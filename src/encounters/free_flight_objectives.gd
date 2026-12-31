class_name FreeFlightObjectives
extends CommsOrders
## Free flight's events as objectives, in the target menu, the HUD's list and the pause menu as a mission's are (`ObjectiveSource`): a
## civilian that calls for help, a raid on Babylon 5, and the capital encounters whose data has an `objective` (`CapitalEventObjective`).
##
## One appears when the radio says the call that asks for it, and lasts as long as its event (`FreeFlightEvents`) or until it is settled;
## then it is done or failed, and the HUD's status line says so for a while. None is for a side that is hostile to the player, or to a
## friend of his. The words are in `data/encounters/objectives.json`.
##
## Looked at once a second, the open ones alone. `FreeFlightEvents`' child.

const PATH: String = "res://data/encounters/objectives.json"
const CHECK_S: float = 1.0
const SPEAKER: StringName = &"control"
## The most at once: an event's own, and the ships that call for help during it.
const MOST: int = 3
const MAYDAY_MOST_S: float = 240.0
## This near a ship that needs help, or one of its attackers, the player is there for it.
const NEAR_M: float = CapitalEventData.NEAR_M

## One has ended as `state` says, `done` or `failed`.
signal settled(objective: EventObjective, state: StringName)

var events: FreeFlightEvents = null
var calls: FreeFlightCalls = null
## What the HUD says of those that ended, one after the other, and until when: `{text, until_s}`.
var notes: Array[Dictionary] = []
var shown: int = 0

var _check_in_s: float = 0.0


static func create(p_services: GameServices, p_events: FreeFlightEvents) -> FreeFlightObjectives:
	var made := FreeFlightObjectives.new()
	made.name = "FreeFlightObjectives"
	made.services = p_services
	made.events = p_events
	made.calls = FreeFlightCalls.create(p_services, p_events)
	RaidDefense.create(p_services, p_events)
	made.lines = _read_data(PATH, "FreeFlightObjectives")
	p_events.add_child(made)
	return made


func _ready() -> void:
	_setup_comms()
	queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: _on_line(line))
	events.began.connect(_on_began)
	events.ended.connect(_on_ended)
	if services.standing != null:
		services.standing.maydays.calls_out.connect(func(marker: Targetable) -> void:
			_on_mayday(marker, &"standing_under_fire", StandingScene.speaker_of(marker)))
	if services.stopped_ships != null:
		services.stopped_ships.calls_out.connect(func(marker: Targetable) -> void:
			_on_mayday(marker, &"ship_stopped", StoppedShips.speaker_of(marker.get_parent())))
	services.director.player_destroyed.connect(_on_player_destroyed)
	services.objectives.fill(snapshot, targets)
	if not services.hud.extra_input.is_valid():
		services.hud.extra_input = fill_hud_input


func _exit_tree() -> void:
	services.objectives.leave(snapshot)
	super()


func _physics_process(delta: float) -> void:
	super(delta)
	_check_in_s -= delta
	if _check_in_s <= 0.0:
		_check_in_s = CHECK_S
		check()


## Those that show, the nearest first, and those of an event still in progress that are done or failed; as `ObjectiveBook.snapshot`.
func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for objective: EventObjective in _all():
		if objective.state != ObjectiveBook.HIDDEN:
			out.append({"id": objective.id, "text": objective.text(), "primary": true, "state": objective.state})
	return out


func targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for objective: EventObjective in _active():
		var marker: Targetable = objective.marker()
		if marker == null:
			continue
		var at: Vector3 = TierDirector.flying_position(marker.get_parent() as Node3D)
		out.append({"text": objective.text(), "label": objective.ship_name, "target_id": objective.target_id, "point": null, "position": at, "event": true,
				"near": Targetable.near_point_of(objective.target_id, services.ship.global_position, at)})
	return out


# What destroyed his ship, on the HUD at once: the lines waiting come after it.
func _on_player_destroyed(info: HitInfo) -> void:
	var shown_s: float = float(calls.lines["killed_by"]["shown_s"])
	for note: Dictionary in notes:
		note["until_s"] = float(note["until_s"]) + shown_s
	notes.push_front({"text": calls.killed_by(info), "until_s": SimClock.now() + shown_s})


## The HUD's line while an end is news.
func fill_hud_input(input: HudInput) -> void:
	while not notes.is_empty() and SimClock.now() >= float(notes[0]["until_s"]):
		notes.pop_front()
	if not notes.is_empty():
		input.status_line = notes[0]["text"]


## Once a second: those the radio has asked for show once their ship is there, and the open ones may be settled.
func check() -> void:
	for event: FreeFlightEvent in events.open:
		for objective: EventObjective in event.objectives:
			if objective.state == ObjectiveBook.HIDDEN and objective.asked:
				_show(objective)
			if objective.state != ObjectiveBook.ACTIVE:
				continue
			objective.joined = objective.joined or _is_there(event, objective)
			var how: StringName = objective.step.call() if objective.step.is_valid() else &""
			var marker: Targetable = objective.marker()
			if how.is_empty() and marker != null and _is_foe(marker):
				how = ObjectiveBook.FAILED  # he has turned on those he was to help
			if not how.is_empty():
				_finish(objective, how)
		event.objectives.sort_custom(func(a: EventObjective, b: EventObjective) -> bool: return _away(a) < _away(b))


# Whether the player takes part in `event`: he is near the ship `objective` is about or one of its enemies, or has hit an enemy since
# it began. Being near Babylon 5 is no help to it.
func _is_there(event: FreeFlightEvent, objective: EventObjective) -> bool:
	if services.standing != null and services.standing.struck_foe_s >= event.since_s:
		return true
	if not services.player_alive:
		return false
	var marker: Targetable = objective.marker()
	if marker != null and not marker.station and _away(objective) <= NEAR_M:
		return true
	var foes: PackedVector3Array = objective.foes.call() if objective.foes.is_valid() else event.raider_places()
	return Array(foes).any(func(at: Vector3) -> bool: return at.distance_to(services.ship.global_position) <= NEAR_M)


func _all() -> Array[EventObjective]:
	var out: Array[EventObjective] = []
	for event: FreeFlightEvent in events.open:
		out.append_array(event.objectives)
	return out


func _active() -> Array[EventObjective]:
	return _all().filter(func(objective: EventObjective) -> bool: return objective.state == ObjectiveBook.ACTIVE)


func _away(objective: EventObjective) -> float:
	var marker: Targetable = objective.marker()
	return TierDirector.flying_position(marker.get_parent() as Node3D).distance_to(services.ship.global_position) if marker != null else INF


# --- how one comes ------------------------------------------------------------------------------------------------------------


# Control calls out a raid; one on Babylon 5 or a civilian ship asks for the player's help.
func _on_began(event: FreeFlightEvent) -> void:
	var said: String = calls.raid_text(event)
	if said.is_empty():
		return
	if event.subject != null:
		var watch: CivilianWatch = CivilianWatch.new(services, event.subject) if not event.subject.station else null
		var find: Callable = (func() -> Targetable: return watch.marker()) if watch != null else (func() -> Targetable: return event.subject)
		var objective := EventObjective.new(str(lines["station_raid" if watch == null else "mayday"]), find, FreeFlightObjectives.kept)
		objective.asked_by = said
		objective.needs_him = true
		event.objectives.append(objective)
	calls.say_raid(said)


# The ship of `marker` has called for help, or will as soon as the radio is free: a part of the event in progress, else one of its own.
func _on_mayday(marker: Targetable, call_id: StringName, speaker: StringName) -> void:
	var going: Array[EventObjective] = _all().filter(func(o: EventObjective) -> bool:
		return o.state == ObjectiveBook.ACTIVE or o.state == ObjectiveBook.HIDDEN)
	if going.size() >= MOST or going.any(func(o: EventObjective) -> bool: return o.marker() == marker):
		return
	var watch := CivilianWatch.new(services, marker)
	var event: FreeFlightEvent = events.now()
	if event == null:
		event = events.begin(FreeFlightEvent.MAYDAY, marker.display_name, MAYDAY_MOST_S, func() -> StringName: return watch.step())
		event.subject = marker
	var objective := EventObjective.new(str(lines["mayday"]), func() -> Targetable: return watch.marker(), func(how: StringName) -> StringName:
		if watch.fate() == FreeFlightEvent.LOST:
			return ObjectiveBook.FAILED
		return &"" if how == FreeFlightEvent.LOST else kept(how))  # what the event was about is lost, not this ship
	objective.step = func() -> StringName:
		var how: StringName = watch.step()
		return &"" if how.is_empty() else kept(how)
	objective.needs_him = true
	objective.call_id = call_id
	objective.speaker = speaker
	objective.marker()
	event.objectives.append(objective)
	if queue.current != null:
		_on_line(queue.current)  # its call may be on already


func _on_line(line: DialogBook.Line) -> void:
	for objective: EventObjective in _all():
		if objective.state == ObjectiveBook.HIDDEN and objective.is_asked_by(line):
			objective.asked = true
			_show(objective)


func _show(objective: EventObjective) -> void:
	var marker: Targetable = objective.marker()
	if marker == null or _is_foe(marker):
		return
	shown += 1
	objective.id = StringName("event_%d" % shown)
	objective.state = ObjectiveBook.ACTIVE


# Whether the side `marker` shows is hostile to the player or to a friend of his.
func _is_foe(marker: Targetable) -> bool:
	var own: StringName = services.player_faction
	var side: StringName = marker.faction_seen_by(own)
	if Factions.is_hostile(own, side):
		return true
	return Factions.table().ids().any(func(friend: StringName) -> bool:
		return Factions.relation(own, friend) == Factions.Relation.FRIENDLY and Factions.is_hostile(friend, side))


# --- how one ends -------------------------------------------------------------------------------------------------------------


## The end of one about a ship or a station that is to come through: failed when it was lost, "" when the console dropped the event
## or its time ran out: neither saved nor lost.
static func kept(how: StringName) -> StringName:
	match how:
		FreeFlightEvent.CLEARED, FreeFlightEvent.OVER:
			return &""
		FreeFlightEvent.LOST:
			return ObjectiveBook.FAILED
	return ObjectiveBook.DONE


func _on_ended(event: FreeFlightEvent) -> void:
	for objective: EventObjective in event.objectives:
		if objective.state == ObjectiveBook.ACTIVE:
			objective.joined = objective.joined or event.ran_from_him or _is_there(event, objective)
			_finish(objective, objective.result.call(event.how), objective.is_told.is_valid() and objective.is_told.call(event.how))


# Its line on the HUD, and a waypoint the pilot had set on it goes. The ship he helped thanks him, unless its end is `told` already.
func _finish(objective: EventObjective, state: StringName, told: bool = false) -> void:
	if state == ObjectiveBook.DONE and objective.needs_him and not objective.joined:
		state = &""  # it came through without him
	objective.state = state if not state.is_empty() else ObjectiveBook.HIDDEN
	if not state.is_empty():
		var from_s: float = maxf(SimClock.now(), float(notes[-1]["until_s"])) if not notes.is_empty() else SimClock.now()
		notes.append({"text": Sentences.fill(str(lines[String(state)]), {"text": objective.text()}), "until_s": from_s + float(lines["ended_s"])})
		settled.emit(objective, state)
		var saved := instance_from_id(objective.target_id) as Targetable if is_instance_id_valid(objective.target_id) else null
		if state == ObjectiveBook.DONE and objective.needs_him and not told and saved != null and not saved.station and services.standing != null:
			services.standing.thank(saved)
	objective.asked = false
	var waypoint: HudWaypoint = services.target_menu.waypoint if services.target_menu != null else null
	if waypoint != null and int(waypoint.pick.get("target_id", 0)) == objective.target_id:
		waypoint.drop_pick()
