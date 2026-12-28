extends LaunchSequenceCase
## `LaunchSequence` and `LaunchProfile`: the profile, the nose-first hand-off state, a skip landing in the same state, the
## hold under the spine (none released inside a blocked sector), the gap between the waves, the doors and a rebase.


func test_the_profile_file_reads() -> void:
	var made: Dictionary = LaunchProfile.load_file()
	assert_true(bool(made["ok"]), str(made.get("error", "")))
	var profile: LaunchProfile = made["profile"]
	assert_almost_eq(profile.wave_gap_s, 10.0, 1e-9, "the maintainer's 10 s between the waves")
	for phase: Dictionary in profile.phases:
		for variant: Dictionary in phase["variants"]:
			for key: CinematicShot.Frame in (variant["shot"] as CinematicShot).keys:
				assert_false(key.up_actor.is_empty(), "%s keeps its picture upright against the arm" % variant["id"])
	var bad_fill: Dictionary = LaunchProfile.from_dict({"phases": [{"phase": "drop", "step": "drop", "variants": [{"id": "x",
			"fill": {"actor": "bay", "energy": 0}, "keys": [{"t": 0.0, "position": {"actor": "bay"}, "look_at": {"actor": "bay"}}]}]}]})
	assert_false(bool(bad_fill["ok"]), "a fill needs light")
	var bad_phase: Dictionary = LaunchProfile.from_dict({"phases": [{"phase": "drop", "step": "drop", "variants": []}]})
	assert_false(bool(bad_phase["ok"]), "a phase needs variants")
	var bad: Dictionary = LaunchProfile.from_dict({"phases": [{"step": "landing", "variants": [{"id": "x", "keys": [{"t": 0.0,
			"position": {"actor": "bay"}, "look_at": {"actor": "bay"}}]}]}]})
	assert_false(bool(bad["ok"]), "an unknown step is refused")
	assert_false(bool(LaunchProfile.from_dict({"drop_s": 0.0})["ok"]), "a drop takes time")


func test_bad_launches_are_refused() -> void:
	var hp := _hardpoints()
	assert_false(LaunchSequence.create(hp, "omega", _ids(1), _profile()).valid, "no such wing")
	assert_false(LaunchSequence.create(hp, "alpha", _ids(13), _profile()).valid, "twelve at most")
	assert_false(LaunchSequence.create(hp, "alpha", _ids(1), _profile(), 7).valid, "doors 1 to 6")
	assert_false(LaunchSequence.create(hp, "alpha", PackedStringArray(), _profile()).valid, "someone launches")
	assert_true(LaunchSequence.create(hp, "ALPHA", _ids(12), _profile(), 3).valid)


func test_the_first_wave_takes_the_racks_from_the_named_door_round_the_arm() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(8), _profile(), 3)
	var doors := PackedInt32Array()
	for f: Dictionary in seq.fighters:
		doors.append(int((seq.bays[f["bay"]] as Dictionary)["door_number"]))
	assert_eq(doors, PackedInt32Array([3, 4, 5, 6, 2, 1, 3, 4]),
			"the named door first, then aft along the arm, then forward of it; the second row behind the same doors")
	assert_eq(seq.fighter("F1")["phase"], LaunchSequence.Phase.RACKED)
	assert_eq(seq.fighter("F7")["phase"], LaunchSequence.Phase.STAGED)
	assert_eq(seq.local_pose("F1").origin, Vector3(0.0, 227.5, -1898.5), "door 3's rack")
	assert_eq(seq.local_pose("F7").origin, Vector3(-28.0, 214.0, -1898.5), "door 3's staging point")
	assert_eq(seq.local_pose("F1").basis * Vector3.FORWARD, Vector3(0.0, 0.0, -1.0), "nose to the bow")
	assert_eq(seq.local_pose("F1").basis * Vector3.UP, Vector3(0.0, -1.0, 0.0), "top toward the axis")


func test_the_hand_off_is_the_release_point_with_the_drums_surface_velocity() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 2, _drum_for(200.0), SPIN)
	var log: Array[Dictionary] = []
	var at_release: Dictionary = {}
	var handoff: Dictionary = {}
	var release_angle: float = 0.0
	for i: int in 500:
		for e: Dictionary in seq.advance(DT, seq.drum_angle + SPIN * DT, SPIN):
			e["t"] = seq.time_s
			log.append(e)
			if e["kind"] == "release":
				at_release = seq.state_of("F1", PIVOT)
				handoff = seq.handoff_of("F1", PIVOT)
				release_angle = seq.drum_angle
	assert_almost_eq(float(_first(log, "door_open", "")["t"]), 3.0, 1e-6, "the door opens over door_open_s")
	assert_almost_eq(float(_first(log, "drop", "F1")["t"]), DROP_AT_S, 1e-6, "the drop follows the clamp's turn")
	assert_almost_eq(float(_first(log, "release", "F1")["t"]), RELEASE_AT_S, 1e-6, "the rail takes drop_s")
	var bay: Dictionary = seq.bays[seq.fighter("F1")["bay"]]
	var turn := Basis(Vector3.BACK, release_angle)
	var arm: Vector3 = turn * ((bay["release"] as Vector3) + Vector3(0.0, 6.0, 0.0))
	var speed: float = 2.0 * RAIL_M / DROP_S  # 23 m of rail from rest in 0.75 s: 61.3 m/s
	var expected_v: Vector3 = turn * Vector3(0.0, speed, 0.0) + Vector3(0.0, 0.0, SPIN).cross(arm)
	assert_almost_eq((handoff["transform"] as Transform3D).origin, PIVOT + arm, Vector3.ONE * 1e-4,
			"at the release point, 6 m further out so its tail is clear")
	assert_almost_eq((handoff["transform"] as Transform3D).basis * Vector3.FORWARD, turn * Vector3.UP, Vector3.ONE * 1e-4,
			"nose first: its nose along the drop")
	assert_almost_eq(handoff["velocity"], expected_v, Vector3.ONE * 1e-4, "with the drum's surface velocity and the rail's speed")
	assert_almost_eq((expected_v - turn * Vector3(0.0, speed, 0.0)).length(), SPIN * 250.5, 1e-3, "about 37 m/s at r 250.5")
	assert_almost_eq(handoff["angular"], Vector3(0.0, 0.0, SPIN), Vector3.ONE * 1e-9, "turning with the drum")
	assert_almost_eq((at_release["transform"] as Transform3D).origin, (handoff["transform"] as Transform3D).origin,
			Vector3.ONE * 1e-4, "the played drop ends in the hand-off state")
	assert_almost_eq(at_release["velocity"], handoff["velocity"], Vector3.ONE * 1e-3)


func test_the_rail_is_continuous_into_the_hand_off() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(200.0), SPIN)
	var last: Dictionary = {}
	for i: int in 500:
		var before: Dictionary = seq.state_of("F1", PIVOT)
		var events: Array[Dictionary] = seq.advance(DT, seq.drum_angle + SPIN * DT, SPIN)
		if not events.filter(func(e: Dictionary) -> bool: return e["kind"] == "release").is_empty():
			last = before
			break
	assert_false(last.is_empty())
	var handoff: Dictionary = seq.handoff_of("F1", PIVOT)
	assert_lt(((handoff["transform"] as Transform3D).origin - (last["transform"] as Transform3D).origin).length(), 1.3,
			"one tick before the release it is within a tick's travel of the release point")


func test_skipping_lands_in_the_same_hand_off_state() -> void:
	var played := LaunchSequence.create(_hardpoints(), "alpha", _ids(2), _profile(), 4, _drum_for(200.0), SPIN)
	_run(played, RELEASE_AT_S + 1.0)
	var skipped := LaunchSequence.create(_hardpoints(), "alpha", _ids(2), _profile(), 4, _drum_for(200.0), SPIN)
	_run(skipped, 1.0)
	skipped.skip("F1")
	assert_eq(skipped.fighter("F1")["phase"], LaunchSequence.Phase.RELEASED, "the skip lets it go at once")
	assert_eq(skipped.fighter("F2")["phase"], LaunchSequence.Phase.RACKED, "the wingman goes on with its own launch")
	var a: Dictionary = _in_drum(played.handoff_of("F1", PIVOT), played.drum_angle, SPIN)
	var b: Dictionary = _in_drum(skipped.state_of("F1", PIVOT), skipped.drum_angle, SPIN)
	assert_almost_eq(a["point"], b["point"], Vector3.ONE * 1e-4, "the same place on the drum")
	assert_almost_eq(a["velocity"], b["velocity"], Vector3.ONE * 1e-4, "the same velocity against the drum")
	assert_true((a["basis"] as Basis).is_equal_approx(b["basis"]), "the same attitude")
	assert_almost_eq(a["point"], Vector3(0.0, 250.5, -1875.5), Vector3.ONE * 1e-4, "door 4's release point")
	assert_almost_eq((b["basis"] as Basis) * Vector3.FORWARD, Vector3.UP, Vector3.ONE * 1e-4, "a skip goes nose first too")


func test_a_skip_under_the_spine_waits_for_clear_space() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(100.0), SPIN)
	seq.skip("F1")
	assert_eq(seq.fighter("F1")["phase"], LaunchSequence.Phase.HELD, "under the spine a skip cannot let it go")
	var log: Array[Dictionary] = _run(seq, 10.0)
	var release: Dictionary = _first(log, "release", "F1")
	assert_false(release.is_empty(), "it goes once the arm is clear")
	assert_false(_hardpoints().launch_blocked(float(release["arm"])), "never inside the sector")
	assert_almost_eq(float(release["arm"]), BLOCKED[1], SPIN * DT * 180.0 / PI + 1e-6, "the tick the arm leaves it")


func test_a_launch_inside_the_blocked_sector_holds_and_drops_on_leaving_it() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(70.0), SPIN)
	var log: Array[Dictionary] = _run(seq, 20.0)
	var hold: Dictionary = _first(log, "hold", "F1")
	var drop: Dictionary = _first(log, "drop", "F1")
	var release: Dictionary = _first(log, "release", "F1")
	assert_almost_eq(float(hold["t"]), DROP_AT_S, 1e-6, "held when its drop was due, nose out")
	assert_eq(float(seq.fighter("F1")["turn"]), 1.0, "turned before it holds")
	assert_almost_eq(float(drop["arm"]), BLOCKED[1], 0.2, "drops as the arm leaves the sector")
	assert_gt(float(seq.fighter("F1")["held_s"]), 0.0, "the hold is counted")
	assert_false(_hardpoints().launch_blocked(float(release["arm"])))


func test_a_launch_with_something_big_in_its_way_holds_until_that_is_gone() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(2), _profile(), 4, _drum_for(200.0), SPIN)
	var gone: Array[bool] = [false]
	seq.way_open = func(_bay: Dictionary, _lead_s: float) -> bool: return gone[0]
	var log: Array[Dictionary] = _run(seq, RELEASE_AT_S + 5.0)
	assert_false(_first(log, "hold", "F1").is_empty(), "held when its drop was due")
	assert_true(_first(log, "drop", "F1").is_empty())
	seq.skip("F2")
	assert_eq(seq.fighter("F2")["phase"], LaunchSequence.Phase.HELD, "a skip does not let it go into that either")
	gone[0] = true
	log = _run(seq, 5.0)
	assert_false(_first(log, "release", "F1").is_empty(), "both go once it is gone")
	assert_false(_first(log, "release", "F2").is_empty())


func test_a_drop_that_would_end_inside_the_sector_waits() -> void:
	# The arm is clear when the drop is due, but would turn into the sector before the release.
	var due_arm: float = 57.0 - 3.0  # 6.4 degrees of turn in a 0.75 s ejection
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1,
			_drum_for(due_arm - rad_to_deg(SPIN * DROP_AT_S)), SPIN)
	var log: Array[Dictionary] = _run(seq, 30.0)
	assert_false(_first(log, "hold", "F1").is_empty(), "held rather than released under the spine")
	var release: Dictionary = _first(log, "release", "F1")
	assert_false(release.is_empty())
	assert_gt(float(release["arm"]), BLOCKED[1], "let go beyond the sector")


func test_no_release_inside_a_blocked_sector_over_a_whole_wing() -> void:
	for start: float in [0.0, 40.0, 90.0, 150.0, 250.0, 330.0]:
		var hp := _hardpoints()
		var seq := LaunchSequence.create(hp, "alpha", _ids(12), _profile(), 1, _drum_for(start), SPIN)
		var log: Array[Dictionary] = _run(seq, 200.0, SPIN, true)
		var released: int = 0
		for e: Dictionary in log:
			if e["kind"] == "release":
				released += 1
				assert_false(hp.launch_blocked(float(e["arm"])), "%s let go at %.1f deg (start %.0f)" % [e["id"], e["arm"], start])
		assert_eq(released, 12, "all twelve go (start %.0f)" % start)
		assert_true(seq.finished(), "and the doors shut (start %.0f)" % start)


# A fighter let go flies straight on while the drum turns under it (its surface velocity), so a release at a sector's edge can fly
# into the frame a few seconds later (M7-T12's clearance test found one 0.9 m from the spine): the hold checks that path too.
func test_no_fighter_is_let_go_onto_a_path_that_meets_the_frame() -> void:
	var reach: float = float(_hardpoints().launch_clearance["clear_distance_m"])
	var checked: int = 0
	for start: float in range(0, 360, 15):
		var hp := _hardpoints()
		var seq := LaunchSequence.create(hp, "alpha", _ids(6), _profile(), 3, _drum_for(start), SPIN)
		for tick: int in roundi(120.0 / DT):
			var angle: float = seq.drum_angle + SPIN * DT
			for e: Dictionary in seq.advance(DT, angle, SPIN):
				if e["kind"] != "release":
					continue
				var state: Dictionary = seq.handoff_of(String(e["id"]), PIVOT)
				var from: Vector3 = (state["transform"] as Transform3D).origin - PIVOT
				var velocity: Vector3 = state["velocity"]
				for step: int in 51:
					var at: Vector3 = from + velocity * (float(step) * 0.1)
					if Vector2(at.x, at.y).length() > Vector2(from.x, from.y).length() + reach:
						break
					assert_false(hp.launch_blocked(rad_to_deg(atan2(at.y, at.x))),
							"%s (start %.0f deg) is on a path into a blocked sector %.1f s out" % [e["id"], start, step * 0.1])
				checked += 1
	assert_gte(checked, 24 * 6 - 6, "the fighters of every start were let go")


# Arm at 45 degrees: out of the sector for the whole 0.75 s drop, yet the fighter's path curves into it a few seconds later.
func test_a_drop_whose_flight_would_meet_the_frame_waits() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(45.0), SPIN)
	var log: Array[Dictionary] = _run(seq, 60.0, SPIN, true)
	assert_false(_first(log, "hold", "F1").is_empty(), "it holds although the arm is clear during the drop")
	assert_false(_first(log, "release", "F1").is_empty(), "and goes once the path is clear")


func test_the_second_wave_drops_ten_seconds_after_the_first_waves_last_release() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(12), _profile(), 1, _drum_for(200.0), 0.0)
	var log: Array[Dictionary] = _run(seq, 60.0, 0.0)
	var last_first: float = 0.0
	for i: int in range(1, 7):
		last_first = maxf(last_first, float(_first(log, "release", "F%d" % i)["t"]))
	assert_almost_eq(seq.first_wave_done_s, last_first, 1e-9)
	assert_almost_eq(float(_first(log, "drop", "F7")["t"]), last_first + 10.0, 1e-6, "10 s after the first wave")
	for i: int in range(7, 13):
		var move: Dictionary = _first(log, "move", "F%d" % i)
		var racked: Dictionary = _first(log, "racked", "F%d" % i)
		var ahead: Dictionary = _first(log, "release", "F%d" % (i - 6))
		assert_almost_eq(float(move["t"]), float(ahead["t"]), 1e-6, "F%d moves up once its rack is empty" % i)
		assert_lt(float(racked["t"]), float(_first(log, "drop", "F%d" % i)["t"]), "and is on the rack before it drops")
	var gap: float = float(_first(log, "drop", "F8")["t"]) - float(_first(log, "drop", "F7")["t"])
	assert_between(gap, 0.25 - DT, 0.5 + DT, "the second wave ripples too")


func test_after_a_hold_the_wave_ripples_out_in_order() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(3), _profile(), 1, _drum_for(70.0), SPIN)
	var log: Array[Dictionary] = _run(seq, 30.0)
	var d1: float = float(_first(log, "drop", "F1")["t"])
	var d2: float = float(_first(log, "drop", "F2")["t"])
	var d3: float = float(_first(log, "drop", "F3")["t"])
	assert_gt(d1, DROP_AT_S + 1.0, "the arm was under the spine")
	assert_true(d1 < d2 and d2 < d3, "still in order")
	assert_almost_eq(d2 - d1, 0.25, DT + 1e-6, "the least gap once they all come clear together")
	assert_almost_eq(d3 - d2, 0.25, DT + 1e-6)


func test_the_doors_fire_in_turn_along_the_arm_a_quarter_to_half_a_second_apart() -> void:
	var gaps_by_seed: Array[PackedFloat64Array] = []
	for seed_value: int in [7, 8, 7]:
		var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(6), _profile(), 1, _drum_for(200.0), 0.0, seed_value)
		var log: Array[Dictionary] = _run(seq, 12.0, 0.0)
		var last_door: int = 0
		var last_t: float = -1.0
		var gaps := PackedFloat64Array()
		for i: int in range(1, 7):
			var drop: Dictionary = _first(log, "drop", "F%d" % i)
			var door: int = int(seq.bays[seq.fighter("F%d" % i)["bay"]]["door_number"])
			assert_gt(door, last_door, "F%d fires from the next door along the arm" % i)
			if last_t >= 0.0:
				var gap: float = float(drop["t"]) - last_t
				assert_between(gap, 0.25 - DT, 0.5 + DT, "a gap of %.3f s (seed %d)" % [gap, seed_value])
				gaps.append(gap)
			last_door = door
			last_t = float(drop["t"])
		gaps_by_seed.append(gaps)
	assert_eq(gaps_by_seed[0], gaps_by_seed[2], "the same seed, the same ripple")
	assert_ne(gaps_by_seed[0], gaps_by_seed[1], "another seed, another ripple")


func test_the_ejection_is_quick() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(200.0), 0.0)
	var clear_at: float = -1.0
	var drop_at: float = -1.0
	for i: int in roundi(6.0 / DT):
		seq.advance(DT, seq.drum_angle, 0.0)
		if seq.fighter("F1")["phase"] == LaunchSequence.Phase.DROPPING and drop_at < 0.0:
			drop_at = seq.time_s
		# Its tail (5.42 m behind its middle) past the top of the door's well (4 m out from the doors' plane, r 240.5).
		var middle_out: float = seq.local_pose("F1").origin.y - 236.5
		if drop_at >= 0.0 and clear_at < 0.0 and middle_out - 5.42 > 4.0:
			clear_at = seq.time_s
	assert_gt(clear_at, 0.0)
	assert_lt(clear_at - drop_at, 0.8, "clear of its door in %.2f s" % (clear_at - drop_at))
	var bay: Dictionary = seq.bays[0]
	assert_almost_eq(seq.release_speed(bay), 61.33, 0.01, "let go at 61 m/s along the drop")


func test_the_second_row_moves_along_its_path_onto_the_rack() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(7), _profile(), 1, _drum_for(200.0), 0.0)
	var seen: Array[Vector3] = []
	for i: int in 1200:
		seq.advance(DT, seq.drum_angle, 0.0)
		if seq.fighter("F7")["phase"] == LaunchSequence.Phase.MOVING:
			seen.append(seq.local_pose("F7").origin)
	assert_gt(seen.size(), 300)
	assert_almost_eq(seen[0], Vector3(-28.0, 214.0, -1944.5), Vector3.ONE * 0.1, "from its staging point")
	assert_almost_eq(seen[-1], Vector3(0.0, 227.5, -1944.5), Vector3.ONE * 0.1, "to its rack")
	# Halfway in time is halfway along the 41.5 m path (eased at both ends): 20.75 m along its first leg.
	assert_almost_eq(seen[seen.size() / 2], Vector3(-7.25, 214.0, -1944.5), Vector3(0.5, 0.01, 0.01), "halfway along the path")


func test_a_door_slides_open_for_its_fighter_and_shuts_after() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(200.0), 0.0)
	assert_eq(seq.door_share(0), 0.0, "shut")
	var log: Array[Dictionary] = _run(seq, 1.5, 0.0)
	assert_almost_eq(seq.door_share(0), 0.5, 0.02, "half way back, half way through its 3 s (eased)")
	assert_eq(seq.door_share(1), 0.0, "a door with no fighter stays shut")
	log.append_array(_run(seq, 1.5 + DT, 0.0))
	assert_eq(seq.door_share(0), 1.0, "fully back at door_open_s")
	log.append_array(_run(seq, 20.0, 0.0, true))
	assert_eq(seq.door_share(0), 0.0, "and shut again")
	var closing: Dictionary = _first(log, "door_closing", "")
	assert_almost_eq(float(closing["t"]), RELEASE_AT_S + 2.0 + DT, 1e-6, "closing door_close_after_s after the release (its first tick)")
	assert_almost_eq(float(_first(log, "door_closed", "")["t"]), RELEASE_AT_S + 2.0 + 3.0, 1e-6)
	assert_true(seq.finished())


func test_a_rebase_moves_nothing_in_the_drums_frame() -> void:
	var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile(), 1, _drum_for(200.0), SPIN)
	_run(seq, 4.0)
	var station := Transform3D(Basis.IDENTITY, Vector3(1200.0, -40.0, 300.0))
	var shift := Vector3(-4000.0, 0.0, 2500.0)
	var state: Dictionary = seq.state_of("F1", PIVOT)
	var before: Vector3 = station * (state["transform"] as Transform3D).origin
	var after: Vector3 = station.translated(shift) * (state["transform"] as Transform3D).origin
	assert_almost_eq(after - before, shift, Vector3.ONE * 1e-6, "the fighter moves exactly with the station")
	assert_eq(seq.state_of("F1", PIVOT)["velocity"], state["velocity"], "and its velocity is untouched")


func test_a_launch_says_when_each_fighter_goes_and_when_it_is_over() -> void:
	# Some of them wait under the spine. The forecast's steps are coarser than the game's: well under a second, the least the pilot is told.
	for angle: float in [0.0, 1.5, 3.0, 4.5]:
		var seq := LaunchSequence.create(_hardpoints(), "alpha", _ids(8), _profile(), 1, angle, SPIN)
		var first: LaunchForecast = LaunchForecast.of(seq, "F1")
		var last: LaunchForecast = LaunchForecast.of(seq, "F8")
		var over: LaunchForecast = LaunchForecast.of(seq)
		assert_false(over.work(), "a long launch is worked out over several ticks")
		assert_eq(over.at_s, INF, "with no answer until then")
		for forecast: LaunchForecast in [first, last, over]:
			for tick: int in 600:
				if forecast.work():
					break
		assert_eq(seq.time_s, 0.0, "asking moves nothing")
		assert_eq(seq.fighter("F1")["phase"], LaunchSequence.Phase.RACKED)
		var went: Dictionary = {}
		while not seq.finished() and seq.time_s < 200.0:
			seq.advance(DT, seq.drum_angle + SPIN * DT, SPIN)
			for id: String in ["F1", "F8"]:
				if seq.fighter(id)["phase"] == LaunchSequence.Phase.RELEASED and not went.has(id):
					went[id] = seq.time_s
		assert_almost_eq(first.at_s, float(went["F1"]), 0.4, "the first, the drum at %.1f" % angle)
		assert_almost_eq(last.at_s, float(went["F8"]), 0.4, "the last, the drum at %.1f" % angle)
		assert_almost_eq(over.at_s, seq.time_s, 0.4, "the doors shut, the drum at %.1f" % angle)
	var nobody: LaunchForecast = LaunchForecast.of(LaunchSequence.create(_hardpoints(), "alpha", _ids(1), _profile()), "nobody")
	assert_true(nobody.ready)
	assert_eq(nobody.at_s, INF)
