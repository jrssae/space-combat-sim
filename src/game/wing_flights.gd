class_name WingFlights
extends RefCounted
## Squadrons flown as flights of three (`FlightRules`, `data/wings/flights.json`). Static; the director's wing list (changed
## in place), its rules and its `refresh` come in per call.
##
## A squadron split into flights is several wings of one name, numbered by `Wing.flight` (`flights_of`). Newcomers take the
## next place (`next_flight_place`, the director's `take_place`): the first flight without a lead, then its empty slots, then a
## new flight. The pilots of an AI-led flight get the flight's rules each tick (`AiContext.cover`; a wingman's `cohesion_m`),
## and the leads of a squadron's later flights hold a slot on its first AI lead while there is nothing to fight. A wing
## declared `flight` that the player leads is the player's own flight: it has two slots, only they take the player's orders,
## and the rest of the squadron flies in flights from 2 on.


## The flights of squadron `squadron_name` (any case), in flight order: every wing of that name that is a flight.
static func flights_of(wings: Array[Wing], squadron_name: String) -> Array[Wing]:
	var out: Array[Wing] = []
	for wing: Wing in wings:
		if wing.flight > 0 and wing.name.to_lower() == squadron_name.to_lower():
			out.append(wing)
	out.sort_custom(func(a: Wing, b: Wing) -> bool: return a.flight < b.flight)
	return out


## How many ships fly in squadron `squadron_name`'s flights, leads and the player included; each flight is refreshed first.
static func flight_strength(wings: Array[Wing], squadron_name: String, refresh: Callable) -> int:
	var n: int = 0
	for wing: Wing in flights_of(wings, squadron_name):
		refresh.call(wing)
		n += wing.members().size() + (1 if WingBriefing.leader_alive(wing) else 0)
	return n


## Where the next newcomer to squadron `squadron_name` flies, among its AI flights from number `first_flight` on (2 when the
## player commands the first): `{"wing", "slot"}`, slot 0 for a flight without a living lead, else its first empty slot
## (`Wing.fill_order`), else a new flight, added to `wings` with `home`, `order` and `shape`.
static func next_flight_place(wings: Array[Wing], rules: FlightRules, refresh: Callable, squadron_name: String,
		first_flight: int, home: StringName, order: AiContext.Order, shape: Formation.Shape) -> Dictionary:
	var next: int = first_flight
	for wing: Wing in flights_of(wings, squadron_name):
		if wing.flight < first_flight or (wing.leader != null and wing.leader.is_player):
			continue
		refresh.call(wing)
		if not WingBriefing.leader_alive(wing):
			return {"wing": wing, "slot": 0}
		var free: PackedInt32Array = wing.fill_order()
		if not free.is_empty():
			return {"wing": wing, "slot": free[0]}
		next = maxi(next, wing.flight + 1)
	var made := Wing.new(squadron_name.to_upper(), null, rules.wingmen())
	made.flight = next
	made.first_number = rules.first_number(next)
	made.order = order
	made.formation.shape = shape
	made.home = home
	wings.append(made)
	return {"wing": made, "slot": 0}


## Takes away the AI flights of squadron `squadron_name` that nobody flies (a launch that fell through).
static func drop_empty_flights(wings: Array[Wing], squadron_name: String) -> void:
	for wing: Wing in flights_of(wings, squadron_name):
		if wing.leader == null and wing.members().is_empty():
			wings.erase(wing)


## The AI lead a squadron's flights form on: the lead of its first AI-led flight with a living lead, or null.
static func squadron_lead(wings: Array[Wing], squadron_name: String) -> Combatant:
	for wing: Wing in flights_of(wings, squadron_name):
		if wing.leader != null and not wing.leader.is_player and WingBriefing.leader_alive(wing):
			return wing.leader
	return null


## A flight's AI lead covers its flight, and unless it is the squadron's own lead it holds a slot on that one while there is
## nothing to fight, so a squadron's flights form up together.
static func brief_flight_lead(wings: Array[Wing], wing: Wing, ctx: AiContext, rules: FlightRules, world: WorldFrame) -> void:
	ctx.cover = true
	ctx.order = wing.order
	var lead: Combatant = squadron_lead(wings, wing.name)
	if lead == null or lead == wing.leader or lead.targetable == null:
		ctx.leader_id = 0
		ctx.has_slot = false
		ctx.leader_link_position = null
		return
	var first: int = 0
	for other: Wing in flights_of(wings, wing.name):
		if other.leader == lead:
			first = other.flight
	var spread := Formation.new(wing.formation.shape, wing.formation.spacing_m * rules.lead_spacing)
	ctx.leader_id = lead.targetable.get_instance_id()
	ctx.leader_target_id = lead.ship.targeting.selected_id()
	ctx.has_slot = true
	ctx.slot_offset = spread.offset(wing.flight - first)
	ctx.leader_link_position = world.to_universe(lead.ship.global_position) if world != null else null
	ctx.leader_link_velocity = WorldFrame.against_rest(world, lead.ship.linear_velocity)
