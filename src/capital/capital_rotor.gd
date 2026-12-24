class_name CapitalRotor
extends AnimatableBody3D
## One rotating section of a capital ship (M10-T07, D12.4): a kinematic body turned about its pivot on the hull every tick,
## as the station's drum is (§20.1), so Jolt gives its skin the motion it has and ships collide with it. Built from the
## manifest's piece (`pivot`, `axis`, `spin_rad_s`) and its sections' collision, which sit in the piece's own frame.
##
## It is a child of its capital but placed by script in the World (`top_level`), aimed one tick ahead of the hull so the two
## move together through Jolt's step. Its hits and rams are the capital's: its `Damageable` shares the capital's hull points,
## routes its hits to the capital's sections and passes every signal on (the capital's `section_hit` names the section). A
## kinematic body is as heavy as the world to Jolt: a capital that rams another's rotor is stopped as by a wall (known gap
## until a ram resolver takes rotors).
##
## Only near the player does its body move in Jolt (M10-T68): a moving kinematic body costs Jolt every tick, and only a ship near
## the player needs its skin's turn. Farther out the body leaves Jolt and copies of its shapes rest on the hull at the rest
## turn; the picture and the core's hit surface (which follows the node) turn everywhere.

## Beyond the player's near radius (`ai_think_near_m`) by this much before the drum parks, so a ship on the edge does not flip
## it every tick.
const PARK_MARGIN_M: float = 200.0

## The hull this rotor belongs to.
var capital: CapitalShip = null
## The piece's name in the manifest, the pivot in the capital's frame, the turn axis (piece frame) and the spin, rad/s.
var piece_name: String = ""
var pivot: Vector3 = Vector3.ZERO
var axis: Vector3 = Vector3.BACK
var spin_rad_s: float = 0.0
## Its turn now, radians.
var angle: float = 0.0
var hull: Damageable = null
## Its sections' collision shapes, and its hit volumes as the core's surface takes them.
var shape_count: int = 0
var packed_volumes := PackedFloat64Array()
var packed_hulls := PackedFloat64Array()
## The picture, on a pivot under the capital turned each frame (interpolated with the hull).
var visual_pivot: Node3D = null
## Whether its body moves in Jolt now (near the player); when not, its collision is parked on the hull.
var moving: bool = true
## The farthest its skin reaches from the pivot, m (for the distance to the player).
var reach_m: float = 0.0

## The size its ship has in a jump vortex's funnel, 1 outside one (`shrink`).
var size: float = 1.0

# Its shapes' parked copies: shape owners on the capital, at the rest turn, enabled only while parked.
var _parked_owners := PackedInt32Array()
# The player's place and the near radius, read once a tick for every rotor.
static var _player_frame: int = -1
static var _player_live: bool = false
static var _player_at: Vector3 = Vector3.ZERO
static var _near_m: float = 2000.0


## A rotor for `cap` from manifest piece `entry` (named `p_name`) and its sections' `shapes` and `volumes`.
static func make(cap: CapitalShip, p_name: String, entry: Dictionary, shapes: Array[Dictionary], volumes: Array[HitShape]) -> CapitalRotor:
	var rotor := CapitalRotor.new()
	rotor.setup(cap, p_name, entry, shapes, volumes)
	return rotor


## Makes this body the piece `make` was asked for.
func setup(cap: CapitalShip, p_name: String, entry: Dictionary, shapes: Array[Dictionary], volumes: Array[HitShape]) -> void:
	name = "Rotor_%s" % p_name.to_pascal_case()
	capital = cap
	piece_name = p_name
	pivot = _vec3(entry.get("pivot", [0.0, 0.0, 0.0]))
	var raw_axis: Vector3 = _vec3(entry.get("axis", [0.0, 0.0, 1.0]))
	axis = raw_axis.normalized() if raw_axis.length() > 1e-6 else Vector3.BACK
	spin_rad_s = float(entry.get("spin_rad_s", 0.0))
	top_level = true
	sync_to_physics = false  # the script places it each tick: Jolt moves it there with the speed that takes
	collision_layer = cap.collision_layer
	collision_mask = cap.collision_mask
	for shape: Dictionary in shapes:
		var node := CollisionShape3D.new()
		node.name = str(shape["name"]).to_pascal_case().validate_node_name()
		node.shape = shape["shape"]
		node.transform = shape["transform"]
		add_child(node, true)
		if shape["shape"] is ConvexPolygonShape3D:
			for p: Vector3 in (shape["shape"] as ConvexPolygonShape3D).points:
				reach_m = maxf(reach_m, ((shape["transform"] as Transform3D) * p).length())
	shape_count = shapes.size()
	packed_volumes = Station.pack_volumes(volumes)
	packed_hulls = Station.pack_hulls(shapes, volumes)
	var entries: Array[Dictionary] = []
	for v: HitShape in volumes:
		entries.append(Station.volume_entry(v))
	hull = Damageable.new()
	hull.name = "Hull"
	hull.setup(entries, 1.0, cap.faction)
	add_child(hull)


func _ready() -> void:
	add_collision_exception_with(capital)
	_park_shapes()
	set_meta(Targetable.SPEAKS_FOR, capital.targetable)  # its shots and hits answer for the capital
	hull.hull = capital.damageable.hull  # one set of hull points for the whole ship
	hull.hit_router = capital.route_hit  # its hits land on its sections (M10-T08)
	hull.ram_mass_kg = capital.mass
	hull.ram_safe_dv_mps = capital.damageable.ram_safe_dv_mps
	hull.ram_lethal_dv_mps = capital.damageable.ram_lethal_dv_mps
	hull.hit_taken.connect(func(info: HitInfo) -> void:
		info.set_meta(CapitalShip.PIECE_META, piece_name)  # the capital names the section on this body
		capital.damageable.hit_taken.emit(info))
	hull.damaged.connect(func(info: HitInfo, applied: float) -> void: capital.damageable.damaged.emit(info, applied))
	hull.destroyed.connect(func(info: HitInfo) -> void: capital.damageable.destroyed.emit(info))
	hull.hits_landed.connect(func(summary: HitSummary) -> void: capital.damageable.hits_landed.emit(summary))


## Where the rotor stands with the hull at `hull_xform` and turned by `turn`, World frame.
func pose_for(hull_xform: Transform3D, turn: float) -> Transform3D:
	return hull_xform * Transform3D(Basis(axis, turn), pivot)


## One tick: turned on by `delta` and aimed where the hull will be after this tick's step.
func step(delta: float) -> void:
	angle = fposmod(angle + spin_rad_s * delta, TAU)
	if not is_inside_tree() or size != 1.0:
		return
	var near: bool = _near_player()
	if near != moving:
		_set_moving(near)
	apply_pose(pose_for(_hull_ahead(delta), angle))


## Places the drum's body (and so the core's hit surface) at World pose `xform`; Jolt sweeps it there only while it moves.
## The one place a pose reaches the body, so the core can later feed it (M10-T105).
func apply_pose(xform: Transform3D) -> void:
	global_transform = xform


## Puts the rotor where it belongs now with no motion (spawn, a rebase, back from the tier): moved as a kinematic body it would
## sweep the whole jump and ram whatever it crossed.
func snap() -> void:
	if not is_inside_tree() or size != 1.0:
		return
	var target: Transform3D = pose_for(capital.global_transform, angle)
	var rid: RID = get_rid()
	PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
	global_transform = target
	reset_physics_interpolation()
	if not moving:
		PhysicsServer3D.body_set_space(rid, RID())  # back from the tier or a rebase still parked: out of Jolt again


## Turns the picture to where it stands `fraction` of the way through the frame's tick.
func draw_turn(fraction: float) -> void:
	visual_pivot.transform = Transform3D(Basis(axis, visual_angle(fraction)) * size, pivot * size)


## Its ship is `factor` of its size (`TransitScale`): the picture shrinks with it. Its body is out of play meanwhile, for Jolt and
## for the core: the hull's stands for the whole ship, and a full-size drum would stop the craft flying in behind.
func shrink(factor: float) -> void:
	if factor == size:
		return
	var folded: bool = size != 1.0
	size = factor
	draw_turn(1.0)
	if (factor != 1.0) == folded or not is_inside_tree():
		return
	visible = folded
	if not folded:
		PhysicsServer3D.body_set_space(get_rid(), RID())
		for owner_id: int in _parked_owners:
			capital.shape_owner_set_disabled(owner_id, true)
	else:
		_set_moving(moving)


## The turn it has `seconds` after now, radians.
func angle_after(seconds: float) -> float:
	return fposmod(angle + spin_rad_s * seconds, TAU)


## The turn as drawn `fraction` of the way through the frame's tick.
func visual_angle(fraction: float) -> float:
	return angle_after((fraction - 1.0) * SimClock.tick_s())


# Whether the player flies within the near radius of its skin (the think rate's rule, M4-T04), with a margin to leave it; no
# live player keeps it moving, as before the rule.
func _near_player() -> bool:
	var frame: int = Engine.get_physics_frames()
	if frame != _player_frame:
		_player_frame = frame
		var player: Combatant = AiPilotDriver.player
		_player_live = player != null and is_instance_valid(player.ship) and player.damageable != null \
				and player.damageable.is_active()
		if _player_live:
			_player_at = player.ship.global_position
		_near_m = float(Settings.get_value(&"ai_think_near_m"))
	if not _player_live:
		return true
	var gap: float = _player_at.distance_to(capital.global_transform * pivot) - reach_m
	return gap <= _near_m + (PARK_MARGIN_M if moving else 0.0)


# Moves the body in Jolt again (near) or takes it out and rests its collision on the hull (far).
func _set_moving(on: bool) -> void:
	moving = on
	for owner_id: int in _parked_owners:
		capital.shape_owner_set_disabled(owner_id, on)
	if on:
		PhysicsServer3D.body_set_space(get_rid(), get_world_3d().space)
		snap()  # at the turn the picture shows, with no sweep from where it parked
	else:
		PhysicsServer3D.body_set_space(get_rid(), RID())


# Copies of its shapes on the capital at the rest turn, off until it parks.
func _park_shapes() -> void:
	var rest := Transform3D(Basis.IDENTITY, pivot)
	for node: Node in get_children():
		if node is CollisionShape3D:
			var owner_id: int = capital.create_shape_owner(self)
			capital.shape_owner_add_shape(owner_id, (node as CollisionShape3D).shape)
			capital.shape_owner_set_transform(owner_id, rest * (node as CollisionShape3D).transform)
			capital.shape_owner_set_disabled(owner_id, true)
			_parked_owners.append(owner_id)


# The hull's pose one tick on, from its velocity and spin: where Jolt's step will take it.
func _hull_ahead(delta: float) -> Transform3D:
	var xform: Transform3D = capital.global_transform
	var w: Vector3 = capital.angular_velocity
	var turned: Basis = xform.basis
	if w.length_squared() > 1e-12:
		turned = Basis(w.normalized(), w.length() * delta) * turned
	return Transform3D(turned.orthonormalized(), xform.origin + capital.linear_velocity * delta)


static func _vec3(value: Variant) -> Vector3:
	if value is Array and (value as Array).size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO
