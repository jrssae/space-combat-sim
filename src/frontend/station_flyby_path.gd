class_name StationFlybyPath
extends RefCounted
## The camera's flight along Babylon 5 for the main menu, after the fourth season's title sequence: it draws back from the
## reactor's aft face, swings out and climbs over the spine looking down, passes between the solar fins, rolls down the drum's
## port flank, sinks under the forward sphere looking up, and comes round the bow to run in on the docking bay. Then it cuts back
## to the reactor, half a turn away.
##
## A few key poses joined by a cubic, at rest at both ends. The frame is the station's: x to starboard, y up, z aft. Pure, so
## the path is tested without a scene.

## Time (s), place (m), the way it looks and the way that is up in the picture (neither needs to be of unit length).
const KEYS: Array[Array] = [
	[0.0, Vector3(0, 0, 11000), Vector3(0, 0, -1), Vector3(0, 1, 0)],
	[11.0, Vector3(60, 20, 12100), Vector3(-0.06, 0, -1), Vector3(0, 1, 0)],
	[20.0, Vector3(1400, 400, 9700), Vector3(-0.62, -0.2, -0.76), Vector3(-0.2, 0.97, -0.1)],
	[28.0, Vector3(1450, 1000, 7300), Vector3(-0.8, -0.48, -0.36), Vector3(-0.5, 0.86, -0.1)],
	[37.0, Vector3(1000, 1800, 4700), Vector3(-0.58, -0.8, 0.15), Vector3(-0.72, 0.58, 0.38)],
	[46.0, Vector3(300, 2500, 1900), Vector3(-0.08, -0.99, 0.12), Vector3(-0.4, 0.12, 0.9)],
	[55.0, Vector3(-650, 2450, -500), Vector3(0.16, -0.94, 0.3), Vector3(-0.02, 0.32, 0.95)],
	[64.0, Vector3(-2000, 1150, -2300), Vector3(0.78, -0.46, 0.42), Vector3(-0.34, 0.28, 0.9)],
	[74.0, Vector3(-2300, -100, -4500), Vector3(0.98, 0.1, 0.14), Vector3(-0.18, 0.35, 0.92)],
	[84.0, Vector3(-1850, -850, -7100), Vector3(0.88, 0.47, 0.07), Vector3(-0.45, 0.89, 0.05)],
	[96.0, Vector3(-800, -1200, -9900), Vector3(0.42, 0.72, 0.52), Vector3(-0.55, 0.66, -0.45)],
	[107.0, Vector3(-60, -250, -12000), Vector3(0.02, 0.1, 1), Vector3(-0.03, 1, -0.1)],
	[122.0, Vector3(0, 0, -9650), Vector3(0, 0, 1), Vector3(0, 1, 0)],
]

## The camera's upright picture angle, as a lens of the show's.
const FOV_DEG: float = 55.0
## The whole view is turned this far to the left, so what the camera looks at stands right of the menu's column.
const ASIDE_DEG: float = 8.0


## How long the flight lasts, s; the next one starts with a cut.
static func period() -> float:
	return KEYS[-1][0]


## Which flight `time_s` is in, counted from 0: it goes up at each cut.
static func flight(time_s: float) -> int:
	return floori(time_s / period())


## The camera's pose `time_s` into the view (any time: the flight repeats), in the station's frame.
static func pose(time_s: float) -> Transform3D:
	var t: float = fposmod(time_s, period())
	var i: int = 0
	while i < KEYS.size() - 2 and t >= float(KEYS[i + 1][0]):
		i += 1
	var look: Vector3 = _between(i, t, 2).normalized()
	var up: Vector3 = _between(i, t, 3).normalized()
	return Transform3D(Basis.looking_at(look, up) * Basis(Vector3.UP, deg_to_rad(ASIDE_DEG)), _between(i, t, 1))


# The vector in column `column` between key `i` and the next at `t`: a cubic through the keys, at rest at the first and the last.
static func _between(i: int, t: float, column: int) -> Vector3:
	var span: float = float(KEYS[i + 1][0]) - float(KEYS[i][0])
	var from: Vector3 = KEYS[i][column]
	var to: Vector3 = KEYS[i + 1][column]
	return from.bezier_interpolate(from + _slope(i, column) * span / 3.0, to - _slope(i + 1, column) * span / 3.0, to,
			(t - float(KEYS[i][0])) / span)


static func _slope(i: int, column: int) -> Vector3:
	if i == 0 or i == KEYS.size() - 1:
		return Vector3.ZERO
	return ((KEYS[i + 1][column] as Vector3) - (KEYS[i - 1][column] as Vector3)) / (float(KEYS[i + 1][0]) - float(KEYS[i - 1][0]))


## The part of the station the camera passes, for the console.
static func leg(time_s: float) -> String:
	var z: float = pose(time_s).origin.z
	return "reactor" if z > 6800.0 else "spine" if z > -1000.0 else "flank" if z > -6800.0 else "bow"
