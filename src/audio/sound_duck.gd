class_name SoundDuck
extends RefCounted
## The rest of the world gives way a little while the player's own guns fire or the radio speaks, so that both stay on top of the
## loudest fight: the `World` bus goes down by `BY_DB` at once and comes back slowly.

const BY_DB: float = 4.0
## How long after the player's last shot the world stays down, s.
const HOLD_S: float = 0.25
const DOWN_TAU_S: float = 0.04
const UP_TAU_S: float = 0.35

## The world's level now, dB (0 or less).
var level_db: float = 0.0
var _hold_s: float = 0.0


## The player's own ship fired.
func own_shot() -> void:
	_hold_s = HOLD_S


## Moves on by `delta`; `speaking`: the radio or a warning is heard now.
func step(delta: float, speaking: bool) -> void:
	var goal: float = -BY_DB if speaking or _hold_s > 0.0 else 0.0
	_hold_s = maxf(_hold_s - delta, 0.0)
	level_db = goal + (level_db - goal) * exp(-maxf(delta, 0.0) / (DOWN_TAU_S if goal < level_db else UP_TAU_S))
