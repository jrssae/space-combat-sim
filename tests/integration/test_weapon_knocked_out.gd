extends TestSteps
## A weapon of the capital the player flies that is shot off: the HUD says so at the charge bar, the next mode that stands is chosen by itself,
## the weapon button passes the lost ones by, and a mended one is back.

const Mode = FlownWeapons.Mode

var main: Main = null
var seat: FlownCapital = null
var source: FakeInputSource = null


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	seat = main.ship as FlownCapital


func _shoot_off(mode: Mode, most: int = 99) -> void:
	for name: String in seat.weapons._mounts[mode].slice(0, most):
		seat.capital.damage.hit_mount(name, 1.0e6)


func _hud() -> HudFrame:
	return HudLayout.compute(main._build_hud_input())


func test_every_mode_knows_its_mounts() -> void:
	await _start(&"ea_omega")
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_capital(type):
			continue
		assert_eq(main.ship_swap.swap_to(type), "", str(type))
		await _ticks(3)
		var weapons: FlownWeapons = (main.ship as FlownCapital).weapons
		for mode: Mode in weapons.modes:
			var stands: Vector2i = weapons.standing(mode)
			assert_gt(stands.y, 0, "%s: %s" % [type, FlownWeapons.NAMES[mode]])
			assert_eq(stands.x, stands.y, "%s: every one of its %s stands" % [type, FlownWeapons.NAMES[mode]])


func test_one_of_two_guns_lost_shows_and_the_last_one_changes_the_mode() -> void:
	await _start(&"ea_hyperion")
	assert_eq(_hud().charge_color, HudLayout.LINE_COLOR)
	_shoot_off(Mode.GUNS, 1)
	await _ticks(3)
	assert_eq(seat.weapons.mode, Mode.GUNS, "one is left")
	assert_eq(_hud().charge_text, "GUNS  1/2 LEFT")
	assert_eq(_hud().charge_color, HudLayout.AMBER)
	_shoot_off(Mode.GUNS)
	await _ticks(3)
	assert_eq(seat.weapons.mode, Mode.BEAMS, "the next that works")
	assert_eq(_hud().ack_line, "GUNS OUT: BEAMS CHOSEN")
	assert_eq(_hud().charge_color, HudLayout.LINE_COLOR)
	await _ticks(roundi(OwnDamage.EVERY_S * 60.0) + 1)
	assert_true(_hud().own_damage.any(func(line: Dictionary) -> bool: return line["label"] == "GUNS" and line["state"] == OwnDamageList.LOST), "and it stands beside YOU")


func test_the_weapon_button_passes_the_lost_modes_by() -> void:
	await _start(&"ea_hyperion")
	_shoot_off(Mode.BEAMS)
	await _ticks(3)
	assert_eq(seat.weapons.mode, Mode.GUNS, "the one chosen stands")
	var seen: Array = []
	for i: int in 3:
		seat.weapons.cycle()
		seen.append(seat.weapons.mode)
	assert_eq(seen, [Mode.MISSILES, Mode.GUNS, Mode.MISSILES])


func test_with_none_left_the_hud_says_so_and_a_mended_one_is_back() -> void:
	await _start(&"ea_hyperion")
	for mode: Mode in [Mode.BEAMS, Mode.MISSILES, Mode.GUNS]:
		_shoot_off(mode)
	await _ticks(3)
	assert_eq(seat.weapons.standing().x, 0)
	assert_eq(_hud().ack_line, "GUNS OUT: NO WEAPON LEFT")
	assert_eq(_hud().charge_text, "GUNS  OUT")
	assert_eq(_hud().charge_color, HudLayout.RED)
	assert_eq(_hud().charge_fraction, 0.0)
	seat.weapons.cycle()
	assert_eq(seat.weapons.mode, Mode.GUNS, "there is nothing to change to")
	seat.capital.damageable.restore()
	await _ticks(3)
	assert_eq(_hud().ack_line, "GUNS WORK AGAIN")
	assert_eq(_hud().charge_color, HudLayout.LINE_COLOR)
	seat.weapons.cycle()
	assert_eq(seat.weapons.mode, Mode.BEAMS, "and the others can be chosen again")


# The trigger held while the guns go fires nothing of the next weapon until it is pressed anew.
func test_a_trigger_held_as_the_guns_go_fires_no_torpedo() -> void:
	await _start(&"ea_hyperion")
	_shoot_off(Mode.BEAMS)
	main.debug_fire = true
	await _ticks(5)
	var rounds: int = seat.weapons.tubes().z
	_shoot_off(Mode.GUNS)
	await _ticks(60)
	assert_eq(seat.weapons.mode, Mode.MISSILES)
	assert_eq(seat.weapons.tubes().z, rounds, "none has left its tube")
	main.debug_fire = false
	await _ticks(3)
	main.debug_fire = true
	await _ticks(60)
	assert_lt(seat.weapons.tubes().z, rounds, "a new press fires")
	main.debug_fire = false


func test_guns_without_power_say_so() -> void:
	var input := HudInput.new()
	input.fire_mode = "alternating"
	input.weapon_standing = Vector2i(2, 2)
	input.weapon_powered = false
	var frame: HudFrame = HudLayout.compute(input)
	assert_eq(frame.charge_text, "GUNS  NO POWER")
	assert_eq(frame.charge_color, HudLayout.RED)
