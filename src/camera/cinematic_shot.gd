class_name CinematicShot
extends RefCounted
## One camera shot of a mission (architecture §18), read from the scenario's `cinematics: {<shot_id>: {...}}`.
## A shot is one run of keys or several takes cut one after another; its keys, points and limits: `docs/missions/scenario-schema.md`.
## `MAX_TAKE_S` is the rule every take keeps (`test_cinematic_shot_lengths`); a `feature` shot may run to `MAX_FEATURE_S`.
##
## Pure: `pose_at` is handed the actors' poses and the origin's local position by the caller, every frame, and keeps nothing
## between calls, so a shot is rebase-proof by construction: shift every pose and the pose moves by the same shift. The camera
## position runs on a Catmull-Rom curve through the keys (with their times, so uneven spacing does not kink it); the look-at
## point and the field of view ease from key to key (smoothstep), so the aim starts and settles gently. In a `smooth` shot they run
## on the same curve as the position and never rest at a key: for one long move through many keys.

## The keys of a shot, of one take, of a camera key, of a point and of a key's `up`.
const SHOT_KEYS: Array[StringName] = [&"keys", &"takes", &"loop", &"feature", &"smooth"]
const TAKE_KEYS: Array[StringName] = [&"keys"]
const FRAME_KEYS: Array[StringName] = [&"t", &"position", &"look_at", &"fov", &"roll", &"up"]
const POINT_KEYS: Array[StringName] = [&"actor", &"offset", &"origin"]
const UP_KEYS: Array[StringName] = [&"actor", &"direction"]
const DEFAULT_FOV_DEG: float = 70.0
const MIN_FOV_DEG: float = 1.0
const MAX_FOV_DEG: float = 179.0
## No take may last this long or longer, seconds (maintainer, 2026-11-19).
const MAX_TAKE_S: float = 3.0
## No angle may be shorter than this, seconds (maintainer, 2026-11-19).
const MIN_TAKE_S: float = 1.0
## A featured shot's angle may last up to this, seconds.
const MAX_FEATURE_S: float = 5.0


## Where a key puts the camera or its aim: an actor and an offset in its frame, or a universe offset from the scenario origin.
class Point:
	extends RefCounted
	## Empty for an origin point.
	var actor: String = ""
	## Metres in the actor's frame.
	var offset: Vector3 = Vector3.ZERO
	## Metres from the scenario origin (64-bit), for an origin point.
	var universe: PackedFloat64Array = PackedFloat64Array()


class Frame:
	extends RefCounted
	var t: float = 0.0
	var position: Point = null
	var look_at: Point = null
	var fov: float = DEFAULT_FOV_DEG
	var roll: float = 0.0
	## The picture's up: a direction in `up_actor`'s frame; empty actor for the world's up.
	var up_actor: String = ""
	var up_direction: Vector3 = Vector3.UP


## The camera for one instant: a World-local transform (-z looks at the aim point) and the field of view in degrees.
class Pose:
	extends RefCounted
	var transform: Transform3D = Transform3D.IDENTITY
	var fov: float = DEFAULT_FOV_DEG
	## The point it aims at (World-local): what the shot frames, for the new-angle rule (`CutAngle`).
	var look_at: Vector3 = Vector3.ZERO


var id: StringName = &""
var keys: Array[Frame] = []
## The index in `keys` of each take's first key (one take: [0]); key times run on across the takes.
var take_starts: PackedInt32Array = PackedInt32Array([0])
## Seconds from the start to the last key.
var duration_s: float = 0.0
## The takes start again after the last (a shot held until an event); its length is then open-ended.
var loop: bool = false
## An interesting shot allowed to run to `MAX_FEATURE_S` (data: `feature: true`).
var feature: bool = false
## The aim, the roll, and the field of view run on through the keys (data: `smooth: true`).
var smooth: bool = false


## "" when every level of a shot's data (shot, takes, keys, points, up) holds only keys it reads, else the first stray one; the
## values themselves are checked by `from_dict` when the shot is built.
static func key_problem(shot_id: Variant, data: Variant) -> String:
	var where: String = "cinematics.%s" % shot_id
	if not (data is Dictionary):
		return ""
	var stray: String = KeyCheck.problem(data as Dictionary, SHOT_KEYS, where)
	var takes: Variant = (data as Dictionary).get("takes")
	var lists: Array = [[where, (data as Dictionary).get("keys")]]
	if takes is Array:
		lists.clear()
		for k: int in (takes as Array).size():
			var take: Variant = (takes as Array)[k]
			var take_where: String = "%s.takes[%d]" % [where, k]
			if take is Dictionary:
				stray = stray if not stray.is_empty() else KeyCheck.problem(take as Dictionary, TAKE_KEYS, take_where)
				lists.append([take_where, (take as Dictionary).get("keys")])
	for list: Array in lists:
		stray = stray if not stray.is_empty() else _frame_key_problem(list[1], list[0] as String)
	return stray


static func _frame_key_problem(keys: Variant, where: String) -> String:
	if not (keys is Array):
		return ""
	for i: int in (keys as Array).size():
		var frame: Variant = (keys as Array)[i]
		if not (frame is Dictionary):
			continue
		var at: String = "%s.keys[%d]" % [where, i]
		var stray: String = KeyCheck.problem(frame as Dictionary, FRAME_KEYS, at)
		for field: String in ["position", "look_at"]:
			if stray.is_empty() and (frame as Dictionary).get(field) is Dictionary:
				stray = KeyCheck.problem((frame as Dictionary)[field], POINT_KEYS, "%s.%s" % [at, field])
		if stray.is_empty() and (frame as Dictionary).get("up") is Dictionary:
			stray = KeyCheck.problem((frame as Dictionary)["up"], UP_KEYS, "%s.up" % at)
		if not stray.is_empty():
			return stray
	return ""


## Reads a shot from its scenario dictionary: `{ok: true, shot}` or `{ok: false, error}`.
static func from_dict(shot_id: StringName, data: Variant) -> Dictionary:
	var where: String = "cinematics.%s" % shot_id
	if not (data is Dictionary):
		return _failure("%s must be an object with keys" % where)
	var shot := CinematicShot.new()
	shot.id = shot_id
	shot.loop = bool((data as Dictionary).get("loop", false))
	shot.feature = bool((data as Dictionary).get("feature", false))
	shot.smooth = bool((data as Dictionary).get("smooth", false))
	var raw_takes: Variant = (data as Dictionary).get("takes")
	if raw_takes == null:
		var one: Variant = _parse_keys(shot, (data as Dictionary).get("keys"), where, 0.0)
		if one is String:
			return _failure(one as String)
	else:
		if not (raw_takes is Array) or (raw_takes as Array).is_empty():
			return _failure("%s.takes must be a non-empty array of {keys}" % where)
		shot.take_starts = PackedInt32Array()
		var start: float = 0.0
		for k: int in (raw_takes as Array).size():
			var take: Variant = (raw_takes as Array)[k]
			var take_where: String = "%s.takes[%d]" % [where, k]
			shot.take_starts.append(shot.keys.size())
			var made: Variant = _parse_keys(shot, (take as Dictionary).get("keys") if take is Dictionary else null, take_where, start)
			if made is String:
				return _failure(made as String)
			if shot.keys[-1].t <= start:
				return _failure("%s must last longer than 0 s" % take_where)
			start = shot.keys[-1].t
	shot.duration_s = shot.keys[-1].t
	return {"ok": true, "shot": shot}


## How many takes the shot cuts between.
func take_count() -> int:
	return take_starts.size()


## Seconds the take `k` lasts.
func take_length_s(k: int) -> float:
	var first: float = keys[take_starts[k]].t
	var last: float = keys[_take_end(k) - 1].t
	return last - first


## How long one of this shot's angles may last: under `MAX_TAKE_S`, or up to `MAX_FEATURE_S` for a featured shot.
func max_take_s() -> float:
	return MAX_FEATURE_S if feature else MAX_TAKE_S


## Whether every angle keeps the rule: at least `MIN_TAKE_S`, and under `max_take_s` (up to it for a feature shot).
func keeps_length_rule() -> bool:
	for k: int in take_count():
		if take_length_s(k) < MIN_TAKE_S - 1e-6:
			return false
	return longest_take_s() <= MAX_FEATURE_S if feature else longest_take_s() < MAX_TAKE_S


## The longest take, seconds.
func longest_take_s() -> float:
	var out: float = 0.0
	for k: int in take_count():
		out = maxf(out, take_length_s(k))
	return out


# One take's keys, appended to `shot` with their times moved on by `offset`; null or why not.
static func _parse_keys(shot: CinematicShot, raw_keys: Variant, where: String, offset: float) -> Variant:
	if not (raw_keys is Array):
		return "%s.keys must be an array" % where
	if (raw_keys as Array).is_empty():
		return "%s needs at least one key" % where
	var last_t: float = -INF
	for i: int in (raw_keys as Array).size():
		var key_where: String = "%s.keys[%d]" % [where, i]
		var raw: Variant = (raw_keys as Array)[i]
		if not (raw is Dictionary):
			return "%s must be an object" % key_where
		var entry: Dictionary = raw
		var t: Variant = entry.get("t")
		if not _is_number(t) or float(t) < 0.0 or float(t) <= last_t:
			return "%s.t must be a number of seconds, 0 or more and after the key before" % key_where
		var key := Frame.new()
		key.t = float(t) + offset
		last_t = float(t)
		for field: String in ["position", "look_at"]:
			var parsed: Variant = _parse_point(entry.get(field), "%s.%s" % [key_where, field])
			if parsed is String:
				return parsed
			key.set(field, parsed)
		var fov: Variant = entry.get("fov", DEFAULT_FOV_DEG)
		if not _is_number(fov) or float(fov) < MIN_FOV_DEG or float(fov) > MAX_FOV_DEG:
			return "%s.fov must be degrees between %.0f and %.0f" % [key_where, MIN_FOV_DEG, MAX_FOV_DEG]
		key.fov = float(fov)
		var roll: Variant = entry.get("roll", 0.0)
		if not _is_number(roll) or absf(float(roll)) > 180.0:
			return "%s.roll must be degrees between -180 and 180" % key_where
		key.roll = float(roll)
		if entry.has("up"):
			var up: Variant = entry["up"]
			var direction: Variant = _triple((up as Dictionary).get("direction")) if up is Dictionary else null
			if not (up is Dictionary) or not ((up as Dictionary).get("actor") is String) \
					or ((up as Dictionary)["actor"] as String).strip_edges().is_empty() or direction == null \
					or Vector3(direction[0], direction[1], direction[2]).is_zero_approx():
				return "%s.up must be {actor: <name>, direction: [x, y, z]} (not zero)" % key_where
			key.up_actor = ((up as Dictionary)["actor"] as String).strip_edges()
			key.up_direction = Vector3(direction[0], direction[1], direction[2]).normalized()
		shot.keys.append(key)
	return null


## Every actor the shot frames or aims at, once each, in order of first use.
func actors() -> PackedStringArray:
	var out := PackedStringArray()
	for key: Frame in keys:
		for point: Point in [key.position, key.look_at]:
			if not point.actor.is_empty() and not out.has(point.actor):
				out.append(point.actor)
		if not key.up_actor.is_empty() and not out.has(key.up_actor):
			out.append(key.up_actor)
	return out


## The camera at `t` seconds into the shot. `actor_pose(name) -> Transform3D or null` gives an actor's World-local pose (null
## when it is not in play); `origin_to_local(offset: PackedFloat64Array) -> Vector3` gives the World-local position of a point
## that far from the scenario origin. Null when the keys either side of `t` cannot be placed (an actor is gone).
func pose_at(t: float, actor_pose: Callable, origin_to_local: Callable) -> Pose:
	if loop and duration_s > 0.0:
		t = fposmod(t, duration_s)
	var take: int = _take_at(t)
	var i: int = _segment(t, take)
	var a: Frame = keys[i]
	var b: Frame = keys[mini(i + 1, _take_end(take) - 1)]
	var p1: Variant = _place(a.position, actor_pose, origin_to_local)
	var p2: Variant = _place(b.position, actor_pose, origin_to_local)
	var l1: Variant = _place(a.look_at, actor_pose, origin_to_local)
	var l2: Variant = _place(b.look_at, actor_pose, origin_to_local)
	if p1 == null or p2 == null or l1 == null or l2 == null:
		return null
	var span: float = b.t - a.t
	var u: float = clampf((t - a.t) / span, 0.0, 1.0) if span > 0.0 else 0.0
	var position: Vector3 = _curve(i, u, p1 as Vector3, p2 as Vector3, func(k: int) -> Variant: return _place(keys[k].position, actor_pose, origin_to_local), take)
	var eased: float = smoothstep(0.0, 1.0, u)
	var pose := Pose.new()
	var up: Vector3 = _up_of(a, actor_pose).lerp(_up_of(b, actor_pose), eased)
	pose.look_at = (l1 as Vector3).lerp(l2 as Vector3, eased)
	var lens := Vector2(lerpf(a.roll, b.roll, eased), lerpf(a.fov, b.fov, eased))
	if smooth:
		pose.look_at = _curve(i, u, l1 as Vector3, l2 as Vector3, func(k: int) -> Variant: return _place(keys[k].look_at, actor_pose, origin_to_local), take)
		var run: Vector3 = _curve(i, u, _lens(i), _lens(mini(i + 1, _take_end(take) - 1)), _lens, take)
		lens = Vector2(run.x, run.y)
	pose.transform = _looking(position, pose.look_at, up if not up.is_zero_approx() else _up_of(a, actor_pose))
	if lens.x != 0.0:
		# The camera turns the other way about its view axis, so the picture turns clockwise.
		pose.transform.basis = pose.transform.basis * Basis(Vector3.BACK, deg_to_rad(lens.x))
	pose.fov = lens.y
	return pose


## Which of the shot's takes is on screen `t` seconds in (a looping shot's time wraps).
func take_index(t: float) -> int:
	return _take_at(fposmod(t, duration_s) if loop and duration_s > 0.0 else t)


## Counts the angles shown up to `t`, a looping shot's further rounds included, so every cut inside a shot changes it: from take
## to take, and from the last key back to the first.
func angle_index(t: float) -> int:
	var rounds: int = floori(t / duration_s) if loop and duration_s > 0.0 else 0
	return rounds * take_count() + take_index(t)


# The take holding `t`: the last whose first key is at or before it.
func _take_at(t: float) -> int:
	var take: int = 0
	for k: int in range(1, take_starts.size()):
		if t >= keys[take_starts[k]].t:
			take = k
	return take


# One past the last key of take `k`.
func _take_end(k: int) -> int:
	return take_starts[k + 1] if k + 1 < take_starts.size() else keys.size()


# The key that starts the segment of take `take` holding `t` (its last key once past its end).
func _segment(t: float, take: int = 0) -> int:
	var first: int = take_starts[take]
	var end: int = _take_end(take)
	for i: int in range(first, end - 1):
		if t < keys[i + 1].t:
			return i
	return maxi(end - 2, first)


# Catmull-Rom through the segment's two keys, shaped by the keys either side. At the ends, or where a neighbour cannot be placed,
# the missing neighbour mirrors the segment so the curve still runs smoothly. `placed(key) -> Vector3 or null` gives what runs on it.
func _curve(i: int, u: float, p1: Vector3, p2: Vector3, placed: Callable, take: int = 0) -> Vector3:
	var first: int = take_starts[take]
	var end: int = _take_end(take)
	if end - first == 1:
		return p1
	var t1: float = keys[i].t
	var t2: float = keys[i + 1].t
	var p0: Variant = placed.call(i - 1) if i > first else null
	var t0: float = keys[i - 1].t if p0 != null else t1 - (t2 - t1)
	if p0 == null:
		p0 = p1 * 2.0 - p2
	var p3: Variant = placed.call(i + 2) if i + 2 < end else null
	var t3: float = keys[i + 2].t if p3 != null else t2 + (t2 - t1)
	if p3 == null:
		p3 = p2 * 2.0 - p1
	return p1.cubic_interpolate_in_time(p2, p0 as Vector3, p3 as Vector3, u, t2 - t1, t0 - t1, t3 - t1)


# Key `k`'s roll and field of view.
func _lens(k: int) -> Vector3:
	return Vector3(keys[k].roll, keys[k].fov, 0.0)


# A key's up in the World: its actor's direction, or the world's up (also when the actor is gone).
static func _up_of(key: Frame, actor_pose: Callable) -> Vector3:
	if key.up_actor.is_empty():
		return Vector3.UP
	var pose: Variant = actor_pose.call(key.up_actor)
	if pose == null:
		return Vector3.UP
	return ((pose as Transform3D).basis * key.up_direction).normalized()


# A camera at `from` aiming at `at`, kept level with `up` unless it looks straight along it.
static func _looking(from: Vector3, at: Vector3, up: Vector3 = Vector3.UP) -> Transform3D:
	var direction: Vector3 = at - from
	if direction.length_squared() < 1e-8:
		return Transform3D(Basis.IDENTITY, from)
	var level: Vector3 = up.normalized()
	if absf(direction.normalized().dot(level)) >= 0.999:
		level = Vector3.BACK if absf(direction.normalized().dot(Vector3.BACK)) < 0.999 else Vector3.RIGHT
	return Transform3D(Basis.looking_at(direction, level), from)


static func _place(point: Point, actor_pose: Callable, origin_to_local: Callable) -> Variant:
	if point.actor.is_empty():
		return origin_to_local.call(point.universe) as Vector3
	var pose: Variant = actor_pose.call(point.actor)
	if pose == null:
		return null
	return (pose as Transform3D) * point.offset


# A point, or why it is not one.
static func _parse_point(raw: Variant, where: String) -> Variant:
	if not (raw is Dictionary):
		return "%s must be an object with an actor or origin" % where
	var d: Dictionary = raw
	if d.has("actor") == d.has("origin"):
		return "%s needs either an actor or origin, not both" % where
	var point := Point.new()
	if d.has("origin"):
		if d.has("offset"):
			return "%s: offset goes with an actor; an origin point is its own offset" % where
		var universe: Variant = _triple(d["origin"])
		if universe == null:
			return "%s.origin must be [x, y, z] metres" % where
		point.universe = universe
		return point
	if not (d["actor"] is String) or (d["actor"] as String).strip_edges().is_empty():
		return "%s.actor must be an actor's name" % where
	point.actor = (d["actor"] as String).strip_edges()
	if d.has("offset"):
		var offset: Variant = _triple(d["offset"])
		if offset == null:
			return "%s.offset must be [x, y, z] metres" % where
		var o: PackedFloat64Array = offset
		point.offset = Vector3(o[0], o[1], o[2])
	return point


static func _triple(raw: Variant) -> Variant:
	if not (raw is Array) or (raw as Array).size() != 3:
		return null
	var out := PackedFloat64Array()
	for v: Variant in raw as Array:
		if not _is_number(v):
			return null
		out.append(float(v))
	return out


static func _is_number(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


static func _failure(error: String) -> Dictionary:
	return {"ok": false, "error": error}
