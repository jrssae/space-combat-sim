extends LaunchSequenceCase
## The two waves of a Cobra bay laid out as the reference Babylon 5's (`station_ref_cobra`): each fighter in its carriage on the
## arm's track, the second wave a slot aft of its door. It waits there while the first wave turns and launches; once the whole
## first wave has gone and its arms are back up, the track moves forward a slot as a conveyor and the second wave launches through
## the same doors.

const DOOR_R: float = 657.0
const HANG_R: float = 649.5
const RELEASE_R: float = 666.5
const PITCH_M: float = 33.5
const SLOT_M: float = 16.75


# The top arm with the reference's radii: six doors, each fighter hanging 7.5 m over its door, the second wave a slot aft.
func _track_hardpoints() -> StationHardpoints:
	var bays: Array = []
	var names: Array = []
	for n: int in range(1, 7):
		var z: float = -3826.0 + PITCH_M * (n - 1)
		var bay_name: String = "cobra_bay_alpha_%d" % n
		names.append(bay_name)
		bays.append({"name": bay_name, "wing": "alpha", "arm": "top", "door_number": n, "body": "drum", "door": [0.0, DOOR_R, z],
				"door_half_m": [20.1, 12.06], "normal": [0.0, 1.0, 0.0], "across": [1.0, 0.0, 0.0], "rail_start": [0.0, HANG_R, z],
				"rail_end": [0.0, DOOR_R, z], "release": [0.0, RELEASE_R, z], "release_direction": [0.0, 1.0, 0.0],
				"surface_velocity": [-SPIN * RELEASE_R, 0.0, 0.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, -1.0, 0.0],
				"leaves": [{"leaf": "r", "slide": [1.0, 0.0, 0.0], "travel_m": 22.5, "reach_m": 2.2},
						{"leaf": "l", "slide": [-1.0, 0.0, 0.0], "travel_m": 22.5, "reach_m": 2.2}],
				"staging": [0.0, HANG_R, z + SLOT_M], "staging_path": [[0.0, HANG_R, z + SLOT_M], [0.0, HANG_R, z]], "conveyor": true})
	var hp := StationHardpoints.from_manifest({"hardpoints": {"spin_rad_s": SPIN, "cobra_bays": bays,
			"cobra_arm": {"arms": [{"name": "top", "wing": "alpha", "angle_deg": ARM_DEG, "bays": names}], "door_floor_r": DOOR_R,
					"hang_r": HANG_R, "release_r": RELEASE_R, "door_depth_m": 3.06, "door_half_m": [20.1, 12.06],
					"well_half_m": [11.0, 12.06], "pitch_m": PITCH_M, "slot_pitch_m": SLOT_M, "hall": {"ceiling_r": 639.5, "floor_r": DOOR_R}},
			"launch_clearance": {"blocked_sectors_deg": [BLOCKED], "clear_distance_m": 260.0, "margin_deg": 10.0},
			"main_docking_bay": {"name": "main_docking_bay", "body": "drum"}, "cargo_bay": {"name": "cargo_bay", "body": "frame"},
			"grid_mounts": [], "lights": [], "tour_points": [], "damage_sections": []}})
	assert_true(hp.valid, hp.error)
	return hp


func _launch(count: int) -> LaunchSequence:
	return LaunchSequence.create(_track_hardpoints(), "alpha", _ids(count), _profile(), 1, _drum_for(200.0), 0.0)


func test_the_second_wave_waits_aft_of_its_door_until_the_whole_first_wave_has_gone() -> void:
	var seq := _launch(12)
	var rack: Vector3 = seq.local_pose("F1").origin
	var stored: Vector3 = seq.local_pose("F7").origin
	assert_eq(seq.fighter("F7")["bay"], seq.fighter("F1")["bay"], "launched through the same door")
	assert_almost_eq(stored, rack + Vector3(0.0, 0.0, SLOT_M), Vector3.ONE * 1e-4, "a slot aft on the track, at the same height")
	assert_almost_eq(seq.local_pose("F7").basis * Vector3.UP, Vector3(0.0, -1.0, 0.0), Vector3.ONE * 1e-6, "held as the first wave is")
	var moved: float = -1.0
	for i: int in 3000:
		seq.advance(DT, seq.drum_angle, 0.0)
		var waiting: int = 0
		for k: int in range(7, 13):
			if seq.fighter("F%d" % k)["phase"] == LaunchSequence.Phase.STAGED:
				waiting += 1
		if waiting < 6:
			moved = seq.time_s
			assert_eq(waiting, 0, "the track moves the whole second wave at once")
			break
		assert_almost_eq(seq.local_pose("F7").origin, stored, Vector3.ONE * 1e-4, "still in its slot")
		assert_eq(seq.track_share(), 0.0, "the track at rest")
	assert_gt(seq.first_wave_done_s, 0.0, "the first wave launched")
	assert_almost_eq(moved, seq.first_wave_done_s + LaunchSequence.ARM_RETURN_S, DT + 1e-6, "once its arms are back up")


func test_the_track_slides_the_second_wave_forward_over_its_door_and_it_launches_through_it() -> void:
	var seq := _launch(12)
	var rack: Vector3 = seq.local_pose("F1").origin
	var along: Array[float] = []
	var phases: Array[int] = []
	var released: bool = false
	for i: int in 4000:
		seq.advance(DT, seq.drum_angle, 0.0)
		var f7: Dictionary = seq.fighter("F7")
		if phases.is_empty() or phases[-1] != int(f7["phase"]):
			phases.append(int(f7["phase"]))
		if f7["phase"] == LaunchSequence.Phase.MOVING:
			var at: Vector3 = seq.local_pose("F7").origin
			assert_almost_eq(Vector2(at.x, at.y), Vector2(rack.x, rack.y), Vector2.ONE * 1e-4, "along the track, at the hang point's height")
			assert_almost_eq(seq.track_share(), (at.z - rack.z - SLOT_M) / -SLOT_M, 1e-4, "the track carries it")
			along.append(at.z)
		if f7["phase"] == LaunchSequence.Phase.RELEASED:
			released = true
			break
	assert_true(released, "the second wave launched")
	assert_gt(along.size(), 300, "its move takes the profile's row_move_s")
	assert_almost_eq(along[0], rack.z + SLOT_M, 0.1, "from its slot aft of the door")
	assert_almost_eq(along[-1], rack.z, 0.1, "onto the door")
	for k: int in range(1, along.size()):
		assert_lte(along[k], along[k - 1] + 1e-6, "forward all the way")
	assert_eq(seq.track_share(), 1.0, "the track a slot forward")
	var names: Array[int] = [LaunchSequence.Phase.STAGED, LaunchSequence.Phase.MOVING, LaunchSequence.Phase.RACKED,
			LaunchSequence.Phase.ROTATING]
	assert_eq(str(phases.slice(0, 4)), str(names), "waiting, sliding, over its door, turning nose out")
	assert_true(phases.has(LaunchSequence.Phase.DROPPING), "then dropped through the door")


func test_each_wave_drops_through_the_fully_open_door() -> void:
	var seq := _launch(7)
	var index: int = int(seq.fighter("F1")["bay"])
	var dropped: Dictionary = {}
	for i: int in 4000:
		seq.advance(DT, seq.drum_angle, 0.0)
		for id: String in ["F1", "F7"]:
			if seq.fighter(id)["phase"] == LaunchSequence.Phase.DROPPING:
				dropped[id] = true
				assert_eq(seq.door_share(index), 1.0, "%s drops through the open door" % id)
		if seq.finished():
			break
	assert_eq(dropped.keys().size(), 2, "both waves dropped through the same door")
	assert_eq(seq.door_share(index), 0.0, "shut after the second")


func test_each_carriages_arm_turns_with_its_own_fighter_and_the_first_is_up_before_the_track_moves() -> void:
	var seq := _launch(7)
	var index: int = int(seq.fighter("F1")["bay"])
	assert_eq(seq.arm_share(index, 1), 0.0, "up, holding the stored fighter")
	var downs: Array[int] = [0, 0]
	var was_down: Array[bool] = [false, false]
	var checked_move: bool = false
	for i: int in 4000:
		seq.advance(DT, seq.drum_angle, 0.0)
		var f1: Dictionary = seq.fighter("F1")
		var f7: Dictionary = seq.fighter("F7")
		if f1["phase"] == LaunchSequence.Phase.ROTATING:
			assert_almost_eq(seq.arm_share(index, 1), smoothstep(0.0, 1.0, float(f1["turn"])), 1e-6, "turning with its fighter")
		if f1["phase"] == LaunchSequence.Phase.DROPPING:
			assert_eq(seq.arm_share(index, 1), 1.0, "down while its fighter drops")
		if f7["phase"] != LaunchSequence.Phase.RELEASED and float(f7["turn"]) == 0.0:
			assert_eq(seq.arm_share(index, 2), 0.0, "the second carriage's arm up until its own fighter turns")
		if f7["phase"] == LaunchSequence.Phase.MOVING and not checked_move:
			checked_move = true
			assert_eq(seq.arm_share(index, 1), 0.0, "the first carriage's arm back up before the track moves")
		for w: int in 2:
			var down: bool = seq.arm_share(index, w + 1) == 1.0
			if down and not was_down[w]:
				downs[w] += 1
			was_down[w] = down
		if seq.finished():
			break
	assert_true(checked_move, "the track moved")
	assert_eq(downs, [1, 1] as Array[int], "each carriage's arm down once, for its own fighter")


func test_each_carriages_grip_holds_its_fighter_through_the_turn_and_opens_as_it_drops() -> void:
	var seq := _launch(7)
	var index: int = int(seq.fighter("F1")["bay"])
	var opened_at: float = -1.0
	for i: int in 4000:
		seq.advance(DT, seq.drum_angle, 0.0)
		var f1: Dictionary = seq.fighter("F1")
		match int(f1["phase"]):
			LaunchSequence.Phase.RACKED, LaunchSequence.Phase.ROTATING, LaunchSequence.Phase.HELD:
				assert_eq(seq.grip_share(index, 1), 0.0, "holding by the cockpit until the drop")
			LaunchSequence.Phase.DROPPING:
				if seq.grip_share(index, 1) == 1.0 and opened_at < 0.0:
					opened_at = seq.time_s - float(f1["drop_start"])
			LaunchSequence.Phase.RELEASED:
				assert_eq(seq.grip_share(index, 1), seq.arm_share(index, 1), "shutting as the arm swings back up")
		if seq.fighter("F7")["phase"] != LaunchSequence.Phase.DROPPING and seq.fighter("F7")["phase"] != LaunchSequence.Phase.RELEASED:
			assert_eq(seq.grip_share(index, 2), 0.0, "the second carriage's grip shut until its own fighter drops")
		if seq.finished():
			break
	assert_between(opened_at, 0.0, LaunchSequence.GRIP_OPEN_S + 0.02, "open within the drop's first moments")
	assert_eq(seq.grip_share(index, 1), 0.0, "shut again once the arm is up")


func test_each_fighter_launches_from_the_place_it_is_given_and_a_second_row_alone_needs_no_first() -> void:
	var seq := LaunchSequence.create(_track_hardpoints(), "alpha", _ids(3), _profile(), 1, _drum_for(200.0), 0.0, 0, PackedInt32Array([2, 7, 10]))
	assert_eq(seq.fighters.map(func(f: Dictionary) -> Array: return [f["bay"], f["wave"], f["k"]]), [[2, 1, 0], [1, 2, 0], [4, 2, 1]],
			"and no gap is left for the empty racks")
	var alone := LaunchSequence.create(_track_hardpoints(), "alpha", _ids(2), _profile(), 1, _drum_for(200.0), 0.0, 0, PackedInt32Array([8, 9]))
	var gone_s: float = -1.0
	for i: int in 4000:
		alone.advance(DT, alone.drum_angle, 0.0)
		if gone_s < 0.0 and alone.fighters.all(func(f: Dictionary) -> bool: return f["phase"] == LaunchSequence.Phase.RELEASED):
			gone_s = alone.time_s
		if alone.finished():
			break
	assert_true(alone.finished(), alone.describe())
	assert_between(gone_s, LaunchSequence.ARM_RETURN_S, 40.0)
