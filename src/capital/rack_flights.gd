class_name RackFlights
extends RefCounted
## The warships of a carrier's racks (`WarshipRacks`) that are out, and their flight off the racks and back: a drop straight down out of the
## recess, the way home round the hull to a point below the own rack and up to it, and the places they form up in. The native docking rows
## fly it (`ScsDockRows`, as a bay's craft): they place a ship that drops or is drawn in, and say what one on its way should fly, which is
## handed to its helm here. In between its own captain has it.
##
## A carrier and its own ships never ram each other: seven kilometers of hull that swing or roll round reach whoever is below faster than a
## warship gets out of the way, and one such blow is the end of both.

signal released(hull: CapitalShip)
signal docked(hull: CapitalShip)

enum Stage { LEAVING, OUT, HOMING, DRAWN_IN, FORMING }

## One coming home first flies to this far below its approach point, m, then up its lane; within the cone of this cosine it may.
const BELOW_M: float = 500.0
const LANE_COS: float = 0.9
## Each one's way round the hull lies this much farther out than the last one's, m.
const APART_M: float = 220.0
## A ship that is its carrier's no more can touch it from this far outside the hull's box, m; one nearer than that never does.
const CLEAR_M: float = 150.0
## A capital's helm makes a change of velocity good in the first (`capital_helm.rs`, `HORIZON_S`), s; beside a hull that turns that is too slow,
## and it is asked for as much more as makes it good in the second.
const HELM_S: float = 4.0
const CLOSE_S: float = 1.0
## A change of velocity larger than this it flies nose first, m/s.
const FACE_DV_MPS: float = 40.0
## Forming up they stand side by side this far apart and this far under the keel, below the forward half; one this near its place is there, m.
const FORM_GAP_M: float = 450.0
const FORM_BELOW_M: float = 900.0
const FORMED_M: float = 150.0

var cradles: CarrierCradles = null
var launch_m: float = 150.0

var _carrier: CapitalShip = null
var _rest: Vector3 = Vector3.ZERO  # the point of a hull that hangs at its rack's place
var _rows: ScsDockRows = ScsDockRows.new()
var _motion: HangarMotion = HangarMotion.new()
var _shell_m: float = -1.0
var _steadies: bool = false
var _out: Dictionary[int, Dictionary] = {}  # instance id -> {ship, rack, stage, capability, place}


func _init(carrier: CapitalShip, p_cradles: CarrierCradles, rest: Vector3) -> void:
	_carrier = carrier
	cradles = p_cradles
	_rest = rest
	_motion.setup(cradles)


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


## `hull`, hanging on rack `index`, drops clear.
func launch(hull: CapitalShip, index: int) -> void:
	var key: int = hull.get_instance_id()
	_out[key] = {"ship": hull, "rack": index, "stage": Stage.LEAVING, "place": -1,
			"capability": ShipCapability.from_spec(hull.flight_spec, hull.layout)}
	hull.add_collision_exception_with(_carrier)
	_add_row(key, CarrierDock.PHASE_LAUNCH)


## `hull` flies home to its rack, or to the free one nearest it when its own is lost. False when no rack is left or it has just dropped off.
func call_home(hull: CapitalShip) -> bool:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if entry.is_empty() or entry["stage"] == Stage.LEAVING:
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
	_rows.hold_at(key, cradles.lane_point(index, cradles.approach_m[index] + BELOW_M), APART_M * _out.keys().find(key))
	return true


## `hull` flies to its place below the ship and stays there.
func form_up(hull: CapitalShip) -> void:
	var entry: Dictionary = _out.get(hull.get_instance_id(), {})
	if entry.is_empty() or entry["stage"] == Stage.LEAVING or entry["stage"] == Stage.DRAWN_IN or entry["stage"] == Stage.FORMING:
		return
	entry["stage"] = Stage.FORMING
	var taken: Array = _out.values().map(func(e: Dictionary) -> int: return e["place"])
	for k: int in _out.size():
		if int(entry["place"]) < 0 and not taken.has(k):
			entry["place"] = k
	var key: int = hull.get_instance_id()
	_add_row(key, CarrierDock.PHASE_RETURN)
	_rows.hold_at(key, form_place(int(entry["place"])), APART_M * _out.keys().find(key))


## The `k`th place below the ship, the carrier's frame: the first in the middle, the others by turns to starboard and to port.
func form_place(k: int) -> Vector3:
	var half: Vector3 = _carrier.half_extents()
	@warning_ignore("integer_division")
	var side: float = float((k + 1) / 2) * (1.0 if k % 2 == 1 else -1.0)
	return Vector3(side * FORM_GAP_M, -half.y - FORM_BELOW_M, -0.5 * half.z)


## How many stand in their places below the ship.
func formed_count() -> int:
	var n: int = 0
	for entry: Dictionary in _out.values():
		if entry["stage"] == Stage.FORMING:
			var at: Vector3 = _carrier.global_transform * form_place(int(entry["place"]))
			n += 1 if (entry["ship"] as CapitalShip).global_position.distance_to(at) <= FORMED_M else 0
	return n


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
	_out.erase(key)
	cradles.set_state(int(entry["rack"]), CarrierCradles.State.FREE)
	var near := AABB(-_carrier.half_extents(), 2.0 * _carrier.half_extents()).grow(CLEAR_M)
	if not hull.visible or not near.has_point(_carrier.global_transform.affine_inverse() * hull.global_position):
		hull.remove_collision_exception_with(_carrier)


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
	var out: Array = _rows.step_bodies(delta, _carrier.get_rid(), _shell_m)
	if out.size() < 4:
		return
	var keys: PackedInt64Array = out[1]
	for i: int in keys.size():
		_steer(_out[keys[i]], (out[2] as PackedVector3Array)[i], (out[3] as PackedVector3Array)[i])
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
		if entry["stage"] == Stage.HOMING:
			var index: int = entry["rack"]
			var off: Vector3 = into * (entry["ship"] as CapitalShip).global_position - cradles.approach_point(index)
			if off.dot(cradles.out_axis(index)) > LANE_COS * off.length() and off.length() < 2.0 * BELOW_M:
				_rows.clear_in(key)


# The rows' wish for a ship on its way becomes its helm's course. The rows fly in the carrier's turning frame, which holds beside the hull
# only, and what the carrier's own drive gives it the ship needs as well.
func _steer(entry: Dictionary, wanted: Vector3, nose: Vector3) -> void:
	var hull: CapitalShip = entry["ship"]
	var off: Vector3 = hull.global_position - _carrier.global_position
	if not _motion.swinging:
		wanted -= _carrier.angular_velocity.cross(off) * clampf(off.length() / _shell_m - 1.0, 0.0, 1.0)
	var change: Vector3 = wanted - hull.linear_velocity
	hull.set_course(change.normalized() if change.length() > FACE_DV_MPS else nose,
			hull.linear_velocity + HELM_S * (change / CLOSE_S + _motion.thrust), true)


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
			var into: Transform3D = _carrier.global_transform.affine_inverse()
			_rows.begin_capture(key, into * hull.global_position, (into.basis * hull.global_basis).orthonormalized())
		CarrierDock.EVENT_DOCKED:
			_out.erase(key)
			cradles.set_state(int(entry["rack"]), CarrierCradles.State.DOCKED)
			hull.remove_collision_exception_with(_carrier)
			docked.emit(hull)


func _free(entry: Dictionary) -> void:
	var hull: CapitalShip = entry["ship"]
	entry["stage"] = Stage.OUT
	entry["place"] = -1
	_rows.remove(hull.get_instance_id())
	hull.set_course(Vector3.ZERO, hull.linear_velocity, true)
	hull.release_helm()


func _add_row(key: int, phase: int) -> void:
	var entry: Dictionary = _out[key]
	var index: int = entry["rack"]
	var able: ShipCapability = entry["capability"]
	_rows.add_bay(key, phase, cradles.positions[index], cradles.bases[index], cradles.out_axis(index), cradles.approach_m[index], launch_m, 0.0, _rest)
	_rows.set_body(key, (entry["ship"] as CapitalShip).get_rid(), CarrierPads.brake_mps2(able), minf(able.a_rcs.x, able.a_rcs.y))
