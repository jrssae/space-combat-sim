class_name HangarBays
extends CarrierDock
## The bay half of a capital's hangar: the bay table (door idle time, lift, craft aboard and cradles per bay), each bay's
## door and lift, the pump that sends the next craft of its queue out (the launches waiting are its traffic control's tickets,
## `HangarTraffic`), and the tests that say whether a bay may take a craft in. Nothing here
## decides which craft goes or comes: `CapitalHangar` (which extends this node and is the type everyone uses) holds the stock,
## the wings, the recall and the brain's API, and supplies `_send` and `_wake`. The bay table comes from `BayBerths` (`build_bays`);
## the lift keys of a hull's `hardpoints.json` bays are read by `_add_lift_nodes`.

## A craft coming home was turned away: `reason` says why.
signal turned_away(craft: Ship, reason: String)

## A door shuts this long after its bay was last used, s.
const DOOR_IDLE_S: float = 3.0
## Craft drawn onto a lift wait this long for others before it takes them down, s.
const LIFT_GATHER_S: float = 2.0
## A lift sinks for its next trip this long after its last trip reached the floor: its craft have run clear of it by then, s.
const LIFT_CLEAR_S: float = 1.5
var ship: CapitalShip = null
var options: Dictionary = {}
## Craft aboard by type.
var stock: Dictionary = {}
## Launches refused (no power, no pool ship).
var refused: int = 0

## The craft that wait in sight beside its lanes; null for a hangar whose craft are all below.
var stands: HangarStands = null
## Holds the ship's beams off its bay's lane while craft fly there; null for a hull whose beams do not reach across it.
var beam_lane: BayBeamLane = null

var _bays: Dictionary = {}  # bay name -> {since_s, idle_s, lift, aboard, gather_s, cradles}
var _clock_s: float = 0.0  # the hangar's own time while awake, for its lifts' cycle
var _moving: Array[BayElevator] = []  # the lifts on the move, stepped every tick
var _lift_bay: Dictionary = {}  # lift -> its bay
var _sent_on: Dictionary = {}  # cradle at the front of an axis -> launches sent along it
var _visitors: Dictionary = {}  # cradle -> whether the visiting craft kept there is passing the mouth now


## Builds the bay table and its lifts from the hull's berths.
func build_bays(berths: CarrierCradles) -> void:
	for i: int in berths.count():
		var bay: String = berths.bays[i]
		if not _bays.has(bay):
			_bays[bay] = {"since_s": INF, "idle_s": 0.0, "lift": null, "aboard": [], "gather_s": 0.0,
					"cradles": [], "lifted_at": -INF}
		(_bays[bay]["cradles"] as Array).append(i)
		if berths.lift_m[i] > 0.0 and _bays[bay]["lift"] == null:
			_bays[bay]["lift"] = BayElevator.new()
			_lift_bay[_bays[bay]["lift"]] = bay
	stands = HangarStands.make(berths)
	if stands != null:
		add_child(stands)
	beam_lane = BayBeamLane.make(self)
	if beam_lane != null:
		add_child(beam_lane)


# Sends a craft of `type` out of cradle `index`: the hangar takes it from the pool. A subclass must override it.
func _send(_entry: Dictionary, _index: int) -> void:
	push_error("HangarBays._send: a subclass (CapitalHangar) must override it to send a craft out")


# Back to work, deciding at once: the hangar wakes its tick. A subclass must override it.
func _wake() -> void:
	push_error("HangarBays._wake: a subclass (CapitalHangar) must override it to wake its tick")


# A craft is home: aboard, and back to its pool. A subclass must override it.
func _on_docked(_craft: Ship) -> void:
	push_error("HangarBays._on_docked: a subclass (CapitalHangar) must override it to take a craft in")


## The roll-up door of `bay` (null when it has none).
func door_of(bay: String) -> BayDoorNode:
	return ship.bay_doors.get(bay) as BayDoorNode


## The lift of `bay` (null when it has none).
func lift_of(bay: String) -> BayElevator:
	return _bays[bay]["lift"] as BayElevator if _bays.has(bay) else null


## The bays it launches from, in hardpoint order.
func bay_names() -> PackedStringArray:
	return PackedStringArray(_bays.keys())


## Launches waiting in every bay's queue.
func queued_count() -> int:
	return rules.queued_count()


## Whether it is launching now: a craft waits in a bay's queue or is on its way out of the mouth.
func is_launching() -> bool:
	if queued_count() > 0:
		return true
	for key: int in _held.keys():
		if not bool(_held[key]["returning"]) and not bool(_held[key]["flying"]):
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


## Whether anyone flies the lane before `bay` now: one of the hangar's craft on its way out, drawn in or cleared to come in, or a visitor.
func lane_in_use(bay: String) -> bool:
	if _visitor_passing(bay):
		return true
	for entry: Dictionary in _held.values():
		if cradles.bays[int(entry["cradle"])] == bay and (not bool(entry["flying"]) or bool(entry.get("cleared", false))):
			return true
	return false


## Whether the ship's own beams leave the bay's lane free; asking stops those that would cross it, so ask only when someone is ready to go.
func beams_clear() -> bool:
	return beam_lane == null or beam_lane.ask()


## Every craft still in a bay's hands, out or in, is aboard now: the ship is off in its jump with them.
func take_in_held() -> void:
	for key: int in _held.keys():
		var craft: Ship = _held[key]["ship"] if is_instance_valid(_held[key]["ship"]) else null
		for bay: String in _bays:
			(_bays[bay]["aboard"] as Array).erase(craft)
		_let_go(key, false)
		if is_instance_valid(craft) and not JumpCapability.is_destroyed(craft):
			_on_docked(craft)


## How many craft each lane has coming to it or standing beside it already: cradle -> count.
func lane_loads() -> Dictionary:
	var out: Dictionary = {}
	for entry: Dictionary in _held.values():
		out[int(entry["cradle"])] = int(out.get(int(entry["cradle"]), 0)) + 1
	if stands != null:
		for i: int in cradles.count():
			out[i] = int(out.get(i, 0)) + stands.full_at(i)
	return out


## How many of its craft fly out of or home to lane `index` now; one drawn in already is not in the next one's way.
func flying_at(index: int) -> int:
	return _held.values().filter(func(entry: Dictionary) -> bool:
		return int(entry["cradle"]) == index and (bool(entry["flying"]) or not bool(entry["returning"]))).size()


## The craft in sight beside the lanes are those aboard: the stock and the launches still waiting.
func match_stands() -> void:
	if stands == null:
		return
	var aboard: Dictionary = stock.duplicate()
	for bay: String in _bays:
		for entry: Dictionary in rules.queue_of(bay):
			aboard[entry["type"]] = int(aboard.get(entry["type"], 0)) + 1
	stands.match_stock(aboard, _held)


## A lost section takes its bays along, with the craft in them (`BayLoss`); the other lanes' stay.
func on_section_changed(section: String, state: int) -> void:
	if state == CapitalSection.State.DISABLED or state == CapitalSection.State.DESTROYED:
		BayLoss.take(self, section)
	match_stands()


## How many craft sit on the racks of `bay`, which can launch no more than those; no limit for a hall.
func on_its_racks(bay: String) -> int:
	var n: int = 0
	for i: int in _bays[bay]["cradles"]:
		if not cradles.outside[i]:
			return 1 << 30
		n += 1 if stands.has_craft(i) else 0
	return n


## The bay that still works and launches `type` with the fewest in `waiting` (bay -> launches queued), "" when none can take one more.
func shortest_queue(type: StringName, waiting: Dictionary) -> String:
	var best: String = ""
	for bay: String in _bays:
		var takes: bool = (_bays[bay]["cradles"] as Array).any(func(i: int) -> bool: return cradles.launches(i, type))
		if takes and ship.bay_works(bay) and int(waiting[bay]) < on_its_racks(bay) and (best.is_empty() or int(waiting[bay]) < int(waiting[best])):
			best = bay
	return best


## The craft aboard by type, those waiting to launch too.
func count_aboard() -> Dictionary[StringName, int]:
	var out: Dictionary[StringName, int] = {}
	for type: StringName in stock:
		out[type] = int(stock[type])
	for bay: String in _bays:
		for entry: Dictionary in rules.queue_of(bay):
			out[entry["type"]] = int(out.get(entry["type"], 0)) + 1
	return out


## How many craft of `type` the bays it leaves by hold together.
func capacity_for(type: StringName) -> int:
	return BayBerths.capacity_for(ship.hardpoints(), options, type)


## Whether every cradle of `bay` is lost.
func is_bay_lost(bay: String) -> bool:
	return (_bays[bay]["cradles"] as Array).all(func(i: int) -> bool: return cradles.states[i] == CarrierCradles.State.LOST)


## Lost `bay` sends nobody out any more, and takes nobody down on its lift.
func close_bay(bay: String) -> void:
	_clear_queue(bay)
	(_bays[bay]["aboard"] as Array).clear()


## The craft `lost` (type -> how many) went with their bay. `CapitalHangar` tells its wings.
func lose_aboard(lost: Dictionary[StringName, int]) -> void:
	for type: StringName in lost:
		stock[type] = maxi(int(stock.get(type, 0)) - lost[type], 0)


## `craft`, in the hall of a bay that is lost, is lost with it.
func lose_held(craft: Ship) -> void:
	_let_go(craft.get_instance_id(), false)
	_lose_docked(craft)


## `craft`, coming home to a bay that is lost, is its pilot's again.
func turn_away(craft: Ship) -> void:
	_let_go(craft.get_instance_id(), true)
	turned_away.emit(craft, "%s has lost the bay" % ship.targetable.display_name)


## Lets go of the craft that are gone, and turns away those coming home to a bay shot off since: they would wait outside it for good.
func drop_gone_rows() -> void:
	super.drop_gone_rows()
	for entry: Dictionary in _held.values():
		if bool(entry["returning"]) and bool(entry["flying"]) and ship.damage.bay_lost(cradles.bays[int(entry["cradle"])]):
			turn_away(entry["ship"])


## Whether a bay that works takes a craft of `type` home.
func takes_home(type: StringName) -> bool:
	for i: int in cradles.count():
		if cradles.recovers(i, type) and ship.bay_works(cradles.bays[i]):
			return true
	return false


## Whether a bay that works sends fighters out.
func has_fighter_bay() -> bool:
	for i: int in cradles.count():
		if ship.bay_works(cradles.bays[i]) and Array(cradles.crafts[i]).any(func(type: String) -> bool:
				return HangarCraft.is_fighter(StringName(type)) and cradles.launches(i, StringName(type))):
			return true
	return false


# Whether every bay is at rest: nothing queued, its door shut, its lift up.
func _all_idle() -> bool:
	for bay: String in _bays:
		var door: BayDoorNode = door_of(bay)
		var lift: BayElevator = _bays[bay]["lift"]
		if not rules.queue_of(bay).is_empty() or (door != null and door.amount > 0.0) or (lift != null and not lift.is_free()) \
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
	var queue: Array[Dictionary] = rules.queue_of(bay)
	var door: BayDoorNode = door_of(bay)
	var lift: BayElevator = state["lift"]
	if queue.is_empty() and int(held_in_bay.get(bay, 0)) == 0 and (door == null or door.amount <= 0.0) \
			and (lift == null or lift.is_free()) and not _visitor_passing(bay):
		ship.lights.set_bay_in_use(bay, false)
		return  # at rest
	if not queue.is_empty() and (not has_power() or not ship.bay_works(bay)):
		refused += queue.size()
		_clear_queue(bay)  # a dark ship or a lost bay launches nothing
		queue.clear()
	if door != null:
		if not queue.is_empty() or _bay_busy(bay) or _visitor_passing(bay):
			state["idle_s"] = 0.0
			ship.set_bay_door(bay, true)
		else:
			state["idle_s"] = float(state["idle_s"]) + delta
			if door.is_open() and float(state["idle_s"]) >= DOOR_IDLE_S:
				ship.set_bay_door(bay, false)
	else:  # an open bay has its hall's light on for a craft in its mouth
		ship.lights.set_bay_in_use(bay, not queue.is_empty() or _bay_busy(bay) or _visitor_passing(bay))
	for craft: Ship in rules.break_off(bay, _motion.swinging, delta):
		_wait_outside(craft)
	rules.wait_for_returns(bay, queue[0] if not queue.is_empty() else {}, delta)
	if not rules.sending(bay) and not _visitor_passing(bay) and not held_back() and (lift == null or not lift.is_fetching()) and not _motion.swinging \
			and not rules.launch_has_turn(bay):
		for craft: Ship in rules.clear_in(bay):
			_rows.clear_in(craft.get_instance_id())
	var door_ready: bool = door == null or door.amount >= 1.0
	if lift != null:
		_pump_lift(bay, state, lift, delta, door_ready)
		return
	state["since_s"] = float(state["since_s"]) + delta
	if queue.is_empty():
		lookout.tell(bay, false)
	if queue.is_empty() or float(state["since_s"]) < launch_gap_s or rules.returning_near(bay) \
			or _visitor_passing(bay) or _motion.swinging or held_back():
		return
	var type: StringName = queue[0]["type"]
	var met: bool = false
	for i: int in state["cradles"]:
		if cradles.states[i] == CarrierCradles.State.FREE and cradles.launches(i, type) and (door_ready or cradles.on_deck[i]) and not _lane_crossed(i) \
				and (stands == null or not stands.has_places(i) or stands.has_craft(i)):
			met = not _way_is_clear(i)
			if met:
				continue
			if not beams_clear():
				return
			rules.launched(queue[0])
			state["since_s"] = 0.0
			lookout.tell(bay, false)
			_send(queue[0], i)
			return
	lookout.tell(bay, met)


## Whether every bay with a launch waiting has its lanes blocked by something big, as things stand now.
func lanes_blocked() -> bool:
	var waits: bool = false
	for bay: String in _bays:
		if rules.queue_of(bay).is_empty():
			continue
		waits = true
		if (_bays[bay]["cradles"] as Array).any(_way_is_clear):
			return false
	return waits


# Whether a launch from cradle `index` now meets nothing big, by the way out whose turn it is or else by one of the others: the next launch
# there takes that one.
func _way_is_clear(index: int) -> bool:
	var axis: int = BayHolds.axis_of(cradles, index)
	var last: int = int(_sent_on.get(axis, -1))
	for more: int in BayHolds.FAN_UP_DEG.size():
		var nth: int = last + 1 + more
		if lookout.is_clear(index, BayHolds.way_out(cradles, index, nth), float(options["run_out_m"]) + BayHolds.further_out(nth),
				float(options["straight_m"])):
			_sent_on[axis] = nth - 1
			return true
	return false


# One tick of a moving lift: down on the deck it takes its trip aboard and rises with it the same tick, so the lift and the
# craft's rows move together.
func _advance_lift(lift: BayElevator, delta: float) -> void:
	var ended: int = lift.advance(delta)
	if ended == BayElevator.State.DOWN:
		var state: Dictionary = _bays[_lift_bay[lift]]
		var queue: Array[Dictionary] = rules.queue_of(_lift_bay[lift])
		for i: int in state["cradles"]:
			if not queue.is_empty() and cradles.launches(i, queue[0]["type"]) and _way_is_clear(i):
				var next: Dictionary = queue.pop_front()
				rules.launched(next)
				_send(next, i)
		lift.rise()
	elif lift.is_free():
		_moving.erase(lift)


# Starts a lift moving (`move` is its fetch or lower): it is stepped every tick until it is back at the floor.
func _start_lift(lift: BayElevator, move: Callable) -> void:
	if bool(move.call()) and not _moving.has(lift):
		_moving.append(lift)


# A lift bay at rest: it sinks empty for a trip, and takes craft drawn in down in a group.
func _pump_lift(bay: String, state: Dictionary, lift: BayElevator, delta: float, door_ready: bool) -> void:
	var queue: Array[Dictionary] = rules.queue_of(bay)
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
			and not rules.returning_near(bay) and not _motion.swinging:
		var clear: bool = (state["cradles"] as Array).any(_way_is_clear)
		lookout.tell(bay, not clear)
		if clear:
			_start_lift(lift, lift.fetch)
	elif queue.is_empty():
		lookout.tell(bay, false)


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
	if not has_power() or not ship.bay_works(bay) or cradles.states[index] != CarrierCradles.State.FREE or _visitor_passing(bay) \
			or not rules.way_open(index) or _lane_crossed(index) or held_back():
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
	if not ((door == null or door.amount >= 1.0 or cradles.on_deck[index]) and (fold == null or fold.is_folded()) and lift_ok and beams_clear()):
		return false
	if stands != null:
		_rows.set_stand(craft.get_instance_id(), stands.keep(index, craft.get_instance_id()))
	return true


# Whether a craft of the bay is launching, coming in, or close enough on its way back that the door should be open.
func _bay_busy(bay: String) -> bool:
	if int(held_in_bay.get(bay, 0)) == 0:
		return false
	var lead_m: float = float(options["door_lead_m"])
	for entry: Dictionary in _held.values():
		var i: int = int(entry["cradle"])
		if cradles.bays[i] != bay or (bool(entry["flying"]) and not bool(entry["returning"])):
			continue  # another bay's, or out and clear of the mouth
		if not bool(entry["flying"]):
			return true
		var craft: Ship = entry["ship"] if is_instance_valid(entry["ship"]) else null
		var mouth: Vector3 = carrier().global_transform * cradles.approach_point(i)
		if is_instance_valid(craft) and craft.global_position.distance_to(mouth) < lead_m:
			return true
	return false


## Whether nobody leaves or enters now, visitors neither: the ship fades in or out, or is about to fire the gun that takes all of its
## power, or has none yet after it. Who is in the mouth already flies on.
func held_back() -> bool:
	var gun: MainGun = MainGun.of(ship)
	var fades: PhaseTransit = PhaseTransit.of(ship.get_parent())
	if fades != null and fades.stage_of(ship) > PhaseTransit.Stage.RETREAT:
		return true
	return ship.in_shock or (gun != null and gun.is_firing())


# Whether another of the hangar's craft launches or is drawn in where cradle `index`'s needs the whole mouth or needs it itself, or is
# about to pass over a place on the open deck from one farther in on the same axis.
func _lane_crossed(index: int) -> bool:
	for i: int in _bays[cradles.bays[index]]["cradles"]:
		if i != index and cradles.states[i] == CarrierCradles.State.BUSY and not _visitors.has(i) and (cradles.alone[i] or cradles.alone[index]
				or (cradles.on_deck[index] and cradles.launch_m[i] > cradles.launch_m[index] and BayHolds.same_axis(cradles, i, index))):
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


# Calls off a bay's launches still waiting: their craft go back in the stock.
func _clear_queue(bay: String) -> void:
	for type: StringName in rules.clear(bay):
		stock[type] = int(stock.get(type, 0)) + 1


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


# A bay's row also gets its launch's way out past the mouth, or its craft's place to wait on the way home.
func _add_row(craft: Ship, phase: int, index: int) -> void:
	super._add_row(craft, phase, index)
	var key: int = craft.get_instance_id()
	if phase == PHASE_LAUNCH:
		var stand: Vector3 = stands.take(index) if stands != null else Vector3.ZERO
		if stand != Vector3.ZERO:
			_rows.set_stand(key, stand)
			craft.global_position += carrier().global_basis * stand
			craft.reset_physics_interpolation()
		var axis: int = BayHolds.axis_of(cradles, index)
		_sent_on[axis] = int(_sent_on.get(axis, -1)) + 1
		_rows.set_run_out(key, BayHolds.way_out(cradles, index, int(_sent_on[axis])),
				float(options["run_out_m"]) + BayHolds.further_out(int(_sent_on[axis])), float(options["straight_m"]))
	elif phase == PHASE_RETURN:
		var local: Vector3 = carrier().global_transform.affine_inverse() * craft.global_position
		var taken: PackedVector3Array = rules.holds_taken(craft)
		_held[key]["hold"] = BayHolds.place(cradles, index, local, taken)
		_held[key]["cleared"] = false
		_held[key]["further_m"] = BayHolds.further_round(taken.size())
		_wait_outside(craft)


# The carrier has steadied after a swing: the craft still out fly round it as near as so few can, the nearest one innermost, none by the wide
# way it was given among many. That way takes so long that a carrier turning again and again would never have its last one home.
func _after_swing() -> void:
	var home: Array = held_entries().filter(func(entry: Dictionary) -> bool: return entry.has("hold") and bool(entry["flying"]))
	var off := func(entry: Dictionary) -> float: return (entry["ship"] as Ship).global_position.distance_squared_to(carrier().global_position)
	home.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return off.call(a) < off.call(b))
	for k: int in home.size():
		home[k]["further_m"] = BayHolds.further_round(k)
		_rows.set_further((home[k]["ship"] as Ship).get_instance_id(), home[k]["further_m"])


# Sends `craft`, coming home, to its place beside the lanes.
func _wait_outside(craft: Ship) -> void:
	var entry: Dictionary = _held[craft.get_instance_id()]
	_rows.hold_at(craft.get_instance_id(), entry["hold"], entry["further_m"])


# A launch past the mouth is out: its lane is free and it collides with the carrier again; its pilot takes it once it has run clear.
func _placed_event(key: int, event: int) -> void:
	var entry: Dictionary = _held[key]
	if event == EVENT_OUT:
		var craft: Ship = entry["ship"]
		launches += 1
		free_lane(craft)
		entry["flying"] = true
		if not _motion.swinging:
			craft.remove_collision_exception_with(carrier())  # else once let go: the hull sweeps round past it
		launched.emit(craft)
	elif event == EVENT_RELEASED and bool(entry["flying"]):
		_let_go(key, false)
	else:
		super._placed_event(key, event)
		if event == EVENT_DOCKED and stands != null:
			stands.put(key)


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
