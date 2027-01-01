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

## How long a recalled Starfury is made ready in the hangar before it can launch again, s.
const MADE_READY_S: float = 4.0

var services: GameServices = null
# How many of each wing (lower case) are home since it was recalled.
var _recalls: Dictionary[String, RecallCount] = {}
# When each fighter that came home is ready to launch, by its wing (lower case), sim time.
var _ready_at: Dictionary[String, PackedFloat64Array] = {}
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


## How many of wing `wing`'s launched Starfuries still fly for it: in play, not shot down, not handed to someone else and not called home.
func strength(wing: String) -> int:
	var n: int = 0
	var in_play: Array[Combatant] = services.ships.alive(ShipPool.ALLY_TYPE)
	for entry: Dictionary in _wing_ships.get(wing.to_lower(), []):
		var c: Combatant = entry["combatant"]
		if is_instance_valid(c) and is_instance_valid(c.ship) and c.display_name == entry["name"] and in_play.has(c) \
				and WingDirector.is_in_play(c) and (services.docking == null or not services.docking.passage.is_recalled(c)):
			n += 1
	return n


## A recalled fighter of wing `wing` is in the hangar: it can launch again in `MADE_READY_S`.
func came_home(wing: String) -> void:
	if LaunchDirector.WINGS.has(wing):
		var times: PackedFloat64Array = _ready_at.get(wing, PackedFloat64Array())
		times.append(SimClock.now() + MADE_READY_S)
		_ready_at[wing] = times
		if _recalls.has(wing):
			_recalls[wing].came_in()


## Wing `wing` is called home.
func recalled(wing: String) -> void:
	if LaunchDirector.WINGS.has(wing):
		(_recalls.get_or_add(wing, RecallCount.new()) as RecallCount).start(returning(wing))


## How many of wing `wing` are on their way home from a recall, those still on their launch racks among them.
func returning(wing: String) -> int:
	return services.docking.returning(wing.to_lower()) if services.docking != null else 0


## Wing `wing` as a carrier's wing stands (`CarrierWings.state`), from the same numbers as `tally`.
func state(wing: String) -> Dictionary:
	var racked: int = 0
	for launch: Dictionary in services.launches.launches:
		if launch["wing"] == wing:
			racked += (launch["ships"] as Dictionary).values().filter(func(c: Combatant) -> bool:
				return is_instance_valid(c) and is_instance_valid(c.ship) and not c.is_player and c.ship.clamped and not services.docking.is_returning(c)).size()
	var where: Dictionary[String, int] = tally(wing)
	return {"callsign": wing, "order": &"", "target": "", "left": LaunchDirector.WING_SIZE, "full": LaunchDirector.WING_SIZE, "out": maxi(where["out"] - racked, 0),
			"launching": racked, "recalled": _recalls[wing].reading(where["docking"]) if _recalls.has(wing) else Vector2i.ZERO}


## How many of wing `wing` are being made ready in the hangar.
func arming(wing: String) -> int:
	return Array(_ready_at.get(wing.to_lower(), PackedFloat64Array())).filter(func(at: float) -> bool: return at > SimClock.now()).size()


## Where wing `wing`'s twelve Starfuries are, the player's own ship among them when he leads it: `{out, docking, arming, ready}`. A lost one
## has its successor aboard, so they always add up to the whole wing.
func tally(wing: String) -> Dictionary[String, int]:
	var docking: int = returning(wing)
	var ready: int = aboard(wing)
	var being_armed: int = arming(wing)
	return {"out": maxi(LaunchDirector.WING_SIZE - ready - being_armed - docking, 0), "docking": docking, "arming": being_armed, "ready": ready}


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


## How many of wing `wing` hang in the hangar ready to launch, the player's own ship not counted.
func aboard(wing: String) -> int:
	var loose: int = services.docking.passage.recalled(wing.to_lower(), true) if services.docking != null else 0
	return maxi(_not_in_play(wing) - arming(wing) - loose, 0)


# How many of wing `wing` fly in none of its flights.
func _not_in_play(wing: String) -> int:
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
	if count > 0 and aboard(wing) <= 0:
		return "wing %s has nobody ready to launch" % prefix
	count = mini(count, aboard(wing))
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
	if _recalls.has(wing.to_lower()) and returning(wing) == 0:
		_recalls[wing.to_lower()].call_off()  # all home and out again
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


## Calls off those of `launch` that are not on their way out yet: they are back aboard, ready to launch, and no slot reads as lost.
## The others go on, and the doors shut behind them. Returns how many stay.
func call_off(launch: Dictionary) -> int:
	var seq: LaunchSequence = launch["seq"]
	var ships: Dictionary = launch["ships"]
	var n: int = 0
	for id: String in _take_off_racks(seq, launch["player"]):
		var c: Combatant = ships.get(id)
		ships.erase(id)
		if not services.launches.is_flying(c):
			continue
		n += 1
		services.launches.let_go(c.ship)
		if services.docking.is_returning(c) and _recalls.has(launch["wing"]):
			_recalls[launch["wing"]].came_in()  # called home on its rack: it is there
		var visit: Dictionary = services.docking.passage.entry_named(c.display_name)
		if not visit.is_empty():
			services.docking.passage.end(visit, "launch called off")
		for flown: Wing in services.wings.wings.filter(func(w: Wing) -> bool: return w.leader == c or w.slot_of(c) > 0):
			services.wings.leave(flown, c)
		services.ships.release(c)
	services.wings.drop_empty_flights(String(launch["wing"]).to_upper())
	return n


# The fighters of `seq` not on the rail yet, but the one called `but`, are no part of it any more; a door opened for one of them shuts.
static func _take_off_racks(seq: LaunchSequence, but: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f: Dictionary in seq.fighters.duplicate():
		if f["phase"] != LaunchSequence.Phase.DROPPING and f["phase"] != LaunchSequence.Phase.RELEASED and f["id"] != but:
			out.append(f["id"])
			seq.fighters.erase(f)
	for door: Dictionary in seq.doors:
		if float(door["last_release"]) < 0.0:
			door["last_release"] = seq.time_s
	return out
