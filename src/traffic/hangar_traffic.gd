class_name HangarTraffic
extends TrafficRules
## A carrier's launches and recoveries, for its traffic control (docs/research/traffic-control-design.md, Q142): a capital's
## hangar bays (`HangarBays`) and a raider carrier's pads (`CarrierDock`). A launch order is one ticket, its craft in the order
## asked: a wing's fighters go as one group with nothing cutting in, and each bay sends the first craft of its own queue
## (`queue_of`). A craft coming home holds a ticket of its own, held while it waits at its place beside the lanes (`BayHolds`)
## and cleared once it may come in: one at a time on each axis, and none while a launch is under way (`sending`, `clear_in`). A bay
## launches nothing while a craft coming home is cleared or within `RETURN_CLEAR_M` of its approach point (`returning_near`). A raider carrier's pads keep the same rule
## scaled to the pads: a launch waits while a craft coming home is within `RETURN_CLEAR_M` of its pad's approach point
## (`pad_may_launch`), and a craft coming home holds at its approach point while a launch from a pad within `PAD_NEAR_M` of its
## own is still leaving (`pad_clear`). A scramble is one group sent at once. The flying stays the dock's own.

## A bay launches nothing while a craft coming home is this near its approach point, m.
const RETURN_CLEAR_M: float = 400.0
## One this near its place to wait is in the line as well, however far out that lies, m.
const IN_LINE_M: float = 100.0
## A craft cleared in that is not taken by its cradle within this breaks off: it goes back to its place and to the end of the line, s.
const COME_IN_S: float = 45.0
## A launch order waits at most this long for craft coming home, s: then nobody else is cleared in until it is out.
const LAUNCH_WAIT_S: float = 60.0
## A craft coming home to a pad holds while a launch from a pad this near its own is still leaving, m.
const PAD_NEAR_M: float = 100.0
## It holds, too, for another that passes this near its lane, m, less than from there to the next pad's approach point (25), so that no two
## wait for each other; one farther than `PAD_LAST_M` from its own approach point is not there before the pad has taken this one.
const PAD_PASS_M: float = 24.0
const PAD_LAST_M: float = 150.0

var dock: CarrierDock = null
## Craft that broke off their way in so far, for tests and the console.
var broke_off: int = 0

var _next_out: Dictionary = {}  # bay -> the ticket of its next launch
var _waits_s: Dictionary = {}  # bay -> how long its next launch order has waited for craft coming home, s


func _init(p_dock: CarrierDock) -> void:
	dock = p_dock


## Asks for the launch of `entries` (each `{type, bay, label}`, a craft made at its turn) as one group. Returns its ticket.
func ask_launches(entries: Array[Dictionary], label: String) -> TrafficTicket:
	return dock.traffic.ask_unmade(TrafficTicket.OUT, entries, label)


## The launches waiting in `bay`, in the order asked.
func queue_of(bay: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ticket: TrafficTicket in dock.traffic.tickets:
		if ticket.kind != TrafficTicket.OUT:
			continue
		for entry: Dictionary in ticket.entries:
			if str(entry.get("bay", "")) == bay:
				out.append(entry)
	return out


## Launches waiting in every bay.
func queued_count() -> int:
	var n: int = 0
	for ticket: TrafficTicket in dock.traffic.tickets:
		n += ticket.entries.size() if ticket.kind == TrafficTicket.OUT else 0
	return n


## Launch `entry` is gone out (or given up): it leaves its ticket, and an emptied ticket is done.
func launched(entry: Dictionary) -> void:
	var ticket: TrafficTicket = TrafficControl.ticket_of_entry(entry)
	dock.traffic.drop_entry(entry)
	if ticket != null and ticket.is_empty():
		dock.traffic.released += 1


## Calls off every launch waiting in `bay` ("": in every bay). Returns their types, for the stock.
func clear(bay: String = "") -> Array[StringName]:
	return _drop_waiting(func(entry: Dictionary) -> bool: return bay.is_empty() or str(entry.get("bay", "")) == bay)


## Launches of the carrier's wing `wing` (an entry's `wing`) still waiting.
func waiting_of(wing: int) -> int:
	var n: int = 0
	for ticket: TrafficTicket in dock.traffic.tickets:
		if ticket.kind == TrafficTicket.OUT:
			for entry: Dictionary in ticket.entries:
				n += 1 if int(entry.get("wing", -1)) == wing else 0
	return n


## Calls off the launches of wing `wing` still waiting. Returns their types, for the stock.
func call_off(wing: int) -> Array[StringName]:
	return _drop_waiting(func(entry: Dictionary) -> bool: return int(entry.get("wing", -1)) == wing)


# Drops the waiting launches `which` names; an emptied ticket counts as called off. Returns the types of those that have one.
func _drop_waiting(which: Callable) -> Array[StringName]:
	var types: Array[StringName] = []
	for ticket: TrafficTicket in dock.traffic.tickets.duplicate():
		if ticket.kind != TrafficTicket.OUT:
			continue
		for entry: Dictionary in ticket.entries.duplicate():
			if bool(which.call(entry)):
				if entry.has("type"):
					types.append(entry["type"] as StringName)
				dock.traffic.drop_entry(entry)
		if ticket.is_empty():
			dock.traffic.aborted += 1
	return types


## Whether a craft coming home to `bay` is near its mouth: cleared, drawn in, or flying within `RETURN_CLEAR_M` of its approach point.
## The bay's launches wait, so nothing leaves into a craft waiting to come in.
func returning_near(bay: String) -> bool:
	if int(dock.held_in_bay.get(bay, 0)) == 0:
		return false
	var turn: bool = launch_has_turn(bay)
	for entry: Dictionary in dock.held_entries():
		var i: int = int(entry["cradle"])
		if dock.cradles.bays[i] != bay or not bool(entry["returning"]):
			continue
		var craft: Ship = entry["ship"] if is_instance_valid(entry["ship"]) else null
		if not bool(entry["flying"]) or bool(entry.get("cleared", false)) or (not turn and is_instance_valid(craft) and craft.global_position.distance_to(
				dock.carrier().global_transform * dock.cradles.approach_point(i)) < RETURN_CLEAR_M):
			return true
	return false


## Whether `bay`'s next launch order has waited long enough for the craft coming home: it goes before those not cleared in yet.
func launch_has_turn(bay: String) -> bool:
	return float(_waits_s.get(bay, 0.0)) >= LAUNCH_WAIT_S


## `bay`'s next launch order waits `delta` more; `next` is the first launch of its queue, {} for none. The count starts again with each
## order, so craft coming home get their turn between two.
func wait_for_returns(bay: String, next: Dictionary, delta: float) -> void:
	var ticket: TrafficTicket = TrafficControl.ticket_of_entry(next) if not next.is_empty() else null
	if ticket == null or _next_out.get(bay) != ticket:
		_waits_s.erase(bay)
	_next_out[bay] = ticket
	if ticket != null and (launch_has_turn(bay) or returning_near(bay)):
		_waits_s[bay] = float(_waits_s.get(bay, 0.0)) + delta


## The craft cleared in to `bay` that must break off, their clearance gone: all of them while the carrier is `swinging`, each whose lane
## something big moves into (`DockLookout`), and each whose cradle has not taken it within `COME_IN_S`, which goes to the end of the line.
func break_off(bay: String, swinging: bool, delta: float) -> Array[Ship]:
	var out: Array[Ship] = []
	for entry: Dictionary in dock.held_entries():
		if dock.cradles.bays[int(entry["cradle"])] != bay or not bool(entry.get("cleared", false)) or not bool(entry["flying"]) \
				or not is_instance_valid(entry["ship"]):
			continue
		entry["coming_s"] = float(entry.get("coming_s", 0.0)) + delta
		var barred: bool = bool(entry.get("barred", false))
		if not swinging and not barred and float(entry["coming_s"]) < COME_IN_S:
			continue
		entry["cleared"] = false
		entry["coming_s"] = 0.0
		if not swinging:
			entry["tries"] = int(entry.get("tries", 0)) + (0 if barred else 1)
			broke_off += 1
		out.append(entry["ship"] as Ship)
	return out


## The hold places given out to the craft coming home (the carrier's frame), but `ship`'s.
func holds_taken(ship: Ship) -> PackedVector3Array:
	var out := PackedVector3Array()
	for entry: Dictionary in dock.held_entries():
		if entry["ship"] != ship and entry.has("hold") and bool(entry["flying"]):
			out.append(entry["hold"])
	return out


## Whether a launch of `bay` is under way: up its lift, down the hall or still running out of the lane.
func sending(bay: String) -> bool:
	for entry: Dictionary in dock.held_entries():
		if not bool(entry["returning"]) and dock.cradles.bays[int(entry["cradle"])] == bay:
			return true
	return false


## The craft waiting outside `bay` that come in now, marked `cleared`: one at a time on each axis, once at its place, or before its lane and as
## near as the way round it was given (it waits at its approach point for its cradle). After a turn the hull lies between, and those of the
## other side come round it head-on: each flies to its place first, at its own distance from the hull. Those that broke off go last, those with
## a free cradle first, then the furthest in, so no craft bars the way of the next, then the nearest. Call it only while nothing leaves the bay.
func clear_in(bay: String) -> Array[Ship]:
	var best: Dictionary = {}  # axis -> {entry, rank}
	var to_hull: Transform3D = dock.carrier().global_transform.affine_inverse()
	var berths: CarrierCradles = dock.cradles
	var taken: Array[int] = []
	for entry: Dictionary in dock.held_entries():
		if bool(entry.get("cleared", false)) and bool(entry["flying"]):
			taken.append(BayHolds.axis_of(berths, int(entry["cradle"])))
	for entry: Dictionary in dock.held_entries():
		var i: int = int(entry["cradle"])
		var axis: int = BayHolds.axis_of(berths, i)
		if berths.bays[i] != bay or not entry.has("hold") or bool(entry["cleared"]) or not is_instance_valid(entry["ship"]) \
				or taken.has(axis):
			continue
		var local: Vector3 = to_hull * (entry["ship"] as Ship).global_position
		var off: float = local.distance_to(berths.approach_point(i))
		if (off > RETURN_CLEAR_M + float(entry["further_m"]) or not BayHolds.before(berths, i, local)) and local.distance_to(entry["hold"]) > IN_LINE_M:
			continue
		var rank: float = off - 1000.0 * berths.launch_m[i] - (1.0e7 if berths.states[i] == CarrierCradles.State.FREE else 0.0) \
				+ 1.0e8 * float(entry.get("tries", 0))
		if not best.has(axis) or rank < float(best[axis]["rank"]):
			best[axis] = {"entry": entry, "rank": rank}
	var out: Array[Ship] = []
	for row: Dictionary in best.values():
		if _barred(row["entry"]):
			continue
		row["entry"]["cleared"] = true
		out.append(row["entry"]["ship"] as Ship)
	return out


# Whether something big lies in the way in of the craft of `entry`, or that craft or one cleared in to its bay needs the bay's whole mouth
# (`CarrierCradles.alone`): one of them at a time.
func _barred(entry: Dictionary) -> bool:
	if bool(entry.get("barred", false)):
		return true
	var berths: CarrierCradles = dock.cradles
	var i: int = int(entry["cradle"])
	for other: Dictionary in dock.held_entries():
		var k: int = int(other["cradle"])
		if bool(other.get("cleared", false)) and bool(other["flying"]) and berths.bays[k] == berths.bays[i] and (berths.alone[i] or berths.alone[k]):
			return true
	return false


## Whether the way in to cradle `index` is open: no craft is drawn into, or sits on, a cradle nearer the mouth on its axis.
func way_open(index: int) -> bool:
	var berths: CarrierCradles = dock.cradles
	for i: int in berths.count():
		if berths.states[i] == CarrierCradles.State.BUSY and berths.launch_m[i] < berths.launch_m[index] - 1.0 \
				and BayHolds.same_axis(berths, i, index):
			return false
	return true


## Whether pad `cradle`'s launch is waiting already.
func pad_queued(cradle: int) -> bool:
	for entry: Dictionary in queue_of(""):
		if int(entry.get("cradle", -1)) == cradle:
			return true
	return false


## Whether a pad's launch may go now: no craft coming home is within `RETURN_CLEAR_M` of its own pad's approach point.
func pad_may_launch() -> bool:
	var hull: Transform3D = dock.carrier().global_transform
	for entry: Dictionary in dock.held_entries():
		var craft: Ship = entry["ship"] if is_instance_valid(entry["ship"]) else null
		if bool(entry["returning"]) and bool(entry["flying"]) and is_instance_valid(craft) and craft.global_position.distance_to(
				hull * dock.cradles.approach_point(int(entry["cradle"]))) < RETURN_CLEAR_M:
			return false
	return true


## The pads of the craft that fly home, given out among them again, the nearest pair first: craft (instance id) -> pad.
func nearest_pads() -> Dictionary:
	var to_hull: Transform3D = dock.carrier().global_transform.affine_inverse()
	var home: Array = dock.held_entries().filter(func(entry: Dictionary) -> bool:
		return bool(entry["returning"]) and bool(entry["flying"]) and is_instance_valid(entry["ship"]))
	var pairs: Array[Array] = []  # [distance, craft, pad]
	for entry: Dictionary in home:
		for other: Dictionary in home:
			var pad: int = int(other["cradle"])
			pairs.append([dock.cradles.approach_point(pad).distance_to(to_hull * (entry["ship"] as Ship).global_position),
					(entry["ship"] as Ship).get_instance_id(), pad])
	pairs.sort()
	var out: Dictionary = {}
	for pair: Array in pairs:
		if not out.has(pair[1]) and not out.values().has(pair[2]):
			out[pair[1]] = pair[2]
	return out


## Whether a craft coming home to pad `index` may be drawn in now: no launch from a pad within `PAD_NEAR_M` of it is still
## leaving, and no other craft on its last way to its own pad passes through the lane, where the one drawn in cannot step aside.
func pad_clear(index: int) -> bool:
	var to_hull: Transform3D = dock.carrier().global_transform.affine_inverse()
	for entry: Dictionary in dock.held_entries():
		if bool(entry["returning"]) and bool(entry["flying"]) and int(entry["cradle"]) != index and is_instance_valid(entry["ship"]):
			var to: Vector3 = dock.cradles.approach_point(int(entry["cradle"]))
			var from: Vector3 = to_hull * (entry["ship"] as Ship).global_position
			var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(from, to, dock.cradles.approach_point(index),
					dock.cradles.positions[index])
			if from.distance_to(to) < PAD_LAST_M and near[0].distance_to(near[1]) < PAD_PASS_M:
				return false
		if not bool(entry["returning"]) and dock.cradles.positions[int(entry["cradle"])].distance_to(
				dock.cradles.positions[index]) < PAD_NEAR_M:
			return false
	return true


func step(control: TrafficControl) -> void:
	if control.tickets.is_empty() and dock.busy_count() == 0:
		return
	# Every craft coming home holds a ticket: held while it waits outside, cleared once it comes in; given back once docked or let go.
	# The dock's hold keeps it, so only a craft new on its way is looked for among them all.
	for entry: Dictionary in dock.held_entries():
		var craft: Ship = entry["ship"] if is_instance_valid(entry["ship"]) else null
		if not bool(entry["returning"]) or not is_instance_valid(craft):
			continue
		var ticket: TrafficTicket = entry.get("home_ticket")
		if ticket == null or ticket.is_empty():
			ticket = control.ticket_of(craft)
			if ticket == null:
				ticket = control.ask(TrafficTicket.IN, [craft] as Array[Node3D], Callable(), {}, String(craft.name))
			entry["home_ticket"] = ticket
		ticket.entries[0]["instruction"] = TrafficControl.CLEARED if bool(entry.get("cleared", not bool(entry["flying"]))) \
				else TrafficControl.HOLD
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.kind != TrafficTicket.IN:
			continue
		var body: Variant = ticket.entries[0].get("body") if not ticket.entries.is_empty() else null
		if not is_instance_valid(body) or not bool(dock.hold_of(body as Ship).get("returning", false)):
			control.release(ticket)


func describe() -> PackedStringArray:
	return PackedStringArray(["  %d launches waiting, %d coming home, %d broke off so far" % [queued_count(), dock.returning_count(), broke_off]])
