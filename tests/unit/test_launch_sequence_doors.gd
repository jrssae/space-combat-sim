extends LaunchSequenceCase
## The launch sequence's clamp and cuts: a fighter stored at ninety degrees turns nose out on time, a Starfury fits the
## door, and the launch's camera shots hold and frame their subject.

## The Starfury's bounds (`starfury_aurora`'s manifest): span 15.39 m, height 7.47 m, length 9.83 m, nose at -z.
const STARFURY := AABB(Vector3(-7.695, -3.6394, -4.4085), Vector3(15.39, 7.47, 9.83))
## The clamp turns the fighter from 2 s to 4 s.
const TURN_S: float = 2.0


func test_stored_at_ninety_degrees_the_clamp_turns_it_nose_out_on_time() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(2), _profile(), 1, _drum_for(200.0), 0.0)
	var bay: Dictionary = seq.bays[0]
	assert_almost_eq(seq.stored_pose_offset_deg(bay), 0.0, 1e-3, "the station's rack pose is the profile's stored pose")
	assert_almost_eq(seq.local_pose("F1").basis * Vector3.FORWARD, Vector3(0, 0, -1), Vector3.ONE * 1e-5, "stored nose to the bow")
	assert_eq(seq.step_of("F1"), &"door")
	var log: Array[Dictionary] = []
	var halfway: Basis
	var rate_seen: Vector3
	var rate_measured: Vector3
	for i: int in roundi(RELEASE_AT_S / DT):
		var before: Basis = seq.local_pose("F1").basis
		for e: Dictionary in seq.advance(DT, seq.drum_angle, 0.0):
			e["t"] = seq.time_s
			log.append(e)
		if is_equal_approx(seq.time_s, TURN_S + 1.0):
			halfway = seq.local_pose("F1").basis
			rate_seen = Basis(Vector3.BACK, seq.drum_angle).inverse() * (seq.state_of("F1", PIVOT)["angular"] as Vector3)
			var turned: Basis = seq.local_pose("F1").basis * before.inverse()
			rate_measured = turned.get_rotation_quaternion().get_axis() * turned.get_rotation_quaternion().get_angle() / DT
	assert_almost_eq(float(_first(log, "rotate", "F1")["t"]), TURN_S, 1e-6, "the clamp turns rotate_after_s in")
	assert_almost_eq(float(_first(log, "turned", "F1")["t"]), TURN_S + 2.0, 1e-6, "for rotate_s")
	assert_almost_eq(float(_first(log, "rotate", "F2")["t"]), TURN_S + seq.slots[0][1], DT, "the next a stagger later")
	assert_almost_eq(rad_to_deg((halfway * Vector3.FORWARD).angle_to(Vector3(0, 0, -1))), 45.0, 0.5, "halfway round at halfway")
	assert_almost_eq(rate_seen, rate_measured, Vector3.ONE * 0.02, "its spin is the turn's own rate")
	assert_almost_eq(rate_seen.length(), PI / 2.0 * 1.5 / 2.0, 0.01, "an eased quarter turn in 2 s peaks at 1.18 rad/s")
	var drop_from: Dictionary = _first(log, "drop", "F1")
	assert_almost_eq(float(drop_from["t"]), DROP_AT_S, 1e-6, "drops as the turn ends")
	assert_almost_eq(seq.handoff_of("F1", PIVOT)["transform"].basis * Vector3.FORWARD, Basis(Vector3.BACK, seq.drum_angle) * Vector3.UP,
			Vector3.ONE * 1e-5, "nose out through the door")


func test_the_turn_waits_for_the_second_row_to_be_on_the_rack() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(7), _profile(), 1, _drum_for(200.0), 0.0)
	var log: Array[Dictionary] = _run(seq, 40.0, 0.0)
	var racked: float = float(_first(log, "racked", "F7")["t"])
	var turn: float = float(_first(log, "rotate", "F7")["t"])
	assert_gt(turn, racked, "turned on the rack, not on its way up")
	assert_almost_eq(float(_first(log, "drop", "F7")["t"]) - turn, TURN_S, 1e-6, "and drops when the turn is done")


func test_a_starfury_fits_the_door_nose_first_and_turns_clear_in_the_hall() -> void:
	var fit: Dictionary = LaunchSequence.clearances(STARFURY, _hardpoints().cobra_arm, _profile())
	assert_almost_eq(float(fit["door_across_m"]), 2.305, 0.01, "its 15.4 m span through the 20 m door")
	assert_almost_eq(float(fit["door_along_m"]), 3.17, 0.01, "its 7.5 m height through the 14 m door")
	assert_gt(float(fit["turn_ceiling_m"]), 1.5, "turning clear of the hall's ceiling")
	assert_gt(float(fit["turn_floor_m"]), 2.0, "and of the doors' plane")
	assert_gt(float(fit["turn_neighbour_m"]), 10.0, "and of the next rack's fighter")
	assert_almost_eq(float(fit["release_tail_m"]), 4.58, 0.01, "let go with its tail 4.6 m past the arm's top")
	var stored_only: Dictionary = LaunchProfile.from_dict({"release_extra_m": 0.0})
	var at_station_release: Dictionary = LaunchSequence.clearances(STARFURY, _hardpoints().cobra_arm, stored_only["profile"])
	assert_lt(float(at_station_release["release_tail_m"]), 0.0, "at the station's own release point its tail would still be in the well")


# Whether `point` is in the picture of a 16:9 camera at `pose` (fov vertical, degrees), a margin in from the edges.
static func _in_view(pose: CinematicShot.Pose, point: Vector3) -> bool:
	var p: Vector3 = pose.transform.affine_inverse() * point
	if p.z > -1.0:
		return false
	var half_v: float = tan(deg_to_rad(pose.fov) * 0.5) * 0.95
	return absf(p.y / -p.z) < half_v and absf(p.x / -p.z) < half_v * 16.0 / 9.0


# A whole launch of `count` fighters from Alpha 3 (the player is F1) through the shipped profile, its cut drawn from `cut` and played
# through the shot sequencer, the drum still: each shot's window on screen, the player's pose each tick (drum frame; past the release
# at its hand-off velocity), the ejection times and the doors of the first wave in firing order.
func _timeline(cut: LaunchCut, seed_value: int, count: int, start_arm: float = 200.0, seconds: float = 14.0) -> Dictionary:
	var profile: LaunchProfile = cut.profile
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(count), profile, 3, _drum_for(start_arm), 0.0, seed_value)
	var shots: Array[Dictionary] = cut.pick(seed_value, mini(count, 6))
	var sequencer := LaunchShotSequencer.new(profile)
	var starts: Dictionary = {}
	var poses: Array[Transform3D] = []
	var releases := PackedFloat64Array()
	var windows: Array[Dictionary] = []
	var handoff: Dictionary = {}
	var released_at: float = -1.0
	for i: int in roundi(seconds / DT):
		for e: Dictionary in seq.advance(DT, seq.drum_angle, 0.0):
			if e["kind"] == "release":
				releases.append(seq.time_s)
		var step: StringName = seq.step_of("F1")
		if not step.is_empty() and not starts.has(step):
			starts[step] = seq.time_s - seq.step_time("F1")
		var due := PackedInt32Array()
		for k: int in shots.size():
			if starts.has(shots[k]["step"]) and seq.time_s - float(starts[shots[k]["step"]]) >= float(shots[k]["at_s"]) - 1e-6:
				due.append(k)
		var play: int = sequencer.next(seq.time_s, due, shots, LaunchDirector.released_count(seq), LaunchDirector.wave_left(seq))
		if play >= 0:
			if not windows.is_empty():
				windows[-1]["end"] = seq.time_s
			windows.append({"entry": shots[play], "start": seq.time_s,
					"end": seq.time_s + (shots[play]["shot"] as CinematicShot).duration_s})
		if step == &"release" and handoff.is_empty():
			var bay: Dictionary = seq.bays[seq.fighter("F1")["bay"]]
			handoff = {"transform": Transform3D(seq.launch_basis(bay), seq.release_point(bay)),
					"velocity": (bay["release_direction"] as Vector3).normalized() * seq.release_speed(bay)}
			released_at = seq.time_s
		if handoff.is_empty():
			poses.append(seq.local_pose("F1"))
		else:
			var at: Transform3D = handoff["transform"]
			poses.append(Transform3D(at.basis, at.origin + (handoff["velocity"] as Vector3) * (seq.time_s - released_at)))
	var doors: Array[Vector3] = []
	for k: int in mini(count, 3):
		doors.append(seq.bays[seq.fighter("F%d" % (k + 1))["bay"]]["door"])
	return {"windows": windows, "poses": poses, "releases": releases, "doors": doors,
			"door_frame": LaunchSequence.door_frame(seq.bays[seq.fighter("F1")["bay"]]), "seconds": seconds}


# Checks every shot window of a timeline: at least `min_shot_s` on screen (the last one its own length), a row shot over three
# ejections in a wave, and its subject in the picture all the time it is on screen. Returns the variants seen.
func _check_windows(run: Dictionary, profile: LaunchProfile, count: int, what: String) -> PackedStringArray:
	var seen := PackedStringArray()
	var poses: Array[Transform3D] = run["poses"]
	var door: Transform3D = run["door_frame"]
	var windows: Array[Dictionary] = run["windows"]
	for w: Dictionary in windows:
		var entry: Dictionary = w["entry"]
		var shot: CinematicShot = entry["shot"]
		var start: float = w["start"]
		var end: float = minf(float(w["end"]), float(run["seconds"]))
		seen.append(String(entry["variant"]))
		if float(w["end"]) <= float(run["seconds"]):
			assert_gte(float(w["end"]) - start, profile.min_shot_s - 1e-6, "%s held %.2f s (%s)" % [entry["variant"],
					float(w["end"]) - start, what])
		if bool(entry["row"]) and count >= profile.row_wave_min:
			var out: int = Array(run["releases"]).filter(func(t: float) -> bool: return t >= start - 1e-6 and t <= end + 1e-6).size()
			assert_gte(out, 3, "%s shows %d fighters come out (%s)" % [entry["variant"], out, what])
		for n: int in 9:
			var t: float = lerpf(start, end, float(n) / 8.0)
			var tick: int = clampi(roundi(t / DT) - 1, 0, poses.size() - 1)
			var fighter: Transform3D = poses[tick]
			var actor := func(name: String) -> Variant: return door if name == "bay" else (fighter if name == "fighter" else null)
			var pose: CinematicShot.Pose = shot.pose_at(t - start, actor, func(_o: PackedFloat64Array) -> Vector3: return Vector3.ZERO)
			if entry["subject"] == "row":
				for d: Vector3 in run["doors"] as Array[Vector3]:
					assert_true(_in_view(pose, d), "%s keeps door %s in frame %.2f s in (%s)" % [entry["variant"], d, t - start, what])
			else:
				assert_true(_in_view(pose, fighter.origin), "%s frames the fighter %.2f s in (%s)" % [entry["variant"], t - start, what])
	return seen


func test_every_shot_holds_a_second_and_frames_its_subject_in_seeded_runs() -> void:
	var profile: LaunchProfile = LaunchProfile.load_file()["profile"]
	var seen: Dictionary = {}
	for count: int in [1, 4]:
		var cut := LaunchCut.new(profile)
		for i: int in 10:
			var run: Dictionary = _timeline(cut, 9000 + i, count)
			for id: String in _check_windows(run, profile, count, "seed %d, %d fighters" % [9000 + i, count]):
				seen[id] = true
	var held := LaunchCut.new(profile)
	for i: int in 2:  # under the spine for good (the drum still): the hold pool
		for id: String in _check_windows(_timeline(held, 77 + i, 1, 70.0, 8.0), profile, 1, "held"):
			seen[id] = true
	for phase: Dictionary in profile.phases:
		for variant: Dictionary in phase["variants"]:
			assert_true(seen.has(String(variant["id"])), "%s played in some run" % variant["id"])


func test_a_wave_films_its_drop_with_a_row_shot_over_three_ejections() -> void:
	var profile: LaunchProfile = LaunchProfile.load_file()["profile"]
	var cut := LaunchCut.new(profile)
	for i: int in 6:
		var run: Dictionary = _timeline(cut, 500 + i, 4)
		var rows: Array = (run["windows"] as Array).filter(func(w: Dictionary) -> bool: return bool(w["entry"]["row"]))
		assert_eq(rows.size(), 1, "one row shot for the wave's drop (seed %d)" % (500 + i))
		var w: Dictionary = rows[0]
		var out: int = Array(run["releases"]).filter(func(t: float) -> bool: return t >= float(w["start"]) and t <= float(w["end"])).size()
		assert_gte(out, 3, "%s: %d come out in the shot" % [w["entry"]["variant"], out])
		assert_false((run["windows"] as Array).any(func(x: Dictionary) -> bool: return x["entry"]["phase"] == "exit"),
				"no cut per fighter: the exit is left out")
	assert_false(LaunchProfile.from_dict({"min_shot_s": 0.5})["ok"], "no shot under a second (maintainer)")


func test_the_launch_follows_the_doors_briskly_and_clear_of_the_leaves() -> void:
	var profile: LaunchProfile = LaunchProfile.load_file()["profile"]
	var hp := _hardpoints()
	var seq := LaunchSequence.create(hp, "alpha", _ids(6), profile, 1, _drum_for(200.0), 0.0, 31)
	var events: Dictionary = {}
	var worst_turn_y: float = -INF
	var nose_out_ajar: int = 0
	for i: int in roundi(10.0 / DT):
		for e: Dictionary in seq.advance(DT, seq.drum_angle, 0.0):
			var key: String = "%s %s" % [e["kind"], e["id"] if not String(e["id"]).is_empty() else e["bay"]]
			if not events.has(key):
				events[key] = seq.time_s
		for f: Dictionary in seq.fighters:
			var bay: Dictionary = seq.bays[f["bay"]]
			var to_door: Transform3D = LaunchSequence.door_frame(bay).affine_inverse() * seq.local_pose(String(f["id"]))
			var reach: float = -INF
			for c: int in 8:
				reach = maxf(reach, (to_door * STARFURY.get_endpoint(c)).y)
			if f["phase"] == LaunchSequence.Phase.ROTATING:
				worst_turn_y = maxf(worst_turn_y, reach)
			# Any part of it at the doors' plane (where the leaves slide) while the leaves are not fully back would meet them.
			if f["phase"] != LaunchSequence.Phase.RELEASED and reach > -0.5 \
					and seq.door_share(int(f["bay"])) < 1.0 - 1e-6:
				nose_out_ajar += 1
	for k: int in 6:
		var id: String = "F%d" % (k + 1)
		var bay_name: String = seq.bays[seq.fighter(id)["bay"]]["name"]
		var opened: float = events["door_open %s" % bay_name]
		var dropped: float = events["drop %s" % id]
		assert_between(dropped - opened, 0.25 - DT, 0.5 + DT, "%s ejected %.2f s after its door is open" % [id, dropped - opened])
		assert_lt(float(events["rotate %s" % id]), opened, "%s turns while its leaves slide" % id)
		assert_lte(float(events["turned %s" % id]), dropped + 1e-6, "and is nose-out before its ejection")
	assert_lt(worst_turn_y, -1.0, "the turn stays inside the doors' plane (%.2f m)" % worst_turn_y)
	assert_eq(nose_out_ajar, 0, "nothing reaches the doors' plane before the leaves are fully open")
	assert_almost_eq(LaunchSequence.leaf_clearance(STARFURY, seq.bays[0], 1.0, profile), 10.0 - 7.695, 1e-4,
			"fully back the leaves are out of the well: the whole 20 m door, 2.3 m each side of its wings")
	assert_lt(LaunchSequence.leaf_clearance(STARFURY, seq.bays[0], 0.5, profile), 0.0, "half-open leaves would be in its way")
	assert_almost_eq(LaunchSequence.leaf_clearance(STARFURY, seq.bays[0], 0.0, profile), -1.1 - 7.695, 1e-4, "shut, their teeth mesh")
	assert_almost_eq(profile.lead_s(), 2.3, 1e-6, "slot to ejection: door 2 s plus 0.3 s")
