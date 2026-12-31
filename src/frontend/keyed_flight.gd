class_name KeyedFlight
extends RefCounted
## A camera's flight through a few key poses joined by a cubic, over and over with a cut between: the views behind the main menu
## that fly along the station are made of one each. Pure, so a flight is tested without a scene.

## Each key: time (s), place (m), the way the camera looks and the way that is up in the picture (neither needs to be of unit
## length). The first is at 0 s.
var keys: Array[Array] = []
## The whole view is turned this far to the left, degrees, so what the camera looks at stands right of the menu's column.
var aside_deg: float = 0.0
## The camera stands still at the first and the last key; else it is already moving when the picture comes up and still when it goes.
var rests: bool = true


func _init(p_keys: Array[Array], p_aside_deg: float, p_rests: bool) -> void:
	keys = p_keys
	aside_deg = p_aside_deg
	rests = p_rests


## How long the flight lasts, s; the next one starts with a cut.
func period() -> float:
	return keys[-1][0]


## Which flight `time_s` is in, counted from 0: it goes up at each cut.
func flight(time_s: float) -> int:
	return floori(time_s / period())


## The camera's pose `time_s` into the view (any time: the flight repeats), in the frame of the keys.
func pose(time_s: float) -> Transform3D:
	var t: float = fposmod(time_s, period())
	var i: int = 0
	while i < keys.size() - 2 and t >= float(keys[i + 1][0]):
		i += 1
	var look: Vector3 = _between(i, t, 2).normalized()
	var up: Vector3 = _between(i, t, 3).normalized()
	return Transform3D(Basis.looking_at(look, up) * Basis(Vector3.UP, deg_to_rad(aside_deg)), _between(i, t, 1))


## The camera's mean speed over one flight, m/s.
func mean_speed() -> float:
	const STEPS: int = 2000
	var way: float = 0.0
	var before: Vector3 = pose(0.0).origin
	for k: int in range(1, STEPS):
		var now: Vector3 = pose(period() * k / STEPS).origin
		way += now.distance_to(before)
		before = now
	return way / (period() * (STEPS - 1) / STEPS)


# The vector in column `column` between key `i` and the next at `t`: a cubic through the keys.
func _between(i: int, t: float, column: int) -> Vector3:
	var span: float = float(keys[i + 1][0]) - float(keys[i][0])
	var from: Vector3 = keys[i][column]
	var to: Vector3 = keys[i + 1][column]
	return from.bezier_interpolate(from + _slope(i, column) * span / 3.0, to - _slope(i + 1, column) * span / 3.0, to,
			(t - float(keys[i][0])) / span)


func _slope(i: int, column: int) -> Vector3:
	var a: int = maxi(i - 1, 0)
	var b: int = mini(i + 1, keys.size() - 1)
	if rests and b - a < 2:
		return Vector3.ZERO
	return ((keys[b][column] as Vector3) - (keys[a][column] as Vector3)) / (float(keys[b][0]) - float(keys[a][0]))
