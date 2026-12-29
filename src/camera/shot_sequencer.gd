class_name ShotSequencer
extends RefCounted
## Cuts a cinematic whose stages last as long as the action does (M8-T31: docking) into short takes from a `ShotPool`: each take
## held to its longest (under 3 s, a feature under 5 s), then another of the same stage; a new stage cuts at once, or as soon as
## the take on screen has had its second (a feature take its 2.5 s). Takes are seeded per sequence, never the same twice in a row, never the last sequence's
## opening, and only those `usable(stage, id)` passes (the caller's clearance test). A cut never lands on nearly the angle on
## screen (`CutAngle`, maintainer 2026-12-03), across stages too: that rule gives way only when no take of the stage keeps it, and
## before it the clearance test does. `barred` is a rule that never gives way (no camera in the docking bay's void). `stop` ends it
## all in one call (an abort).
## Pure but for `play(shot)`, `stop`'s callable and the pose callables, which the caller supplies.

var pool: ShotPool = null
## The caller's clearance test, `func(stage: StringName, id: String) -> bool`; unset: every take.
var usable: Callable = Callable()
## Takes that must never play now, `func(stage: StringName, id: String) -> bool` (maintainer, 2026-12-03: no camera in the inner
## void); unlike `usable` nothing relaxes it: when every take of the stage is barred, a take of `stand_in` plays instead. Unset: none.
var barred: Callable = Callable()
## The stage whose takes stand in while every take of the stage on screen is barred, so the cinematic never gives the camera back
## unasked; &"" none, and then the take on screen only plays out.
var stand_in: StringName = &""
## This sequence's takes in order: `{stage, id, at_s}` on its clock; and the clock.
var played: Array[Dictionary] = []
var clock_s: float = 0.0
## The last sequence's opening take, and sequences begun (each one's seed).
var last_opening: String = ""
var sequences: int = 0
## A take every sequence opens with instead of a pick (console captures); "" picks.
var pinned: String = ""
## For the new-angle rule, where a take's camera would open: `actor_pose(name) -> Transform3D or null` and `origin_to_local(offset)`
## as `CinematicShot.pose_at` takes them (unset: no rule); `camera_now() -> Transform3D or null`, the camera on screen (a shot's, or
## the free autopilot camera's, Q136; null: the pilot's own camera in free flight, exempt; unset: the take on screen at its time);
## `filmed`, the actor the takes film (`CutAngle.subject_of`).
var actor_pose: Callable = Callable()
var origin_to_local: Callable = Callable()
var camera_now: Callable = Callable()
var filmed: String = "player"

var _rng := RandomNumberGenerator.new()
var _tag: String = ""
var _stage: StringName = &""
var _wanted: StringName = &""  # a stage asked for while the take on screen has not had its second
var _take_at: float = 0.0
var _take_until: float = INF
var _running: bool = false


func _init(p_pool: ShotPool, seed_tag: String = "shots") -> void:
	pool = p_pool
	_tag = seed_tag


## Starts a sequence (`seed_extra` varies it between sessions) in `stage`.
func begin(stage: StringName, play: Callable, seed_extra: int = 0) -> void:
	_rng.seed = hash([_tag, sequences, seed_extra])
	sequences += 1
	if not played.is_empty():
		last_opening = String(played[0]["id"])
	played.clear()
	clock_s = 0.0
	_running = true
	_stage = stage
	_wanted = &""
	_cut(play)


## Moves to `stage`: a cut now, or once the take on screen has had its second. Nothing when it is the stage already.
func to_stage(stage: StringName, play: Callable) -> void:
	if not _running or (stage == _stage and _wanted == &"") or stage == _wanted:
		return
	_wanted = stage
	if clock_s - _take_at >= _least_hold_s():
		_stage = stage
		_wanted = &""
		_cut(play)


## One tick, `delta` seconds: a waiting stage once the take has had its second, else another take when this one has had its time.
func tick(delta: float, play: Callable) -> void:
	if not _running:
		return
	clock_s += delta
	if _wanted != &"" and clock_s - _take_at >= _least_hold_s():
		_stage = _wanted
		_wanted = &""
		_cut(play)
	elif clock_s >= _take_until:
		_cut(play)


## Ends the sequence: nothing more is cut and `stop_camera` ends the take on screen. The one call an abort makes.
func stop(stop_camera: Callable = Callable()) -> void:
	_running = false
	_wanted = &""
	_take_until = INF
	if stop_camera.is_valid():
		stop_camera.call()


func is_running() -> bool:
	return _running


## Whether the take on screen has had its second (a feature take its 2.5 s), so a cut away from it now never flashes it by.
func take_held() -> bool:
	return not _running or played.is_empty() or clock_s - _take_at >= _least_hold_s()


## The stage on screen.
func stage() -> StringName:
	return _stage


## This sequence's takes as `stage/id`, in order.
func sequence() -> PackedStringArray:
	var out := PackedStringArray()
	for take: Dictionary in played:
		out.append("%s/%s" % [take["stage"], take["id"]])
	return out


# How long the take on screen is held before a new stage cuts in: a second, a feature take its `FEATURE_MIN_S`, so its moment
# plays out.
func _least_hold_s() -> float:
	if played.is_empty():
		return ShotPool.MIN_HOLD_S
	var last: Dictionary = played[played.size() - 1]
	return ShotPool.FEATURE_MIN_S if pool.is_feature(last["stage"], String(last["id"])) else ShotPool.MIN_HOLD_S


func _cut(play: Callable) -> void:
	var stage: StringName = _stage
	var id: String = _pick(stage)
	if id.is_empty() and stand_in != &"":
		stage = stand_in
		id = _pick(stage)
	if id.is_empty():
		_take_until = INF
		return
	var made: Dictionary = CinematicShot.from_dict(StringName("%s_%s" % [stage, id]), {"keys": pool.keys(stage, id)})
	if not bool(made["ok"]):
		push_warning("ShotSequencer: %s" % made["error"])
		_take_until = INF
		return
	_take_at = clock_s
	_take_until = clock_s + pool.max_s(stage, id)
	played.append({"stage": stage, "id": id, "at_s": clock_s})
	play.call(made["shot"])


# The take of `stage` to cut to now, or "" when the stage has none that may play.
func _pick(stage: StringName) -> String:
	var used := PackedStringArray()
	var previous: String = ""
	for take: Dictionary in played:
		if take["stage"] == stage:
			used.append(String(take["id"]))
		previous = String(take["id"])
	var opening: bool = played.is_empty()
	if opening and pool.ids(stage).has(pinned):
		return pinned
	var check: Callable = usable if usable.is_valid() else func(_s: StringName, _i: String) -> bool: return true
	var fresh: Callable = _fresh_angle_test()
	var allowed: Callable = func(s: StringName, i: String) -> bool: return not (barred.is_valid() and bool(barred.call(s, i)))
	# The strictest choice first: clear and a new angle, then a new angle, then clear, then any take the hard rule allows.
	var tests: Array[Callable] = [
		func(s: StringName, i: String) -> bool: return allowed.call(s, i) and fresh.call(s, i) and check.call(s, i),
		func(s: StringName, i: String) -> bool: return allowed.call(s, i) and fresh.call(s, i),
		func(s: StringName, i: String) -> bool: return allowed.call(s, i) and check.call(s, i),
		allowed]
	for test: Callable in tests:
		if Array(pool.ids(stage)).any(func(i: String) -> bool: return test.call(stage, i)):
			return pool.next(_rng, stage, used, previous, last_opening if opening else "", test)
	return ""


# Whether a take would cut to a clearly new angle on the camera now (`CutAngle`); every take passes when the poses are unknown.
func _fresh_angle_test() -> Callable:
	var now: Variant = _camera_on_screen()
	if now == null:
		return func(_s: StringName, _i: String) -> bool: return true
	var at: Variant = actor_pose.call(filmed)
	var ship: Variant = (at as Transform3D).origin if at is Transform3D else null
	return func(stage: StringName, id: String) -> bool:
		var pose: CinematicShot.Pose = _pose_of(stage, id, 0.0)
		return pose == null or CutAngle.is_new(now as Transform3D, pose.transform,
				CutAngle.subject_of(pose.transform, pose.look_at, pose.fov, ship))


func _camera_on_screen() -> Variant:
	if camera_now.is_valid():
		return camera_now.call()
	if played.is_empty() or not actor_pose.is_valid():
		return null
	var last: Dictionary = played[played.size() - 1]
	var pose: CinematicShot.Pose = _pose_of(last["stage"], String(last["id"]), clock_s - _take_at)
	return pose.transform if pose != null else null


# The camera of take `id` `t` seconds in, or null when it cannot be placed.
func _pose_of(stage: StringName, id: String, t: float) -> CinematicShot.Pose:
	if not actor_pose.is_valid():
		return null
	var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": pool.keys(stage, id)})
	if not bool(made["ok"]):
		return null
	return (made["shot"] as CinematicShot).pose_at(t, actor_pose, origin_to_local)
