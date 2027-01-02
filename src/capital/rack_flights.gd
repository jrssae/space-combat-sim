class_name RackFlights
extends RefCounted
## The warships of a carrier's racks (`WarshipRacks`) that are out, and their flight off the racks and back: a drop straight down out of the
## recess, the way home round the hull to a point below the own rack and up to it, and the places they form up in. The native docking rows
## fly it (`ScsDockRows`, as a bay's craft): they place a ship that drops or is drawn in, and say what one on its way should fly, which is
## handed to its helm here. In between its own captain has it.
##
## Seven kilometers of hull that swing or roll round reach whoever is beside them faster than a warship gets out of the way. So they fly in
## formation where a turn about no single axis brings it (`RackWings.flank_places`), and the rows steer them off the hull as it turns
## (`off_hull.rs`); their captains keep out of its sweep. Only a ship on its rack, dropping or being drawn in may touch it.

signal released(hull: CapitalShip)
signal docked(hull: CapitalShip, wing: int)

## AWAY: in a funnel, or gone through it.
enum Stage { LEAVING, OUT, HOMING, DRAWN_IN, FORMING, AWAY }

## One coming home first flies to this far below its approach point, m, then up its lane; within the cone of this cosine it may.
const BELOW_M: float = 500.0
const LANE_COS: float = 0.9
## The most room two of them leave each other, in lengths of one.
const ROOM: float = 1.6
## A capital's helm makes a change of velocity good in the first (`capital_helm.rs`, `HORIZON_S`), s; beside a hull that turns that is too slow,
## and it is asked for as much more as makes it good in the second.
const HELM_S: float = 4.0
const CLOSE_S: float = 1.0
## A change of velocity larger than this it flies nose first, m/s.
const FACE_DV_MPS: float = 40.0
## One nearer its place than this goes there sideways, its nose the carrier's way, m: off their racks they are closer side by side than one is
## long, and turning together they would strike each other.
const ABREAST_M: float = 3000.0
## A rack that pulls (`pull_mps2`) has all of its pull this near its approach point and none from so far on, m. Its ships make a change of velocity
## good in the third, s, and it lets go and takes hold over the fourth. Theirs is the wider cone on the way up to the rack.
const PULL_FULL_M: float = 2800.0
const PULL_NONE_M: float = 3800.0
const PULL_CLOSE_S: float = 0.5
const PULL_RISE_S: float = 0.7
const PULL_COS: float = 0.68
## Forming up where `places` says nothing each stands this far under the keel below its rack, the rows and the ships in a row that much
## farther apart than the racks are; one this near its place is there, m.
const FORM_BELOW_M: float = 620.0
const SPREAD := Vector2(1.6, 1.3)
const FORMED_M: float = 150.0

var cradles: CarrierCradles = null
var launch_m: float = 150.0
## What a rack pulls its ship in with on its way home, over the ship's own engines, m/s2; 0: it comes up by itself.
var pull_mps2: float = 0.0
## The room they leave each other, in lengths of one (`ROOM`); 0: they go through each other, as pieces that leave one hull side by side do.
var room: float = ROOM
## Where the ship of each rack stands in formation, the carrier's frame; empty: below its rack.
var places := PackedVector3Array()

var _carrier: CapitalShip = null
var _hull: AABB = AABB()  # the carrier's, in its own frame
var _rest: Vector3 = Vector3.ZERO  # the point of a hull that hangs at its rack's place
var _rows: ScsDockRows = ScsDockRows.new()
var _motion: HangarMotion = HangarMotion.new()
var _shell_m: float = -1.0
var _middle: Vector3 = Vector3.ZERO  # of all the racks
var _steadies: bool = false
var _carried: Vector3 = Vector3.ZERO  # what pushed those beside the carrier as it pushed the carrier this tick, m/s2
var _out: Dictionary[int, Dictionary] = {}  # instance id -> {ship, rack, stage, capability, place}


func _init(carrier: CapitalShip, p_cradles: CarrierCradles, rest: Vector3) -> void:
	_carrier = carrier
	cradles = p_cradles
	_rest = rest
	_hull = carrier.outline()
	_motion.setup(cradles)
	for at: Vector3 in cradles.positions:
		_middle += at / float(cradles.count())


func ships() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for entry: Dictionary in _out.values():
		out.append(entry["ship"])
	return out


func count_in(stages: Array[Stage]) -> int:
	return _out.values().filter(func(e: Dictionary) -> bool: return stages.has(e["stage"])).size()


func stage_of(hull: CapitalShip) -> int:
	return int(_out[hull.get_instance_id()]["stage"]) if _out.has(hull.get_instance_id()) else -1


func rack_of(hull: CapitalShip) -> int:
	return int(_out[hull.get_instance_id()]["rack"]) if _out.has(hull.get_instance_id()) else -1


## Whether the carrier turns too fast for anyone to leave.
func holds_back() -> bool:
	return _motion.sweeping


## The index of the wing `hull` flies with, -1 for one that is none of theirs.
func wing_of(hull: CapitalShip) -> int:
	return int(_out[hull.get_instance_id()]["wing"]) if _out.has(hull.get_instance_id()) else -1


## `hull` of wing `wing`, hanging on rack `index`, drops clear.
func launch(hull: CapitalShip, index: int, wing: int = 0) -> void:
	var key: int = hull.get_instance_id()
	_out[key] = {"ship": hull, "rack": index, "wing": wing, "stage": Stage.LEAVING,
			"capability": ShipCapability.from_spec(hull.flight_spec, hull.layout)}
	hull.add_collision_exception_with(_carrier)
	_rows.keep_clear_of(key, hull.get_rid())
	_add_row(key, CarrierDock.PHASE_LAUNCH)


## `hull` flies home to its rack, or to the free one nearest it when its own is lost. False when no rack is left or it has just dropped off.
func call_home(hull: CapitalShip) -> bool:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if entry.is_empty() or entry["stage"] == Stage.LEAVING or entry["stage"] == Stage.AWAY:
		return false
	if entry["stage"] == Stage.HOMING or entry["stage"] == Stage.DRAWN_IN:
		return true
	if cradles.states[int(entry["rack"])] == CarrierCradles.State.LOST:
		var free: int = cradles.nearest_free(_carrier.global_transform.affine_inverse() * hull.global_position)
		if free < 0:
			return false
		entry["rack"] = free
		cradles.set_state(free, CarrierCradles.State.BUSY)
	entry["stage"] = Stage.HOMING
	var key: int = hull.get_instance_id()
	_add_row(key, CarrierDock.PHASE_RETURN)
	var index: int = entry["rack"]
	_rows.hold_at(key, cradles.lane_point(index, cradles.approach_m[index] + BELOW_M), 0.0)
	if pull_mps2 > 0.0:
		entry["pull"] = Vector3.ZERO
		_rows.set_pull(key, pull_mps2, PULL_FULL_M, PULL_NONE_M, hull.outline().size)
	return true


## `hull` flies to its place below the ship and stays there.
func form_up(hull: CapitalShip) -> void:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if entry.is_empty() or entry["stage"] not in [Stage.OUT, Stage.HOMING] or VortexTransits.carries(_carrier.get_parent(), _carrier):
		return  # a carrier in a funnel has no place beside it
	entry["stage"] = Stage.FORMING
	var key: int = hull.get_instance_id()
	_add_row(key, CarrierDock.PHASE_RETURN)
	_rows.hold_at(key, form_place(int(entry["rack"])), 0.0)


## Where the ship of rack `index` stands beside the carrier, the carrier's frame.
func form_place(index: int) -> Vector3:
	if not places.is_empty():
		return places[index]
	var off: Vector3 = cradles.positions[index] - _middle
	return Vector3(_middle.x + off.x * SPREAD.x, _hull.position.y - FORM_BELOW_M, _middle.z + off.z * SPREAD.y)


## Whether `hull` is within `near_m` of its place below the ship, and on it.
func is_formed(hull: CapitalShip, near_m: float = FORMED_M) -> bool:
	return stage_of(hull) == Stage.FORMING \
			and hull.global_position.distance_to(_carrier.global_transform * form_place(rack_of(hull))) <= near_m


## Something pushes the carrier by `push`, m/s2, and those in formation with it.
func carry(push: Vector3) -> void:
	_carried = push
	for key: int in _out:
		var entry: Dictionary = _out[key]
		if entry["stage"] == Stage.FORMING:
			(entry["ship"] as CapitalShip).apply_central_force(push * (entry["ship"] as CapitalShip).mass)


## `hull` is in a funnel, which flies it.
func hand_over(hull: CapitalShip) -> void:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if not entry.is_empty():
		_rows.remove(hull.get_instance_id())
		entry["stage"] = Stage.AWAY


## `hull` is no longer told where to fly: its captain has the helm. One dropping or being drawn in stays in the racks' hands.
func turn_back(hull: CapitalShip) -> void:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if entry.is_empty() or not (entry["stage"] == Stage.HOMING or entry["stage"] == Stage.FORMING):
		return
	_free(entry)


## `hull` is off the books, whatever it was at; its rack is empty from now on.
func forget(hull: CapitalShip) -> void:
	var key: int = hull.get_instance_id()
	var entry: Dictionary = _out.get(key, {})
	if entry.is_empty():
		return
	_rows.remove(key)
	_rows.forget_out(key)
	_out.erase(key)
	cradles.set_state(int(entry["rack"]), CarrierCradles.State.FREE)
	hull.remove_collision_exception_with(_carrier)
	_keep_off(hull, false)


## One flying free or home whose rack is lost keeps flying: whoever was in the racks' hands has its helm again.
func let_fly(hull: CapitalShip) -> void:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if not entry.is_empty() and entry["stage"] != Stage.OUT:
		_free(entry)


## One tick.
func step(delta: float) -> void:
	_motion.step(_carrier, delta, _rows)
	if _rows.count() == 0:
		return
	if _shell_m < 0.0:
		_shell_m = CarrierPads.shell_m(_carrier)
		var able := ShipCapability.from_spec(_carrier.flight_spec, _carrier.layout)
		_rows.set_hull(_hull.get_center(), 0.5 * _hull.size, maxf(able.rate_max_rad.x, maxf(able.rate_max_rad.y, able.rate_max_rad.z)))
	var out: Array = _rows.step_bodies(delta, _carrier.get_rid(), _shell_m)
	if out.size() < 4:
		return
	var keys: PackedInt64Array = out[1]
	for i: int in keys.size():
		_steer(_out[keys[i]], (out[2] as PackedVector3Array)[i], (out[3] as PackedVector3Array)[i], delta)
	_carried = Vector3.ZERO
	var pairs: PackedInt64Array = out[0]
	for k: int in range(0, pairs.size(), 2):
		_on_event(pairs[k], int(pairs[k + 1]))


## The carrier keeps its bow and its velocity as they are (`on`), so that its ships find their racks where they look for them, or has its
## captain back at the helm. One under orders, or a pilot's, flies as it is told.
func steady(on: bool) -> void:
	if on == _steadies:
		return
	if not on:
		_steadies = false
		_carrier.release_helm()
	elif _carrier.pilot == null and not _carrier.is_hulk():
		var brains: CapitalBrains = CapitalBrains.of(WorldFrame.of(_carrier))
		_steadies = brains != null and not bool(brains.brain_state(_carrier).get("held", true))
		if _steadies:
			_carrier.set_course(Vector3.ZERO, _carrier.linear_velocity)


## Several times a second: who has come below its rack goes up to it.
func look() -> void:
	var into: Transform3D = _carrier.global_transform.affine_inverse()
	for key: int in _out:
		var entry: Dictionary = _out[key]
		if entry["stage"] == Stage.HOMING and not _motion.sweeping:
			var index: int = entry["rack"]
			var off: Vector3 = into * (entry["ship"] as CapitalShip).global_position - cradles.approach_point(index)
			if off.dot(cradles.out_axis(index)) > (PULL_COS if pull_mps2 > 0.0 else LANE_COS) * off.length() and off.length() < 2.0 * BELOW_M:
				_rows.clear_in(key)


# The rows' wish for a ship on its way becomes its helm's course. What the carrier's own drive gives it the ship needs as well.
func _steer(entry: Dictionary, wanted: Vector3, nose: Vector3, delta: float) -> void:
	var hull: CapitalShip = entry["ship"]
	var change: Vector3 = wanted - hull.linear_velocity
	var thrust: Vector3 = _motion.thrust - (_carried if entry["stage"] == Stage.FORMING else Vector3.ZERO)
	var index: int = entry["rack"]
	var place: Vector3 = form_place(index) if entry["stage"] == Stage.FORMING else cradles.approach_point(index)
	var abreast: bool = room > 0.0 and hull.global_position.distance_to(_carrier.global_transform * place) < ABREAST_M
	var push: Vector3 = change / CLOSE_S + thrust
	if pull_mps2 > 0.0 and entry["stage"] == Stage.HOMING:
		push = change / PULL_CLOSE_S + thrust
		push -= _pull(entry, push, delta)
	# Only beside the carrier, which may lie close to a station, does its helm not fly round stations by itself.
	var beside: bool = hull.global_position.distance_to(_carrier.global_transform * place) < PULL_NONE_M
	hull.set_course(change.normalized() if change.length() > FACE_DV_MPS and not abreast else nose, hull.linear_velocity + HELM_S * push, beside)


# The rack pulls at a ship on its way home with what that needs, m/s2, beyond its own engines. Returns what it pulls with.
func _pull(entry: Dictionary, needed: Vector3, delta: float) -> Vector3:
	var hull: CapitalShip = entry["ship"]
	var able: ShipCapability = entry["capability"]
	var far: float = hull.global_position.distance_to(_carrier.global_transform * cradles.approach_point(int(entry["rack"])))
	var most: float = pull_mps2 * clampf((PULL_NONE_M - far) / (PULL_NONE_M - PULL_FULL_M), 0.0, 1.0)
	var pull: Vector3 = needed.normalized() * clampf(needed.length() - minf(able.a_rcs.x, able.a_rcs.y), 0.0, most)
	entry["pull"] = (entry["pull"] as Vector3).move_toward(pull, pull_mps2 * delta / PULL_RISE_S)
	hull.apply_central_force(entry["pull"] * hull.mass)
	return entry["pull"]


func _on_event(key: int, event: int) -> void:
	var entry: Dictionary = _out.get(key, {})
	if entry.is_empty():
		return
	var hull: CapitalShip = entry["ship"]
	match event:
		CarrierDock.EVENT_RELEASED:
			_free(entry)
			released.emit(hull)
		CarrierDock.EVENT_AT_APPROACH when entry["stage"] == Stage.HOMING:
			entry["stage"] = Stage.DRAWN_IN
			hull.add_collision_exception_with(_carrier)
			var into: Transform3D = _carrier.global_transform.affine_inverse()
			var basis: Basis = (into.basis * hull.global_basis).orthonormalized()
			if pull_mps2 > 0.0:
				var round: Vector3 = _carrier.angular_velocity.cross(hull.global_position - _carrier.global_position)
				_rows.begin_draw(key, into * hull.global_position, basis, into.basis * (hull.linear_velocity - _carrier.linear_velocity - round))
			else:
				_rows.begin_capture(key, into * hull.global_position, basis)
		CarrierDock.EVENT_DOCKED:
			_out.erase(key)
			_rows.forget_out(key)
			_keep_off(hull, false)
			cradles.set_state(int(entry["rack"]), CarrierCradles.State.DOCKED)
			hull.remove_collision_exception_with(_carrier)
			docked.emit(hull, int(entry["wing"]))


func _free(entry: Dictionary) -> void:
	var hull: CapitalShip = entry["ship"]
	entry["stage"] = Stage.OUT
	_rows.remove(hull.get_instance_id())
	hull.remove_collision_exception_with(_carrier)
	_keep_off(hull, true)
	hull.set_course(Vector3.ZERO, hull.linear_velocity, true)
	hull.release_helm()


func _add_row(key: int, phase: int) -> void:
	var entry: Dictionary = _out[key]
	var index: int = entry["rack"]
	var able: ShipCapability = entry["capability"]
	_rows.add_bay(key, phase, cradles.positions[index], cradles.bases[index], cradles.out_axis(index), cradles.approach_m[index], launch_m, 0.0, _rest)
	_rows.set_body(key, (entry["ship"] as CapitalShip).get_rid(), CarrierPads.brake_mps2(able), minf(able.a_rcs.x, able.a_rcs.y))
	_rows.set_room(key, room * (entry["ship"] as CapitalShip).length_m(), -_hull.position.y)


# Whether the captain of `hull` keeps out of what the carrier's hull can sweep.
func _keep_off(hull: CapitalShip, on: bool) -> void:
	var core: Object = hull.surfaces.core if hull.surfaces != null else null
	if core != null and is_instance_valid(core):
		core.capital_set_carrier(hull.get_instance_id(), _carrier.get_instance_id() if on else 0, _hull.get_center(), 0.5 * _hull.size)
