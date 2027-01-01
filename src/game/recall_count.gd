class_name RecallCount
extends RefCounted
## How many fighters of one wing are home since it was recalled, of how many: one count for a carrier's wing, the warships on a ship's
## racks, and a wing of Babylon 5, and one wording (`text`). Whoever keeps the wing says who docked and how many are still on their way; one
## that is lost or turns back is no longer among those, so the total shrinks and the count still ends.

## The last count stays this long once everybody is home, s.
const SHOWN_S: float = 4.0

## Home since the recall.
var home: int = 0

var _since_s: float = -1.0  # when the last one docked, sim time; the recall itself until then
var _running: bool = false


## The wing is called home. `returning` are still on their way from the recall before: then the count goes on.
func start(returning: int = 0) -> void:
	if not _running or returning == 0:
		home = 0
	_running = true
	_since_s = SimClock.now()


## One of the wing docked.
func came_in() -> void:
	if _running:
		home += 1
		_since_s = SimClock.now()


## The recall is off: the wing has other orders.
func call_off() -> void:
	_running = false


## Home (x) of all that are home or on their way (y), `returning` of them still out; ZERO for no recall to show.
func reading(returning: int) -> Vector2i:
	if not _running or home + returning == 0 or (returning == 0 and SimClock.now() - _since_s > SHOWN_S):
		return Vector2i.ZERO
	return Vector2i(home, home + returning)


## A `reading` in words, "RECALLED 3 OF 11"; "" for none. `joins`: the pieces of a ship, which join it again.
static func text(count: Vector2i, joins: bool = false) -> String:
	return "%s %d OF %d" % ["JOINED" if joins else "RECALLED", count.x, count.y] if count.y > 0 else ""


## The readings of several wings together.
static func sum(counts: Array) -> Vector2i:
	return counts.reduce(func(all: Vector2i, one: Vector2i) -> Vector2i: return all + one, Vector2i.ZERO)
