class_name HangarTraffic
extends TrafficRules
## A carrier's launches and recoveries, for its traffic control (docs/research/traffic-control-design.md, Q142): a capital's
## hangar bays (`HangarBays`) and a raider carrier's pads (`CarrierDock`). A launch order is one ticket, its craft in the order
## asked: a wing's fighters go as one group with nothing cutting in, and each bay sends the first craft of its own queue
## (`queue_of`). A craft coming home holds a ticket of its own, held while it flies in and cleared once it is drawn in; of
## the craft waiting at one lane's approach point the nearest goes first (`may_capture`). A bay launches nothing while a craft
## coming home is within `RETURN_CLEAR_M` of its approach point (`returning_near`). A raider carrier's pads keep the same rule
## scaled to the pads: a launch waits while a craft coming home is within `RETURN_CLEAR_M` of its pad's approach point
## (`pad_may_launch`), and a craft coming home holds at its approach point while a launch from a pad within `PAD_NEAR_M` of its
## own is still leaving (`pad_clear`). A scramble is one group sent at once. The flying stays the dock's own.

## A bay launches nothing while a craft coming home is this near its approach point, m.
const RETURN_CLEAR_M: float = 400.0
## A craft coming home to a pad holds while a launch from a pad this near its own is still leaving, m.
const PAD_NEAR_M: float = 100.0

var dock: CarrierDock = null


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
	var types: Array[StringName] = []
	for ticket: TrafficTicket in dock.traffic.tickets.duplicate():
		if ticket.kind != TrafficTicket.OUT:
			continue
		for entry: Dictionary in ticket.entries.duplicate():
			if bay.is_empty() or str(entry.get("bay", "")) == bay:
				if entry.has("type"):
					types.append(entry["type"] as StringName)
				dock.traffic.drop_entry(entry)
		if ticket.is_empty():
			dock.traffic.aborted += 1
	return types


## Whether a craft coming home to `bay` is near its mouth: drawn in, or flying within `RETURN_CLEAR_M` of its approach point.
## The bay's launches wait, so nothing leaves into a craft waiting to come in.
func returning_near(bay: String) -> bool:
	if int(dock.held_in_bay.get(bay, 0)) == 0:
		return false
	for entry: Dictionary in dock.held_entries():
		var i: int = int(entry["cradle"])
		if dock.cradles.bays[i] != bay or not bool(entry["returning"]):
			continue
		var craft: Ship = entry["ship"]
		if not bool(entry["flying"]) or (is_instance_valid(craft) and craft.global_position.distance_to(
				dock.carrier().global_transform * dock.cradles.approach_point(i)) < RETURN_CLEAR_M):
			return true
	return false


## Whether returning `ship`, at the approach point of cradle `index`, goes next: no other craft flying home to the same lane
## is nearer its approach point.
func may_capture(ship: Ship, index: int) -> bool:
	var point: Vector3 = dock.carrier().global_transform * dock.cradles.approach_point(index)
	var mine: float = ship.global_position.distance_to(point)
	for entry: Dictionary in dock.held_entries():
		var other: Ship = entry["ship"]
		if other == ship or int(entry["cradle"]) != index or not bool(entry["returning"]) or not bool(entry["flying"]) \
				or not is_instance_valid(other):
			continue
		if other.global_position.distance_to(point) < mine:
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
		var craft: Ship = entry["ship"]
		if bool(entry["returning"]) and bool(entry["flying"]) and is_instance_valid(craft) and craft.global_position.distance_to(
				hull * dock.cradles.approach_point(int(entry["cradle"]))) < RETURN_CLEAR_M:
			return false
	return true


## Whether a craft coming home to pad `index` may be drawn in now: no launch from a pad within `PAD_NEAR_M` of it is still
## leaving.
func pad_clear(index: int) -> bool:
	for entry: Dictionary in dock.held_entries():
		if not bool(entry["returning"]) and dock.cradles.positions[int(entry["cradle"])].distance_to(
				dock.cradles.positions[index]) < PAD_NEAR_M:
			return false
	return true


func step(control: TrafficControl) -> void:
	if control.tickets.is_empty() and dock.busy_count() == 0:
		return
	# Every craft coming home holds a ticket: held while it flies in, cleared once drawn in; given back once docked or let go.
	for entry: Dictionary in dock.held_entries():
		var craft: Ship = entry["ship"]
		if not bool(entry["returning"]) or not is_instance_valid(craft):
			continue
		var ticket: TrafficTicket = control.ticket_of(craft)
		if ticket == null:
			ticket = control.ask(TrafficTicket.IN, [craft] as Array[Node3D], Callable(), {}, String(craft.name))
		ticket.entries[0]["instruction"] = TrafficControl.HOLD if bool(entry["flying"]) else TrafficControl.CLEARED
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.kind != TrafficTicket.IN:
			continue
		var craft := ticket.entries[0].get("body") as Ship if not ticket.entries.is_empty() else null
		if craft == null or not is_instance_valid(craft) or not _returning(craft):
			control.release(ticket)


func describe() -> PackedStringArray:
	return PackedStringArray(["  %d launches waiting, %d coming home" % [queued_count(), dock.returning_count()]])


func _returning(craft: Ship) -> bool:
	for entry: Dictionary in dock.held_entries():
		if entry["ship"] == craft:
			return bool(entry["returning"])
	return false
