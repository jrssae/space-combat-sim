class_name FreeFlightEvent
extends RefCounted
## One event of free flight, as `FreeFlightEvents` keeps it.

## A few smaller ships of raiders, after the player or a civilian; the same after Babylon 5; warships that fight or ask for help.
const RAID: StringName = &"raid"
const STATION_RAID: StringName = &"station_raid"
const CAPITAL: StringName = &"capital"
## A civilian that calls for help while nothing else is in progress; one during an event is a part of that.
const MAYDAY: StringName = &"mayday"

## How one ends: its enemies are beaten or gone; what it was about is safe, or lost; its time is up; its ships are gone from play;
## the console dropped it. A capital encounter's are `CapitalEventStory`'s.
const WON: StringName = &"won"
const SAFE: StringName = &"safe"
const LOST: StringName = &"lost"
const OVER: StringName = &"over"
const GONE: StringName = &"gone"
const CLEARED: StringName = &"cleared"

var kind: StringName = &""
var title: String = ""
## The marker of the ship or station it is about; null for none (and once that is freed).
var subject: Targetable = null:
	get:
		return subject if is_instance_valid(subject) else null
	set(value):
		subject = value
		about = value.display_name if value != null else ""
## Its name, which stays when the ship is gone.
var about: String = ""
## Where a raid comes in, and whether out of the jumpgate; null for the other kinds.
var entry: UniversePos = null
var by_gate: bool = false
## Returns the raiders of a raid still in play, `Array[Combatant]`; unset for the other kinds.
var attackers: Callable = Callable()
## The people that are after the player in it, "" when it is about somebody else.
var hunts: StringName = &""
## The ship a raid ran from (`RaidFear`), "" while it has not, and whether the player flies it.
var ran_from: String = ""
var ran_from_him: bool = false
var since_s: float = 0.0
var most_s: float = 0.0
## Says how it has ended, "" while it goes on. A lambda: a `Callable` of a `RefCounted`'s method does not keep that alive.
var watch: Callable = Callable()
## The player's part in it.
var objectives: Array[EventObjective] = []
var how: StringName = &""
var ended_s: float = 0.0


func _init(p_kind: StringName, p_title: String, p_most_s: float, p_watch: Callable) -> void:
	kind = p_kind
	title = p_title
	most_s = p_most_s
	watch = p_watch
	since_s = SimClock.now()


## The raiders of it still in play.
func raiders() -> Array[Combatant]:
	return attackers.call() if attackers.is_valid() else ([] as Array[Combatant])


## Where they are, World.
func raider_places() -> PackedVector3Array:
	var out := PackedVector3Array()
	for c: Combatant in raiders():
		if is_instance_valid(c.ship):
			out.append(TierDirector.flying_position(c.ship))
	return out


func age_s() -> float:
	return SimClock.now() - since_s


## One line for the console: `raid #3 raid: 4 raider_fighter, at a civilian (LUCKY STAR), 41 s`.
func summary() -> String:
	return "%s %s%s, %s" % [kind, title, " (%s)" % about if not about.is_empty() else "", "%.0f s" % age_s() if how.is_empty() else "%s after %.0f s" % [how, ended_s - since_s]]
