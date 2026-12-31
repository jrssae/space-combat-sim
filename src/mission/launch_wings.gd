class_name LaunchWings
extends RefCounted
## The station's wing launches for `LaunchDirector` (`launch wing <wing>`, `launch wing all`): AI Starfuries from the ally
## pool (topped up when short), named after the wing, launched in two waves, and which of them still fly for it.
##
## A wing the player leads (Alpha, with the player as Alpha 1) takes the launched ships as its own wingmen, as many as its eleven
## slots have room for, so they answer the player's orders. A wing nobody but the station commands flies as flights of three
## (`WingDirector.next_flight_place`: BETA 1 leads 2 and 3, BETA 4 leads 5 and 6, ...), and so does the rest of a wing the player
## leads when the scenario gives the player only its own flight (`wings[].flight`): two of the launched ships fill it, the others
## fly in flights from 2 on.

var services: GameServices = null
## Each wing launched (its name, lower case) -> the Starfuries it sent as `{combatant, name}`, so the station knows which wing is
## still out and how strong it is.
var _wing_ships: Dictionary = {}


## The hull of fighter `_number` of Babylon 5's wing `_wing`, in flight or parked in its bay, whatever the player flies: the one
## place to say otherwise for a wing that is not all Starfuries.
static func craft_of(_wing: String, _number: int) -> StringName:
	return ShipPool.ALLY_TYPE


func _init(p_services: GameServices) -> void:
	services = p_services


## Whether wing `wing` was launched in this run (it may be gone since).
func has_flown(wing: String) -> bool:
	return _wing_ships.has(wing.to_lower())


## How many of wing `wing`'s launched Starfuries still fly for it: in play, not shot down and not handed to someone else.
func strength(wing: String) -> int:
	var n: int = 0
	var in_play: Array[Combatant] = services.ships.alive(ShipPool.ALLY_TYPE)
	for entry: Dictionary in _wing_ships.get(wing.to_lower(), []):
		var c: Combatant = entry["combatant"]
		if is_instance_valid(c) and is_instance_valid(c.ship) and c.display_name == entry["name"] and in_play.has(c) \
				and WingDirector.is_in_play(c):
			n += 1
	return n


## A launched ship now goes by `now` instead of `was`: it still counts for its wing.
func renamed(was: String, now: String) -> void:
	for sent: Array in _wing_ships.values():
		for entry: Dictionary in sent:
			if entry["name"] == was:
				entry["name"] = now


## The wing called `wing_name` when the player leads it, or null: its launched ships fly as the player's wingmen.
func led_by_player(wing_name: String) -> Wing:
	var wing: Wing = services.wings.wing_named(wing_name) if services.wings != null else null
	return wing if wing != null and wing.leader != null and wing.leader.is_player else null


## How many of wing `wing` may launch still: those of it not in flight, the player's own ship not counted. None while it is launching.
func left(wing: String) -> int:
	return 0 if services.launches.is_launching(wing) else aboard(wing)


## How many of wing `wing` are not in play, the player's own ship not counted.
func aboard(wing: String) -> int:
	var led: Wing = led_by_player(wing.to_upper())
	if led == null or led.flight > 0:
		return LaunchDirector.WING_SIZE - (services.wings.flight_strength(wing.to_upper()) if services.wings != null else 0)
	return maxi(led.size, LaunchDirector.WING_SIZE - 1) - led.members().filter(func(c: Combatant) -> bool:
			return led.is_away(c) or WingDirector.is_in_play(c)).size()


## `count` AI Starfuries launch from wing `wing`'s arm on station `s` in two waves, `extra` ships in play first in the same launch;
## `as_flights` keeps the player's wing as it is: the new ships fill only its empty slots and fly in flights from 2 on. `start`
## starts the launch (the director's). `names`: the callsigns of those that join the player's wing, for one that comes out again.
## "" or why not.
func launch(wing: String, count: int, extra: Array[Combatant], as_flights: bool, s: Station, start: Callable,
		names: PackedStringArray = PackedStringArray()) -> String:
	var pool: ShipPool = services.ships
	count = clampi(count, 1, LaunchDirector.WING_SIZE)
	var prefix: String = wing.to_upper()
	var led: Wing = led_by_player(prefix)
	# The player commands only its own flight: its two slots take the first ships, the rest fly in flights from 2 on.
	var own_flight: bool = led != null and (led.flight > 0 or as_flights)
	var size_before: int = led.size if led != null else 0
	var slots := PackedInt32Array()
	if led != null:
		services.wings.refresh(led)  # a wingman down a moment ago frees its slot
		if not own_flight:
			led.resize(maxi(led.size, LaunchDirector.WING_SIZE - 1))  # the player flies number 1, the rest of the wing the other eleven
		slots = led.fill_order()  # the arms stay even if fewer launch
	if led == null or own_flight:
		count = mini(count, LaunchDirector.WING_SIZE - (services.wings.flight_strength(prefix) if services.wings != null else 0))
	else:
		count = mini(count, slots.size())
	count = mini(count, LaunchDirector.WING_SIZE - extra.size())
	if count <= 0:
		return "wing %s is full: every %s is flown" % [prefix, "slot of the player's wing" if led != null and not own_flight
				else "place of its flights"]
	# A station scenario built these at load (`StationTraffic.reserve_pools`); a console launch elsewhere may hitch.
	services.ensure_free(ShipPool.ALLY_TYPE, count)
	var ships: Array[Combatant] = []
	var flights: Array[Wing] = []  # the flight each ship of `ships` took, null for one in the player's wing
	var at: UniversePos = services.world.to_universe(s.global_position)
	for i: int in count:
		var to_led: bool = led != null and i < slots.size()
		var place: Dictionary = {}  # empty without a wing director: the ship flies alone
		if not to_led and services.wings != null:
			place = services.wings.next_flight_place(prefix, 2 if own_flight else 1, s.home_id)  # the station's own: it docks here
		var callsign: String = pool.next_name(prefix, 1)
		if to_led:
			callsign = names[i] if i < names.size() else services.wings.callsign_for(led, slots[i])
		elif not place.is_empty():
			callsign = services.wings.place_callsign(place)
		var behaviour: Dictionary = {"type": "ai", "profile": LaunchDirector.WING_PROFILE}
		if to_led:
			behaviour["orders"] = String(AiContext.order_word(led.order))
		var made: Dictionary = BrainFactory.from_behaviour(behaviour, at, hash([callsign, services.scenario_seed]))
		var ally: Combatant = pool.acquire(callsign, at, Basis.IDENTITY, services.world.anchored_velocity(),
				made["brain"] as PilotBrain if bool(made["ok"]) else null, craft_of(wing, Livery.parse_name(callsign)[1]))
		if ally == null:
			break
		if to_led and services.wings.add_member(led, ally, slots[i]) != slots[i]:
			pool.release(ally)  # a ship the player's wing refuses would fly on deaf to its orders
			break
		if not place.is_empty() and services.wings.take_place(place, ally) == null:
			pool.release(ally)
			break
		ships.append(ally)
		flights.append(place.get("wing") as Wing)
	if services.wings != null:
		services.wings.drop_empty_flights(prefix)  # a flight made for a ship the pool could not give
	var going: Array[Combatant] = extra.duplicate()
	going.append_array(ships)
	var why: String = "no allied Starfury free" if ships.is_empty() else \
			start.call(wing, services.launches.rack_wing.door_of(wing) if services.launches.rack_wing != null else 1, going, "", hash([services.scenario_seed, wing.to_lower(), "wing", SimClock.now()]))
	if not why.is_empty():
		for i: int in ships.size():
			if flights[i] != null:
				services.wings.leave(flights[i], ships[i])
			elif led != null:
				services.wings.remove_member(led, ships[i])
			pool.release(ships[i])
		if led != null and not own_flight:
			led.resize(size_before)  # the player's wing as it was, so a replenish does not fill slots it never had
		if services.wings != null:
			services.wings.drop_empty_flights(prefix)  # a retry starts from nothing, not from flights of parked hulls
		return why
	var in_play: Array[Combatant] = services.ships.alive(ShipPool.ALLY_TYPE)
	var sent: Array = _wing_ships.get(wing.to_lower(), []).filter(func(e: Dictionary) -> bool:
		return is_instance_valid(e["combatant"]) and in_play.has(e["combatant"]) and not ships.has(e["combatant"]))  # a hull sent again is one entry
	for ally: Combatant in ships:
		sent.append({"combatant": ally, "name": ally.display_name})
	_wing_ships[wing.to_lower()] = sent
	if services.wings != null:
		services.wings.sent_home.erase(wing.to_lower())
	return ""


## Takes `c` out of the launch it is in, on its rack or gone from it; a launch with nobody left ends, so its wing can launch again.
func withdraw(c: Combatant) -> void:
	var director: LaunchDirector = services.launches
	director.let_go(c.ship)
	for launch: Dictionary in director.launches.duplicate():
		var ships: Dictionary = launch["ships"]
		if ships.find_key(c) == null:
			continue
		ships.erase(ships.find_key(c))
		if not ships.values().any(director.is_flying):
			director.end_launch(launch)
