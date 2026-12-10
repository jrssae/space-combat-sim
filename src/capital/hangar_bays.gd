class_name HangarBays
extends CarrierDock
## The bay half of a capital's hangar: the bay table (queue, door idle time, lift, craft aboard and cradles per bay), each bay's
## door and lift, the pump that sends the next craft out, and the tests that say whether a bay may take a craft in. Nothing here
## decides which craft goes or comes: `CapitalHangar` (which extends this node and is the type everyone uses) holds the stock,
## the wings, the recall and the brain's API, and supplies `_send` and `_wake`. The bay table comes from `BayBerths` (`build_bays`);
## the lift keys of a hull's `hardpoints.json` bays are read by `_add_lift_nodes`.

## A door shuts this long after its bay was last used, s.
const DOOR_IDLE_S: float = 3.0
## Craft drawn onto a lift wait this long for others before it takes them down, s.
const LIFT_GATHER_S: float = 2.0
## A lift sinks for its next trip this long after its last trip reached the floor: its craft have run clear of it by then, s.
const LIFT_CLEAR_S: float = 1.5
## A bay launches nothing while a craft coming home is this near its approach point, m.
const RETURN_CLEAR_M: float = 400.0

var ship: CapitalShip = null
var options: Dictionary = {}
## Craft aboard by type.
var stock: Dictionary = {}
## Launches refused (no power, no pool ship).
var refused: int = 0

var _bays: Dictionary = {}  # bay name -> {queue, since_s, idle_s, lift, aboard, gather_s, cradles}
var _clock_s: float = 0.0  # the hangar's own time while awake, for its lifts' cycle
var _moving: Array[BayElevator] = []  # the lifts on the move, stepped every tick
var _lift_bay: Dictionary = {}  # lift -> its bay
var _visitors: Dictionary = {}  # cradle -> whether the visiting craft kept there is passing the mouth now


## Builds the bay table and its lifts from the hull's berths.
func build_bays(berths: CarrierCradles) -> void:
	for i: int in berths.count():
		var bay: String = berths.bays[i]
		if not _bays.has(bay):
			_bays[bay] = {"queue": [], "since_s": INF, "idle_s": 0.0, "lift": null, "aboard": [], "gather_s": 0.0,
					"cradles": [], "lifted_at": -INF}
		(_bays[bay]["cradles"] as Array).append(i)
		if berths.lift_m[i] > 0.0 and _bays[bay]["lift"] == null:
			_bays[bay]["lift"] = BayElevator.new()
			_lift_bay[_bays[bay]["lift"]] = bay


# Sends a craft of `type` out of cradle `index`: the hangar takes it from the pool. A subclass must override it.
func _send(_type: StringName, _index: int) -> void:
	push_error("HangarBays._send: a subclass (CapitalHangar) must override it to send a craft out")


# Back to work, deciding at once: the hangar wakes its tick. A subclass must override it.
func _wake() -> void:
	push_error("HangarBays._wake: a subclass (CapitalHangar) must override it to wake its tick")


## The roll-up door of `bay` (null when it has none).
func door_of(bay: String) -> BayDoorNode:
	return ship.bay_doors.get(bay) as BayDoorNode


## The lift of `bay` (null when it has none).
func lift_of(bay: String) -> BayElevator:
	return _bays[bay]["lift"] as BayElevator if _bays.has(bay) else null


## The bays it launches from, in hardpoint order.
func bay_names() -> PackedStringArray:
	return PackedStringArray(_bays.keys())


func queued_count() -> int:
	var n: int = 0
	for bay: Dictionary in _bays.values():
		n += (bay["queue"] as Array).size()
	return n


## Whether it is launching now: a craft waits in a bay's queue or is on its way out.
func is_launching() -> bool:
	if queued_count() > 0:
		return true
	for key: int in _held.keys():
		if not bool(_held[key]["returning"]):
			return true
	return false


## A visiting craft takes cradle `index` (`here`) or gives it up; while it is `passing` the mouth the bay's door stays open.
func set_visitor(index: int, here: bool, passing: bool = false) -> void:
	if here:
		_visitors[index] = passing
	else:
		_visitors.erase(index)
	cradles.set_state(index, CarrierCradles.State.BUSY if here else CarrierCradles.State.FREE)
	_wake()


## Whether one of the hangar's own craft is flying through `bay`'s mouth, out or in (a visitor waits its turn).
func mouth_in_use(bay: String) -> bool:
	for entry: Dictionary in _held.values():
		if cradles.bays[int(entry["cradle"])] == bay and not bool(entry["flying"]):
			return true
	return false


# Whether every bay is at rest: nothing queued, its door shut, its lift up.
func _all_idle() -> bool:
	for bay: String in _bays:
		var door: BayDoorNode = door_of(bay)
		var lift: BayElevator = _bays[bay]["lift"]
		if not (_bays[bay]["queue"] as Array).is_empty() or (door != null and door.amount > 0.0) or (lift != null and not lift.is_free()) \
				or _visitor_passing(bay):
			return false
	return true


# Whether a visiting craft is flying through `bay`'s mouth.
func _visitor_passing(bay: String) -> bool:
	for index: int in _visitors:
		if bool(_visitors[index]) and cradles.bays[index] == bay:
			return true
	return false


# One bay a tick: its door, its lift and its next launch.
func _pump(bay: String, delta: float) -> void:
	var state: Dictionary = _bays[bay]
	var queue: Array = state["queue"]
	var door: BayDoorNode = door_of(bay)
	var lift: BayElevator = state["lift"]
	if queue.is_empty() and int(held_in_bay.get(bay, 0)) == 0 and (door == null or door.amount <= 0.0) \
			and (lift == null or lift.is_free()) and not _visitor_passing(bay):
		return  # at rest
	if not queue.is_empty() and (not has_power() or not ship.bay_works(bay)):
		refused += queue.size()
		_clear_queue(bay)  # a dark ship or a lost bay launches nothing
	if door != null:
		if not queue.is_empty() or _bay_busy(bay) or _visitor_passing(bay):
			state["idle_s"] = 0.0
			ship.set_bay_door(bay, true)
		else:
			state["idle_s"] = float(state["idle_s"]) + delta
			if door.is_open() and float(state["idle_s"]) >= DOOR_IDLE_S:
				ship.set_bay_door(bay, false)
	var door_ready: bool = door == null or door.amount >= 1.0
	if lift != null:
		_pump_lift(bay, state, lift, delta, door_ready)
		return
	state["since_s"] = float(state["since_s"]) + delta
	if queue.is_empty() or not door_ready or float(state["since_s"]) < launch_gap_s or _returning_near(bay) or _visitor_passing(bay):
		return
	var type: StringName = queue[0]
	for i: int in state["cradles"]:
		if cradles.states[i] == CarrierCradles.State.FREE and cradles.takes(i, type):
			queue.pop_front()
			state["since_s"] = 0.0
			_send(type, i)
			return


# One tick of a moving lift: down on the deck it takes its trip aboard and rises with it the same tick, so the lift and the
# craft's rows move together.
func _advance_lift(lift: BayElevator, delta: float) -> void:
	var ended: int = lift.advance(delta)
	if ended == BayElevator.State.DOWN:
		var state: Dictionary = _bays[_lift_bay[lift]]
		var queue: Array = state["queue"]
		for i: int in state["cradles"]:
			if not queue.is_empty() and cradles.takes(i, queue[0]):
				_send(queue.pop_front(), i)
		lift.rise()
	elif lift.is_free():
		_moving.erase(lift)


# Starts a lift moving (`move` is its fetch or lower): it is stepped every tick until it is back at the floor.
func _start_lift(lift: BayElevator, move: Callable) -> void:
	if bool(move.call()) and not _moving.has(lift):
		_moving.append(lift)


# A lift bay at rest: it sinks empty for a trip, and takes craft drawn in down in a group.
func _pump_lift(bay: String, state: Dictionary, lift: BayElevator, delta: float, door_ready: bool) -> void:
	var queue: Array = state["queue"]
	var aboard: Array = state["aboard"]
	if not lift.is_free():
		return
	if not aboard.is_empty():
		state["gather_s"] = float(state["gather_s"]) + delta
		if not _capturing_into(bay) and (aboard.size() >= (state["cradles"] as Array).size()
				or float(state["gather_s"]) >= LIFT_GATHER_S):
			for craft: Ship in aboard:
				begin_lower(craft)
			aboard.clear()
			_start_lift(lift, lift.lower)
		return
	if not queue.is_empty() and door_ready and _clock_s - float(state["lifted_at"]) >= LIFT_CLEAR_S and _lanes_free(state) \
			and not _returning_near(bay):
		_start_lift(lift, lift.fetch)


# Whether every lane of a bay is free: nothing launching from it or drawn into it holds one.
func _lanes_free(state: Dictionary) -> bool:
	for i: int in state["cradles"]:
		if cradles.states[i] != CarrierCradles.State.FREE:
			return false
	return true


# Whether a returning craft at its bay's approach point may come in now: the bay works and is free, its door is open, its
# wings are folded, and a lift bay's lift is at the floor and not about to go down.
func _may_enter(craft: Ship, index: int) -> bool:
	var bay: String = cradles.bays[index]
	if not has_power() or not ship.bay_works(bay) or cradles.states[index] != CarrierCradles.State.FREE or _visitor_passing(bay):
		return false
	var door: BayDoorNode = door_of(bay)
	if door != null:
		_bays[bay]["idle_s"] = 0.0
		ship.set_bay_door(bay, true)
	var fold: WingFoldNode = WingFoldNode.attach(craft)
	if fold != null:
		fold.set_folded(true)
	var lift: BayElevator = _bays[bay]["lift"]
	var lift_ok: bool = lift == null or lift.is_free()
	return (door == null or door.amount >= 1.0) and (fold == null or fold.is_folded()) and lift_ok


# Whether a craft of the bay is launching, coming in, or close enough on its way back that the door should be open.
func _bay_busy(bay: String) -> bool:
	if int(held_in_bay.get(bay, 0)) == 0:
		return false
	var lead_m: float = float(options["door_lead_m"])
	for entry: Dictionary in _held.values():
		var i: int = int(entry["cradle"])
		if cradles.bays[i] != bay:
			continue
		if not bool(entry["flying"]):
			return true
		var craft: Ship = entry["ship"]
		var mouth: Vector3 = carrier().global_transform * cradles.approach_point(i)
		if is_instance_valid(craft) and craft.global_position.distance_to(mouth) < lead_m:
			return true
	return false


# Whether a craft coming home to `bay` is near its mouth: its launches wait, so nothing leaves into a craft waiting to come in.
func _returning_near(bay: String) -> bool:
	if int(held_in_bay.get(bay, 0)) == 0:
		return false
	for entry: Dictionary in _held.values():
		var i: int = int(entry["cradle"])
		if cradles.bays[i] != bay or not bool(entry["returning"]):
			continue
		var craft: Ship = entry["ship"]
		if not bool(entry["flying"]) or (is_instance_valid(craft) and craft.global_position.distance_to(
				carrier().global_transform * cradles.approach_point(i)) < RETURN_CLEAR_M):
			return true
	return false


# Whether a craft is being drawn into `bay` now.
func _capturing_into(bay: String) -> bool:
	for key: int in _held.keys():
		var entry: Dictionary = _held[key]
		if cradles.bays[int(entry["cradle"])] == bay and _rows.phase_of(key) == PHASE_CAPTURE:
			return true
	return false


func _clear_queues() -> void:
	for bay: String in _bays:
		_clear_queue(bay)


# Puts a bay's queued craft back in the stock.
func _clear_queue(bay: String) -> void:
	for type: StringName in _bays[bay]["queue"]:
		stock[type] = int(stock.get(type, 0)) + 1
	(_bays[bay]["queue"] as Array).clear()


func _add_lift_nodes() -> void:
	for raw: Variant in ship.hardpoints().get("bays", []):
		var bay: Dictionary = raw
		var lift: BayElevator = lift_of(str(bay.get("name", "")))
		if lift == null:
			continue
		var forward: Vector3 = BayBerths._vec(bay.get("forward"), Vector3.FORWARD).normalized()
		var up: Vector3 = BayBerths._vec(bay.get("up"), Vector3.UP).normalized()
		var abreast: int = int(options.get("elevator_abreast", 3))
		var rows: int = maxi((_bays[str(bay["name"])]["cradles"] as Array).size() / maxi(abreast, 1), 1)
		var width: float = minf(BayBerths.LANE_SPACING_M * float(abreast), float((bay.get("mouth_m", [60.0]) as Array)[0]) - 2.0)
		var length: float = float(options.get("elevator_row_gap_m", 14.0)) * float(rows) + 2.0
		var basis := Basis(forward.cross(up).normalized(), up, -forward)
		add_child(BayElevatorNode.create(lift, BayBerths._vec(bay.get("elevator"), Vector3.ZERO), basis, Vector2(width, length),
				float(bay.get("elevator_travel_m", 30.0))))


func _on_launched(craft: Ship) -> void:
	var fold: WingFoldNode = WingFoldNode.of(craft)
	if fold != null:
		fold.set_folded(false)  # clear of the bay: the wings spread


# A trip reached the floor: its lanes are free for the next one, which sinks once these have run clear.
func _on_lifted(craft: Ship, index: int) -> void:
	free_lane(craft)
	_bays[cradles.bays[index]]["lifted_at"] = _clock_s


func _on_in_bay(craft: Ship, index: int) -> void:
	var state: Dictionary = _bays[cradles.bays[index]]
	if (state["aboard"] as Array).is_empty():
		state["gather_s"] = 0.0
	(state["aboard"] as Array).append(craft)
