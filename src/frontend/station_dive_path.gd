class_name StationDivePath
extends RefCounted
## The camera's flight along Babylon 5 for the main menu, after the fourth season's title sequence: from high ahead of the bow it
## dives at the station while the picture rolls until the spine runs up it, levels out close over the bow's top, skims aft along the
## spine from one side to the other between the solar fins, banking as it goes, drops over the truss to the ring behind it, and
## leaves past the reactor, still flying. Then it cuts back to the start.
##
## A few key poses (`KeyedFlight`). The frame is the station's: x to starboard, y up, z aft.

## Time (s, before `PACE` stretches it: an even speed along the way), place (m), the way it looks and the way that is up in the
## picture (neither needs to be of unit length).
const KEYS: Array[Array] = [
	[0.0, Vector3(-1700, 4900, -11700), Vector3(0.27, -0.67, 0.7), Vector3(0.75, 0, 0.66)],
	[5.2, Vector3(-1150, 3650, -11050), Vector3(0.2, -0.7, 0.7), Vector3(0.55, 0, 0.83)],
	[11.8, Vector3(-450, 2250, -9950), Vector3(0.1, -0.7, 0.7), Vector3(0.03, 0.3, 1)],
	[18.6, Vector3(200, 1470, -8250), Vector3(-0.08, -0.72, 0.7), Vector3(0.02, 0.6, 0.8)],
	[25.4, Vector3(350, 1650, -6300), Vector3(-0.07, -0.1, 1), Vector3(0, 1, 0.1)],
	[37.2, Vector3(80, 1730, -2900), Vector3(0.02, -0.1, 1), Vector3(0.35, 1, 0.1)],
	[47.5, Vector3(-620, 1700, 0), Vector3(0.08, -0.13, 1), Vector3(0.45, 1, 0.1)],
	[51.6, Vector3(-640, 1560, 1200), Vector3(0.05, -0.16, 1), Vector3(0.5, 1, 0.1)],
	[57.0, Vector3(-420, 1470, 2750), Vector3(0.05, -0.22, 1), Vector3(0.25, 1, 0.1)],
	[63.4, Vector3(150, 1250, 4500), Vector3(0.09, -0.22, 1), Vector3(-0.08, 1, 0.1)],
	[72.4, Vector3(230, 1080, 7100), Vector3(0.03, -0.12, 1), Vector3(-0.12, 1, 0.1)],
	[81.8, Vector3(80, 980, 9800), Vector3(0, -0.06, 1), Vector3(0, 1, 0)],
	[89.0, Vector3(0, 1100, 11900), Vector3(0, 0, 1), Vector3(0, 1, 0)],
]

## The camera's upright picture angle.
const FOV_DEG: float = 55.0
## The flight's mean speed is this many times the third season's (to stay within 1.2 to 1.5). It alone sets the pace: the times
## of `KEYS` are stretched to match.
const PACE: float = 1.35

static var _flight := _paced()


static func _paced() -> KeyedFlight:
	var stretch: float = KeyedFlight.new(KEYS, 0.0, false).mean_speed() / (PACE * StationFlybyPath.mean_speed())
	var keys: Array[Array] = []
	for key: Array in KEYS:
		keys.append([float(key[0]) * stretch, key[1], key[2], key[3]])
	return KeyedFlight.new(keys, 0.0, false)


static func period() -> float:
	return _flight.period()


static func flight(time_s: float) -> int:
	return _flight.flight(time_s)


## The camera's pose `time_s` into the view (any time: the flight repeats), in the station's frame.
static func pose(time_s: float) -> Transform3D:
	return _flight.pose(time_s)


static func mean_speed() -> float:
	return _flight.mean_speed()


## The part of the station the camera passes, for the console.
static func leg(time_s: float) -> String:
	var z: float = pose(time_s).origin.z
	return "dive" if z < -9400.0 else "bow" if z < -6900.0 else "spine" if z < -1100.0 else "fins" if z < 2000.0 \
			else "truss" if z < 6800.0 else "reactor"
