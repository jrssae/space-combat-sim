class_name JumpDrive
extends RefCounted
## A jump-capable ship's drive. Opening a point takes `JumpPassageRules.OPEN_COST` of its charge at once, and holding the point drains the
## rest evenly until the drive can hold it no longer. It recharges only once the point has closed, from what is left, and opens another
## point only when it is full again. A jumpgate needs no drive. Pure: sim seconds in.

## How long it takes to charge from empty to full, s.
var recharge_s: float = 0.0

var _level: float = 1.0  # its charge at `_since_s`
var _since_s: float = -INF
var _drains_s: float = 0.0  # while it holds a point: over how long its charge runs out, s; 0 while it holds none


func _init(p_recharge_s: float = 0.0) -> void:
	recharge_s = maxf(p_recharge_s, 0.0)


## It opened a point at `now_s` that it can hold until `hold_s` later. With 0 it is spent at once and starts to recharge.
func fire(now_s: float, hold_s: float = 0.0) -> void:
	_level = maxf(level(now_s) - JumpPassageRules.OPEN_COST, 0.0) if hold_s > 0.0 else 0.0
	_drains_s = maxf(hold_s, 0.0)
	_since_s = now_s


## Its point has closed at `now_s`: it recharges from what is left.
func close(now_s: float) -> void:
	if _drains_s <= 0.0:
		return
	_level = level(now_s)
	_drains_s = 0.0
	_since_s = now_s


## Whether it holds a point now.
func is_holding() -> bool:
	return _drains_s > 0.0


## Full now (a ship fresh from its pool, the console).
func charge() -> void:
	_level = 1.0
	_drains_s = 0.0
	_since_s = -INF


## It needs `for_s` more at `now_s` until it is full (a ship that comes in with its drive spent).
func spend(now_s: float, for_s: float) -> void:
	_level = 1.0 - clampf(for_s / maxf(recharge_s, 1e-3), 0.0, 1.0)
	_drains_s = 0.0
	_since_s = now_s


## Seconds of recharge until it can open a point again (0: now); while it holds one, as if that closed now.
func left_s(now_s: float) -> float:
	return (1.0 - level(now_s)) * recharge_s


func is_ready(now_s: float) -> bool:
	return recharge_s <= 0.0 or not is_holding() and level(now_s) >= 1.0 - 1e-9


## Its charge, 0 to 1.
func level(now_s: float) -> float:
	if is_holding():
		return _level * clampf(1.0 - (now_s - _since_s) / _drains_s, 0.0, 1.0)
	return 1.0 if recharge_s <= 0.0 or _level >= 1.0 else clampf(_level + (now_s - _since_s) / recharge_s, 0.0, 1.0)
