class_name LaunchSequenceCase
extends GutTest
## The shared arm of the launch sequence's tests, laid out as the generator lays out the top (Alpha) arm: the drum's
## spin and pivot, the first wave's timings and the helpers that build and run a sequence.

const DT: float = 1.0 / 60.0
const SPIN: float = 0.148
const PIVOT := Vector3(0.0, 0.0, -1000.0)
## The generator's blocked sector over the arms (T05) and the top arm's angle.
const BLOCKED := [57.0, 123.5]
const ARM_DEG: float = 90.0
## First-wave timings with the profile below: the turn from 2 s to 4 s, the ejection from 4 s, the release at 4.75 s; 23 m of rail.
const DROP_AT_S: float = 4.0
const DROP_S: float = 0.75
const RELEASE_AT_S: float = 4.75
const RAIL_M: float = 23.0


func _hardpoints() -> StationHardpoints:
	var bays: Array = []
	var names: Array = []
	for n: int in range(1, 7):
		var z: float = -1944.5 + 23.0 * (n - 1)
		var bay_name: String = "cobra_bay_alpha_%d" % n
		names.append(bay_name)
		bays.append({"name": bay_name, "wing": "alpha", "arm": "top", "door_number": n, "body": "drum", "door": [0.0, 236.5, z],
				"door_half_m": [10.0, 7.0], "normal": [0.0, 1.0, 0.0], "across": [1.0, 0.0, 0.0], "rail_start": [0.0, 227.5, z],
				"rail_end": [0.0, 236.5, z], "release": [0.0, 244.5, z], "release_direction": [0.0, 1.0, 0.0],
				"surface_velocity": [-36.186, 0.0, 0.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, -1.0, 0.0],
				"leaves": [{"leaf": "r", "slide": [1.0, 0.0, 0.0], "travel_m": 11.3, "reach_m": 1.1},
						{"leaf": "l", "slide": [-1.0, 0.0, 0.0], "travel_m": 11.3, "reach_m": 1.1}],
				"staging": [-28.0, 214.0, z], "staging_path": [[-28.0, 214.0, z], [0.0, 214.0, z], [0.0, 227.5, z]]})
	var hp := StationHardpoints.from_manifest({"hardpoints": {"spin_rad_s": SPIN, "cobra_bays": bays,
			"cobra_arm": {"arms": [{"name": "top", "wing": "alpha", "angle_deg": ARM_DEG, "bays": names}], "door_floor_r": 236.5,
					"hang_r": 227.5, "release_r": 244.5, "door_depth_m": 4.0, "door_half_m": [10.0, 7.0], "pitch_m": 23.0,
					"hall": {"ceiling_r": 219.0, "floor_r": 236.5}},
			"launch_clearance": {"blocked_sectors_deg": [BLOCKED], "clear_distance_m": 260.0, "margin_deg": 10.0},
			"main_docking_bay": {"name": "main_docking_bay", "body": "drum"}, "cargo_bay": {"name": "cargo_bay", "body": "frame"},
			"grid_mounts": [], "lights": [], "tour_points": [], "damage_sections": []}})
	assert_true(hp.valid, hp.error)
	return hp


func _profile() -> LaunchProfile:
	var made: Dictionary = LaunchProfile.from_dict({"door_open_s": 3.0, "door_close_s": 3.0, "door_close_after_s": 2.0,
			"drop_s": 0.75, "stagger_min_s": 0.25, "stagger_max_s": 0.5, "wave_gap_s": 10.0, "row_move_s": 6.0, "rotate_after_s": 2.0, "rotate_s": 2.0,
			"release_extra_m": 6.0, "stored_pose": {"forward": [0, 0, -1], "up": [0, -1, 0]},
			"launch_pose": {"forward": [0, 1, 0], "up": [0, 0, -1]}})
	assert_true(bool(made["ok"]), str(made.get("error", "")))
	return made["profile"]


func _ids(count: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i: int in count:
		out.append("F%d" % (i + 1))
	return out


# The drum angle (radians) that puts the top arm at `arm_deg`.
func _drum_for(arm_deg: float) -> float:
	return deg_to_rad(arm_deg - ARM_DEG)


# Runs `seq` for `seconds` with the drum turning from where it stands; every event with its time.
func _run(seq: LaunchSequence, seconds: float, spin: float = SPIN, until_done: bool = false) -> Array[Dictionary]:
	var log: Array[Dictionary] = []
	var ticks: int = roundi(seconds / DT)
	for i: int in ticks:
		var angle: float = seq.drum_angle + spin * DT
		for e: Dictionary in seq.advance(DT, angle, spin):
			e["t"] = seq.time_s
			e["arm"] = seq.arm_angle_now()
			log.append(e)
		for f: Dictionary in seq.fighters:
			if f["phase"] == LaunchSequence.Phase.DROPPING:
				assert_false(seq.blocked_now(), "%s drops inside a blocked sector at %.2f deg" % [f["id"], seq.arm_angle_now()])
		if until_done and seq.finished():
			break
	return log


func _first(log: Array[Dictionary], kind: String, id: String) -> Dictionary:
	for e: Dictionary in log:
		if e["kind"] == kind and e["id"] == id:
			return e
	return {}


# A state put back in the drum's frame: the point against the drum's axis and the velocity against the turning drum.
func _in_drum(state: Dictionary, drum_angle: float, spin: float) -> Dictionary:
	var turn := Basis(Vector3.BACK, drum_angle)
	var arm: Vector3 = (state["transform"] as Transform3D).origin - PIVOT
	var relative: Vector3 = (state["velocity"] as Vector3) - Vector3(0.0, 0.0, spin).cross(arm)
	return {"point": turn.inverse() * arm, "velocity": turn.inverse() * relative,
			"basis": turn.inverse() * (state["transform"] as Transform3D).basis}
