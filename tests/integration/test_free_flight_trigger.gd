extends TestSteps
## What the trigger does in the hull the player flies (M10-T100 follow-up, Q119): on a turreted civilian a held trigger hands
## the selected target to its turrets ("auto plus trigger", `TurretFocus`), let go it hands it back; a hull without a gun of its own shows no
## charge bar, and the bar comes back with an armed hull swapped in from the pause menu.

const TURRETED: StringName = &"saturn_4_transport"
const UNARMED: StringName = &"ea_shuttle"
const ARMED: StringName = &"starfury_aurora"

var main: Main = null
var _saved_ship: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved_ship = Settings.get_value(FreeFlightShips.SETTING)


func after_each() -> void:
	if main != null:
		main.debug_fire = false
	Settings.set_value(FreeFlightShips.SETTING, _saved_ship)


func _main() -> Main:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	add_child_autofree(main)
	await _ticks(2)
	return main


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


## The trigger held with a target hands the target to the turrets; let go, or swapped out of the hull, they pick for themselves.
func test_the_trigger_hands_the_selected_target_to_the_turrets() -> void:
	await _main()
	assert_eq(main.ship_swap.swap_to(TURRETED), "")
	await _ticks(2)
	assert_false(main.combatant.turrets.is_empty(), "the Saturn 4 carries its turrets")
	var body: int = main.ship.get_instance_id()
	var buoy: NavBuoy = main.buoys[0]
	assert_true(main.ship.targeting.select_id(buoy.targetable.get_instance_id()), "a buoy selected")
	await _ticks(2)
	assert_eq(int(_core().turret_focus(body)), 0, "no trigger: no focus")
	main.debug_fire = true
	await _ticks(2)
	assert_eq(int(_core().turret_focus(body)), buoy.get_instance_id(), "the held trigger hands the turrets the target")
	main.debug_fire = false
	await _ticks(2)
	assert_eq(int(_core().turret_focus(body)), 0, "let go, they pick for themselves")
	main.debug_fire = true
	await _ticks(2)
	assert_eq(main.ship_swap.swap_to(ARMED), "")
	await _ticks(2)
	assert_eq(int(_core().turret_focus(body)), 0, "the hull swapped out keeps no focus")
	assert_eq(int(_core().turret_focus(main.ship.get_instance_id())), 0, "a hull without turrets sets none")


## The charge bar shows only on a hull with a gun of its own: hidden on the shuttle and on the Saturn's turrets, back on the Starfury.
func test_the_charge_bar_follows_the_hulls_arms() -> void:
	await _main()
	assert_true(main._build_hud_input().armed, "the Starfury has guns")
	for step: Array in [[UNARMED, false], [ARMED, true], [UNARMED, false], [TURRETED, false]]:
		assert_eq(main.ship_swap.swap_to(step[0]), "", "%s swaps in" % step[0])
		await _ticks(2)
		assert_eq(main._build_hud_input().armed, step[1], "%s: the charge bar %s" % [step[0], "shows" if step[1] else "hides"])
		await _ticks(2)
		assert_eq(main.hud.frame.armed, step[1], "%s: the HUD's frame follows the swap" % step[0])
