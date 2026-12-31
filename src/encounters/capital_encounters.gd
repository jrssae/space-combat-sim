class_name CapitalEncounters
extends CommsOrders
## Free flight's capital encounters: warships that pass, stand by, hunt the player or fight each other near them, from the data the
## pools file's `capital` names (`CapitalEventData`). A child of the `EncounterDirector`, running while it is on, on a clock of its own.
## One that is due goes before the smaller raids (`leaves_room`).
##
## One at a time, and only while nothing else is in progress in free flight (`FreeFlightEvents`, which it tells when one with something for the
## player to do begins and when it is decided); the wait for the next runs from the end of the last. An event whose free flight switch is
## off does not come; one that finds no clear place (`CapitalEventPlaces`) gives way to another that is built, else it waits.
##
## For a player who flies a capital they are the main thing, by the file's `capital_pilot`: the clock is then that of the next fight and runs
## whenever none is on. Ships that only pass come in between while there is time, and whoever is still about when the fight is due leaves
## beside it (`CapitalLeavers`). A raid leaves room for the next fight too.
##
## Building a warship takes a moment, so the next few events' fleets are built behind the loading screen (`FleetSpawner`, waiting out of
## play), and one more each time an event is over.
##
## What its ships do is `CapitalEventActs`, what is said and how it ends `CapitalEventStory`. A side may wait to come until the player is
## near (`joins`).
##
## An event ends when a side is beaten and it has been quiet, or after its `stay_s`; whoever is left leaves by their own way out. What is
## gone, or `EncounterShips.RELEASE_M` from the player, is freed; the last wrecks stay until the player is far from them.

const DIR: String = "res://data/encounters/"
const PROVIDER: StringName = &"capital_encounters"
const SPEAKER: StringName = &"control"
## Events built ahead.
const BUILT_AHEAD: int = 3
const CHECK_S: float = 1.0
## With no clear place for an event that is due, it looks again this much later, s.
const AGAIN_S: float = 48.0
const AGAIN_CAPITAL_S: float = 15.0
## A captain's next fight leaves this long after whatever was last in progress, s.
const AFTER_EVENT_S: float = 20.0
## A beaten side leaves the field to the other this long before that goes too, s.
const QUIET_S: float = 60.0
## A fleet that has not come by this long after its event's time never will: it is let go wherever the player is, so that nothing holds back
## the events after it, s.
const ARRIVE_MOST_S: float = 180.0
## Wrecks kept, the newest, while the player is near them (`FleetRelease.drop_far_hulks`).
const MAX_HULKS: int = 2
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
var _for_capital: int = 0  # waits for a fight begun while the player flew one
var _next_set: bool = false  # the wait for the next runs already, though ships of an event are about
var _passer_next: bool = false  # ships that only pass come before the next fight
var _places: CapitalEventPlaces = null
var _leavers: CapitalLeavers = null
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
	made._places = CapitalEventPlaces.new(p_director.services, p_director.seed_value)
	made._leavers = CapitalLeavers.new(p_director.services)
	made.due_in_s = CapitalEventData.wait_s(read, p_director.seed_value, 0)
	p_director.add_child(made)
	return made


func _ready() -> void:
	_setup_comms()
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"phase": {"get": func() -> String: return String(Phase.keys()[phase]).to_lower(), "doc": "waiting, playing or leaving"},
		&"event": {"get": func() -> String: return String(event.get("id", "none")), "doc": "The capital encounter in play"},
		&"next_in_s": {"get": func() -> float: return due_in_s if _is_clock_on() else -1.0, "unit": "s",
				"doc": "Encounter time to the next one, for a capital's captain the next fight (-1 while one is in play)"},
		&"built": {"get": func() -> String: return ", ".join(built_ids()), "doc": "The events whose fleets are built, in their order"},
		&"begun": {"get": func() -> int: return begun, "doc": "Capital encounters begun so far"},
		&"story": {"get": func() -> String: return "none" if story == null else "%s%s" % ["near" if story.near else "not near",
				", %s" % story.outcome if not story.outcome.is_empty() else ""], "doc": "Whether the player has been near its first side, and how it ended"},
		&"leaving": {"get": func() -> int: return _leavers.count(), "doc": "Past ones whose ships are still on their way out"},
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
	if _is_clock_on() and director.on:
		due_in_s = maxf(due_in_s - delta, 0.0)
		_pace_capital()
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	_hulks.append_array(_leavers.step(CHECK_S))
	_drop_hulks()
	if director.on:
		_begin_due()
	match phase:
		Phase.PLAYING:
			_step_play()
		Phase.LEAVING:
			_step_leaving()


# The next one, when it is due and nothing else is in progress; or ships that pass, in the time before a fight.
func _begin_due() -> void:
	if phase == Phase.WAITING:
		_restock()
	if is_due() and _is_quiet():
		if phase != Phase.WAITING:
			_set_aside()
		_nowhere = not _start_any()
		if _nowhere:
			due_in_s = AGAIN_CAPITAL_S if for_capital() else AGAIN_S  # nowhere is clear now: it looks again when the player has flown on
		elif _next_set:
			_wait_for_fight()  # the fights are switched off, and ships that pass came in the place of one
	elif phase == Phase.WAITING and _passer_next and for_capital() and due_in_s > _room_s() and _is_quiet():
		_passer_next = false
		_start_passer()


# Nothing else is in progress, but for a call for help that a capital's captain has not answered; for him the last one's end is a moment ago.
func _is_quiet() -> bool:
	if not for_capital():
		return director.is_quiet()
	var past: Array[FreeFlightEvent] = director.events.past
	if not past.is_empty() and SimClock.now() - past[-1].ended_s < AFTER_EVENT_S:
		return false
	return director.events.open.all(func(e: FreeFlightEvent) -> bool: return e == current)


# Whether the wait for the next one runs now.
func _is_clock_on() -> bool:
	return phase == Phase.WAITING or _next_set


## Whether the next one is due: it comes as soon as nothing else is in progress.
func is_due() -> bool:
	return _is_clock_on() and due_in_s <= 0.0


## Whether a raid may begin before the next one: not when that is due, nor soon before it while the player flies a capital.
func leaves_room() -> bool:
	return not is_due() and (not _is_clock_on() or not for_capital() or _nowhere or due_in_s > _room_s())


func _room_s() -> float:
	return float(data["capital_pilot"]["raid_room_s"])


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
		_build_a_fight()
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
	return "nowhere near is clear for %s%s" % [id, " (it comes through the gate: fly within %.0f km of it)" % (CapitalEventPlaces.GATE_REACH_M / 1000.0) if by_gate else ""]


# --- the next events ---------------------------------------------------------------------------------------------------------


# The events whose switch is on.
func _open_events() -> Array[Dictionary]:
	return (data["events"] as Array[Dictionary]).filter(func(e: Dictionary) -> bool: return director.kind_on(e["switch"]))


# Builds one more event when too few are ready: one at a time, for each takes a moment.
func _restock() -> void:
	if _built_open() < mini(BUILT_AHEAD, _open_events().size()):
		_build_next()


# Builds the next drawn event that is not built already; false when all are, or none may come. For a capital's captain one of them passes and
# the others are fights.
func _build_next() -> bool:
	var built: PackedStringArray = built_ids()
	var open: Array[Dictionary] = _open_events().filter(func(e: Dictionary) -> bool: return not built.has(String(e["id"])))
	if open.is_empty():
		return false
	if for_capital():
		open = CapitalEventData.of_kind(open, _built.filter(_is_built_fight).size() < BUILT_AHEAD - 1)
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


# The first built event that may come and finds a place; for a capital's captain a fight, unless their switch is off.
func _start_any() -> bool:
	var fights_alone: bool = _build_a_fight() if for_capital() else false
	for i: int in _built.size():
		if director.kind_on(_built[i]["event"]["switch"]) and (not fights_alone or _is_built_fight(_built[i])) and _start(i):
			return true
	if _built_open() == 0:
		_build_next()
	return false


# Builds a fight when none is ready. Whether there is one: not while their switch is off.
func _build_a_fight() -> bool:
	if not _open_events().any(CapitalEventData.is_fight):
		return false
	if not _built.any(_is_built_fight):
		_build_next()
	return true


# Ships that pass, before the next fight; none this time when none of those built finds a place.
func _start_passer() -> void:
	for i: int in _built.size():
		if director.kind_on(_built[i]["event"]["switch"]) and not CapitalEventData.is_fight(_built[i]["event"]) and _start(i):
			return


# Whether a built event is a fight that may come.
func _is_built_fight(built: Dictionary) -> bool:
	return CapitalEventData.is_fight(built["event"]) and director.kind_on(built["event"]["switch"])


# How many of the built events may come now: one whose switch went off since waits until it is on again.
func _built_open() -> int:
	return _built.filter(func(b: Dictionary) -> bool: return director.kind_on(b["event"]["switch"])).size()


func _start(i: int) -> bool:
	var chosen: Dictionary = _built[i]
	var places: Array[Dictionary] = _places.places_for(chosen)
	if places.is_empty():
		return false
	_built.remove_at(i)
	event = chosen["event"]
	groups = chosen["groups"]
	_sides = chosen["sides"]
	last_id = event["id"]
	begun += 1
	story = CapitalEventStory.new(self, event, _sides, groups)
	_acts = CapitalEventActs.new(services, story, _sides, groups)
	_feud(true)
	var here: int = 0
	for k: int in groups.size():
		if _sides[k]["joins"] != CapitalEventData.NEAR:
			_call_in(k, places[here])
			here += 1
	_turn_to(Phase.PLAYING)
	_next_set = for_capital() and not _is_fighting()
	_quiet_s = 0.0
	var most_s: float = float(event["stay_s"]) + ARRIVE_MOST_S + 5.0 * CHECK_S  # its own clock ends it first
	if CapitalEventData.is_event(event, _sides.size()):
		current = director.events.begin(FreeFlightEvent.CAPITAL, String(last_id), most_s,
				func() -> StringName: return story.outcome if story != null else FreeFlightEvent.GONE)
		if groups.size() == 1 and _is_fighting():
			current.hunts = groups[0].faction
		if not groups[0].hulls().is_empty():
			current.subject = groups[0].hulls()[0].targetable
		story.objective = CapitalEventObjective.of(services, event, groups, story)
		if story.objective != null:
			current.objectives.append(story.objective)
	_call(places)
	story.tell(&"start")
	return true


# Whether the event in play has a fight in it now: a trap is none until the player is in it.
func _is_fighting() -> bool:
	return _sides.any(func(side: Dictionary) -> bool: return side["does"] == CapitalEventData.FIGHT and (side["joins"] != CapitalEventData.NEAR or story.near))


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
		_wait_for_fight()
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


# The fleets of the event that were called in.
func _due() -> Array[FleetGroup]:
	return CapitalLeavers.called_in(groups)


# The player is near the first side: whoever posed is found out, and whoever waited for this comes, if there is room.
func _near() -> void:
	for k: int in groups.size():
		if _sides[k]["poses_as"] != &"":
			_acts.unmask(k)
			FleetSpawner.attach(services).leave(groups[k])
		if _sides[k]["joins"] != CapitalEventData.NEAR:
			continue
		var places: Array[Dictionary] = _places.places_of(event, begun, [_sides[k]], [groups[k]])
		if not places.is_empty():
			_call_in(k, places[0])
			_phase_s = 0.0  # the event is only beginning
			_next_set = false
			if current != null:
				current.hunts = groups[k].faction
				current.most_s += current.age_s()


func _step_leaving() -> void:
	_phase_s += CHECK_S
	story.step()
	_acts.wait_to_leave()
	if CapitalLeavers.is_over(services, groups, _phase_s):
		_end()


# Everything of the event is freed but its wrecks, and the wait for the next begins.
func _end() -> void:
	director.events.end(current, story.outcome if not story.outcome.is_empty() else FreeFlightEvent.GONE)
	_feud(false)
	_hulks.append_array(CapitalLeavers.take_back(services, groups))
	if not _next_set:
		if for_capital():
			_wait_for_fight()
		else:
			due_in_s = _wait_s()
	_forget()
	_restock()


# The next fight is due and ships of the last event are still about: they leave while it goes on.
func _set_aside() -> void:
	story.end(CapitalEventStory.IGNORED)
	director.events.end(current, story.outcome)
	_feud(false)
	_leavers.take(groups, _acts, story)
	_forget()


# No event is in play any more.
func _forget() -> void:
	groups = []
	_sides = []
	story = null
	current = null
	_acts = null
	event = {}
	_next_set = false
	_turn_to(Phase.WAITING)


# A capital's captain waits for his next fight from now on, now and then with ships that pass before it.
func _wait_for_fight() -> void:
	_for_capital += 1
	due_in_s = _wait_s()
	_passer_next = CapitalEventData.passes_before(director.seed_value, _for_capital, data["capital_pilot"]["fights_per_passer"])


func _wait_s() -> float:
	return CapitalEventData.wait_s(data["capital_pilot"], director.seed_value, _for_capital) if for_capital() \
			else CapitalEventData.wait_s(data, director.seed_value, begun)


## Ends the event in play at once (the console's `clear`), and lets go of whoever was still leaving. Whether there was one.
func clear() -> bool:
	_hulks.append_array(_leavers.clear())
	if phase == Phase.WAITING:
		return false
	director.events.end(current, FreeFlightEvent.CLEARED)
	_end()
	return true


func _all_far() -> bool:
	return CapitalLeavers.nearest_m(services, groups) > EncounterShips.RELEASE_M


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
	text = Sentences.fill(text, {"km": FreeFlightCalls.kilometers(middle.distance_to(services.ship.global_position))})
	if story.objective != null and event["objective"]["on"] == &"start":
		story.objective.asked_by = text
	_say(&"capital_encounter", SPEAKER, text)
