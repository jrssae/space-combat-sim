extends "res://tests/integration/test_launch_bay.gd"
## The cobra-bay launch tests on the reference Babylon 5 (`StationModel.REFERENCE`): its hatches opened onto a hall, the doors'
## leaves in them and the racks under them. Skipped while that station is not generated.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	var why: String = StationModel.problem(StationModel.id_of(StationModel.REFERENCE))
	return false if why.is_empty() else "the reference station: %s" % why


func before_each() -> void:
	station_model = StationModel.REFERENCE
	super()


func test_the_reference_station_stands() -> void:
	await _start()
	assert_eq(station.asset_id, StationModel.id_of(StationModel.REFERENCE), "the launches run on the reference model")


func test_the_arm_turns_the_fighter_about_its_bearing_under_a_still_tower_and_the_bay_goes_red_while_the_doors_are_open() -> void:
	await _start()
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	var bay_name: String = "cobra_bay_alpha_3"
	var index: int = -1
	for k: int in seq.bays.size():
		if seq.bays[k]["name"] == bay_name:
			index = k
	await _ticks(1)
	var hall: StationLaunchHall = main.launches.launch_hall()
	assert_not_null(hall, "the director found the bay's props")
	assert_eq(hall.arm_count(), 48, "a carriage and its arm for each fighter, two a door")
	assert_true(main.launches.hall_light.interior_only, "the bay's light stays inside it, off the hull and the shut doors")
	var up: Transform3D = hall.arm_transform(bay_name)
	var rest: Transform3D = hall.carriage_transform(bay_name)
	var pivot_m: Array = station.hardpoints.cobra_arm["turn_pivot_m"]
	var pivot := Vector3(0.0, float(pivot_m[0]), float(pivot_m[1]))
	assert_gt(pivot.z, 1.0, "the layout names the arm's bearing, behind the fighter")
	var turned_red: bool = false
	for tick: int in 400:
		await _ticks(1)
		assert_almost_eq(hall.arm_share(bay_name, 1), seq.arm_share(index, 1), 1e-6, "the drawn arm follows the sequence")
		assert_almost_eq(hall.carriage_transform(bay_name).origin, rest.origin, Vector3.ONE * 1e-4, "its tower stands still")
		assert_almost_eq(hall.arm_transform(bay_name) * pivot, up * pivot, Vector3.ONE * 1e-4, "the arm turns about its bearing")
		if seq.door_share(index) > 0.0:
			turned_red = turned_red or hall.is_open("top")
		if seq.fighter(main.combatant.display_name)["phase"] == LaunchSequence.Phase.DROPPING:
			break
	assert_true(turned_red, "red once its doors open")
	assert_eq(main.launches.hall_light.color, StationLaunchHall.LIGHT_OPEN)
	assert_false(LightRig.of(main.launches).has_emitter(hall.light_white), "no white light while the doors are open")
	var down: Transform3D = hall.arm_transform(bay_name)
	assert_almost_eq(down.basis * Vector3.UP, up.basis * Vector3.BACK, Vector3.ONE * 1e-4, "a quarter turn: the arm from over the back to fore of it")
	var bay: Dictionary = seq.bays[index]
	var moved: Vector3 = seq.local_pose(main.combatant.display_name).origin - (bay["rail_start"] as Vector3)
	assert_almost_eq(LaunchSequence.door_frame(bay).basis.inverse() * moved, Vector3(0.0, pivot.y + pivot.z, pivot.z - pivot.y),
			Vector3.ONE * 0.05, "the fighter turned about the bearing with its arm: lower and aft of where it hung")
	assert_true(await _until(func() -> bool: return hall.grip_share(bay_name) == 1.0, 60), "the grip opens as the fighter drops")
	assert_true(await _until(func() -> bool: return seq.finished(), 1200), "the launch ends")
	assert_false(hall.is_open("top"), "its doors shut, the bay is red and white again")
	assert_eq(hall.arm_share(bay_name), 0.0, "the arm back up")
	assert_eq(hall.grip_share(bay_name), 0.0, "its grip shut for the next fighter")
	assert_almost_eq(hall.arm_transform(bay_name).origin, up.origin, Vector3.ONE * 1e-3, "its arm back over the door")
	await _ticks(2)
	assert_null(main.launches.hall_light, "the bay's light goes out with the launch")


func test_the_track_brings_the_second_wave_over_the_doors() -> void:
	await _start()
	var hall: StationLaunchHall = main.launches.launch_hall()
	var bay_name: String = "cobra_bay_beta_3"
	var bay: Dictionary = station.hardpoints.bay(bay_name)
	var arm: String = bay["arm"]
	assert_true(bool(bay.get("conveyor", false)), "the reference's bays launch from a track")
	var first: Transform3D = hall.carriage_transform(bay_name, 1)
	var second: Transform3D = hall.carriage_transform(bay_name, 2)
	assert_almost_eq((second.origin - first.origin).length(), float(station.hardpoints.cobra_arm["slot_pitch_m"]), 1e-3,
			"the second wave's carriage a slot aft of the first's")
	assert_eq(main.launches.launch_wing("beta", 12), "", "a full wing from the next arm")
	var seq: LaunchSequence = main.launches.launches[-1]["seq"]
	assert_true(await _until(func() -> bool: return seq.track_share() > 0.0, 3600), "the track moves once the first wave has gone")
	assert_true(seq.first_wave_done_s >= 0.0, "not before")
	assert_true(await _until(func() -> bool: return hall.track_share(arm) == 1.0, 900), "a whole slot")
	assert_almost_eq(hall.carriage_transform(bay_name, 2).origin, first.origin, Vector3.ONE * 1e-3, "over the door")
