class_name Jumpgate
extends Node3D
## The Earth Alliance jumpgate (M6-T14, D69): the generated `jumpgate` mesh, one Jolt box per truss and fin, a `Targetable` that
## locks on like a nav beacon and broadcasts to 1 000 km (so the AI and missions see it), and its `JumpVortex`, fitted inside the
## arms from the markers (`VortexFit.for_gate`). Before each opening it runs its own activation (`GateActivation`): the fin
## stations' lamps flash in turn along all four arms from front to back, then the back ends glow into the vortex's centre flash.
##
## The four arms run parallel to the vortex's axis at its top, bottom and sides, the side arms further out, so they frame an
## elliptical mouth (T19's correction of T13). The origin is the centre of their front
## ends, where the vortex's mouth lies, and the gate faces -Z: arrivals come out along -Z from the arrival point, departures line
## up at the departure point in front and fly in along +Z (`hardpoints.json`). The gate is at rest and has no hull: bolts pass it,
## ships bounce off its arms.
##
## Traffic: every ship goes through the gate's traffic control (`traffic`, rules `GateTraffic`), never the gate itself: it
## decides who goes when, tells each ship what to do and opens the vortex for it. An arrival's ships are placed once the blue
## vortex is fully open (a group through one opening, `arrivals_per_tick` at most a tick when set), each brought out of the
## funnel's black ring by `bring_through`; a departing ship crossing the mouth while the orange vortex lets it pass goes on down
## the funnel (`through_mouth`, M6-T22, `VortexTransits`) and is handed back through its `on_through` when it vanishes at the
## ring. The vortex stays open while any ship is in its funnel. Spawned through `World` from a scenario's `jumpgate` prop.
##
## Far away (M6-T15): its `FarProp` draws the body, vortex and lamps shrunk toward the eye past the far plane, then a far dot
## once the gate is a few pixels across, so it is seen out to its 1 000 km broadcast range with no pop.

const SCENE_PATH: String = "res://src/props/jumpgate.tscn"
const ASSET_ID: String = "jumpgate"
const ASSET_DIR: String = "res://assets/generated/jumpgate"
const HARDPOINTS_PATH: String = ASSET_DIR + "/hardpoints.json"
const GLOW_SHADER: Shader = preload("res://src/props/jump_glow.gdshader")
## The activation's glows, metres across: a lamp's flash and a back end's.
static var LAMP_GLOW_M: float = VortexLook.number("gate", "lamp_glow_m", 120.0)
static var TIP_GLOW_M: float = VortexLook.number("gate", "tip_glow_m", 520.0)
## The glows' brightness, and a glow's light summed over its disc (`jump_glow.gdshaderinc` with its own halo), per radius squared.
const GLOW_TINT: float = 3.0
const GLOW_DISC_SUM: float = 0.632
## The share of the lamps' light seen from a side, the rest hidden by the arms (measured on the GPU from four sides).
const LAMPS_SEEN: float = 0.75
## A gate's beacon is heard 1 000 km out (D69; the wiki and the fan manual both say so), as the nav buoys are.
const BROADCAST_RANGE_M: float = 1.0e6
## Where the hardpoints are missing: the generator's values for 1 200 m arms, 800 m from the axis above and below, 1 240 m at the sides.
const DEFAULT_RADIUS_M: float = 753.9
const DEFAULT_ARRIVAL: Vector3 = Vector3(0.0, 0.0, -75.4)
const DEFAULT_DEPARTURE: Vector3 = Vector3(0.0, 0.0, -1507.8)
const DEFAULT_ARM_RADIUS_M: float = 800.0
const DEFAULT_SIDE_RADIUS_M: float = 1240.0
const DEFAULT_BACK_Z_M: float = 1210.0
const FALLBACK_REACH_M: float = 2200.0
## A departing ship this close to the mouth, in front, may open the vortex, once it is lined up and due
## (`GateFacing.due_to_open`): a ship at the run-in speed is due about here.
const DEPARTURE_OPEN_M: float = 1600.0
## A run-in paced to a time (a departure's `at_mouth_s`, `GateTraffic`) flies no slower and no faster than this.
const PACED_MIN_MPS: float = 40.0
const PACED_MAX_MPS: float = 400.0
## While a departing ship is on its way in, the vortex is kept open at least this much longer each tick.
const DEPARTURE_KEEP_S: float = 1.5
## Crossing the plane this far out (a share of the mouth's ellipse) still counts as going through.
const THROUGH_RADIUS: float = 1.1
## Ships come out of an arrival at this speed along -Z: clear of the plane in well under the 4 s it stays open.
const ARRIVAL_SPEED_MPS: float = 200.0
## A departing AI ship within this of the gate, in front of it, is flown in by the gate: lined up on the axis and run in at the
## run-in's speed as far as its hull can reach (maintainer, 2026-11-19: civilians jumped too slowly).
const LINE_UP_ZONE_M: float = 3500.0
const AI_RUN_IN_MPS: float = 250.0
## Past the mouth a departing AI ship is swallowed in this long, the hyperspace surge (the hull's limits stop at the threshold).
const AI_SWALLOW_S: float = 2.5
## Every gate in the tree, for a ship that looks for one to leave by (M8-T08: a carrier whose drive is still recharging).
const GROUP: StringName = &"jumpgates"

## Shown in the target readout; the console and missions find it by it.
@export var display_name: String = "JUMPGATE":
	set(value):
		display_name = value
		_sync_targetable()

var vortex: JumpVortex = null
## The vortex's size and place, from the markers.
var fit: VortexFit = null
## The lamps' glows (one per fin-station lamp: steady, flashing in turn during the activation) and the back ends', one multimesh.
var activation_glows: MultiMeshInstance3D = null
var collision_body: StaticBody3D = null
## Ticks a departure waited for an arrival (a readout, M8-T17).
var held_back: int = 0
## Keeps the gate drawn its true size out past the far plane, then as a far dot (M6-T15); its `look` holds the body, the
## vortex and the lamps. Null when the asset has no far section.
var far_prop: FarProp = null
## The mouth's half height: the largest circle inside its ellipse.
var radius_m: float = DEFAULT_RADIUS_M
## Gate-local points and directions from the hardpoints.
var arrival_point: Vector3 = DEFAULT_ARRIVAL
var arrival_forward: Vector3 = Vector3.FORWARD
var departure_point: Vector3 = DEFAULT_DEPARTURE
## Departures fly +Z (`Vector3.BACK`): the lane run its departing ships fly (`GateTraffic`, its join point, `GateLineUp`)
## assumes it.
var departure_forward: Vector3 = Vector3.BACK
## Ships placed through an arrival and handed back through a departure (tests, console).
var arrived: int = 0
var departed: int = 0
## Departing ships that crossed the plane near the gate (within `LINE_UP_ZONE_M`) without being swallowed (tests).
var missed: int = 0
## Waiting ships placed a tick at most once the vortex is open (0: all asked in the same instant, the next `GateTraffic.ARRIVAL_GAP_S` later).
## A battle's gate spreads a wave over a few ticks so no single tick pays for all of it.
var arrivals_per_tick: int = 0

## Out of action until then, s of the sim's time: its vortex was made to collapse (`JumpCollapser`).
var out_until_s: float = -INF
## Who goes through next: the gate's traffic control, its rules `GateTraffic`.
var traffic: TrafficControl = null
# Per activation glow: the lamp's station rank (0 the front), or -1 for a back end.
var _glow_ranks: PackedInt32Array = PackedInt32Array()
var _stations: int = 0
# The glows are at their steady levels (nothing to update until the next activation).
var _steady: bool = false

static var _shared_loaded: bool = false
static var _shared_mesh: Mesh = null
static var _shared_data: Dictionary = {}
static var _shared_manifest: Dictionary = {}

@onready var body: MeshInstance3D = $Body
## The stencil value a gate's hull writes; the vortex's funnel reads it (jump_vortex.gdshader, jump_vortex_over_gate.gdshader).
const HULL_STENCIL: int = 64
static var _marked: Dictionary = {}  # hull material -> its stencil-marked copy, shared by every gate
@onready var targetable: Targetable = $Targetable


## A gate ready for `World.spawn()`.
static func create(p_display_name: String) -> Jumpgate:
	var gate := (load(SCENE_PATH) as PackedScene).instantiate() as Jumpgate
	gate.display_name = p_display_name
	gate.name = p_display_name.to_pascal_case().validate_node_name()
	return gate


func _init() -> void:
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	add_to_group(WorldFrame.ANCHORED_GROUP)
	add_to_group(GROUP)
	traffic = TrafficControl.new(GateTraffic.new(self))
	add_child(traffic)


# Its beacon sits in the middle of the mouth: pilots fly through it instead of keeping clear of it.
func _enter_tree() -> void:
	SimCore.set_navigation(get_instance_id(), true)


func _exit_tree() -> void:
	SimCore.set_navigation(get_instance_id(), false)


func _ready() -> void:
	traffic.label = display_name
	_load_shared()
	body.mesh = _shared_mesh
	_mark_hull(body)
	far_prop = FarProp.attach(self, [body] as Array[Node3D], _shared_manifest.get("far", {}),
			FarProp.albedo_of(_shared_manifest), BROADCAST_RANGE_M, display_name)
	var visuals: Node3D = far_prop.look if far_prop != null else self
	_read_points(_shared_data)
	_build_collision(_shared_data)
	fit = VortexFit.for_gate(_shared_data)
	vortex = JumpVortex.create(_shared_data.get("vortex", {}) as Dictionary, false)
	vortex.name = "Vortex"
	vortex.fit = fit
	vortex.frame_owner = self
	vortex.position = Vector3(0.0, 0.0, fit.mouth_z_m)
	visuals.add_child(vortex)
	_build_activation(_shared_data, visuals)
	if far_prop != null:
		far_prop.keep_drawn = [vortex] as Array[Node3D]  # a far open vortex stays itself; its own detail by distance is T20's
	_sync_targetable()


# The hull marks its pixels in the stencil (`HULL_STENCIL`), so the vortex's walls draw solid in front of it and no arm shows
# through them (M8-T17). On copies of the hull's materials: they may be shared with other models.
func _mark_hull(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance.mesh == null:
		return
	for i: int in mesh_instance.mesh.get_surface_count():
		var source: Material = mesh_instance.mesh.surface_get_material(i)
		if HullPaintMaterial.is_paint(source) and not _marked.has(source):
			var paint := source.duplicate() as ShaderMaterial
			paint.shader = HullPaintMaterial.OVER_VORTEX
			_marked[source] = paint
		elif source is BaseMaterial3D and not _marked.has(source):
			var marked := source.duplicate() as BaseMaterial3D
			marked.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
			marked.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
			marked.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
			marked.stencil_reference = HULL_STENCIL
			_marked[source] = marked
		if _marked.has(source):
			mesh_instance.set_surface_override_material(i, _marked[source])


func _process(_delta: float) -> void:
	update_activation()


## Opens the vortex `direction` after the gate's activation (or keeps the one opening that way open); false while it runs the
## other way, or while the gate is shut, but for the player on the way back (`returning`).
func open_vortex(direction: JumpVortex.Direction, hold_s: float = VortexTiming.DEFAULT_HOLD_S, returning: bool = false) -> bool:
	if is_shut() and not returning:
		return false
	return vortex.open(direction, hold_s, GateActivation.DURATION_S)


## How much longer it is out of action, s (0: it works).
func out_left_s() -> float:
	return maxf(out_until_s - SimClock.now(), 0.0)


## Whether it takes nobody now: out of action, or its vortex about to collapse.
func is_shut() -> bool:
	return out_left_s() > 0.0 or vortex != null and vortex.is_active() and vortex.timing.is_doomed()


## Puts the activation's lamps and tips on the vortex's age. Public for tests and captures.
func update_activation() -> void:
	if activation_glows == null:
		return
	# The lamps always burn (steadily between openings); only the activation changes them.
	var running: bool = vortex.is_active() and vortex.timing.lead_s > 0.0 and GateActivation.is_showing(vortex.age_s)
	if not running and _steady:
		return
	_steady = not running
	var age: float = vortex.age_s if running else INF
	var mm: MultiMesh = activation_glows.multimesh
	for i: int in _glow_ranks.size():
		var rank: int = _glow_ranks[i]
		var level: float
		if rank < 0:
			level = GateActivation.tip_level(age) if running else 0.0
		else:
			level = GateActivation.lamp_level(rank, _stations, age) if running else GateActivation.STEADY_LEVEL
		var c: Color = mm.get_instance_color(i)
		c.a = level
		mm.set_instance_color(i, c)


## The level of the lamps at station `rank` now (tests, captures).
func activation_level(rank: int) -> float:
	return GateActivation.lamp_level(rank, _stations, vortex.age_s) if vortex.is_active() else GateActivation.STEADY_LEVEL


## Stops watching `ship` (it was destroyed, or its mission changed its mind); one already in the funnel is let go there, whole.
func cancel_departure(ship: Node3D) -> void:
	var transits: VortexTransits = VortexTransits.for_node(self)
	if transits != null:
		transits.cancel_departure(ship)
	traffic.cancel(ship)


func pending_arrivals() -> int:
	return traffic.pending_arrivals()


func departing() -> int:
	return traffic.departures().size()


## The departing ships' entries, in the order asked (the crossing meter reads them).
func departures() -> Array[Dictionary]:
	return traffic.departures()


## Brings `body`, just placed at `arrival_transform(offset)` with its exit velocity, out of the open arrival vortex (M6-T22): it
## starts at the funnel's black ring, shrunk, and flies out to that place, growing to its whole size by the mouth (`always`: even
## when too small on screen to see, as the player's own ship; `glows`: the ring's flash behind it all the way, as the player's has).
func bring_through(body: RigidBody3D, always: bool = false, glows: bool = false) -> void:
	var transits: VortexTransits = VortexTransits.for_node(self)
	if transits != null:
		transits.begin_arrival(body, vortex, body.global_position, body.linear_velocity, always, glows)


## How far to the side the arrivals placed now come out, in the gate's frame: past the player's ship, if that stays in front of the gate.
var arrival_shift: Vector3 = Vector3.ZERO


## Where the `k`-th ship of an arrival comes out, World-local: the arrival point plus `offset` in the gate's frame (x right, y up,
## so a group comes out side by side), nose along the arrival direction.
func arrival_transform(offset: Vector3 = Vector3.ZERO) -> Transform3D:
	var forward: Vector3 = global_basis * arrival_forward
	return Transform3D(Basis.looking_at(forward, global_basis.y), global_transform * (arrival_point + arrival_shift + offset))


## The arrival velocity, World frame.
func arrival_velocity() -> Vector3:
	return (global_basis * arrival_forward).normalized() * ARRIVAL_SPEED_MPS


## A ship's place in the gate's frame.
func local_of(world_point: Vector3) -> Vector3:
	return to_local(world_point)


## The way through for a departing AI ship, in universe positions: the departure point, the centre, then well past the plane.
func departure_route(world: WorldFrame, cruise_mps: float) -> Route:
	var route := Route.new()
	route.name = "%s DEPARTURE" % display_name
	route.pace = Route.PACE_NONE
	route.loop = false
	route.cruise_mps = cruise_mps
	for point: Vector3 in [departure_point, Vector3.ZERO, departure_forward.normalized() * radius_m * 2.0]:
		route.add(world.to_universe(global_transform * point))
	return route


## Whether an arrival has the gate now (asked for, or its vortex running): it goes first and every departure waits (M8-T17),
## but one asked for waits for a departure that can no longer stop short of the plane (`GateDepartureOrder`).
func arrival_first() -> bool:
	return (traffic.rules as GateTraffic).arrival_first(traffic)


## The AI pilot flying `ship`, or null (the player, a capital).
static func pilot_of(ship: Node) -> AiPilotDriver:
	for child: Node in ship.get_children():
		if child is AiPilotDriver and (child as AiPilotDriver).brain != null:
			return child as AiPilotDriver
	return null


## A departing ship crossed the mouth: it flies on down the funnel to the ring (M6-T22) and is handed back from there.
func through_mouth(ship: Node3D, on_through: Callable, swallow_s: float = 0.0) -> void:
	var through: Callable = func(body: Node3D) -> void:
		departed += 1
		if body is PhysicsBody3D and is_instance_valid(body) and collision_body != null:
			(body as PhysicsBody3D).remove_collision_exception_with(collision_body)
		on_through.call(body)
		if traffic.departures().is_empty() and vortex.passing == 0 and vortex.direction == JumpVortex.Direction.DEPARTURE:
			vortex.close()  # its last ship is through
	var transits: VortexTransits = VortexTransits.for_node(self)
	if ship is RigidBody3D and transits != null and transits.begin_departure(ship as RigidBody3D, vortex, through, swallow_s):
		return
	through.call(ship)


## The arm the collision shape `shape_name` is part of ("arm_0" for "arm_0_fin_1"), or none.
func arm_of(shape_name: String) -> String:
	for arm: Variant in _shared_data.get("arms", []) as Array:
		var named: String = str((arm as Dictionary).get("name", "")) if arm is Dictionary else ""
		if not named.is_empty() and shape_name.begins_with(named + "_"):
			return named
	return ""


func _sync_targetable() -> void:
	var marker := get_node_or_null(^"Targetable") as Targetable
	if marker == null:
		return
	marker.display_name = display_name
	marker.kind = Targetable.Kind.PROP
	marker.role = Targetable.Role.BEACON  # a navigation target, not a civilian ship (M7-T27)
	marker.faction = Factions.NAVIGATION
	marker.velocity = Vector3.ZERO
	marker.broadcast_range_m = BROADCAST_RANGE_M


func _read_points(data: Dictionary) -> void:
	var v: Variant = data.get("vortex")
	if v is Dictionary:
		radius_m = float((v as Dictionary).get("radius_m", DEFAULT_RADIUS_M))
	var a: Variant = data.get("arrival")
	if a is Dictionary:
		arrival_point = JsonFile.vec3((a as Dictionary).get("position"), DEFAULT_ARRIVAL)
		arrival_forward = JsonFile.vec3((a as Dictionary).get("forward"), Vector3.FORWARD).normalized()
	var d: Variant = data.get("departure")
	if d is Dictionary:
		departure_point = JsonFile.vec3((d as Dictionary).get("position"), DEFAULT_DEPARTURE)
		departure_forward = JsonFile.vec3((d as Dictionary).get("forward"), Vector3.BACK).normalized()
		if not departure_forward.is_equal_approx(Vector3.BACK):
			push_error("Jumpgate: %s has departures flying %s, not +Z; the gate's run-in assumes +Z"
					% [HARDPOINTS_PATH, departure_forward])


# One glow per fin-station lamp (ranked by its place along the arm, the same on all four arms) and one per back end, in a single
# multimesh; the lamps' colour from the markers, the back ends' from the vortex's flash.
func _build_activation(data: Dictionary, visuals: Node3D) -> void:
	var points: Array[Vector3] = []
	var colours: Array[Color] = []
	var along := PackedFloat32Array()
	var lights: Variant = data.get("lights")
	if lights is Array:
		for e: Variant in lights as Array:
			if e is Dictionary:
				var p: Vector3 = JsonFile.vec3((e as Dictionary).get("position"), Vector3.ZERO)
				points.append(p)
				colours.append(VortexParts.colour((e as Dictionary).get("colour"), Color(1.0, 0.66, 0.26)))
				along.append(p.z)
	_glow_ranks = GateActivation.station_ranks(along)
	_stations = 0
	for r: int in _glow_ranks:
		_stations = maxi(_stations, r + 1)
	var tips: Array[Vector3] = _tips(data)
	for tip: Vector3 in tips:
		points.append(tip)
		colours.append(vortex.centre_colour)
		_glow_ranks.append(-1)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var material := ShaderMaterial.new()
	material.shader = GLOW_SHADER
	material.set_shader_parameter(&"tint", Vector3.ONE * GLOW_TINT)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = points.size()
	for i: int in points.size():
		var size: float = (TIP_GLOW_M if _glow_ranks[i] < 0 else LAMP_GLOW_M) * 0.5
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), points[i]))
		var c: Color = colours[i]
		c.a = 0.0
		mm.set_instance_color(i, c)
	activation_glows = MultiMeshInstance3D.new()
	activation_glows.name = "ActivationGlows"
	activation_glows.multimesh = mm
	activation_glows.material_override = material
	activation_glows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var reach: float = FALLBACK_REACH_M
	for p: Vector3 in points:
		reach = maxf(reach, p.length() + TIP_GLOW_M)
	activation_glows.custom_aabb = AABB(-Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
	visuals.add_child(activation_glows)
	if far_prop != null:
		far_prop.lamp_light = _steady_lamp_light(colours)


# The light of all the lamps as they burn between openings, for the far dot; `colours` as `_glow_ranks`.
func _steady_lamp_light(colours: Array[Color]) -> Color:
	var sum := Color(0.0, 0.0, 0.0, 0.0)
	for i: int in _glow_ranks.size():
		if _glow_ranks[i] >= 0:
			sum += colours[i]
	var lamp_radius_m: float = LAMP_GLOW_M * 0.5
	return sum * (GateActivation.STEADY_LEVEL * GLOW_TINT * GLOW_DISC_SUM * lamp_radius_m * lamp_radius_m * LAMPS_SEEN)


func _tips(data: Dictionary) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var emitters: Variant = data.get("emitters")
	if emitters is Array:
		for e: Variant in emitters as Array:
			if e is Dictionary:
				out.append(JsonFile.vec3((e as Dictionary).get("position"), Vector3.ZERO))
	if out.is_empty():
		for axis: Vector3 in [Vector3.UP, Vector3.LEFT, Vector3.DOWN, Vector3.RIGHT]:
			var out_m: float = DEFAULT_ARM_RADIUS_M if is_zero_approx(axis.x) else DEFAULT_SIDE_RADIUS_M
			out.append(axis * out_m + Vector3(0.0, 0.0, DEFAULT_BACK_Z_M))
	return out


# One Jolt box per truss and fin, on the rock layer: ships bounce off the arms; nothing else in the world touches them.
func _build_collision(data: Dictionary) -> void:
	collision_body = StaticBody3D.new()
	collision_body.name = "Collision"
	collision_body.collision_layer = CollisionLayers.layer_of(&"rock")
	collision_body.collision_mask = CollisionLayers.mask_of(&"rock")
	add_child(collision_body)
	var raw: Variant = data.get("collision")
	if not (raw is Array):
		return
	for value: Variant in raw as Array:
		var entry: Dictionary = Hardpoints.collision_entry(value)
		if entry.is_empty():
			continue
		var shape := CollisionShape3D.new()
		shape.name = String(entry["name"])
		shape.shape = entry["shape"]
		shape.transform = entry["transform"]
		collision_body.add_child(shape)


static func _load_shared() -> void:
	if _shared_loaded:
		return
	_shared_loaded = true
	_shared_mesh = MeshAssets.for_asset(ASSET_ID)
	_shared_manifest = MeshAssets.read_manifest(ASSET_ID)
	if _shared_mesh == null:
		push_warning("Jumpgate: %s has no textured mesh (run scripts/gen_assets.sh, then import); the gate has no body" % ASSET_ID)
	_shared_data = JsonFile.object_if_any(HARDPOINTS_PATH)
	if _shared_data.is_empty():
		push_warning("Jumpgate: no %s; the vortex and its points take the generator's defaults" % HARDPOINTS_PATH)
