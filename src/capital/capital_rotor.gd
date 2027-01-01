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
##
## The core works out its turn, its place and whether it moves, every tick (`CapitalRotorRows`); this node takes them (`take`).

## The hull this rotor belongs to.
var capital: CapitalShip = null
## The piece's name in the manifest, the pivot in the capital's frame, the turn axis (piece frame) and the spin, rad/s.
var piece_name: String = ""
var pivot: Vector3 = Vector3.ZERO
var axis: Vector3 = Vector3.BACK
var spin_rad_s: float = 0.0
## The spin it has while it runs, rad/s, and whether it runs only while its ship stands open (`runs_open` in the manifest: a hold's gears).
var built_spin_rad_s: float = 0.0
var runs_open: bool = false
## Its turn now, radians: the core's, as of the last tick in play.
var angle: float = 0.0
var hull: Damageable = null
## Its sections' collision shapes, and its hit volumes as the core's surface takes them.
var shape_count: int = 0
var packed_volumes := PackedFloat64Array()
var packed_hulls := PackedFloat64Array()
## The picture, on a pivot under the capital turned each frame (interpolated with the hull).
var visual_pivot: Node3D = null
## What draws it, on that pivot.
var picture: RenderPiece = null
## The small lights on it, which turn with it; null for a piece without.
var tip_lights: CapitalTipLights = null
## Whether its body moves in Jolt now (near the player); when not, its collision is parked on the hull.
var moving: bool = true
## The farthest its skin reaches from the pivot, m (for the distance to the player).
var reach_m: float = 0.0
## How far its collision shapes reach from the axis it turns on, m: what it sweeps. 0 with no convex shape.
var sweep_m: float = 0.0

## The size its ship has in a jump vortex's funnel, 1 outside one (`shrink`).
var size: float = 1.0
## It is part of the hull that never moves on it and can come off whole (`come_off`): the Primus's mass driver.
var fixed: bool = false
## It came off: neither drawn nor hit until `come_off(false)`.
var is_off: bool = false

# Its shapes' parked copies: shape owners on the capital, at the rest turn, enabled only while parked.
var _parked_owners := PackedInt32Array()


## Makes this body `cap`'s manifest piece `entry` (named `p_name`), with its sections' `shapes` and `volumes`.
func setup(cap: CapitalShip, p_name: String, entry: Dictionary, shapes: Array[Dictionary], volumes: Array[HitShape]) -> void:
	name = "Rotor_%s" % p_name.to_pascal_case()
	capital = cap
	piece_name = p_name
	pivot = JsonFile.vec3(entry.get("pivot", [0.0, 0.0, 0.0]))
	var raw_axis: Vector3 = JsonFile.vec3(entry.get("axis", [0.0, 0.0, 1.0]))
	axis = raw_axis.normalized() if raw_axis.length() > 1e-6 else Vector3.BACK
	built_spin_rad_s = float(entry.get("spin_rad_s", 0.0))
	runs_open = bool(entry.get("runs_open", false))
	fixed = bool(entry.get("fixed", false))
	spin_rad_s = 0.0 if runs_open else built_spin_rad_s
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
				var at: Vector3 = (shape["transform"] as Transform3D) * p
				reach_m = maxf(reach_m, at.length())
				sweep_m = maxf(sweep_m, at.slide(axis).length())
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


## One tick as the core worked it out: turned to `turn`, moving in Jolt while `near`, and its body (and so the core's hit surface)
## at World pose `pose`, where Jolt's step takes the hull; Jolt sweeps it there only while it moves.
func take(turn: float, near: bool, pose: Transform3D) -> void:
	angle = turn
	if is_folded() or not is_inside_tree():
		return
	if near != moving:
		_set_moving(near)
	global_transform = pose


## Whether its body is out of play: its ship is shrunk in a jump vortex, or it came off.
func is_folded() -> bool:
	return size != 1.0 or is_off


## Whether far away it is drawn at its own turn: one that turns by itself, or stands fixed (a gun is drawn as its mount aims it).
func turns() -> bool:
	return built_spin_rad_s != 0.0 or fixed


## It comes off its ship (`off`), its picture and its body with it, or is put back.
func come_off(off: bool) -> void:
	if off == is_off:
		return
	var folded: bool = is_folded()
	is_off = off
	visual_pivot.visible = not off
	_fold(folded)


## Every place a point `p` of its frame can be while it turns, in the ship's frame; empty for one that goes all the way round.
func places_of(_p: Vector3) -> PackedVector3Array:
	return PackedVector3Array()


## Sets one that runs only while its ship stands open going, or stops it; it is drawn only when `shown`, not inside the closed hull.
func run(on: bool, shown: bool) -> void:
	if not runs_open:
		return
	spin_rad_s = built_spin_rad_s if on else 0.0
	visual_pivot.visible = shown
	var core: Object = capital.surfaces.core
	if core != null and is_instance_valid(core):
		core.capital_set_rotor_spin(capital.get_instance_id(), capital.rotors.find(self), spin_rad_s)


## Tells `core` how it stands on its ship when it is more than a drum on its axle (piece `index` of the ship's body `body_id`).
func hand_stand(_core: Object, _body_id: int, _index: int) -> void:
	pass


## Puts the rotor where it belongs now with no motion (spawn, a rebase, back from the tier): moved as a kinematic body it would
## sweep the whole jump and ram whatever it crossed.
func snap() -> void:
	if not is_inside_tree() or is_folded():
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
	var stands: Transform3D = pose_for(Transform3D.IDENTITY, visual_angle(fraction))
	visual_pivot.transform = Transform3D(stands.basis * size, stands.origin * size)


## Its ship is `factor` of its size (`TransitScale`): the picture shrinks with it. Its body is out of play meanwhile, for Jolt and
## for the core: the hull's stands for the whole ship, and a full-size drum would stop the craft flying in behind.
func shrink(factor: float) -> void:
	if factor == size:
		return
	var folded: bool = is_folded()
	size = factor
	draw_turn(1.0)
	_fold(folded)


# Takes its body out of play, for Jolt and for the core, or back in, when that is not as it was (`folded`).
func _fold(folded: bool) -> void:
	if is_folded() == folded:
		return
	if capital.surfaces.core != null:
		capital.surfaces.core.capital_fold_rotor(capital.get_instance_id(), capital.rotors.find(self), not folded)
	if not is_inside_tree():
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
