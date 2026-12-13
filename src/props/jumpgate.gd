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
## Traffic: `request_arrival` opens the blue vortex and places the waiting ships once it is fully open (a group comes through
## one opening, `arrivals_per_tick` at most a tick when set), each brought out of the funnel's black ring by `bring_through`;
## `send_departure` watches a ship flying in, opens the orange vortex as it nears, takes it on down the funnel once it crosses
## the mouth (M6-T22, `VortexTransits`) and hands it back through `on_through` when it vanishes at the ring. The vortex stays
## open while any ship is in its funnel. The rules for who flies where are the callers' (missions, encounters, the player's
## jump); the gate only keeps the vortex in step with them. Spawned through `World` from a scenario's `jumpgate` prop.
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
## A run-in paced to a time (`send_departure`'s `at_mouth_s`) flies no slower and no faster than this.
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
## Departures fly +Z (`Vector3.BACK`): the gate's run-in for the ships it flies (`_fly_in`, its join point,
## `GateLineUp`) assumes it.
var departure_forward: Vector3 = Vector3.BACK
## Ships placed through an arrival and handed back through a departure (tests, console).
var arrived: int = 0
var departed: int = 0
## Departing ships that crossed the plane near the gate (within `LINE_UP_ZONE_M`) without being swallowed (tests).
var missed: int = 0
## Waiting ships placed a tick at most once the vortex is open (0: all at once). A battle's gate spreads a wave over a few
## ticks so no single tick pays for all of it.
var arrivals_per_tick: int = 0

var _pending_arrivals: Array[Callable] = []
var _order := GateDepartureOrder.new()  # which goes first, an asked-for arrival or a departure that cannot stop
var _arrival_tick: int = -1  # the physics tick `_arrived_this_tick` counts in
var _arrived_this_tick: int = 0
# Per activation glow: the lamp's station rank (0 the front), or -1 for a back end.
var _glow_ranks: PackedInt32Array = PackedInt32Array()
var _stations: int = 0
# The glows are at their steady levels (nothing to update until the next activation).
var _steady: bool = false
# One entry per departing ship: {body: Node3D, on_through: Callable, z: float (gate-local z last tick)}.
var _departures: Array[Dictionary] = []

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


func _ready() -> void:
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
		var source := mesh_instance.mesh.surface_get_material(i) as BaseMaterial3D
		if source == null:
			continue
		if not _marked.has(source):
			var marked := source.duplicate() as BaseMaterial3D
			marked.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
			marked.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
			marked.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
			marked.stencil_reference = HULL_STENCIL
			_marked[source] = marked
		mesh_instance.set_surface_override_material(i, _marked[source])


func _physics_process(_delta: float) -> void:
	_step_arrivals()
	_step_departures()


func _process(_delta: float) -> void:
	update_activation()


## Opens the vortex `direction` after the gate's activation (or keeps the one opening that way open); false while it runs the
## other way.
func open_vortex(direction: JumpVortex.Direction, hold_s: float = VortexTiming.DEFAULT_HOLD_S) -> bool:
	return vortex.open(direction, hold_s, GateActivation.DURATION_S)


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


## Opens the arrival vortex (or joins the one opening) and calls `place` once it is fully open; `place` puts the ship at
## `arrival_transform` itself. An opening the other way is let finish first; with `wins` no departure holds it (the player's).
func request_arrival(place: Callable, wins: bool = false) -> void:
	_order.arrival_wins = _order.arrival_wins or wins
	_pending_arrivals.append(place)
	_step_arrivals()


## Watches `ship` flying in: the departure vortex opens as it nears and `on_through(ship)` runs once it crosses the vortex.
## `swallow_s` > 0: from the mouth to the ring in that many seconds, whatever its speed (the player's jump, M8-T29).
## `at_mouth_s` >= 0 (SimClock time): the gate paces its run-in to cross the mouth then (a wingman trailing the player, M8-T17),
## on its own `lane` (x, y in the gate's frame, parallel to the axis), so ships sent together never meet on the axis.
func send_departure(ship: Node3D, on_through: Callable, swallow_s: float = 0.0, at_mouth_s: float = -1.0,
		lane: Vector2 = Vector2.ZERO) -> void:
	cancel_departure(ship)
	_departures.append({"body": ship, "on_through": on_through, "z": to_local(ship.global_position).z, "swallow_s": swallow_s,
			"at_mouth_s": at_mouth_s, "lane": lane})


## Stops watching `ship` (it was destroyed, or its mission changed its mind); one already in the funnel is let go there, whole.
func cancel_departure(ship: Node3D) -> void:
	var transits: VortexTransits = VortexTransits.for_node(self)
	if transits != null:
		transits.cancel_departure(ship)
	for i: int in range(_departures.size() - 1, -1, -1):
		if _departures[i]["body"] == ship:
			_release_flown(_departures[i])
			_departures.remove_at(i)


func pending_arrivals() -> int:
	return _pending_arrivals.size()


func departing() -> int:
	return _departures.size()


## Brings `body`, just placed at `arrival_transform(offset)` with its exit velocity, out of the open arrival vortex (M6-T22): it
## starts at the funnel's black ring, shrunk, and flies out to that place, growing to its whole size by the mouth (`always`: even
## when too small on screen to see, as the player's own ship; `burst_s` > 0: out in that many seconds, as the player bursts out).
func bring_through(body: RigidBody3D, always: bool = false, burst_s: float = 0.0) -> void:
	var transits: VortexTransits = VortexTransits.for_node(self)
	if transits != null:
		transits.begin_arrival(body, vortex, body.global_position, body.linear_velocity, always, burst_s)


## Where the `k`-th ship of an arrival comes out, World-local: the arrival point plus `offset` in the gate's frame (x right, y up,
## so a group comes out side by side), nose along the arrival direction.
func arrival_transform(offset: Vector3 = Vector3.ZERO) -> Transform3D:
	var forward: Vector3 = global_basis * arrival_forward
	return Transform3D(Basis.looking_at(forward, global_basis.y), global_transform * (arrival_point + offset))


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


func _step_arrivals() -> void:
	if _pending_arrivals.is_empty() or vortex == null:
		return
	if vortex.is_open_for(JumpVortex.Direction.ARRIVAL):
		var tick: int = Engine.get_physics_frames()
		if tick != _arrival_tick:
			_arrival_tick = tick
			_arrived_this_tick = 0
		var take: int = _pending_arrivals.size()
		if arrivals_per_tick > 0:
			take = mini(take, maxi(arrivals_per_tick - _arrived_this_tick, 0))
		var waiting: Array[Callable] = _pending_arrivals.slice(0, take)
		_pending_arrivals = _pending_arrivals.slice(take)
		_order.arrival_wins = _order.arrival_wins and not _pending_arrivals.is_empty()
		_arrived_this_tick += take
		for place: Callable in waiting:
			if place.is_valid():
				place.call()
				arrived += 1
		return
	if vortex.open_in_s(JumpVortex.Direction.ARRIVAL) == INF and not _order.departure_first(self, _departures):
		open_vortex(JumpVortex.Direction.ARRIVAL)  # refused while a departure runs: tried again next tick


func _step_departures() -> void:
	if _departures.is_empty() or vortex == null:
		return
	for i: int in range(_departures.size() - 1, -1, -1):
		var entry: Dictionary = _departures[i]
		var ship := entry["body"] as Node3D
		if not is_instance_valid(ship) or not ship.is_inside_tree() or not ship.is_visible_in_tree():
			_release_flown(entry)
			_departures.remove_at(i)
			continue
		if vortex.is_active() and vortex.direction == JumpVortex.Direction.DEPARTURE:
			vortex.spare(ship)  # on its way through: neither killed nor kept out by it (M8-T17)
		if arrival_first():
			_hold_back(entry)
			continue
		var local: Vector3 = to_local(ship.global_position)
		var was_z: float = entry["z"]
		entry["z"] = local.z
		# Taken only inside the mouth with its jump axis on the gate's (Q14); anything else crossing is a miss and goes round.
		var inside: bool = fit.contains(Vector2(local.x, local.y), THROUGH_RADIUS) \
				and GateFacing.aligned(ship, global_basis * departure_forward)
		if was_z < 0.0 and local.z >= 0.0 and inside and vortex.is_passable_for(JumpVortex.Direction.DEPARTURE):
			_departures.remove_at(i)
			var swallow: float = float(entry.get("swallow_s", 0.0))
			_through_mouth(ship, entry["on_through"] as Callable, swallow if swallow > 0.0 else AI_SWALLOW_S)
			continue
		if was_z < 0.0 and local.z >= 0.0 and local.length() <= LINE_UP_ZONE_M:
			_missed(entry)  # past the plane beside the mouth or before it opened (far off, a crossing is no departure)
		if local.z < 0.0:
			entry.erase("behind")
		if local.z < 0.0 and local.length() <= LINE_UP_ZONE_M or entry.has("behind") or entry.has("driver"):
			_fly_in(entry, ship, local)
		entry["ready"] = local.z < 0.0 and local.length() <= DEPARTURE_OPEN_M \
				and GateFacing.lined_up_to_open(entry, ship, local, global_basis * departure_forward, fit)  # Q14
		if entry["ready"] and GateFacing.due_to_open(self, entry, ship, local):
			if not open_vortex(JumpVortex.Direction.DEPARTURE):
				continue  # an arrival is running: it opens once that one has closed
			vortex.extend(DEPARTURE_KEEP_S)
	if _departures.is_empty() and vortex.direction == JumpVortex.Direction.DEPARTURE and vortex.passing == 0:
		vortex.close()


# A departing AI ship in front of the gate: the gate flies it (its pilot set aside), lining it up on the axis and running it in at
# the run-in's speed as far as its mains can take it, so a civilian jumps briskly and on the axis instead of slowing for the gate.
# The player's own jump has its own autopilot (`GateAutopilot` through `JumpgateHost`).
func _fly_in(entry: Dictionary, ship: Node3D, local: Vector3) -> void:
	var body := ship as Ship
	var driver: AiPilotDriver = _pilot_of(ship)
	if body == null or body.spec == null or driver == null:
		return
	if not entry.has("capability"):
		entry["capability"] = ShipCapability.from_spec(body.spec, body.get_layout())
		entry["driver"] = driver
		driver.in_passage = true
		if collision_body != null:
			body.add_collision_exception_with(collision_body)  # flown by the gate: never against its own arms
	var capability: ShipCapability = entry["capability"]
	var transits: VortexTransits = VortexTransits.for_node(self)
	var velocity: Vector3 = body.linear_velocity - (transits.rest_velocity() if transits != null else Vector3.ZERO)
	var axis: Vector3 = (global_basis * departure_forward).normalized()
	var speed: float = minf(AI_RUN_IN_MPS, sqrt(velocity.length_squared() + capability.a_main * local.length()))
	var at_mouth: float = float(entry.get("at_mouth_s", -1.0))
	if at_mouth >= 0.0:  # paced to cross the mouth on time
		speed = clampf(local.length() / maxf(at_mouth - SimClock.now(), 0.25), PACED_MIN_MPS, PACED_MAX_MPS)
	var cmd: FlightCommand
	var lane: Vector2 = entry.get("lane", Vector2.ZERO)
	var lined: bool = local.z < 0.0 and GateLineUp.latched(bool(entry.get("lined_up", false)), local,
			global_basis.inverse() * velocity, lane, fit, capability)
	entry["lined_up"] = lined
	if lined:  # held short while the vortex cannot take it (closing, or shut with the ship near and not yet in line to open it)
		cmd = GateLineUp.run_in_command(global_transform * Vector3(lane.x, lane.y, 0.0), axis, local, body, velocity, speed,
				vortex.open_in_s(JumpVortex.Direction.DEPARTURE), vortex.is_active() or local.length() <= DEPARTURE_OPEN_M
				and not entry.get("ready", false), capability, at_mouth >= 0.0)
	else:
		cmd = GateLineUp.command(global_transform, local, velocity, body.global_basis, lane, speed, fit, capability,
				GateFacing.reverse(body))
	body.set_flight_command(cmd)


# A departing ship the gate was flying is given back to its pilot (its departure called off).
func _release_flown(entry: Dictionary) -> void:
	var driver: AiPilotDriver = entry.get("driver")
	if driver != null and is_instance_valid(driver):
		driver.in_passage = false
	var ship := entry.get("body") as PhysicsBody3D
	if ship != null and is_instance_valid(ship) and collision_body != null:
		ship.remove_collision_exception_with(collision_body)


## Whether an arrival has the gate now (asked for, or its vortex running): it goes first and every departure waits (M8-T17),
## but one asked for waits for a departure that can no longer stop short of the plane (`GateDepartureOrder`).
func arrival_first() -> bool:
	return not _pending_arrivals.is_empty() and not _order.departure_first(self, _departures) \
			or vortex.is_active() and vortex.direction == JumpVortex.Direction.ARRIVAL


# A departing ship crossed the plane near the gate unswallowed: counted; one with an AI pilot is the gate's from now on, flown
# round the arms to the front and in (`GateLineUp.command`). The player's or a capital's own helm brings it round.
func _missed(entry: Dictionary) -> void:
	if _pilot_of(entry["body"] as Node) != null:
		entry["behind"] = true
	entry["lined_up"] = false
	missed += 1
	push_warning("Jumpgate: %s crossed the plane without being swallowed" % (entry["body"] as Node).name)


# A departing ship waits while an arrival has the gate: the gate stops flying it, so its own pilot keeps it clear of the mouth
# and the way out (the keep-out); it is flown in again once the arrival is through.
func _hold_back(entry: Dictionary) -> void:
	if entry.has("driver"):
		_release_flown(entry)
		for key: String in ["capability", "driver", "lined_up"]:
			entry.erase(key)
	var local: Vector3 = to_local((entry["body"] as Node3D).global_position)
	if float(entry["z"]) < 0.0 and local.z >= 0.0 and local.length() <= LINE_UP_ZONE_M:
		_missed(entry)  # its own pilot took it across the plane: the gate brings it round once the arrival is through
	entry["z"] = local.z
	held_back += 1


# The AI pilot flying `ship`, or null (the player, a capital).
static func _pilot_of(ship: Node) -> AiPilotDriver:
	for child: Node in ship.get_children():
		if child is AiPilotDriver and (child as AiPilotDriver).brain != null:
			return child as AiPilotDriver
	return null


# A departing ship crossed the mouth: it flies on down the funnel to the ring (M6-T22) and is handed back from there.
func _through_mouth(ship: Node3D, on_through: Callable, swallow_s: float = 0.0) -> void:
	var through: Callable = func(body: Node3D) -> void:
		departed += 1
		if body is PhysicsBody3D and is_instance_valid(body) and collision_body != null:
			(body as PhysicsBody3D).remove_collision_exception_with(collision_body)
		on_through.call(body)
		if _departures.is_empty() and vortex.passing == 0 and vortex.direction == JumpVortex.Direction.DEPARTURE:
			vortex.close()  # its last ship is through
	var transits: VortexTransits = VortexTransits.for_node(self)
	if ship is RigidBody3D and transits != null and transits.begin_departure(ship as RigidBody3D, vortex, through, swallow_s):
		return
	through.call(ship)


func _sync_targetable() -> void:
	var marker := get_node_or_null(^"Targetable") as Targetable
	if marker == null:
		return
	marker.display_name = display_name
	marker.kind = Targetable.Kind.PROP
	marker.role = Targetable.Role.BEACON  # a navigation target, not a civilian ship (M7-T27)
	marker.velocity = Vector3.ZERO
	marker.broadcast_range_m = BROADCAST_RANGE_M


func _read_points(data: Dictionary) -> void:
	var v: Variant = data.get("vortex")
	if v is Dictionary:
		radius_m = float((v as Dictionary).get("radius_m", DEFAULT_RADIUS_M))
	var a: Variant = data.get("arrival")
	if a is Dictionary:
		arrival_point = _vec((a as Dictionary).get("position"), DEFAULT_ARRIVAL)
		arrival_forward = _vec((a as Dictionary).get("forward"), Vector3.FORWARD).normalized()
	var d: Variant = data.get("departure")
	if d is Dictionary:
		departure_point = _vec((d as Dictionary).get("position"), DEFAULT_DEPARTURE)
		departure_forward = _vec((d as Dictionary).get("forward"), Vector3.BACK).normalized()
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
				var p: Vector3 = _vec((e as Dictionary).get("position"), Vector3.ZERO)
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
	material.set_shader_parameter(&"tint", Vector3(3.0, 3.0, 3.0))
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


func _tips(data: Dictionary) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var emitters: Variant = data.get("emitters")
	if emitters is Array:
		for e: Variant in emitters as Array:
			if e is Dictionary:
				out.append(_vec((e as Dictionary).get("position"), Vector3.ZERO))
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
	var file := FileAccess.open(HARDPOINTS_PATH, FileAccess.READ)
	if file == null:
		push_warning("Jumpgate: no %s; the vortex and its points take the generator's defaults" % HARDPOINTS_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		_shared_data = parsed


static func _vec(raw: Variant, fallback: Vector3) -> Vector3:
	if raw is Array and (raw as Array).size() == 3:
		var a: Array = raw
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback
