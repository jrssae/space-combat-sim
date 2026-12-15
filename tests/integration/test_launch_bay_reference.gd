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


func test_the_launch_arm_turns_the_fighter_and_the_hall_goes_red_while_the_doors_are_open() -> void:
	await _start()
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	var bay_name: String = "cobra_bay_alpha_3"
	var index: int = -1
	for k: int in seq.bays.size():
		if seq.bays[k]["name"] == bay_name:
			index = k
	await _ticks(1)
	var hall: StationLaunchHall = main.launches.launch_hall()
	assert_not_null(hall, "the director found the hall's props")
	assert_eq(hall.arm_count(), 24, "an arm over each of the 24 doors")
	var up: Transform3D = hall.arm_transform(bay_name)
	var turned_red: bool = false
	for tick: int in 400:
		await _ticks(1)
		assert_almost_eq(hall.arm_share(bay_name), seq.arm_share(index), 1e-6, "the drawn arm follows the sequence")
		if seq.door_share(index) > 0.0:
			turned_red = turned_red or hall.is_open("top")
		if seq.fighter(main.combatant.display_name)["phase"] == LaunchSequence.Phase.DROPPING:
			break
	assert_true(turned_red, "red once its doors open")
	assert_eq(main.launches.hall_light.color, LaunchDirector.HALL_LIGHT_OPEN)
	var down: Transform3D = hall.arm_transform(bay_name)
	assert_almost_eq(down.origin, up.origin, Vector3.ONE * 1e-4, "it turns about the rack's hang point")
	assert_almost_eq(down.basis * Vector3.UP, up.basis * Vector3.BACK, Vector3.ONE * 1e-4, "a quarter turn: the boom from under the belly to behind it")
	assert_true(await _until(func() -> bool: return seq.finished(), 1200), "the launch ends")
	assert_false(hall.is_open("top"), "its doors shut, the hall is white and red again")
	assert_eq(hall.arm_share(bay_name), 0.0, "the arm back up")
	await _ticks(2)
	assert_null(main.launches.hall_light, "the hall's light goes out with the launch")
