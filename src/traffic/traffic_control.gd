class_name TrafficControl
extends Node
## One traffic control per guarded place (docs/research/traffic-control-design.md): a gate's mouth and
## vortex, a bay's door. Callers ask for a group to pass (`ask_departure`, `ask_arrival`, a lone ship being a group of
## one); the place's `rules` decide who goes next and tell each ship what to do (`instruction_of`): hold at a waiting point,
## line up, cleared, or stay behind. Ships keep their own AI and fly what they are told: the control writes an order into
## the entry, `TrafficCenter` hands every order to the native brains, and the pilot flies it one tick behind. Nothing here
## knows a gate from a bay.

## What a ship is told.
const HOLD: StringName = &"hold"
const LINE_UP: StringName = &"line_up"
const CLEARED: StringName = &"cleared"
## Every guarded place's control, for the console and `TrafficCenter`.
const GROUP: StringName = &"traffic_controls"
## Before the brains' launch and `TrafficCenter`, so this tick's orders go with this tick's job.
const PRIORITY: int = -110

var rules: TrafficRules = null
## The place's name on the console.
var label: String = ""
## Requests in the order asked.
var tickets: Array[TrafficTicket] = []
## Tickets granted and gone through, and called off (readouts).
var released: int = 0
var aborted: int = 0


func _init(p_rules: TrafficRules = null, p_label: String = "") -> void:
	rules = p_rules
	label = p_label
	name = "TrafficControl"


func _ready() -> void:
	process_physics_priority = PRIORITY
	add_to_group(GROUP)
	TrafficCenter.wake(self)


func _physics_process(_delta: float) -> void:
	if rules != null:
		rules.step(self)


## Asks for `ships` (leader first) to leave through the place; `on_through(ship)` runs for each once it is through. `extra`
## goes into each ship's entry (a gate's `swallow_s`, `at_mouth_s`, `lane`; one Dictionary per ship under `per_ship`).
func ask_departure(ships: Array[Node3D], on_through: Callable, extra: Dictionary = {}, label_text: String = "") -> TrafficTicket:
	return ask(TrafficTicket.DEPART, ships, on_through, extra, label_text)


## Asks for `ships` (leader first) to pass the place the way `kind` says (a gate's `DEPART`, a bay's `IN` or `OUT`); the rest
## as `ask_departure`.
func ask(kind: StringName, ships: Array[Node3D], on_through: Callable, extra: Dictionary = {}, label_text: String = "") -> TrafficTicket:
	var ticket := TrafficTicket.new(kind, label_text)
	join(ticket, ships, on_through, extra)
	return ticket


## Adds `ships` to `ticket`, a group still waiting (a caller's group gathered over a tick); the rest as `ask`.
func join(ticket: TrafficTicket, ships: Array[Node3D], on_through: Callable, extra: Dictionary = {}) -> void:
	for ship: Node3D in ships:
		cancel(ship)
	if ticket.leader == null and not ships.is_empty():
		ticket.leader = ships[0]
	var per_ship: Array = extra.get("per_ship", [])
	for i: int in ships.size():
		# The ticket holds its entries; an entry holds its ticket only weakly, or a ticket still open when its place is freed
		# (a scene ending mid-jump) would keep itself, its ships' data and what they hold alive for the rest of the process.
		var entry: Dictionary = {"body": ships[i], "on_through": on_through, "ticket": weakref(ticket), "instruction": &""}
		for key: Variant in extra.keys():
			if key != "per_ship":
				entry[key] = extra[key]
		if i < per_ship.size():
			entry.merge(per_ship[i] as Dictionary, true)
		ticket.entries.append(entry)
	if not tickets.has(ticket):
		tickets.append(ticket)
	if rules != null:
		rules.asked(self, ticket)


## Asks for a group whose ships are not in play yet (a hangar's launches, made at their turn): each of `entries` holds what the
## place's rules need to make its ship (its type, its bay, a `label` for the console); the rest as `ask`.
func ask_unmade(kind: StringName, entries: Array[Dictionary], label_text: String = "") -> TrafficTicket:
	var ticket := TrafficTicket.new(kind, label_text)
	for entry: Dictionary in entries:
		entry["body"] = null
		entry["ticket"] = weakref(ticket)
		entry["instruction"] = entry.get("instruction", HOLD)
		ticket.entries.append(entry)
	tickets.append(ticket)
	if rules != null:
		rules.asked(self, ticket)
	return ticket


## Asks for an arrival: `place` is called once the way in is open, and places its ship.
func ask_arrival(place: Callable, wins: bool = false, label_text: String = "") -> TrafficTicket:
	return ask_arrivals([place] as Array[Callable], wins, label_text)


## Asks for a big ship's arrival: it comes out alone, once `way_out` (its way from the place on, in the place's frame) is clear of everybody for `reach_m` round.
func ask_big_arrival(place: Callable, way_out: PackedVector3Array, reach_m: float, label_text: String = "") -> TrafficTicket:
	var ticket := TrafficTicket.new(TrafficTicket.ARRIVE, label_text)
	ticket.way_out = way_out
	ticket.reach_m = reach_m
	join_arrival(ticket, [place] as Array[Callable])
	return ticket


## Asks for a group's arrival: each of `placers` places one ship, all out of the same opening.
func ask_arrivals(placers: Array[Callable], wins: bool = false, label_text: String = "") -> TrafficTicket:
	var ticket := TrafficTicket.new(TrafficTicket.ARRIVE, label_text)
	ticket.wins = wins
	join_arrival(ticket, placers)
	return ticket


## Adds `placers` to the arrival `ticket` (a caller's group gathered over a tick), out of the same opening while it waits.
func join_arrival(ticket: TrafficTicket, placers: Array[Callable]) -> void:
	ticket.placers.append_array(placers)
	if not tickets.has(ticket):
		tickets.append(ticket)
	if rules != null:
		rules.asked(self, ticket)


## Takes `ship` out of whatever it asked for (destroyed, or its caller changed its mind).
func cancel(ship: Node) -> void:
	for ticket: TrafficTicket in tickets.duplicate():
		var entry: Dictionary = ticket.entry_of(ship)
		if not entry.is_empty():
			drop_entry(entry)
			if ticket.is_empty():
				aborted += 1


## An entry leaves its ticket (through, cancelled or lost); an emptied ticket is done.
func drop_entry(entry: Dictionary) -> void:
	var ticket: TrafficTicket = ticket_of_entry(entry)
	if rules != null:
		rules.let_go(self, entry)
	entry.erase("order")
	if ticket == null:
		return
	ticket.entries.erase(entry)
	if ticket.is_empty():
		tickets.erase(ticket)


## The ticket `entry` belongs to, null once it is gone.
static func ticket_of_entry(entry: Dictionary) -> TrafficTicket:
	var ref := entry.get("ticket") as WeakRef
	return ref.get_ref() as TrafficTicket if ref != null else null


## Takes `entry` out of its group into a ticket of its own, the last asked, its ship's orders kept (it missed its turn, or is far behind).
func split(entry: Dictionary) -> TrafficTicket:
	var from: TrafficTicket = ticket_of_entry(entry)
	var ticket := TrafficTicket.new(from.kind, from.label)
	from.entries.erase(entry)
	if from.leader == entry["body"] and not from.entries.is_empty():
		from.leader = from.entries[0]["body"]
	ticket.leader = entry["body"]
	ticket.entries.append(entry)
	entry["ticket"] = weakref(ticket)
	tickets.append(ticket)
	return ticket


## A ticket is done: every ship of it through (or placed).
func release(ticket: TrafficTicket) -> void:
	for entry: Dictionary in ticket.entries.duplicate():
		drop_entry(entry)
	if tickets.has(ticket):
		tickets.erase(ticket)
	released += 1


## The departure entries of every ticket, in the order asked.
func departures() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ticket: TrafficTicket in tickets:
		if ticket.kind == TrafficTicket.DEPART or ticket.kind == TrafficTicket.IN or ticket.kind == TrafficTicket.OUT:
			out.append_array(ticket.entries)
	return out


## The arrival tickets still to place, in the order asked.
func arrivals() -> Array[TrafficTicket]:
	var out: Array[TrafficTicket] = []
	for ticket: TrafficTicket in tickets:
		if ticket.kind == TrafficTicket.ARRIVE and not ticket.placers.is_empty():
			out.append(ticket)
	return out


## Arrival calls still waiting.
func pending_arrivals() -> int:
	var n: int = 0
	for ticket: TrafficTicket in arrivals():
		n += ticket.placers.size()
	return n


## What `ship` is told now (empty: nothing, its own pilot flies it).
func instruction_of(ship: Node) -> StringName:
	for ticket: TrafficTicket in tickets:
		var entry: Dictionary = ticket.entry_of(ship)
		if not entry.is_empty():
			return entry.get("instruction", &"")
	return &""


## What the place keeps about `ship`, or an empty Dictionary.
func entry_of(ship: Node) -> Dictionary:
	var ticket: TrafficTicket = ticket_of(ship)
	return ticket.entry_of(ship) if ticket != null else {}


## The ticket `ship` is in, or null.
func ticket_of(ship: Node) -> TrafficTicket:
	for ticket: TrafficTicket in tickets:
		if not ticket.entry_of(ship).is_empty():
			return ticket
	return null


## The console's lines: the place, then each request in order.
func describe() -> PackedStringArray:
	var out := PackedStringArray(["%s: %d asked, %d released, %d called off" % [label, tickets.size(), released, aborted]])
	if rules != null:
		out.append_array(rules.describe())
	for ticket: TrafficTicket in tickets:
		out.append("  " + ticket.describe())
	return out
