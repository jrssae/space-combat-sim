extends DockingCase
## The whole way, flown: Alpha launched from Babylon 5, called home, launched again, and the player off to the gate 50 km away at full
## burn as the last one leaves its bay. The wing catches up, and all eleven go through the gate and come out with the player.

## Where the pilot aims to slow down to, in front of the gate, m, and at what speed it gets there, m/s.
const SHORT_M: float = 1500.0
const ARRIVE_MPS: float = 250.0


# The pilot's hands: flies the player's ship to `to` as fast as it can still stop, through the same holds as the console's.
class Pilot extends Node:
	var main: Main
	var to: Jumpgate

	func _init() -> void:
		process_physics_priority = -1

	func _physics_process(_delta: float) -> void:
		var s: GameServices = main.services
		var f := FlightCommand.new()
		if not s.controls_locked():
			var at: Vector3 = s.ship.global_position
			var goal: Vector3 = to.global_position + (at - to.global_position).normalized() * SHORT_M
			f = GateAutopilot.line_up(at, s.ship.linear_velocity - s.world.anchored_velocity(), s.ship.global_basis, goal,
					main.gates.ship_capability(), ARRIVE_MPS)
		s.debug_rot = f.rot
		s.debug_strafe = f.strafe
		s.debug_throttle = f.main_left - f.retro_left


var _saved: Variant = null


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	super()
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, "starfury_aurora")


func after_each() -> void:
	super()
	Settings.set_value(FreeFlightShips.SETTING, _saved)


func _launch_alpha() -> void:
	assert_true(main.station_commands.run(&"launch", "alpha")["ok"])
	assert_true(await _until(func() -> bool: return main.launches.launches.is_empty(), 120.0), "Alpha is away")
	assert_eq(main.wings.player_wing().members().size(), 11)


func test_a_wing_launched_again_follows_the_player_to_the_gate_and_through_it() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)
	main.launches.skip()
	_fast()
	assert_true(await _until(func() -> bool: return main.launches.launches.is_empty(), 60.0), "the player is out")
	await _launch_alpha()
	assert_true(main.station_commands.run(&"recall")["ok"])
	assert_true(await _until(func() -> bool: return main.docking.passage.entries.is_empty() and main.docking.wingmen.called.is_empty(), 360.0),
			"all are home")
	await _until(func() -> bool: return false, LaunchWings.MADE_READY_S + 0.5)
	await _launch_alpha()
	var pilot := Pilot.new()
	pilot.main = main
	pilot.to = main.gates.gate()
	assert_gt(main.ship.global_position.distance_to(pilot.to.global_position), 40000.0, "a long way to fly")
	add_child_autofree(pilot)
	assert_true(await _until(func() -> bool: return main.gates.start_jump(pilot.to).is_empty(), 180.0), "the jump is asked")
	assert_true(await _until(func() -> bool: return not main.gates.jump.is_active(), 120.0), "out and back")
	assert_eq(main.gates.jump.completed, 1, main.gates.jump.ended_why)
	assert_eq(main.gates.wing_jump.carried, 11, "the whole wing went through and came out")
	assert_eq(main.wings.player_wing().members().size(), 11, "nobody was lost")
	for c: Combatant in main.wings.player_wing().members():
		assert_lt(TierDirector.flying_position(c.ship).distance_to(main.ship.global_position), 2500.0, "%s is with the player" % c.display_name)
