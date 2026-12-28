class_name MassDriverRules
extends RefCounted
## The mass driver's numbers and arithmetic (`mass_driver` in `data/capitals/capitals.json`): the run of its lamps, what lies ahead of the
## bow, where a rock lands and where it is on the way there. Pure. Places relative to a planet's middle are three 64-bit numbers.

## How many lamps a drum has, how many of them the run lights at once, and over how much of a lamp's step one comes on or goes out.
const LAMPS: int = 8
const RUN_LAMPS: float = 5.0
const SOFT: float = 0.6
## How long before all lamps burn none goes out any more, how long they take to all come on, to fade after a shot, and to wind down when the
## chase is broken off, s.
const GATHERS_S: float = 0.33
const ALL_ON_S: float = 0.15
const FADE_S: float = 1.0
const WIND_DOWN_S: float = 1.0


static func rule(key: String) -> float:
	return float(CapitalData.table("mass_driver").get(key, 0.0))


## How many turns the run has made `t` seconds after it began.
static func turns_at(t: float) -> float:
	var turns: Array = CapitalData.table("mass_driver").get("lamp_turns_s", [])
	var done: float = 0.0
	for each: Variant in turns:
		if t < float(each):
			return done + maxf(t, 0.0) / float(each)
		t -= float(each)
		done += 1.0
	return done


## How brightly lamp `place` of a drum burns `t` seconds into the chase, 0 to 1: five in a row run round; at the end those that are lit stay
## so (none blinks), and all of them burn.
static func lamp_at(place: int, t: float) -> float:
	var all: float = rule("all_lit_s")
	var level: float = maxf(_in_the_run(place, t), _in_the_run(place, minf(t, all - GATHERS_S)))
	return maxf(level, smoothstep(all - ALL_ON_S, all, t))


static func _in_the_run(place: int, t: float) -> float:
	var head: float = turns_at(t) * LAMPS
	if t <= 0.0 or head < place:  # the run has not come to it yet
		return 0.0
	var behind: float = fposmod(head - place, float(LAMPS))
	return smoothstep(0.0, SOFT, behind) * (1.0 - smoothstep(RUN_LAMPS - SOFT, RUN_LAMPS, behind))


## How bright the flash is `t` seconds after the shot, 0 to 1.
static func flash_at(t: float) -> float:
	if t < 0.0:
		return 0.0
	return smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.2, 0.8, t))


## How far a rock has come `t` seconds after the shot, m, and how long it needs for `way_m`, s.
static func way_at(t: float) -> float:
	return rule("muzzle_mps") * t + 0.5 * rule("accel_mps2") * t * t


static func flight_s(way_m: float) -> float:
	var v: float = rule("muzzle_mps")
	var a: float = rule("accel_mps2")
	return (sqrt(v * v + 2.0 * a * way_m) - v) / a


## Where the line from `from` (relative to a ball's middle, 64-bit) along the unit vector `along` first meets the ball of `radius_m`:
## how far off that is, m, or -1 when it does not.
static func meets(from: PackedFloat64Array, along: Vector3, radius_m: float) -> float:
	var middle: float = -(from[0] * along.x + from[1] * along.y + from[2] * along.z)
	var off2: float = from[0] * from[0] + from[1] * from[1] + from[2] * from[2] - middle * middle
	var inside: float = radius_m * radius_m - off2
	return middle - sqrt(inside) if inside > 0.0 and middle > 0.0 else -1.0


## How far inside a ball's rim the line points, deg: the ball's half width in the sky less the angle to its middle.
static func inside_deg(from: PackedFloat64Array, along: Vector3, radius_m: float) -> float:
	var away: float = sqrt(from[0] * from[0] + from[1] * from[1] + from[2] * from[2])
	if away <= radius_m:
		return -180.0
	var middle := Vector3(-from[0] / away, -from[1] / away, -from[2] / away)
	return rad_to_deg(asin(radius_m / away) - along.angle_to(middle))


## A draw from 0 to 1 for shot number `shot` of the ship called `ship_name` in the session `seed_value`.
static func unit(seed_value: int, ship_name: String, shot: int, what: String) -> float:
	return float(hash([seed_value, "mass driver " + what, ship_name, shot])) / 4294967296.0


## The unit vector `along`, off by up to the table's spread, evenly over the cone.
static func scattered(along: Vector3, seed_value: int, ship_name: String, shot: int) -> Vector3:
	var least: float = cos(deg_to_rad(rule("spread_deg")))
	var c: float = lerpf(1.0, least, unit(seed_value, ship_name, shot, "off"))
	var turn: float = TAU * unit(seed_value, ship_name, shot, "way")
	var side: Vector3 = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
	return (along * c + (side * cos(turn) + along.cross(side) * sin(turn)) * sqrt(maxf(1.0 - c * c, 0.0))).normalized()


## Whether something with `radius_m` at `at` is too near the line from `from` along `along` for a rock to pass.
static func in_the_way(from: Vector3, along: Vector3, at: Vector3, radius_m: float) -> bool:
	var ahead: float = (at - from).dot(along)
	if ahead < -radius_m or ahead > rule("clear_ahead_m") + radius_m:
		return false
	return at.distance_to(from + along * maxf(ahead, 0.0)) < rule("clear_m") + radius_m


## Whether a ship at `at` is in one of the asteroid fields `boxes` (`StaticRows.field_boxes`): inside its box, or as near it as the table says.
static func in_field(at: Vector3, boxes: Array[Dictionary]) -> bool:
	for box: Dictionary in boxes:
		var place: Transform3D = box["place"]
		var half: Vector3 = box["half"]
		var local: Vector3 = place.affine_inverse() * at
		if local.distance_to(local.clamp(-half, half)) <= rule("field_near_m"):
			return true
	return false
