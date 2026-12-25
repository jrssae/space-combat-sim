class_name BallPath
extends RefCounted
## The way of a collapser's ball into a jump point, in the point's frame: a bend from where it is fired round to the front of the mouth and in
## beside the ship on the axis, on the side it comes from, then down to the throat. Pure.

## Where in the mouth it goes in, off the axis, as a share of the radius.
const OFF_AXIS: float = 0.55
## The bend's middle point: this far off the axis and at least this far before the mouth, mouth radii.
const BEND_OUT: float = 1.6
const BEND_BEFORE: float = 1.5
## How far down the funnel it sinks, as a share of its depth.
const SINKS: float = 0.9
const PARTS: int = 24

var _from: Vector3
var _bend: Vector3
var _in: Vector3
var _throat: Vector3
var _length_m: float = 0.0


func _init(fit: VortexFit, from: Vector3) -> void:
	var side := Vector2(from.x, from.y)
	side = side.normalized() if side.length() > 0.05 * fit.mouth_radius_m else Vector2.UP * -1.0
	var rim: Vector2 = side * fit.semi_axes()
	_from = from
	_in = Vector3(rim.x * OFF_AXIS, rim.y * OFF_AXIS, 0.0)
	_bend = Vector3(rim.x * BEND_OUT, rim.y * BEND_OUT, minf(-BEND_BEFORE * fit.mouth_radius_m, 0.25 * from.z))
	_throat = Vector3(0.0, 0.0, SINKS * fit.depth_m)
	var last: Vector3 = _from
	for k: int in PARTS:
		var next: Vector3 = at(float(k + 1) / PARTS)
		_length_m += last.distance_to(next)
		last = next


func length_m() -> float:
	return _length_m


## Where it is after `share` (0 to 1) of its flight.
func at(share: float) -> Vector3:
	return _from.lerp(_bend, share).lerp(_bend.lerp(_in, share), share)


## Where it is after `share` of the time from the hit to the collapse.
func sunk(share: float) -> Vector3:
	return _in.lerp(_throat, share * (2.0 - share))
