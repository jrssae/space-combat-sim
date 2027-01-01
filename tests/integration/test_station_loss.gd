extends GutTest
## Babylon 5 destroyed ends the run (`StationLoss`), on the real main scene under the real `Game`: its shot, black, and the screen that tells
## of the loss, in a mission and in free flight near it; farther off the flight goes on. Skipping leads to the same screen.

const MISSION_PATH: String = "res://tests/fixtures/missions/test_mission.json"

var holder: Node
var main: Main
var source: FakeInputSource
var _saved: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	source = FakeInputSource.new()
	_saved = {"flow": Game.flow, "parent": Game.scene_parent, "career": Game.career, "path": Game.career_path, "kept": Game.checkpoints,
			"kept_path": Game.checkpoints_path}
	Game.flow = GameFlow.new()
	Game.career = Career.new()
	Game.career_path = "user://test_station_loss_career.json"
	Game.checkpoints = {}
	Game.checkpoints_path = "user://test_station_loss_checkpoints.json"
	holder = Node.new()
	add_child_autofree(holder)
	Game.scene_parent = holder


func after_each() -> void:
	get_tree().paused = false
	for path: String in [Game.career_path, Game.checkpoints_path]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	Game.flow = _saved["flow"]
	Game.scene_parent = _saved["parent"]
	Game.career = _saved["career"]
	Game.career_path = _saved["path"]
	Game.checkpoints = _saved["kept"]
	Game.checkpoints_path = _saved["kept_path"]
	ContactScan.invalidate()


func _fly(kind: StringName, path: String) -> void:
	Game.flow.enter_directly(GameFlow.make_request(kind, StringName(path.get_file().get_basename()), false, 7))
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = path
	main.scenario_seed = 7
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	holder.add_child(main)
	await _ticks(3)
	if main.far_props.station == null:
		main.far_props.toggle_station()  # the test mission has none of its own
		await _ticks(2)


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _loss() -> StationLoss:
	return main.services.station_loss


# The screen after the loss; the shot's time is jumped over unless it was skipped.
func _to_the_screen() -> DebriefPage:
	if _loss().on and not _loss()._fading:
		main.camera_rig._shot_time_s = main.camera_rig.playing_shot().duration_s
	for k: int in 120:
		await get_tree().physics_frame
		if holder.get_child_count() == 1 and holder.get_child(0) is DebriefScreen:
			await get_tree().process_frame
			return (holder.get_child(0) as DebriefScreen).frame().current_page() as DebriefPage
	return null


func _expect_the_loss_alone(page: DebriefPage) -> void:
	assert_not_null(page, "the screen came")
	if page == null:
		return
	assert_eq(page.banner().text, "BABYLON 5 DESTROYED")
	assert_eq(page.banner().color, DebriefPage.LOST_COLOR)
	assert_eq(Array(page.shown_texts()).filter(func(t: String) -> bool: return not t.is_empty() and not t.begins_with("More")),
			["The station is gone. Of the quarter of a million humans and aliens, you are one of the few survivors."], "and nothing else")


func test_free_flight_near_it_ends_with_the_shot_and_the_screen() -> void:
	await _fly(&"free_flight", ScenarioLoader.FREE_FLIGHT_PATH)
	var station: Station = main.far_props.station
	StationDeathDirector.destroy(station)
	await _ticks(2)
	assert_true(_loss().on)
	assert_true(main.camera_rig.is_playing_shot())
	assert_true(main.services.controls_locked())
	var shot: CinematicShot = main.camera_rig.playing_shot()
	main.camera_rig.stop_shot()
	main.camera_rig.play_shot(CinematicShot.new(), Callable(), Callable())
	assert_eq(main.camera_rig.playing_shot(), shot, "nothing else takes the picture")
	assert_true(_loss()._prompt.text.contains(SkipPrompt.LABEL))
	var page: DebriefPage = await _to_the_screen()
	_expect_the_loss_alone(page)
	assert_eq(page.option_ids(), [&"retry", &"front_end"] as Array[StringName])
	assert_eq(page.button_of(&"retry").text, "Fly again")
	assert_eq(Game.retry(), "", "and it can be flown again")


func test_skipped_it_goes_black_and_to_the_same_screen() -> void:
	await _fly(&"free_flight", ScenarioLoader.FREE_FLIGHT_PATH)
	StationDeathDirector.destroy(main.far_props.station)
	await _ticks(3)
	source.hold(InputAdapter.FIRE)
	await _ticks(2)
	assert_true(_loss()._fading, "A skips it")
	assert_true(main.camera_rig.is_playing_shot(), "the cockpit does not come back")
	_expect_the_loss_alone(await _to_the_screen())


func test_far_from_it_the_flight_goes_on() -> void:
	await _fly(&"free_flight", ScenarioLoader.FREE_FLIGHT_PATH)
	assert_true(StationLoss.ends_run(true, 9.0e6), "a mission ends at any distance")
	assert_true(StationLoss.ends_run(false, StationLoss.SCENE_WITHIN_M))
	assert_false(StationLoss.ends_run(false, StationLoss.SCENE_WITHIN_M + 1.0))
	main.ship.reset_to(Transform3D(Basis.IDENTITY, main.far_props.station.global_position + Vector3(0.0, 0.0, StationLoss.SCENE_WITHIN_M + 20000.0)))
	await _ticks(3)
	StationDeathDirector.destroy(main.far_props.station)
	await _ticks(3)
	assert_false(_loss().on)
	assert_false(main.camera_rig.is_playing_shot())
	assert_true(main.services.station_death.playing, "it comes apart in the distance")
	assert_eq(Game.flow.state, GameFlow.State.IN_SPACE)


func test_a_mission_is_lost_even_one_just_won_and_with_the_pilot_dead() -> void:
	await _fly(&"mission", MISSION_PATH)
	main.mission.api.end(true)
	assert_true(Game.career.won.has("test_mission"), "won for the moment")
	StationDeathDirector.destroy(main.far_props.station)
	assert_false(Game.career.won.has("test_mission"), "but not with the station gone")
	assert_eq(CareerStore.load_file(Game.career_path).won.size(), 0, "on disk too")
	main.services.director.player_destroyed.emit(HitInfo.new())
	await _ticks(2)
	assert_true(_loss().on)
	var page: DebriefPage = await _to_the_screen()
	_expect_the_loss_alone(page)
	assert_eq(page.option_ids(), [&"retry", &"mission_list"] as Array[StringName])
	assert_true(Game.flow.last_result.has(GameFlow.STATION_LOST))


func test_a_run_no_menu_started_goes_on_after_it() -> void:
	await _fly(&"free_flight", ScenarioLoader.FREE_FLIGHT_PATH)
	Game.flow = GameFlow.new()
	StationDeathDirector.destroy(main.far_props.station)
	await _ticks(2)
	main.camera_rig._shot_time_s = 100.0
	await _ticks(70)
	assert_false(_loss().on, "nothing hangs")
	assert_eq(_loss().black(), 0.0)
	assert_false(main.camera_rig.is_playing_shot())
	assert_false(main.services.controls_locked())
