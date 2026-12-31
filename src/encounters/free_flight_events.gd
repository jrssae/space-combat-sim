class_name FreeFlightEvents
extends Node
## Free flight's one event at a time: the event in progress, its kind, its subject, since when, and how the last ones ended. The
## smaller encounters (`EncounterDirector`), the capital encounters (`CapitalEncounters`) and the raids on the station (`StationRaids`)
## ask it before they start one (`is_free`) and tell it when they have (`begin`). Babylon 5's ordinary traffic is no event.
##
## Every event is sure to end: once a second its `watch` is asked how it has ended (`FreeFlightEvent`'s words, "" while it goes on), and
## after its `most_s` it is over whatever the watch says. The pause before the next one begins there (`ended`).
##
## Only the console can begin one during another; then both are open, and nothing else comes until both are over.
##
## The `EncounterDirector`'s child, so it exists in free flight alone. Console: provider `free_events`.

const NODE_NAME: String = "FreeFlightEvents"
const PROVIDER: StringName = &"free_events"
const CHECK_S: float = 1.0
## Ended events kept, the newest last.
const KEPT: int = 8

signal began(event: FreeFlightEvent)
signal ended(event: FreeFlightEvent)
## A raid in progress gets more raiders, `how` as `RaidWaves` names it.
signal grew(event: FreeFlightEvent, how: StringName)

## The events in progress: one, but for what the console forced.
var open: Array[FreeFlightEvent] = []
var past: Array[FreeFlightEvent] = []
var begun: int = 0

var _check_in_s: float = 0.0


## The owner in the scene of `services`, or null: no free flight with encounters, so no events to keep apart.
static func of(services: GameServices) -> FreeFlightEvents:
	var director: EncounterDirector = services.encounter_director if services != null else null
	return director.events if is_instance_valid(director) and is_instance_valid(director.events) else null


## Whether Babylon 5 is under attack in the scene of `services`: raiders after somebody else near it are no attack on it. Where free flight
## keeps no events nobody can tell, so it may be.
static func station_attacked(services: GameServices) -> bool:
	var events: FreeFlightEvents = of(services)
	return events == null or events.open.any(func(e: FreeFlightEvent) -> bool: return e.kind == FreeFlightEvent.STATION_RAID)


## The peoples that are after the player in the scene of `services` now.
static func hunters(services: GameServices) -> Array[StringName]:
	var out: Array[StringName] = []
	var events: FreeFlightEvents = of(services)
	for event: FreeFlightEvent in events.open if events != null else ([] as Array[FreeFlightEvent]):
		if not event.hunts.is_empty():
			out.append(event.hunts)
	return out


## What the console adds when it forces an event during another; "" when none is in progress.
static func note(services: GameServices) -> String:
	var events: FreeFlightEvents = of(services)
	return " (forced: %s is still in progress)" % events.now().summary() if events != null and not events.is_free() else ""


func _init() -> void:
	name = NODE_NAME


func _ready() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"now": {"get": func() -> String: return now().summary() if now() != null else "none", "doc": "The event in progress"},
		&"open": {"get": func() -> int: return open.size(), "doc": "Events in progress: more than one only when the console forced one"},
		&"since_s": {"get": func() -> float: return now().age_s() if now() != null else -1.0, "unit": "s",
				"doc": "How long it has lasted (-1 with none)"},
		&"most_s": {"get": func() -> float: return now().most_s if now() != null else -1.0, "unit": "s", "doc": "How long it may last"},
		&"last": {"get": func() -> String: return past[-1].summary() if not past.is_empty() else "none", "doc": "The last one over, and how it ended"},
		&"objectives": {"get": func() -> String: return _objectives(), "doc": "The player's part in it: what shows as an objective now"},
		&"begun": {"get": func() -> int: return begun, "doc": "Events begun so far"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _objectives() -> String:
	var out := PackedStringArray()
	for event: FreeFlightEvent in open:
		for objective: EventObjective in event.objectives:
			if objective.state == ObjectiveBook.ACTIVE:
				out.append(objective.text())
	return ", ".join(out) if not out.is_empty() else "none"


## Whether no event is in progress.
func is_free() -> bool:
	return open.is_empty()


## The event in progress, the oldest if the console forced more; null for none.
func now() -> FreeFlightEvent:
	return open[0] if not open.is_empty() else null


## An event begins now. `watch` says how it has ended, "" while it goes on.
func begin(kind: StringName, title: String, most_s: float, watch: Callable) -> FreeFlightEvent:
	return begin_event(FreeFlightEvent.new(kind, title, most_s, watch))


## `event` begins now: for one whose subject and raiders are known from the start.
func begin_event(event: FreeFlightEvent) -> FreeFlightEvent:
	open.append(event)
	begun += 1
	began.emit(event)
	return event


## `event` ended, `how` as `FreeFlightEvent` names it.
func end(event: FreeFlightEvent, how: StringName) -> void:
	if not open.has(event):
		return
	open.erase(event)
	event.how = how
	event.ended_s = SimClock.now()
	past.append(event)
	if past.size() > KEPT:
		past.pop_front()
	ended.emit(event)


## Drops every event in progress (the console's `clear`).
func clear() -> void:
	for event: FreeFlightEvent in open.duplicate():
		end(event, FreeFlightEvent.CLEARED)


func _physics_process(delta: float) -> void:
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	check()


## Asks every event in progress whether it is over.
func check() -> void:
	for event: FreeFlightEvent in open.duplicate():
		var how: StringName = event.watch.call() if event.watch.is_valid() else FreeFlightEvent.GONE
		if how.is_empty() and event.age_s() >= event.most_s:
			how = FreeFlightEvent.OVER
		if not how.is_empty():
			end(event, how)
