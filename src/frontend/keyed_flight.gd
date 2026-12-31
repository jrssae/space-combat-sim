class_name KeyedFlight
extends RefCounted
## A camera's flight through a few key poses joined by a cubic: the views behind the main menu that fly along the station are made
## of one each. Pure, so a flight is tested without a scene.

## Each key: time (s), place (m), the way the camera looks and the way that is up in the picture (neither needs to be of unit
## length). The first is at 0 s.
var keys: Array[Array] = []
## The whole view is turned this far to the left, degrees, so what the camera looks at stands right of the menu's column.
var aside_deg: float = 0.0
## The camera sets off from rest; else it is already moving when the picture comes up. It is always still moving when it goes.
var from_rest: bool = true


func _init(p_keys: Array[Array], p_aside_deg: float, p_from_rest: bool) -> void:
	keys = p_keys
	aside_deg = p_aside_deg
	from_rest = p_from_rest


## How long the flight lasts, s.
func period() -> float:
	return keys[-1][0]


## The camera's pose `time_s` into the view (its end after that), in the frame of the keys.
func pose(time_s: float) -> Transform3D:
	var t: float = clampf(time_s, 0.0, period())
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
	if from_rest and i == 0:
		return Vector3.ZERO
	return ((keys[b][column] as Vector3) - (keys[a][column] as Vector3)) / (float(keys[b][0]) - float(keys[a][0]))
