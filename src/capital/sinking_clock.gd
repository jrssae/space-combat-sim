class_name SinkingClock
extends RefCounted
## How long a ship under fire still has at the rate it is losing it: each thing whose loss ends it (`margins`) runs down on its
## own, and the first to be gone counts. Sampled a couple of times a second, over the last few seconds. Pure but for `margins`.

## The rate is taken over this long, s, once there are this many seconds of it.
const WINDOW_S: float = 10.0
const LEAST_S: float = 1.0

var _at: PackedFloat64Array = PackedFloat64Array()
var _left: Array[PackedFloat32Array] = []
var _window_s: float = WINDOW_S


func _init(window_s: float = WINDOW_S) -> void:
	_window_s = window_s


## What `carrier` has left of all it cannot lose, as shares: a capital's `ShipLife.ways_of_ship`, else its hull.
static func margins(carrier: CapitalBody) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var ship := carrier as CapitalShip
	if ship == null or ship.damage == null:
		out.append(carrier.damageable.hull.fraction())
		return out
	for way: ShipLife.Way in ShipLife.ways_of_ship(ship.damage):
		out.append(way.points() - way.over_at)
	return out


func sample(now: float, left: PackedFloat32Array) -> void:
	if not _at.is_empty() and now <= _at[-1]:
		return
	_at.append(now)
	_left.append(left)
	while _at.size() > 2 and now - _at[1] >= _window_s:
		_at.remove_at(0)
		_left.remove_at(0)


## Seconds until the first of them is gone at the present rate (INF while nothing is being lost, or too little is known).
func left_s() -> float:
	if _at.size() < 2 or _at[-1] - _at[0] < LEAST_S:
		return INF
	var span: float = _at[-1] - _at[0]
	var out: float = INF
	for k: int in mini(_left[0].size(), _left[-1].size()):
		var lost: float = _left[0][k] - _left[-1][k]
		if lost > 0.0:
			out = minf(out, maxf(_left[-1][k], 0.0) * span / lost)
	return out
