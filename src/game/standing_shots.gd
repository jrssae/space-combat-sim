class_name StandingShots
extends RefCounted
## The player's shots in flight: whom he had selected when each left, which press of the trigger it came from and which attack it
## belongs to. `PlayerStanding` asks when one lands. A hit it does not know is not his own doing: a turret that fires by itself.

## One shot, or a beam as long as it stands.
class Shot extends RefCounted:
	## The `Targetable` id he had selected, 0 for none.
	var target_id: int = 0
	var press: int = 0
	var bout: int = 0
	var at_s: float = 0.0

## No shot is in flight longer, s.
const KEPT_S: float = 180.0
## A beam that has just gone off still lands what it fired, s.
const BEAM_TAIL_S: float = 0.25
## Ticks a warhead's blast may come after the round struck.
const BLAST_TICKS: int = 3

var press: int = 0

var _down: bool = false
var _shots: Dictionary[int, Shot] = {}
var _beam: Shot = null
var _struck: Shot = null
var _struck_tick: int = -100


## The trigger as it is now: a new press each time it goes down.
func trigger(down: bool) -> void:
	if down and not _down:
		press += 1
	_down = down


## Shot `id` left now at `target_id`, part of attack `bout`.
func left(id: int, target_id: int, bout: int, now_s: float) -> void:
	_shots[id] = _made(target_id, bout, now_s)
	if _shots.size() % 256 == 0:
		for old: int in _shots.keys():
			if now_s - _shots[old].at_s > KEPT_S:
				_shots.erase(old)


## The trigger's beams burn now, on what he has selected.
func beam(target_id: int, bout: int, now_s: float) -> void:
	_beam = _made(target_id, bout, now_s)


## The shot that `cause` and `id` name (`HitInfo.shot`), null when it is none of his.
func landed(cause: StringName, id: int, tick: int, now_s: float) -> Shot:
	match cause:
		HitInfo.CAUSE_BOLT:
			_struck = _shots.get(id)
			_struck_tick = tick
			return _struck
		HitInfo.CAUSE_BLAST:
			if absi(tick - _struck_tick) <= BLAST_TICKS:
				return _struck
			return Shot.new()  # a mine of his: nobody was aimed at
		HitInfo.CAUSE_BEAM:
			return _beam if _beam != null and now_s - _beam.at_s <= BEAM_TAIL_S else null
	return null


func forget() -> void:
	_shots.clear()
	_beam = null
	_struck = null


func _made(target_id: int, bout: int, now_s: float) -> Shot:
	var out := Shot.new()
	out.target_id = target_id
	out.press = press
	out.bout = bout
	out.at_s = now_s
	return out
