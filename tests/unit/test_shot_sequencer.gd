extends GutTest
## ShotPool and ShotSequencer (M8-T31): a cinematic whose stages last as long as the action is cut into short takes from a pool
## (docking's `data/station/docking_shots.json`): each take held to its longest (under 3 s, a feature under 5 s) and at least 1 s,
## a new stage cut at once or once the take on screen has had its second, never the same take twice in a row, never the last
## sequence's opening, only the takes the caller's clearance passes; one call stops it.

const DOCKING: String = "res://data/station/docking_shots.json"

var pool: ShotPool


func before_each() -> void:
	pool = ShotPool.load_file(DOCKING)


func test_the_docking_pool_holds_every_stage_with_takes_inside_the_rules() -> void:
	assert_eq(pool.error, "")
	for stage: StringName in [&"lane", &"roll", &"entry", &"tunnel", &"wait", &"undock", &"exit"]:
		assert_gte(pool.ids(stage).size(), 2, "%s has a choice" % stage)
	# Q135: the way to the lane and the way out past the mouth are the pilot's free look, so those stages have no takes.
	assert_eq(pool.ids(&"approach").size(), 0, "no approach takes")
	assert_eq(pool.ids(&"away").size(), 0, "no away takes")
	for stage: StringName in pool.stages():
		for id: String in pool.ids(stage):
			var keys: Array = pool.keys(stage, id)
			var length: float = float(keys[keys.size() - 1]["t"]) - float(keys[0]["t"])
			assert_lt(length, 5.0 if pool.is_feature(stage, id) else 3.0, "%s/%s as written" % [stage, id])
			assert_gt(length, pool.max_s(stage, id), "%s/%s outlasts its cut, so it never ends early" % [stage, id])
			assert_true(bool(CinematicShot.from_dict(&"t", {"keys": keys})["ok"]), "%s/%s is a valid shot" % [stage, id])
	assert_true(pool.is_feature(&"roll", "roll_drum"), "the roll match is a feature: it shows the ship turning with the drum")


# A whole sequence on its clock: takes between 1 s and their limit, a stage change waiting for the take's second.
func test_takes_are_held_between_a_second_and_their_limit_and_never_repeat_back_to_back() -> void:
	var seq := ShotSequencer.new(pool, "test")
	var starts: Array[float] = []
	var names: Array[String] = []
	var play: Callable = func(shot: CinematicShot) -> void:
		starts.append(seq.clock_s)
		names.append(String(shot.id))
	var dt: float = 1.0 / 60.0
	seq.begin(&"lane", play)
	var plan: Array = [[&"lane", 7.0], [&"entry", 0.3], [&"roll", 6.0], [&"wait", 9.0]]  # stages in any order: a short one in the middle
	for step: Array in plan:
		seq.to_stage(step[0], play)
		for i: int in roundi(float(step[1]) / dt):
			seq.tick(dt, play)
	for i: int in starts.size() - 1:
		var held: float = starts[i + 1] - starts[i]
		assert_gte(held, ShotPool.MIN_HOLD_S - dt, "%s held %.2f s" % [names[i], held])
		var limit: float = 5.0 if names[i].begins_with("roll_") else 3.0
		assert_lt(held, limit, "%s held %.2f s" % [names[i], held])
		assert_ne(names[i + 1], names[i], "%s twice in a row" % names[i])
	assert_true(names.any(func(n: String) -> bool: return n.begins_with("entry_")), "a short stage still gets its take (1 s)")
	var opening: String = seq.sequence()[0]
	seq.begin(&"lane", play)
	assert_ne(seq.sequence()[0], opening, "the next sequence opens differently")


func test_blocked_takes_are_skipped_and_one_call_stops_everything() -> void:
	var seq := ShotSequencer.new(pool, "test")
	seq.usable = func(stage: StringName, id: String) -> bool: return not (stage == &"lane" and id == "trail_low")
	var names: Array[String] = []
	var play: Callable = func(shot: CinematicShot) -> void: names.append(String(shot.id))
	seq.begin(&"lane", play)
	for i: int in 600:
		seq.tick(1.0 / 60.0, play)
	assert_false(names.has("lane_trail_low"), "a take that fails the clearance never plays")
	var stopped: Array[bool] = [false]
	seq.stop(func() -> void: stopped[0] = true)
	var count: int = names.size()
	seq.tick(10.0, play)
	seq.to_stage(&"roll", play)
	assert_true(stopped[0])
	assert_false(seq.is_running())
	assert_eq(names.size(), count, "nothing plays after the stop")


# Q135: the docking hands the camera back to the pilot's free look only once the take on screen has had its second (a feature
# its 2.5 s), so no take flashes by at the end.
func test_a_take_is_held_before_the_sequence_may_end() -> void:
	var seq := ShotSequencer.new(pool, "test")
	assert_true(seq.take_held(), "nothing running: nothing to hold")
	var play: Callable = func(_shot: CinematicShot) -> void: pass
	seq.pinned = "trail_low"
	seq.begin(&"lane", play)
	seq.tick(0.5, play)
	assert_false(seq.take_held(), "half a second in")
	seq.tick(ShotPool.MIN_HOLD_S - 0.45, play)
	assert_true(seq.take_held(), "past its hold (a second and a margin)")
	seq.pinned = "roll_drum"
	seq.begin(&"roll", play)
	seq.tick(1.5, play)
	assert_false(seq.take_held(), "a feature take holds its 2.5 s")
	seq.tick(1.1, play)
	assert_true(seq.take_held())


# The new-angle rule's margin (maintainer, 2026-12-03): a cut must turn the view and move the camera, both clearly.
func test_a_cut_must_turn_the_view_and_move_the_camera_clearly() -> void:
	var ship := Vector3.ZERO
	var behind := Transform3D(Basis.IDENTITY, Vector3(0, 5, 40)).looking_at(ship)
	assert_false(CutAngle.is_new(behind, behind, ship), "the same view")
	var farther := Transform3D(Basis.IDENTITY, Vector3(0, 10, 400)).looking_at(ship)
	assert_false(CutAngle.is_new(behind, farther, ship), "pulled back along the same line: the same angle")
	var turned_in_place := behind.looking_at(Vector3(100, 5, 40))
	assert_false(CutAngle.is_new(behind, turned_in_place, ship), "turned where it stands: the same place")
	var slightly_round := Transform3D(Basis.IDENTITY, Vector3(40.0 * sin(0.3), 5, 40.0 * cos(0.3))).looking_at(ship)
	assert_false(CutAngle.is_new(behind, slightly_round, ship), "17 degrees round the ship: nearly the same")
	var beside := Transform3D(Basis.IDENTITY, Vector3(40, 5, 0)).looking_at(ship)
	assert_true(CutAngle.is_new(behind, beside, ship), "a quarter round the ship: a new angle")
	# The subject is the ship while it is in the picture, else the point the view aims at.
	assert_eq(CutAngle.subject_of(behind, Vector3(0, 0, -500), 50.0, ship), ship, "the ship in the picture")
	var away := Transform3D(Basis.IDENTITY, Vector3(0, 5, 40)).looking_at(Vector3(0, 5, 500))
	assert_eq(CutAngle.subject_of(away, Vector3(0, 5, 500), 50.0, ship), Vector3(0, 5, 500), "the ship behind it: the aim")
	assert_eq(CutAngle.subject_of(behind, Vector3(1, 2, 3), 50.0, null), Vector3(1, 2, 3), "no ship: the aim")
	# The rig's log marks the cuts within the margin, and leaves the pilot's camera out of the shot-to-shot list.
	var log := CutLog.new()
	log.record("a", behind, "b", farther, ship)
	log.record("b", farther, "c", beside, ship)
	log.record("c", beside, CutLog.PILOT, behind, ship)
	assert_eq(log.between_shots().size(), 2)
	assert_eq(CutLog.same_angle(log.between_shots()).size(), 1, "a > b only")
	assert_string_starts_with(CutLog.same_angle(log.between_shots())[0], "a > b: turn ")


# A toy pool where two takes film from nearly the same place: after one the other never follows, whatever the seed.
func test_the_sequencer_refuses_a_take_on_nearly_the_angle_on_screen() -> void:
	var take: Callable = func(id: String, at: Array) -> Dictionary:
		var key: Dictionary = {"position": {"actor": "player", "offset": at}, "look_at": {"actor": "player"}}
		return {"id": id, "keys": [key.merged({"t": 0.0}), key.merged({"t": 2.9})]}
	var toy: ShotPool = ShotPool.from_dict({"a": [take.call("behind", [0, 5, 40]), take.call("behind_too", [3, 6, 44]),
			take.call("beside", [40, 5, 0])]})
	for seed_value: int in 30:
		var seq := ShotSequencer.new(toy, "toy")
		seq.actor_pose = func(_actor: String) -> Variant: return Transform3D.IDENTITY
		seq.pinned = "behind" if seed_value % 2 == 0 else "behind_too"
		var names: Array[String] = []
		var play: Callable = func(shot: CinematicShot) -> void: names.append(String(shot.id).trim_prefix("a_"))
		seq.begin(&"a", play, seed_value)
		for i: int in 600:
			seq.tick(1.0 / 60.0, play)
		for i: int in names.size() - 1:
			assert_true(names[i] == "beside" or names[i + 1] == "beside", "seed %d: %s after %s" % [seed_value, names[i + 1], names[i]])
	var unruled := ShotSequencer.new(toy, "toy")  # without poses the rule cannot apply: the old behaviour
	unruled.begin(&"a", func(_s: CinematicShot) -> void: pass)
	assert_eq(unruled.sequence().size(), 1)


# Q136: the cut from the free autopilot camera into the lane's first take keeps the new-angle rule, wherever the pilot has turned
# it: on the default view (behind the ship, looking past it at the mouth) `trail_low`, nearly the same view, never opens; turned
# to look back from ahead of the ship, `mouth_out` (from the mouth back at it) never does.
func test_the_first_take_after_the_free_autopilot_camera_is_a_new_angle() -> void:
	var ship := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -600))  # on the lane, nose into the bay
	var poses: Callable = func(actor: String) -> Variant: return ship if actor == "player" else Transform3D.IDENTITY
	var views: Dictionary = {
		"trail_low": Transform3D(Basis.IDENTITY, ship * Vector3(0, 2.5, 9)).looking_at(Vector3.ZERO),
		"mouth_out": Transform3D(Basis.IDENTITY, ship * Vector3(0, 2.5, -9)).looking_at(ship.origin),
	}
	for same: String in views:
		var view: Transform3D = views[same]
		var opened: Dictionary = {}
		for seed_value: int in 40:
			var seq := ShotSequencer.new(pool, "free_look")
			seq.actor_pose = poses
			seq.camera_now = func() -> Variant: return view
			var first: Array = []
			seq.begin(&"lane", func(shot: CinematicShot) -> void: first.append(shot), seed_value)
			var pose: CinematicShot.Pose = (first[0] as CinematicShot).pose_at(0.0, poses, Callable())
			var filmed: Vector3 = CutAngle.subject_of(pose.transform, pose.look_at, pose.fov, ship.origin)
			assert_true(CutAngle.is_new(view, pose.transform, filmed), "seed %d, %s: %s" % [seed_value, first[0].id,
					CutAngle.describe(view, pose.transform, filmed)])
			opened[String(first[0].id).trim_prefix("lane_")] = true
		assert_false(opened.has(same), "never %s from this view (%s)" % [same, opened.keys()])
		assert_gt(opened.size(), 1, "and still a choice (%s)" % [opened.keys()])
	var exempt := ShotSequencer.new(pool, "free_flight")  # the pilot's camera in free flight: no rule
	exempt.actor_pose = poses
	exempt.camera_now = func() -> Variant: return null
	var any: Dictionary = {}
	for seed_value: int in 40:
		exempt.begin(&"lane", func(shot: CinematicShot) -> void: any[String(shot.id)] = true, seed_value)
	assert_eq(any.size(), pool.ids(&"lane").size(), "every lane take may open from it")


# Docking flown on a stand-in lane (the bay's frame, its mouth at the origin, in along +z) from many seeds: every cut, across
# stages too, lands on a clearly new angle, so each stage holds enough distinct takes.
func test_every_cut_of_the_docking_lands_on_a_new_angle() -> void:
	var inward := Basis(Vector3.UP, PI)  # nose into the bay
	var docking: Array = [-600.0, [&"lane", 4.0, 40.0, inward], [&"roll", 6.0, 23.0, inward], [&"entry", 12.0, 30.0, inward],
			[&"wait", 9.0, 0.0, inward]]
	for seed_value: int in 40:
		var bad: PackedStringArray = _fly_stand_in(docking, seed_value)
		assert_eq(bad.size(), 0, "docking seed %d: %s" % [seed_value, "; ".join(bad)])


# The docking-bay departure (Q124) on the same lane, out along -z from the void: its stages are in the pool and every cut, from
# the bay's wait on, lands on a new angle.
func test_every_cut_of_the_departure_lands_on_a_new_angle() -> void:
	for stage: StringName in [&"undock", &"exit"]:
		assert_gte(pool.ids(stage).size(), 2, "%s has a choice" % stage)
	var departure: Array = [130.0, [&"wait", 3.0, 0.0, Basis.IDENTITY], [&"undock", 8.0, -6.0, Basis.IDENTITY],
			[&"exit", 8.0, -20.0, Basis.IDENTITY]]
	for seed_value: int in 40:
		var bad: PackedStringArray = _fly_stand_in(departure, seed_value)
		assert_eq(bad.size(), 0, "departure seed %d: %s" % [seed_value, "; ".join(bad)])


# One sequence over `plan` (the ship's z at the start, then `[stage, seconds, speed along z, nose]` each): the cuts that land on
# nearly the same angle.
func _fly_stand_in(plan: Array, seed_value: int) -> PackedStringArray:
	var ship: Array = [Transform3D.IDENTITY]
	var poses: Callable = func(actor: String) -> Variant: return ship[0] if actor == "player" else Transform3D.IDENTITY
	var seq := ShotSequencer.new(pool, "stand_in")
	seq.actor_pose = poses
	var bad := PackedStringArray()
	var on: Array = [null, 0.0]  # the shot on screen and when it began
	var play: Callable = func(shot: CinematicShot) -> void:
		if on[0] != null:
			var before: Transform3D = (on[0] as CinematicShot).pose_at(seq.clock_s - float(on[1]), poses, Callable()).transform
			var after: CinematicShot.Pose = shot.pose_at(0.0, poses, Callable())
			var filmed: Vector3 = CutAngle.subject_of(after.transform, after.look_at, after.fov, (ship[0] as Transform3D).origin)
			if not CutAngle.is_new(before, after.transform, filmed):
				bad.append("%s > %s (%s)" % [(on[0] as CinematicShot).id, shot.id, CutAngle.describe(before, after.transform, filmed)])
		on[0] = shot
		on[1] = seq.clock_s
	var dt: float = 1.0 / 30.0
	ship[0] = Transform3D(Basis.IDENTITY, Vector3(0, 0, plan[0]))
	for k: int in range(1, plan.size()):
		var step: Array = plan[k]
		ship[0] = Transform3D(step[3], (ship[0] as Transform3D).origin)
		if k == 1:
			seq.begin(step[0], play, seed_value)
		else:
			seq.to_stage(step[0], play)
		for i: int in roundi(float(step[1]) / dt):
			ship[0] = Transform3D(step[3], (ship[0] as Transform3D).origin + Vector3(0, 0, float(step[2]) * dt))
			seq.tick(dt, play)
	return bad


# While every take of a stage is barred the stand-in stage's takes play, so the camera is never left without one; the stage's
# own come back as soon as one may. A take that may never play is never picked for it.
func test_a_stage_with_every_take_barred_is_covered_by_the_stand_in() -> void:
	var seq := ShotSequencer.new(pool, "stand-in")
	var shut: Array[bool] = [false]
	var names: Array[String] = []
	seq.barred = func(stage: StringName, _id: String) -> bool: return shut[0] and stage == &"entry"
	seq.stand_in = &"tunnel"
	var play: Callable = func(shot: CinematicShot) -> void: names.append(String(shot.id))
	var dt: float = 1.0 / 60.0
	seq.begin(&"entry", play)
	shut[0] = true
	var longest: float = 0.0
	var cut_at: float = 0.0
	var seen: int = names.size()
	for i: int in roundi(12.0 / dt):
		seq.tick(dt, play)
		if names.size() > seen:
			seen = names.size()
			cut_at = seq.clock_s
		longest = maxf(longest, seq.clock_s - cut_at)
	assert_true(names[0].begins_with("entry_"), names[0])
	assert_gt(names.size(), 2, "the cuts go on")
	assert_true(names.slice(1).all(func(n: String) -> bool: return n.begins_with("tunnel_")), "the stand-in's takes: %s" % [names])
	assert_lte(longest, ShotPool.FEATURE_MAX_S + dt, "none held past its time")
	assert_false(names.any(func(n: String) -> bool: return n.begins_with("wait_")), "the repair's own takes are left to the repair")
	shut[0] = false
	for i: int in roundi(3.0 / dt):
		seq.tick(dt, play)
	assert_true(names[-1].begins_with("entry_"), "the stage's own again once one may play: %s" % names[-1])

