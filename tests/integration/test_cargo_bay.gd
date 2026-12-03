extends GutTest
## Loading and unloading at Babylon 5's cargo bay on the real main scene (M10-T101, Q122, Q124): a cargo vessel parked beside the bay
## with the bay targeted is offered the hold of X; holding fills the bar and, held to the end, flips its cargo state; letting go or
## drifting out of reach stops it with nothing changed; a hull that is not a cargo vessel is offered nothing. The hold runs as long
## as the traffic's load of the hull; the tests shorten it with `cargo time`.

const SHORT_S: float = 3.0

var main: Main
var source: FakeInputSource


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _start(ship: StringName) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	if main.far_props.station == null or main.cargo_bay.station() == null:
		pending("the babylon5_station asset is not generated")
		return false
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _seconds(s: float) -> void:
	await _ticks(ceili(s * float(Engine.physics_ticks_per_second)))


# Parks at the bay with the bay targeted, the hold shortened.
func _park() -> void:
	assert_true(_run("cargo park").ok)
	assert_true(_run("cargo time %f" % SHORT_S).ok)
	for i: int in 60:
		if main.cargo_bay.offered():
			break
		await get_tree().physics_frame
	await _ticks(1)  # the bay's interaction takes the new time on the host's tick


func test_a_saturn_at_the_bay_is_offered_the_load_and_completes_it() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	await _park()
	assert_true(main.cargo_bay.offered(), "offered beside the bay with it targeted")
	assert_false(main.cargo_bay.is_loaded(), "empty at first")
	assert_string_contains(main.interactions.prompt_line(), "LOAD CARGO", "the HUD's prompt")
	assert_almost_eq(main.interactions.hold_s(), SHORT_S, 1e-3, "the hold runs the load's time")
	source.hold(InputAdapter.AUTOTRACK)
	await _seconds(1.5)
	var mid: float = main.cargo_bay.progress()
	assert_between(mid, 0.3, 0.7, "the bar fills with the hold")
	var hud: HudFrame = HudLayout.compute(main._build_hud_input())
	assert_has(hud.items, HudSurface.INTERACT, "the HUD's bar across the top")
	assert_almost_eq(hud.interact_progress, mid, 0.05)
	assert_string_contains(hud.ack_line, "LOAD CARGO (0:0", "the prompt counts down the time left")
	await _seconds(SHORT_S - 1.0)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_true(main.cargo_bay.is_loaded(), "loaded at the end of the hold")
	assert_true(StationCall.is_loaded(main.ship), "the state is the ship's")
	assert_eq([main.cargo_bay.loads, main.cargo_bay.aborts], [1, 0])
	assert_string_contains(main.interactions.prompt_line(), "UNLOAD CARGO", "it offers the unload next")
	source.hold(InputAdapter.AUTOTRACK)
	await _seconds(SHORT_S + 0.5)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_false(main.cargo_bay.is_loaded(), "unloaded again")
	assert_eq(main.cargo_bay.unloads, 1)


func test_letting_go_stops_the_load_with_nothing_changed() -> void:
	if not await _start(&"saturn_3_freighter"):
		return
	await _park()
	source.hold(InputAdapter.AUTOTRACK)
	await _seconds(1.5)
	assert_true(main.cargo_bay.holding())
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_false(main.cargo_bay.holding())
	assert_false(main.cargo_bay.is_loaded(), "still empty")
	assert_eq([main.cargo_bay.loads, main.cargo_bay.aborts, main.cargo_bay.last_abort], [0, 1, "let go"])
	# A new hold starts from the beginning.
	source.hold(InputAdapter.AUTOTRACK)
	await _seconds(1.0)
	assert_lt(main.cargo_bay.progress(), 0.4, "from the start again")
	source.release(InputAdapter.AUTOTRACK)


func test_drifting_out_of_reach_stops_the_load_with_nothing_changed() -> void:
	if not await _start(&"brakiri_bokmai"):
		return
	await _park()
	assert_true(main.cargo_bay.offered(), "the Bokmai is a cargo vessel")
	StationCall.set_loaded(main.ship, true)  # the mission hook: it came loaded
	source.hold(InputAdapter.AUTOTRACK)
	await _seconds(1.5)
	assert_true(main.cargo_bay.holding())
	var s: Station = main.far_props.station
	var bay: Vector3 = s.cargo_bay.global_position
	var away: Vector3 = (main.ship.global_position - bay).normalized()
	main.ship.reset_to(Transform3D(main.ship.global_basis, bay + away * (Station.BAY_REACH_M + 200.0)))
	main.ship.linear_velocity = main.world.rest_velocity()
	await _seconds(SHORT_S)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_true(main.cargo_bay.is_loaded(), "still loaded")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts, main.cargo_bay.last_abort], [0, 1, "out of reach"])
	assert_false(main.interactions.prompt_line().begins_with("HOLD"), "no button out of reach")


func test_the_real_hold_is_the_traffics_time() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	await _park()
	assert_true(_run("cargo time 0").ok)
	await _ticks(1)
	assert_almost_eq(main.interactions.hold_s(), CargoLoadTime.of(&"saturn_4_tanker", true), 1e-3, "a load: the traffic's own")
	assert_true(_run("cargo load").ok)
	await _ticks(1)
	assert_almost_eq(main.interactions.hold_s(), CargoLoadTime.of(&"saturn_4_tanker", false), 1e-3, "an unload")
	var read: Dictionary = DebugConsole.registry.read("cargo.call")
	assert_eq(String(read["value"]), "cargo_bay")


func test_a_hull_that_is_not_a_cargo_vessel_gets_no_prompt() -> void:
	if not await _start(&"ea_shuttle"):
		return
	await _park()
	var s: Station = main.far_props.station
	assert_eq(main.ship.targeting.selected_id(), s.cargo_bay.targetable.get_instance_id(), "the bay is targeted")
	assert_false(main.cargo_bay.offered(), "no hold offered")
	assert_eq(main.interactions.prompt_line(), "", "no prompt on the HUD")
	source.hold(InputAdapter.AUTOTRACK)
	await _seconds(SHORT_S + 0.5)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_false(main.cargo_bay.is_loaded(), "nothing loaded")
	assert_eq([main.cargo_bay.loads, main.cargo_bay.aborts], [0, 0])
	assert_eq(String(DebugConsole.registry.read("cargo.call")["value"]), "docking_bay")


func test_a_saturn_closing_on_the_bay_gets_the_approach_cue() -> void:
	if not await _start(&"saturn_8_tanker"):
		return
	var s: Station = main.far_props.station
	var point: Targetable = s.cargo_bay.targetable
	var at: Vector3 = point.global_position + s.global_basis * Vector3(0.0, 0.0, -6000.0)
	main.ship.reset_to(Transform3D(Basis.looking_at(point.global_position - at, s.global_basis.y), at))
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(point.get_instance_id()))
	main.ship.linear_velocity = main.world.anchored_velocity() + (point.global_position - main.ship.global_position).normalized() * 50.0
	await _ticks(1)
	assert_not_null(main.interactions.cue(), "the cue on the cargo bay (M8-T18)")
	assert_string_contains(main.interactions.prompt_line(), "TO LOAD CARGO", "out of reach: how close to come")
