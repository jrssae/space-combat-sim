class_name SoundCrowd
extends RefCounted
## Many like sounds at once are each played a little softer, so that together they stay about as loud as one of them: a squadron's guns
## are heard as a squadron's, never as noise. How many there are is counted against the loudest of them (a faint far
## one adds little to those near by, and a fight that is far off as a whole stays as soft as the way makes it); the level follows quickly when more join and slowly when they stop, so it is never heard to move.

## How much softer each plays for ten times as many, dB: at 10 their sum stays as it was.
const TENFOLD_DB: float = 10.0
## Never softer than this, dB.
const MOST_DB: float = 14.0
const DOWN_TAU_S: float = 0.03
const UP_TAU_S: float = 0.4

## What each of them plays at now, dB (0 or less).
var level_db: float = 0.0

var _power: float = 0.0
var _loudest: float = 0.0


## The level each of `count` like sounds has.
static func level_for(count: float) -> float:
	return -minf(TENFOLD_DB * log(maxf(count, 1.0)) / log(10.0), MOST_DB)


## One of them is heard now at `share` of its amplitude, before `step`.
func hear(share: float) -> void:
	_power += share * share
	_loudest = maxf(_loudest, share * share)


## Moves on by `delta` with those that `hear` named since the last time.
func step(delta: float) -> void:
	var goal: float = level_for(_power / _loudest if _loudest > 0.0 else 0.0)
	_power = 0.0
	_loudest = 0.0
	level_db = goal + (level_db - goal) * exp(-maxf(delta, 0.0) / (DOWN_TAU_S if goal < level_db else UP_TAU_S))
