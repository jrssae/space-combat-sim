class_name BerthTraffic
extends TrafficRules
## A capital ship's docking collars' and visitors' berths' rules for their traffic control (docs/research/traffic-control-design.md,
## Q142). Every visit on its way in holds a ticket. A visit asked for a place that is taken (its named collar or berth, every
## collar, a berth the hangar's own craft need) holds at a waiting spot off the place's lane (`spot`) until a place frees;
## waiting visits go in the order asked, except that the player goes first over an AI visitor still approaching (not yet on
## the lane, through the mouth or mated), which goes back to its waiting spot. A bay's mouth takes one craft at a time, the
## hangar's own or a visitor (`mouth_free`). The flying stays the dock's own (`ShipDock`).

## The waiting spot past the start of a place's lane, m, and aside of it; each further visit waiting there one step further aside.
const SPOT_OUT_M: float = 400.0
const SPOT_SIDE_M: float = 500.0
const SPOT_STEP_M: float = 150.0

var dock: ShipDock = null


func _init(p_dock: ShipDock) -> void:
	dock = p_dock


func step(control: TrafficControl) -> void:
	if dock.entries().is_empty() and control.tickets.is_empty():
		return
	_sync(control)
	# The player first, then every other waiting visit in the order asked.
	for player_pass: bool in [true, false]:
		for ticket: TrafficTicket in control.tickets.duplicate():
			var entry: Dictionary = _dock_entry(ticket)
			if not entry.is_empty() and bool(entry["waiting"]) and (entry["visit"] as DockVisit).is_player == player_pass:
				if admit(entry):
					ticket.entries[0]["instruction"] = TrafficControl.CLEARED


## Waiting visit `entry` has place `port` from now: it flies to the start of the place's lane, and a berth is kept for it.
func grant(entry: Dictionary, port: int) -> void:
	var lock: Dictionary = entry["lock"]
	var gap: float = float(dock.options["gap_m"])
	var berth: bool = dock.ports.is_berth(port)
	entry["waiting"] = false
	entry["port"] = port
	entry["mate"] = dock.ports.mate(port, lock, gap)
	entry["way"] = ShipDockRules.keep_out(dock.options, dock.ports.lane_point(port, lock, gap, float(dock.options["join_out_m"])))
	entry["berth"] = berth
	if berth:
		if entry["fold"] == null:
			entry["fold"] = WingFoldNode.attach(entry["craft"])
		dock.tell_hangar(entry, true)


## Visit `entry`, still approaching, gives its place up and goes back to waiting (the player takes it first, Q142).
func requeue(entry: Dictionary) -> void:
	if bool(entry["berth"]):
		entry["passing"] = false
		dock.tell_hangar(entry, false)
		var fold: WingFoldNode = entry["fold"] if is_instance_valid(entry["fold"]) else null
		if fold != null and is_instance_valid(fold):
			fold.set_folded(false)
	entry["berth"] = false
	dock.set_excepted(entry, false)
	wait(entry)


## Visit `entry` waits for its place from now: its way leads to its waiting spot, beside any visits already waiting there.
func wait(entry: Dictionary) -> void:
	var port: int = int(entry["port"])
	entry["waiting"] = true
	entry["mate"] = dock.ports.mate(port, entry["lock"], float(dock.options["gap_m"]))
	entry["way"] = ShipDockRules.keep_out(dock.options, spot(port, entry["lock"], waiting_for(port, entry)))


## The place a craft of `type` waits for when every place for it is taken: the nearest to `local` (the hull's frame) that
## takes it, taken or not, but no lost collar; a berth for visitors alone before one the ship's own craft use. -1 when the ship has
## none for it.
func place_wanted(type: String, has_lock: bool, local: Vector3) -> int:
	var by_lock: bool = dock.ports.mates(type, has_lock)
	for i: int in dock.ports.count():
		if not by_lock and not dock.collars.is_lost(i) and dock.ports.is_visitors(i) and dock.ports.takes(i, type, has_lock):
			return i
	var shut: Array[bool] = []
	for i: int in dock.ports.count():
		shut.append(dock.ports.is_berth(i) == by_lock or not dock.ports.takes(i, type, has_lock) or dock.collars.is_lost(i))
	return dock.ports.nearest_free(local, shut)


## The place waiting visit `entry` would wait for if it asked anew (`place_wanted`).
func place_wanted_by(entry: Dictionary) -> int:
	var craft: Ship = entry["craft"] if is_instance_valid(entry["craft"]) else null
	if not is_instance_valid(craft):
		return -1
	return place_wanted(_type_of(craft), (entry["lock"] as Dictionary).has("position"),
			dock.ship.global_transform.affine_inverse() * craft.global_position)


## Gives waiting visit `entry` a place when one is free for it (for the player, one an AI visitor still approaching gives up).
## Returns whether it has one now.
func admit(entry: Dictionary) -> bool:
	var place: int = place_now(entry)
	if place < 0 and (entry["visit"] as DockVisit).is_player:
		place = _bump_for(entry)
	if place < 0:
		return false
	grant(entry, place)
	return true


## Whether new visit `entry` asks for its place at once: the player's always does; an AI visit waits its turn behind visits
## already waiting.
func goes_now(entry: Dictionary) -> bool:
	if (entry["visit"] as DockVisit).is_player:
		return true
	for other: Dictionary in dock.entries():
		if not is_same(other, entry) and bool(other["waiting"]):
			return false
	return true


## The place waiting visit `entry` may have now: its named place when that is free, else the free place nearest to it; -1
## when it waits on.
func place_now(entry: Dictionary) -> int:
	var port: int = int(entry["port"])
	if bool(entry["named"]):
		return port if not dock.is_taken(port) else -1
	var craft: Ship = entry["craft"]
	return dock.place_for(_type_of(craft), (entry["lock"] as Dictionary).has("position"),
			dock.ship.global_transform.affine_inverse() * craft.global_position)


## Where a visit waits for place `port`, the hull's frame: out past the start of its lane and aside; `rank` visits already
## waiting there put it further aside.
func spot(port: int, lock: Dictionary, rank: int) -> Vector3:
	var out: Vector3 = dock.ports.far_out(port)
	var side: Vector3 = dock.ports.ups[port].cross(out).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var start: Vector3 = dock.ports.lane_point(port, lock, float(dock.options["gap_m"]), float(dock.options["join_out_m"]))
	return start + out * SPOT_OUT_M + side * (SPOT_SIDE_M + SPOT_STEP_M * float(rank))


## Visits already waiting for place `port`, but `entry`.
func waiting_for(port: int, entry: Dictionary = {}) -> int:
	var n: int = 0
	for other: Dictionary in dock.entries():
		n += 1 if not is_same(other, entry) and bool(other["waiting"]) and int(other["port"]) == port else 0
	return n


## Whether a berth's visitor `entry` may take its bay's mouth: no other visitor and none of the hangar's own craft passes it.
func mouth_free(entry: Dictionary) -> bool:
	var bay: String = dock.ports.bays[int(entry["port"])]
	for other: Dictionary in dock.entries():
		if not is_same(other, entry) and bool(other["passing"]) and dock.ports.bays[int(other["port"])] == bay:
			return false
	var hangar: CapitalHangar = CapitalHangar.of(dock.ship)
	return hangar == null or not hangar.mouth_in_use(bay)


func describe() -> PackedStringArray:
	var waiting: int = 0
	for entry: Dictionary in dock.entries():
		waiting += 1 if bool(entry["waiting"]) else 0
	return PackedStringArray(["  %d collars free, %d berths free, %d waiting" % [dock.free_count(), dock.free_berths(), waiting]])


# Every visit on its way in holds a ticket, told to hold while it waits and cleared once it has its place; a visit mated,
# leaving or ended gives its ticket back.
func _sync(control: TrafficControl) -> void:
	for entry: Dictionary in dock.entries():
		var craft: Ship = entry["craft"] if is_instance_valid(entry["craft"]) else null
		var visit: DockVisit = entry["visit"]
		var incoming: bool = visit.state == DockVisit.State.APPROACH or visit.state == DockVisit.State.LANE
		var ticket: TrafficTicket = control.ticket_of(craft) if is_instance_valid(craft) else null
		if ticket != null and not is_same(_dock_entry(ticket), entry):
			control.release(ticket)  # a ticket of an earlier visit of the same craft
			ticket = null
		if ticket == null and incoming and is_instance_valid(craft):
			ticket = control.ask(TrafficTicket.IN, [craft] as Array[Node3D], Callable(), {"dock_entry": entry}, visit.ship_name)
		if ticket == null:
			continue
		if not incoming:
			control.release(ticket)
			continue
		ticket.entries[0]["instruction"] = TrafficControl.HOLD if bool(entry["waiting"]) else TrafficControl.CLEARED
	for ticket: TrafficTicket in control.tickets.duplicate():
		var entry: Dictionary = _dock_entry(ticket)
		if entry.is_empty() or not _visiting(entry):
			control.release(ticket)


# Sends an AI visit still approaching a place the waiting player could have back to its waiting spot. Returns the place, or -1.
func _bump_for(entry: Dictionary) -> int:
	var craft: Ship = entry["craft"]
	var type: String = _type_of(craft)
	var has_lock: bool = (entry["lock"] as Dictionary).has("position")
	var by_lock: bool = dock.ports.mates(type, has_lock)
	for other: Dictionary in dock.entries():
		var visit: DockVisit = other["visit"]
		var port: int = int(other["port"])
		if visit.is_player or bool(other["waiting"]) or visit.state != DockVisit.State.APPROACH or bool(other["passing"]):
			continue
		var fits: bool = port == int(entry["port"]) if bool(entry["named"]) \
				else dock.ports.is_berth(port) != by_lock and dock.ports.takes(port, type, has_lock)
		if fits:
			requeue(other)
			return place_now(entry)
	return -1


func _visiting(entry: Dictionary) -> bool:
	for other: Dictionary in dock.entries():
		if is_same(other, entry):
			return true
	return false


static func _dock_entry(ticket: TrafficTicket) -> Dictionary:
	return ticket.entries[0].get("dock_entry", {}) as Dictionary if not ticket.entries.is_empty() else {}


static func _type_of(craft: Ship) -> String:
	return craft.spec.asset_id if craft != null and is_instance_valid(craft) and craft.spec != null else "craft"
