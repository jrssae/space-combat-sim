class_name CapitalEncounters
extends CommsOrders
## Free flight's capital encounters: warships that pass, stand by, hunt the player or fight each other near them, from the data the
## pools file's `capital` names (`CapitalEventData`). A child of the `EncounterDirector`, running while it is on, on a clock of its own:
## the smaller encounters come as they would without it.
##
## One at a time, and only while nothing else is in progress in free flight (`FreeFlightEvents`, which it tells when one with something for the
## player to do begins and when it is decided); the wait for the next runs from the end of the last. For a player who flies a capital they
## are the main thing: they come sooner, more of them fights, by the file's `capital_pilot`, and a raid leaves room for the next one. An event whose free flight switch is off does not come; one
## that finds no clear place (`CapitalEventSpot`) gives way to another that is built, else it waits.
##
## Building a warship takes a moment, so the next few events' fleets are built behind the loading screen (`FleetSpawner`, waiting out of
## play), and one more each time an event is over.
##
## What its ships do is `CapitalEventActs`, what is said and how it ends `CapitalEventStory`. A side may wait to come until the player is
## near (`joins`).
##
## An event ends when a side is beaten and it has been quiet, or after its `stay_s`; whoever is left leaves by their own way out. What is
## gone, or `EncounterDirector.RELEASE_M` from the player, is freed; the last wrecks stay until the player is far from them.

const DIR: String = "res://data/encounters/"
const PROVIDER: StringName = &"capital_encounters"
const SPEAKER: StringName = &"control"
## Events built ahead.
const BUILT_AHEAD: int = 3
const CHECK_S: float = 1.0
## With no clear place for an event that is due, it looks again this much later, s.
const AGAIN_S: float = 48.0
## A beaten side leaves the field to the other this long before that goes too, s.
const QUIET_S: float = 60.0
## Whoever has not found a way out by then is let go once the player is this far off, s and m.
const LEAVING_S: float = 300.0
const FAR_M: float = 20000.0
## A fleet that has not come by this long after its event's time never will; ships still here this long after it was over are stuck: both are let
## go wherever the player is, so that nothing holds back the events after them, s.
const ARRIVE_MOST_S: float = 180.0
const LEAVING_MOST_S: float = 900.0
## Wrecks kept, the newest, while the player is near them (`FleetRelease.drop_far_hulks`).
const MAX_HULKS: int = 2
## Warships keep this far from the station, those of its enemies much farther, and from the gate, other warships and a planet, m.
const STATION_CLEAR_M: float = 5000.0
const HOSTILE_CLEAR_M: float = 20000.0
const GATE_CLEAR_M: float = 5000.0
const SHIP_CLEAR_M: float = 4000.0
const PLANET_CLEAR_M: float = 200000.0
## A fleet that comes through the gate gathers this far along its axis, over the small ships' lanes (`BigLane`); the player must be this near the gate to see it, m.
const GATE_OUT_M: float = 7000.0
const GATE_REACH_M: float = 25000.0
## One that leaves through the gate starts this far before it, and one that is after it this far to the side of the middle of its way, m.
const DEPART_M: float = 15000.0
const BESIDE_M: float = 9500.0
## Nobody but those that use the gate comes this near the small ships' lanes between the gate and the station, m.
const LANES_CLEAR_M: float = 3500.0
## How far a ship that limps goes toward the station: it starts at least this far from it, m.
const LIMP_CLEAR_M: float = 16000.0
## A check is over this long before the ships part, s.
const PART_S: float = 30.0

## Where their hulls are put together, against the player, m: far from everything, for the moment before they are stowed.
const BUILD_AT: Vector3 = Vector3(0.0, -60000.0, 0.0)

enum Phase { WAITING, PLAYING, LEAVING }

var director: EncounterDirector = null
## The checked file.
var data: Dictionary = {}
var phase: Phase = Phase.WAITING
## Encounter seconds until the next event is due.
var due_in_s: float = 0.0
## Events drawn so far (each has its own index), and begun.
var drawn: int = 0
var begun: int = 0
## The event in play, and the last one's id.
var event: Dictionary = {}
var last_id: StringName = &""
## The fleets of the event in play.
var groups: Array[FleetGroup] = []
## The ship pool as the smaller encounters left it, before the first fleets here added their craft: ships built, by type.
var pool_before: Dictionary[StringName, int] = {}
## What is said, and how the event ends.
var story: CapitalEventStory = null
## Milliseconds the last fleets took to build.
var build_ms: int = 0

## The event in play as free flight's one event in progress; null for one that only passes.
var current: FreeFlightEvent = null

var _built: Array[Dictionary] = []  # {event, index, sides, groups}, in the order they were drawn
var _sides: Array[Dictionary] = []
var _acts: CapitalEventActs = null
var _relation_was: int = -1  # what the two sides of a feud were to each other before
var _hulks: Array[CapitalShip] = []
var _check_in_s: float = 0.0
var _phase_s: float = 0.0
var _quiet_s: float = 0.0
var _flown_capital: Ship = null  # the capital the player flies, as last seen
var _for_capital: int = 0  # events begun while the player flew one
var _next_set: bool = false  # the wait for the next runs already, while the last one's ships leave
var _nowhere: bool = false  # the last look found no clear place: nothing need wait for this


## The capital encounters of `p_director`'s pools file; null when it names none, or (with a warning) when the file is broken.
static func create(p_director: EncounterDirector, file: String) -> CapitalEncounters:
	if file.is_empty():
		return null
	var read: Variant = CapitalEventData.load_file("%s%s.json" % [DIR, file])
	if read is String:
		push_warning("CapitalEncounters: %s" % read)
		return null
	var made := CapitalEncounters.new()
	made.name = "CapitalEncounters"
	made.director = p_director
	made.services = p_director.services
	made.data = read
	made.due_in_s = CapitalEventData.wait_s(read, p_director.seed_value, 0)
	p_director.add_child(made)
	return made


func _ready() -> void:
	_setup_comms()
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"phase": {"get": func() -> String: return String(Phase.keys()[phase]).to_lower(), "doc": "waiting, playing or leaving"},
		&"event": {"get": func() -> String: return String(event.get("id", "none")), "doc": "The capital encounter in play"},
		&"next_in_s": {"get": func() -> float: return due_in_s if phase == Phase.WAITING else -1.0, "unit": "s",
				"doc": "Encounter time to the next one (-1 while one is in play)"},
		&"built": {"get": func() -> String: return ", ".join(built_ids()), "doc": "The events whose fleets are built, in their order"},
		&"begun": {"get": func() -> int: return begun, "doc": "Capital encounters begun so far"},
		&"story": {"get": func() -> String: return "none" if story == null else "%s%s" % ["near" if story.near else "not near",
				", %s" % story.outcome if not story.outcome.is_empty() else ""], "doc": "Whether the player has been near its first side, and how it ended"},
		&"wrecks": {"get": func() -> int: return _hulks.size(), "doc": "Wrecks of past ones still adrift"},
		&"build_ms": {"get": func() -> int: return build_ms, "unit": "ms", "doc": "Time the last fleets took to build"},
	}), self)


## Builds the next events' fleets (behind the loading screen, as the pools).
func prepare() -> void:
	if pool_before.is_empty():
		for ship: Combatant in services.ships.all_ships():
			var type: StringName = services.ships.type_of(ship)
			pool_before[type] = pool_before.get(type, 0) + 1
	while _built_open() < mini(BUILT_AHEAD, _open_events().size()):
		if not _build_next():
			return


func built_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for each: Dictionary in _built:
		out.append(String(each["event"]["id"]))
	return out


func ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for each: Dictionary in data["events"]:
		out.append(String(each["id"]))
	return out


func _physics_process(delta: float) -> void:
	super(delta)
	if (phase == Phase.WAITING or _next_set) and director.on:
		due_in_s = maxf(due_in_s - delta, 0.0)
		_pace_capital()
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	_drop_hulks()
	match phase:
		Phase.WAITING:
			var quiet: bool = director.events.is_free() if for_capital() else director.is_quiet()
			if director.on and is_due() and quiet:
				_nowhere = not _start_any()
				if _nowhere:
					due_in_s = AGAIN_S  # nowhere is clear now: it looks again when the player has flown on
		Phase.PLAYING:
			_step_play()
		Phase.LEAVING:
			_step_leaving()


## Whether the next one is due: it comes as soon as nothing else is in progress.
func is_due() -> bool:
	return phase == Phase.WAITING and due_in_s <= 0.0


## Whether a raid may begin before the next one: not when that is due, nor soon before it while the player flies a capital.
func leaves_room() -> bool:
	return not is_due() and (phase != Phase.WAITING or not for_capital() or _nowhere or due_in_s > float(data["capital_pilot"]["raid_room_s"]))


## Whether the player flies a capital: the file's `capital_pilot` is the pace then.
func for_capital() -> bool:
	return services.ship is FlownCapital


# A player who takes a capital, or has just launched in it, waits for its first one from then on.
func _pace_capital() -> void:
	if not for_capital():
		_flown_capital = null
		return
	var first: bool = _for_capital == 0
	if services.ship != _flown_capital or first and services.controls_locked():
		_flown_capital = services.ship
		due_in_s = _wait_s() if first else minf(due_in_s, _wait_s())


## Starts event `id` now, whatever its time and whatever else is in progress (the console's). "" or why not.
func force(id: StringName) -> String:
	if phase != Phase.WAITING:
		return "%s is still in play" % event["id"]
	var found: int = (data["events"] as Array).find_custom(func(e: Dictionary) -> bool: return e["id"] == id)
	if found < 0:
		return "no capital encounter '%s' (%s)" % [id, ", ".join(ids())]
	var ready_one: int = _built.find_custom(func(b: Dictionary) -> bool: return b["event"]["id"] == id)
	if ready_one < 0:
		_built.append(_build(data["events"][found]))
		ready_one = _built.size() - 1
	var by_gate: bool = (_built[ready_one]["groups"] as Array).any(func(g: FleetGroup) -> bool: return g.arrive == FleetData.GATE)
	if _start(ready_one):
		return ""
	return "nowhere near is clear for %s%s" % [id, " (it comes through the gate: fly within %.0f km of it)" % (GATE_REACH_M / 1000.0) if by_gate else ""]


# --- the next events ---------------------------------------------------------------------------------------------------------


# The events whose switch is on.
func _open_events() -> Array[Dictionary]:
	return (data["events"] as Array[Dictionary]).filter(func(e: Dictionary) -> bool: return director.kind_on(e["switch"]))


# Builds the next drawn event that is not built already; false when all are, or none may come.
func _build_next() -> bool:
	var built: PackedStringArray = built_ids()
	var open: Array[Dictionary] = _open_events().filter(func(e: Dictionary) -> bool: return not built.has(String(e["id"])))
	if open.is_empty():
		return false
	if for_capital():
		open = CapitalEventData.of_kind(open, CapitalEventData.wants_fight(director.seed_value, drawn, data["capital_pilot"]["fights_per_passer"]))
	_built.append(_build(CapitalEventData.pick(open, director.seed_value, drawn, last_id)))
	return true


func _build(wanted: Dictionary) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var spawner: FleetSpawner = FleetSpawner.attach(services)
	var sides: Array[Dictionary] = CapitalEventData.sides_of(wanted, director.seed_value, drawn)
	var out: Array[FleetGroup] = []
	for side: Dictionary in sides:
		out.append(spawner.add({"fleet": side["fleet"], "faction": side["faction"], "at": services.world.to_universe(services.ship.global_position + BUILD_AT),
				"forward": Vector3.FORWARD, "arrive": side["arrive"], "at_s": INF, "closing": _closes(side, sides),
				"helm": ScenarioWings.HELM_FREE if side["does"] == CapitalEventData.FIGHT else ScenarioWings.HELM_HOLD}))
	build_ms = Time.get_ticks_msec() - t0
	drawn += 1
	return {"event": wanted, "index": drawn - 1, "sides": sides, "groups": out}


# Whether a side is under way toward the other from the start: two that meet, and nobody of them has something else to do.
static func _closes(side: Dictionary, sides: Array[Dictionary]) -> bool:
	return sides.size() == 2 and [CapitalEventData.FIGHT, CapitalEventData.PASS].has(side["does"]) \
			and not sides.any(func(s: Dictionary) -> bool: return s["does"] == CapitalEventData.CHECK)


# The first built event that may come and finds a place; for a capital's captain a fight or not, as is its turn, before the others.
func _start_any() -> bool:
	var order: Array = range(_built.size())
	if for_capital():
		var fights: bool = CapitalEventData.wants_fight(director.seed_value, _for_capital, data["capital_pilot"]["fights_per_passer"])
		var fits := func(i: int) -> bool: return CapitalEventData.is_fight(_built[i]["event"]) == fights
		order = order.filter(fits) + order.filter(func(i: int) -> bool: return not fits.call(i))
	for i: int in order:
		if director.kind_on(_built[i]["event"]["switch"]) and _start(i):
			return true
	if _built_open() == 0:
		_build_next()
	return false


# How many of the built events may come now: one whose switch went off since waits until it is on again.
func _built_open() -> int:
	return _built.filter(func(b: Dictionary) -> bool: return director.kind_on(b["event"]["switch"])).size()


func _start(i: int) -> bool:
	var chosen: Dictionary = _built[i]
	var places: Array[Dictionary] = _places_for(chosen)
	if places.is_empty():
		return false
	_built.remove_at(i)
	event = chosen["event"]
	groups = chosen["groups"]
	_sides = chosen["sides"]
	last_id = event["id"]
	begun += 1
	_for_capital += 1 if for_capital() else 0
	story = CapitalEventStory.new(self, event, _sides, groups)
	_acts = CapitalEventActs.new(services, story, _sides, groups)
	_feud(true)
	var here: int = 0
	for k: int in groups.size():
		if _sides[k]["joins"] != CapitalEventData.NEAR:
			_call_in(k, places[here])
			here += 1
	_turn_to(Phase.PLAYING)
	_quiet_s = 0.0
	var most_s: float = float(event["stay_s"]) + ARRIVE_MOST_S + 5.0 * CHECK_S  # its own clock ends it first
	if CapitalEventData.is_event(event):
		current = director.events.begin(FreeFlightEvent.CAPITAL, String(last_id), most_s,
				func() -> StringName: return story.outcome if story != null else FreeFlightEvent.GONE)
		if not groups[0].hulls().is_empty():
			current.subject = groups[0].hulls()[0].targetable
		story.objective = CapitalEventObjective.of(services, event, groups, story)
		if story.objective != null:
			current.objectives.append(story.objective)
	_call(places)
	story.tell(&"start")
	return true


func _call_in(k: int, place: Dictionary) -> void:
	FleetSpawner.attach(services).call_in(groups[k], services.world.to_universe(place["at"]), place["forward"], float(_sides[k]["after_s"]))


# The two sides of a feud are at war while the event is in play.
func _feud(on: bool) -> void:
	if not bool(event.get("feud", false)) or groups.size() < 2 or on == (_relation_was >= 0):
		return
	var a: StringName = groups[0].faction
	var b: StringName = groups[1].faction
	if on:
		_relation_was = Factions.relation(a, b)
	Factions.table().set_relation(a, b, Factions.Relation.HOSTILE if on else _relation_was as Factions.Relation)
	if not on:
		_relation_was = -1


func _exit_tree() -> void:
	_feud(false)
	super()


# --- where ---------------------------------------------------------------------------------------------------------------------


func _places_for(chosen: Dictionary) -> Array[Dictionary]:
	return _places_of(chosen["event"], int(chosen["index"]), (chosen["sides"] as Array[Dictionary]).filter(func(s: Dictionary) -> bool:
		return s["joins"] != CapitalEventData.NEAR), chosen["groups"])


# The places of `sides`, the first of the event's or the one that joins it; [] when nowhere is clear.
func _places_of(wanted: Dictionary, index: int, sides: Array[Dictionary], fleets: Array[FleetGroup]) -> Array[Dictionary]:
	var keep_off: Array[Dictionary] = _keep_off(sides)
	var player_at: Vector3 = services.ship.global_position
	var altitude_m: float = services.flight_reference.frame.altitude_m if services.flight_reference != null else NAN
	if not is_nan(altitude_m) and altitude_m < PLANET_CLEAR_M:
		return []
	var view: Vector3 = -services.ship.global_basis.z
	if sides[0]["does"] == CapitalEventData.DEPART:
		return _places_before_gate(sides, player_at, view, keep_off)
	if fleets.any(func(g: FleetGroup) -> bool: return g.arrive == FleetData.GATE):
		return _places_at_gate(sides, player_at, keep_off)
	for side: Dictionary in sides:
		side["way_m"] = CapitalEventActs.PASS_MPS * float(wanted["stay_s"]) if side["does"] == CapitalEventData.PASS else 0.0
	if sides[0]["does"] == CapitalEventData.LIMP and services.far_props != null and services.far_props.station != null:
		sides[0]["toward"] = services.far_props.station.global_position
	return CapitalEventSpot.find(sides, float(wanted["apart_m"]), player_at, view, func(salt: int) -> float:
		return CapitalEventData.unit(director.seed_value, index, salt), keep_off)


# A fleet through the gate gathers ahead of it; the one that meets it there comes from the side.
func _places_at_gate(sides: Array[Dictionary], player_at: Vector3, keep_off: Array[Dictionary]) -> Array[Dictionary]:
	var gate: Jumpgate = services.gates.gate() if services.gates != null else null
	if gate == null or gate.global_position.distance_to(player_at) > GATE_REACH_M:
		return []
	var out: Transform3D = gate.arrival_transform()
	var ahead: Vector3 = -out.basis.z
	var at: Vector3 = gate.global_transform * BigLane.way_out(BigLane.WARSHIP_M, GATE_OUT_M)
	var side: Vector3 = out.basis.x if out.basis.x.dot(player_at - at) < 0.0 else -out.basis.x
	var places: Array[Dictionary] = []
	for each: Dictionary in sides:
		places.append({"at": at, "forward": ahead} if each["arrive"] == FleetData.GATE
				else {"at": at + (ahead + side).normalized() * CapitalEventData.APART_M.y, "forward": -(ahead + side).normalized()})
	var others: Array[Dictionary] = keep_off.filter(func(each: Dictionary) -> bool: return not each.has("gate"))  # it gathers near it
	return places if CapitalEventSpot.is_clear(places, player_at, others) else ([] as Array[Dictionary])


# A ship that leaves by the gate is already on its lane, out of the player's sight; whoever is after it comes from the side it has room on.
func _places_before_gate(sides: Array[Dictionary], player_at: Vector3, view: Vector3, keep_off: Array[Dictionary]) -> Array[Dictionary]:
	var gate: Jumpgate = services.gates.gate() if services.gates != null else null
	if gate == null or gate.global_position.distance_to(player_at) > GATE_REACH_M:
		return []
	var at: Vector3 = gate.global_transform * BigLane.way_out(BigLane.WARSHIP_M, DEPART_M)
	if (at - player_at).normalized().dot(view) > CapitalEventSpot.UNSEEN_COS:
		return []
	var ahead: Vector3 = (gate.arrival_transform().basis.z).normalized()
	var side: Vector3 = gate.arrival_transform().basis.x.normalized()
	if side.dot(player_at - at) > 0.0:
		side = -side
	var places: Array[Dictionary] = [{"at": at, "forward": ahead}]
	if sides.size() > 1:
		places.append({"at": at + ahead * 0.4 * DEPART_M + side * BESIDE_M, "forward": -side})
	var others: Array[Dictionary] = keep_off.filter(func(each: Dictionary) -> bool: return not each.has("gate"))
	return places if CapitalEventSpot.is_clear(places, player_at, others) else ([] as Array[Dictionary])


# What the sides stay clear of: the station (its enemies far more), the gate, the small ships' lanes between them and every warship there, wrecks too.
func _keep_off(sides: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var station: Station = services.far_props.station if services.far_props != null else null
	if station != null:
		for k: int in sides.size():
			# Nor do strangers fight each other near it.
			var foe: bool = Factions.is_hostile(Factions.EARTH_ALLIANCE, sides[k]["faction"]) or sides.size() == 2 \
					and sides[k]["does"] == CapitalEventData.FIGHT and Factions.relation(Factions.EARTH_ALLIANCE, sides[k]["faction"]) != Factions.Relation.FRIENDLY
			var clear_m: float = LIMP_CLEAR_M if sides[k]["does"] == CapitalEventData.LIMP else STATION_CLEAR_M + station.half_extent.length()
			out.append({"at": station.global_position, "m": HOSTILE_CLEAR_M if foe else clear_m, "side": k})
	var gate: Jumpgate = services.gates.gate() if services.gates != null else null
	if gate != null:
		out.append({"at": gate.global_position, "m": GATE_CLEAR_M, "gate": true})
		if station != null:
			out.append({"at": gate.global_position, "to": station.global_position, "m": LANES_CLEAR_M, "gate": true})
	for ship: CapitalShip in CapitalFlight.attach(services.world).ships():
		if FleetGroup.is_in_the_way(ship):
			out.append({"at": TierDirector.flying_position(ship), "m": SHIP_CLEAR_M})
	return out


# --- in play --------------------------------------------------------------------------------------------------------------------


func _turn_to(next: Phase) -> void:
	phase = next
	_phase_s = 0.0


func _step_play() -> void:
	_phase_s += CHECK_S
	var was_near: bool = story.near
	story.step()
	if story.near and not was_near:
		_near()
	_acts.step()
	var how: StringName = story.ending()
	if not how.is_empty():
		_decided(how)  # with one side lost it is over, though the other may be on its way still
	if not _due().all(func(g: FleetGroup) -> bool: return g.state == FleetGroup.State.HERE):
		if _phase_s >= float(event["stay_s"]) + ARRIVE_MOST_S:
			_end()
		return
	if how.is_empty() and (_phase_s >= float(event["stay_s"]) or _acts.cleared and _quiet_s >= PART_S):
		_decided(CapitalEventStory.OVER if story.near or event["near_m"] >= CapitalEventSpot.FAR_M else CapitalEventStory.IGNORED)
	_quiet_s = _quiet_s + CHECK_S if (not story.outcome.is_empty() or _acts.cleared) and not _hunts_on() else 0.0
	if (_phase_s >= float(event["stay_s"]) or _quiet_s >= (PART_S if _acts.cleared else QUIET_S)) and _acts.ready_to_leave():
		for group: FleetGroup in _due():
			FleetSpawner.attach(services).leave(group)
		_turn_to(Phase.LEAVING)
	elif _all_far():
		_end()


# It has ended `how` (the first time that is known counts); what is left of it may be about for a while yet.
func _decided(how: StringName) -> void:
	if for_capital() and not _next_set:
		_next_set = true
		due_in_s = _wait_s()
	story.end(how)
	director.events.end(current, story.outcome)


# Whether a ship of a people that hunts still has a craft close by to go for: it leaves after that.
func _hunts_on() -> bool:
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	for group: FleetGroup in _due():
		for ship: CapitalShip in group.live_capitals():
			if brains == null or CapitalData.hunts_m(ship.type_id, ship.faction) <= 0.0:
				continue
			var target: int = int(brains.brain_state(ship).get("target", 0))
			var other: CapitalShip = CapitalShip.of_body(target)
			if target != 0 and (other == null or not other.is_hulk()):
				return true
	return false


# The fleets of the event that were called in: one that joins when the player is near may never be.
func _due() -> Array[FleetGroup]:
	return groups.filter(func(g: FleetGroup) -> bool: return not g.is_parked())


# The player is near the first side: whoever posed is found out, and whoever waited for this comes, if there is room.
func _near() -> void:
	for k: int in groups.size():
		if _sides[k]["poses_as"] != &"":
			_acts.unmask(k)
			FleetSpawner.attach(services).leave(groups[k])
		if _sides[k]["joins"] != CapitalEventData.NEAR:
			continue
		var places: Array[Dictionary] = _places_of(event, begun, [_sides[k]], [groups[k]])
		if not places.is_empty():
			_call_in(k, places[0])
			_phase_s = 0.0  # the event is only beginning
			if current != null:
				current.most_s += current.age_s()


func _step_leaving() -> void:
	_phase_s += CHECK_S
	story.step()
	_acts.wait_to_leave()
	var transits: VortexTransits = VortexTransits.of(services.world)
	if _due().all(func(g: FleetGroup) -> bool: return FleetRelease.is_gone(g, transits)) or _all_far() \
			or _phase_s > LEAVING_S and _nearest_m() > FAR_M or _phase_s > LEAVING_MOST_S:
		_end()


# Everything of the event is freed but its wrecks, and the wait for the next begins.
func _end() -> void:
	var spawner: FleetSpawner = FleetSpawner.attach(services)
	director.events.end(current, story.outcome if not story.outcome.is_empty() else FreeFlightEvent.GONE)
	_feud(false)
	for group: FleetGroup in groups:
		_hulks.append_array(FleetRelease.hulks(group))
		FleetRelease.take_back(spawner, group)
	groups = []
	_sides = []
	story = null
	current = null
	_acts = null
	event = {}
	if not _next_set:
		due_in_s = _wait_s()
	_next_set = false
	_turn_to(Phase.WAITING)
	prepare()


func _wait_s() -> float:
	return CapitalEventData.wait_s(data["capital_pilot"], director.seed_value, _for_capital) if for_capital() \
			else CapitalEventData.wait_s(data, director.seed_value, begun)


## Ends the event in play at once (the console's `clear`). Whether there was one.
func clear() -> bool:
	if phase == Phase.WAITING:
		return false
	director.events.end(current, FreeFlightEvent.CLEARED)
	_end()
	return true


func _all_far() -> bool:
	return _nearest_m() > EncounterDirector.RELEASE_M


# How near the event's nearest ship is to the player, m; INF with none in play.
func _nearest_m() -> float:
	var out: float = INF
	for group: FleetGroup in _due():
		if group.state != FleetGroup.State.HERE:
			return 0.0
		for ship: CapitalShip in group.live_capitals():
			out = minf(out, TierDirector.flying_position(ship).distance_to(services.ship.global_position))
		for c: Combatant in group.live_craft():
			out = minf(out, TierDirector.flying_position(c.ship).distance_to(services.ship.global_position))
	return out


func _drop_hulks() -> void:
	FleetRelease.drop_far_hulks(_hulks, services)
	while _hulks.size() > MAX_HULKS and _hulks[0].global_position.distance_to(services.ship.global_position) > CapitalEventSpot.PLAYER_CLEAR_M:
		FleetRelease.free_ship(_hulks.pop_front())


# Control tells everyone what the station sees.
func _call(places: Array[Dictionary]) -> void:
	var text: String = event["call"]
	if text.is_empty():
		return
	var middle := Vector3.ZERO
	for place: Dictionary in places:
		middle += (place["at"] as Vector3) / float(places.size())
	text = text.format({"km": roundi(middle.distance_to(services.ship.global_position) / 1000.0)})
	if story.objective != null and event["objective"]["on"] == &"start":
		story.objective.asked_by = text
	_say(&"capital_encounter", SPEAKER, text)
