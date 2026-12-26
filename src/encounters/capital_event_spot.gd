class_name CapitalEventSpot
extends RefCounted
## Where a capital encounter takes place: near enough to the player to be worth the flight, clear of the station, the gate, the lanes
## between them and every other big hull. Pure.

## How far from the player, m: the first tries keep to the nearer band, the later ones may go further out.
const RANGE_M: Vector2 = Vector2(12000.0, 18000.0)
const FAR_M: float = 26000.0
const TRIES: int = 48
const MAX_ELEVATION_DEG: float = 20.0
## No warship starts nearer to the player than this, m.
const PLAYER_CLEAR_M: float = 9000.0
## A fleet that is simply there from one moment to the next stands off the player's view: at least this far from straight ahead.
const UNSEEN_COS: float = 0.2
## Along each fleet's way the spot must be clear this far astern and ahead, m.
const ASTERN_M: float = 2500.0
const AHEAD_M: float = 5000.0
const STEP_M: float = 2500.0


## The places of `count` sides, `[{at, forward}]` (World), or [] when nowhere is clear. `draw(salt)` gives the event's numbers,
## 0..1. `sides` are the event's (`CapitalEventData`); two of them face each other `apart_m` apart. `keep_off` lists what to stay
## clear of: `{at, m}`, with `side` for one that only that side has to, and `to` for a line from `at` to there. A side's `way_m` is how far it goes, and the
## first one's `toward` the place it makes for, the other coming after it.
static func find(sides: Array[Dictionary], apart_m: float, player_at: Vector3, view: Vector3, draw: Callable,
		keep_off: Array[Dictionary]) -> Array[Dictionary]:
	var unseen: bool = sides.any(func(s: Dictionary) -> bool: return s["arrive"] == FleetData.PLACED)
	for k: int in TRIES:
		var azimuth: float = TAU * fposmod(float(draw.call(CapitalEventData.Salt.AZIMUTH)) + float(k) * 0.381966, 1.0)
		var elevation: float = deg_to_rad(MAX_ELEVATION_DEG) * (2.0 * fposmod(float(draw.call(CapitalEventData.Salt.ELEVATION))
				+ float(k) * 0.618034, 1.0) - 1.0)
		var out := Vector3(cos(elevation) * sin(azimuth), sin(elevation), cos(elevation) * cos(azimuth))
		if unseen and out.dot(view) > UNSEEN_COS:
			continue
		var range_m: float = lerpf(RANGE_M.x, RANGE_M.y, float(draw.call(CapitalEventData.Salt.RANGE)))
		range_m = lerpf(range_m, FAR_M, maxf(float(2 * k - TRIES) / float(TRIES), 0.0))
		var along: Vector3 = out.cross(Vector3.UP).normalized() * (1.0 if float(draw.call(CapitalEventData.Salt.SIDE)) < 0.5 else -1.0)
		var places: Array[Dictionary] = _places(sides, apart_m, player_at + out * range_m, out, along)
		for i: int in places.size():
			places[i]["way_m"] = float(sides[i].get("way_m", 0.0))
		if is_clear(places, player_at, keep_off):
			return places
	return []


## Whether every one of `places`, and the way ahead and astern of it, is clear.
static func is_clear(places: Array[Dictionary], player_at: Vector3, keep_off: Array[Dictionary]) -> bool:
	for i: int in places.size():
		var at: Vector3 = places[i]["at"]
		if at.distance_to(player_at) < PLAYER_CLEAR_M:
			return false
		for each: Dictionary in keep_off:
			if each.has("side") and int(each["side"]) != i:
				continue
			var off: float = -ASTERN_M
			while off <= maxf(AHEAD_M, float(places[i].get("way_m", 0.0))):
				var there: Vector3 = at + (places[i]["forward"] as Vector3) * off
				if there.distance_to(Geometry3D.get_closest_point_to_segment(there, each["at"], each.get("to", each["at"]))) < float(each["m"]):
					return false
				off += STEP_M
	return true


# Two sides stand either end of a line across the player's sight; one alone comes for the player, or steams across.
static func _places(sides: Array[Dictionary], apart_m: float, middle: Vector3, out: Vector3, along: Vector3) -> Array[Dictionary]:
	if sides.size() == 1:
		return [{"at": middle, "forward": -out if sides[0]["does"] == CapitalEventData.FIGHT else along}]
	if sides[0].has("toward"):  # it is on its way there, and the other comes after it
		var way: Vector3 = ((sides[0]["toward"] as Vector3) - middle).normalized()
		return [{"at": middle, "forward": way}, {"at": middle - way * apart_m, "forward": way}]
	return [{"at": middle - along * 0.5 * apart_m, "forward": along}, {"at": middle + along * 0.5 * apart_m, "forward": -along}]
