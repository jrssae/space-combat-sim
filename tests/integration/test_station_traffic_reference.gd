extends "res://tests/integration/test_station_traffic.gd"
## The docking bay's traffic on the reference Babylon 5 (`StationModel.REFERENCE`): civilians in and out through its inner doors,
## and the bay behind them, the model's own tunnel. The cargo bay (pods only there) and the Cobra scramble have their own files.
## Skipped while that station is not generated.

var _model_before: Variant = null


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	var why: String = StationModel.problem(StationModel.id_of(StationModel.REFERENCE))
	return false if why.is_empty() else "the reference station: %s" % why


func before_each() -> void:
	_model_before = Settings.get_value(StationModel.SETTING)
	Settings.set_value(StationModel.SETTING, StationModel.REFERENCE)
	StationModel.reset()
	DockingBayFit.reset()
	super()


func after_each() -> void:
	super()
	Settings.set_value(StationModel.SETTING, _model_before)
	StationModel.reset()
	DockingBayFit.reset()


func test_a_freighter_backs_in_and_the_cargo_pods_carry_its_first_block_into_the_cargo_bay() -> void:
	pass_test("the reference model's cargo bay is its own task")


func test_a_freighter_sent_to_shelter_mid_unload_keeps_the_blocks_moved() -> void:
	pass_test("the reference model's cargo bay is its own task")


func test_a_freighter_on_its_way_in_gives_way_to_the_player_and_comes_in_once_the_lane_is_clear() -> void:
	pass_test("the reference model's cargo bay is its own task")


func test_a_scrambled_wing_is_a_wing_with_orders_and_engages_a_raid_on_the_station() -> void:
	pass_test("the Cobra bays' launches are test_launch_bay_reference.gd's")


func test_a_ship_is_loaded_behind_the_doors_only_while_they_are_shut() -> void:
	if not await _start():
		pending("the reference station is not generated")
		return
	assert_eq(station.asset_id, StationModel.id_of(StationModel.REFERENCE), "the traffic runs on the reference model")
	var lock: StationAirlock = station.airlock
	assert_eq(lock.leaves.count(), 2, "both leaves found on the drum")
	assert_true(_run("airlock open").ok)
	assert_true(await _until(func() -> bool: return not lock.doors.is_shut(), 5.0), "the doors start to open")
	assert_string_contains(main.traffic.undock(&"skylark_transport"), "inner doors are not shut", "no ship is loaded behind open doors")
	assert_true(main.traffic.lane_taken(), "and no liner's shuttle is sent out")
	assert_true(_run("airlock auto").ok)
	assert_true(await _until(func() -> bool: return lock.doors.is_shut(), 30.0), "they shut again")
	assert_eq(main.traffic.undock(&"skylark_transport"), "", "once shut, one is")
	var state: Dictionary = DebugConsole.registry.read("airlock.depth")
	assert_almost_eq(float(state["value"]), lock.void_depth_m, 1e-3, "the console reads the bay's depth behind the doors")
	assert_gte(lock.void_depth_m, 152.0, "a 131 m hull with 10 m to spare at each end")
