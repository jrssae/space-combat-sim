extends LaunchSequenceCase
## The two rows of a Cobra hall laid out as the reference Babylon 5's (`station_ref_cobra`): the second row stored straight under
## the rack waits there while the first turns and launches, then slides out onto the rack and launches through the same door.

const DOOR_R: float = 657.0
const HANG_R: float = 647.0
const STAGE_R: float = 627.0
const RELEASE_R: float = 665.0
const PITCH_M: float = 33.5


# The top arm with the reference's radii: one door, its rack 10 m under it, the store 20 m under the rack.
func _two_row_hardpoints() -> StationHardpoints:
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
				"staging": [0.0, STAGE_R, z], "staging_path": [[0.0, STAGE_R, z], [0.0, HANG_R, z]]})
	var hp := StationHardpoints.from_manifest({"hardpoints": {"spin_rad_s": SPIN, "cobra_bays": bays,
			"cobra_arm": {"arms": [{"name": "top", "wing": "alpha", "angle_deg": ARM_DEG, "bays": names}], "door_floor_r": DOOR_R,
					"hang_r": HANG_R, "release_r": RELEASE_R, "door_depth_m": 3.06, "door_half_m": [20.1, 12.06], "pitch_m": PITCH_M,
					"hall": {"ceiling_r": 632.0, "floor_r": DOOR_R}},
			"launch_clearance": {"blocked_sectors_deg": [BLOCKED], "clear_distance_m": 260.0, "margin_deg": 10.0},
			"main_docking_bay": {"name": "main_docking_bay", "body": "drum"}, "cargo_bay": {"name": "cargo_bay", "body": "frame"},
			"grid_mounts": [], "lights": [], "tour_points": [], "damage_sections": []}})
	assert_true(hp.valid, hp.error)
	return hp


func test_the_second_row_waits_under_the_rack_until_the_first_has_gone() -> void:
	var seq := LaunchSequence.create(_two_row_hardpoints(), "alpha", _ids(7), _profile(), 1, _drum_for(200.0), 0.0)
	var rack: Vector3 = seq.local_pose("F1").origin
	var stored: Vector3 = seq.local_pose("F7").origin
	assert_eq(seq.fighter("F7")["bay"], seq.fighter("F1")["bay"], "behind the same door")
	assert_almost_eq(stored, Vector3(rack.x, STAGE_R, rack.z), Vector3.ONE * 1e-4, "stored straight under the rack, 20 m deeper")
	assert_almost_eq(seq.local_pose("F7").basis * Vector3.UP, Vector3(0.0, -1.0, 0.0), Vector3.ONE * 1e-6, "racked as the first row is")
	var first_gone: float = -1.0
	var moved: float = -1.0
	for i: int in 1200:
		seq.advance(DT, seq.drum_angle, 0.0)
		if first_gone < 0.0 and seq.fighter("F1")["phase"] == LaunchSequence.Phase.RELEASED:
			first_gone = seq.time_s
		if moved < 0.0 and seq.fighter("F7")["phase"] != LaunchSequence.Phase.STAGED:
			moved = seq.time_s
			break
		assert_almost_eq(seq.local_pose("F7").origin, stored, Vector3.ONE * 1e-4, "still in the store")
	assert_gt(first_gone, 0.0, "the first row launched")
	assert_gte(moved, first_gone, "the second row moves only once the rack is empty")


func test_the_second_row_slides_straight_out_onto_the_rack_and_launches_through_the_same_door() -> void:
	var seq := LaunchSequence.create(_two_row_hardpoints(), "alpha", _ids(7), _profile(), 1, _drum_for(200.0), 0.0)
	var rack: Vector3 = seq.local_pose("F1").origin
	var radii: Array[float] = []
	var phases: Array[int] = []
	var released: bool = false
	for i: int in 3000:
		seq.advance(DT, seq.drum_angle, 0.0)
		var f7: Dictionary = seq.fighter("F7")
		if phases.is_empty() or phases[-1] != int(f7["phase"]):
			phases.append(int(f7["phase"]))
		if f7["phase"] == LaunchSequence.Phase.MOVING:
			var at: Vector3 = seq.local_pose("F7").origin
			assert_almost_eq(Vector2(at.x, at.z), Vector2(rack.x, rack.z), Vector2.ONE * 1e-4, "straight out, between the rack's arms")
			radii.append(at.y)
		if f7["phase"] == LaunchSequence.Phase.RELEASED:
			released = true
			break
	assert_true(released, "the second row launched")
	assert_gt(radii.size(), 300, "its move takes the profile's row_move_s")
	assert_almost_eq(radii[0], STAGE_R, 0.1, "from the store")
	assert_almost_eq(radii[-1], HANG_R, 0.1, "onto the rack")
	for k: int in range(1, radii.size()):
		assert_gte(radii[k], radii[k - 1] - 1e-6, "outward all the way")
	var names: Array[int] = [LaunchSequence.Phase.STAGED, LaunchSequence.Phase.MOVING, LaunchSequence.Phase.RACKED,
			LaunchSequence.Phase.ROTATING]
	assert_eq(str(phases.slice(0, 4)), str(names), "stored, sliding, racked, turning nose out")
	assert_eq(phases[-1], LaunchSequence.Phase.RELEASED)
	assert_true(phases.has(LaunchSequence.Phase.DROPPING), "then dropped through the door")


func test_each_row_drops_through_the_fully_open_door() -> void:
	var seq := LaunchSequence.create(_two_row_hardpoints(), "alpha", _ids(7), _profile(), 1, _drum_for(200.0), 0.0)
	var index: int = int(seq.fighter("F1")["bay"])
	var dropped: Dictionary = {}
	for i: int in 3000:
		seq.advance(DT, seq.drum_angle, 0.0)
		for id: String in ["F1", "F7"]:
			if seq.fighter(id)["phase"] == LaunchSequence.Phase.DROPPING:
				dropped[id] = true
				assert_eq(seq.door_share(index), 1.0, "%s drops through the open door" % id)
		if seq.finished():
			break
	assert_eq(dropped.keys().size(), 2, "both rows dropped through the same door")
	assert_eq(seq.door_share(index), 0.0, "shut after the second")


func test_the_launch_arm_turns_with_its_fighter_and_is_back_up_before_the_second_row_arrives() -> void:
	var seq := LaunchSequence.create(_two_row_hardpoints(), "alpha", _ids(7), _profile(), 1, _drum_for(200.0), 0.0)
	var index: int = int(seq.fighter("F1")["bay"])
	var row_move_s: float = _profile().row_move_s
	assert_eq(seq.arm_share(index), 0.0, "up, holding the stored fighter")
	var down_at_drop: bool = false
	var up_when_racked: bool = false
	var downs: int = 0
	var was_down: bool = false
	for i: int in 3000:
		seq.advance(DT, seq.drum_angle, 0.0)
		var share: float = seq.arm_share(index)
		var f1: Dictionary = seq.fighter("F1")
		if f1["phase"] == LaunchSequence.Phase.ROTATING:
			assert_almost_eq(share, smoothstep(0.0, 1.0, float(f1["turn"])), 1e-6, "turning with the fighter")
		if f1["phase"] == LaunchSequence.Phase.DROPPING:
			down_at_drop = share == 1.0
		var f7: Dictionary = seq.fighter("F7")
		if f7["phase"] == LaunchSequence.Phase.MOVING and seq.time_s - float(f7["step_since"]) > 0.5 * row_move_s + DT:
			assert_eq(share, 0.0, "back up before the second fighter is halfway onto the rack")
		if f7["phase"] == LaunchSequence.Phase.RACKED and float(f7["turn"]) == 0.0:
			up_when_racked = share == 0.0
		if share == 1.0 and not was_down:
			downs += 1
		was_down = share == 1.0
		if seq.finished():
			break
	assert_true(down_at_drop, "down while its fighter drops")
	assert_true(up_when_racked, "up to take the second row's fighter")
	assert_eq(downs, 2, "down once for each row")
