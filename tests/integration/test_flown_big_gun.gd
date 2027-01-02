extends TestSteps
## The Victory's big gun in its player's hands: a tap of the fire button does nothing, a hold sets it off while the HUD shows the hold fill,
## and once it is set off nothing the pilot does calls the shot back; a button held on after it starts no second one. And the dark that
## follows: a ship disabled in it, and the pieces of one destroyed in it, do not light up again.

const VICTORY: StringName = &"isa_victory"
const HOLD_TICKS: int = 36

var main: Main = null
var _rate_backup: int = 60
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	_run_at(1)


# `faster` times real time, at the same length of tick.
func _run_at(faster: int) -> void:
	Engine.physics_ticks_per_second = _rate_backup * faster
	Engine.time_scale = float(faster)
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, faster)


# The player in a Victory with its big gun chosen.
func _seat() -> FlownCapital:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = VICTORY
	add_child_autofree(main)
	await _ticks(3)
	var seat := main.ship as FlownCapital
	while seat.weapons.mode != FlownWeapons.Mode.MAIN_GUN:
		await _next_mode()
	return seat


func _source() -> FakeInputSource:
	return main.input_source as FakeInputSource


func _next_mode() -> void:
	_source().hold(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	_source().release(InputAdapter.WEAPON_NEXT)
	await _ticks(2)


func _row() -> Dictionary:
	for row: Dictionary in main._build_hud_input().ship_rows:
		if row["label"] == "BIG GUN":
			return row
	return {}


func test_a_hold_sets_it_off_by_pad_and_keys_and_a_tap_does_not(keys: bool = use_parameters([false, true])) -> void:
	var seat: FlownCapital = await _seat()
	var gun: MainGun = MainGun.of(seat.capital)
	assert_almost_eq(gun.spec.hold_s * 60.0, float(HOLD_TICKS), 0.01, "a little longer than a press")
	assert_string_contains(main._build_hud_input().ack_line, "HOLD TO FIRE")
	_source().hold(InputAdapter.FIRE, 1.0, keys)
	await _ticks(8)
	_source().release(InputAdapter.FIRE)
	for _i: int in 60:
		await _ticks(1)
		assert_eq(gun.charge, 0.0)
	assert_eq([_row()["state"], main._build_hud_input().charge_fraction], ["READY", 1.0], "a tap does nothing")
	_source().hold(InputAdapter.FIRE, 1.0, keys)
	await _ticks(HOLD_TICKS / 2 + 2)
	var input: HudInput = main._build_hud_input()
	assert_between(input.charge_fraction, 0.35, 0.65, "the weapon's bar fills with the hold")
	assert_false(input.guns_ready)
	assert_eq(_row()["state"], "HOLD")
	await _ticks(HOLD_TICKS / 2 + 4)
	assert_gt(gun.charge, 0.0, "held long enough: it charges")
	await _ticks(20)  # the ship's rows are read a few times a second
	assert_eq(_row()["state"], "CHARGES")
	assert_string_contains(main._build_hud_input().ack_line, "CANNOT BE STOPPED")


func test_once_set_off_it_fires_whatever_the_pilot_does_and_a_held_button_starts_no_other() -> void:
	var seat: FlownCapital = await _seat()
	var gun: MainGun = MainGun.of(seat.capital)
	_source().hold(InputAdapter.FIRE)
	await _ticks(HOLD_TICKS + 6)
	assert_gt(gun.charge, 0.0)
	_source().release(InputAdapter.FIRE)
	await _next_mode()
	assert_eq(seat.weapons.mode, FlownWeapons.Mode.BEAMS, "another weapon chosen")
	seat.weapons.switch_off()  # what a cinematic does as it takes the controls
	var charge: float = gun.charge
	await _ticks(20)
	assert_gt(gun.charge, charge, "and it charges on")
	await _next_mode()
	assert_eq(seat.weapons.mode, FlownWeapons.Mode.MAIN_GUN)
	_run_at(4)
	_source().hold(InputAdapter.FIRE)
	for _i: int in 260:
		await _ticks(1)
		if gun.out:
			break
	assert_true(gun.out, "the shot leaves")
	assert_true(seat.capital.in_shock)
	CapitalRecovery.of(main.world)._end_shock(seat.capital)  # a minute later, the button still down
	for _i: int in 720:
		await _ticks(1)
		assert_eq(gun.charge, 0.0)
	assert_almost_eq(gun.shown_share(), 1.0, 1e-3, "recharged")
	_source().release(InputAdapter.FIRE)
	await _ticks(3)
	_source().hold(InputAdapter.FIRE)
	await _ticks(HOLD_TICKS + 6)
	assert_gt(gun.charge, 0.0, "a new press and hold does")


func test_a_friend_ahead_does_not_stall_the_charge() -> void:
	var seat: FlownCapital = await _seat()
	var gun: MainGun = MainGun.of(seat.capital)
	assert_true(bool(Settings.get_value(&"friendly_fire")))
	var friend: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "EAS Test", main.world.rest_velocity())
	var ahead: Vector3 = seat.capital.global_transform * (seat.capital.global_basis.inverse() * (gun.meeting_point() - seat.capital.global_position) + Vector3.FORWARD * 4000.0)
	main.world.spawn(friend, main.world.to_universe(ahead), seat.global_basis)
	await _ticks(5)
	_source().hold(InputAdapter.FIRE)
	await _ticks(HOLD_TICKS + 6)
	assert_gt(gun.charge, 0.0, "a friend in the line: it charges all the same")
	_source().release(InputAdapter.FIRE)
	_run_at(4)
	for _i: int in 260:
		await _ticks(1)
		if gun.out:
			break
	assert_true(gun.out, "and fires")


func test_a_button_already_down_when_the_gun_is_chosen_is_no_press() -> void:
	var seat: FlownCapital = await _seat()
	await _next_mode()
	_source().hold(InputAdapter.FIRE)
	await _ticks(3)
	await _next_mode()
	assert_eq(seat.weapons.mode, FlownWeapons.Mode.MAIN_GUN)
	await _ticks(2 * HOLD_TICKS)
	assert_eq([MainGun.of(seat.capital).hold, MainGun.of(seat.capital).charge], [0.0, 0.0])


# A Victory beside the player's ship whose big gun has just fired, its lights out.
func _dark_ship() -> CapitalShip:
	var seat: FlownCapital = await _seat()
	var cap: CapitalShip = CapitalShip.create(VICTORY, &"isa", "ISA Excalibur", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(seat.global_position + seat.global_basis.x * 8000.0), seat.global_basis)
	cap.set_course(-seat.global_basis.z, main.world.rest_velocity())
	await _ticks(3)
	var gun: MainGun = MainGun.of(cap)
	gun.fired(cap.global_position, cap.global_position - cap.global_basis.z * 9000.0)
	_run_at(4)
	await _ticks(150)
	assert_eq(cap.lights.level(), 0.0, "no power, no lights")
	return cap


func test_a_ship_disabled_in_the_blackout_stays_dark_until_it_is_repaired() -> void:
	var cap: CapitalShip = await _dark_ship()
	assert_true(_exec("capital focus %s" % cap.name).ok)
	assert_true(_exec("capital disable").ok)
	assert_true(cap.is_hulk())
	for _i: int in 400:
		await _ticks(1)
		assert_eq([cap.lights.level(), cap.lights.power(), CapitalPlumes.of(cap)._lit], [0.0, 0.0, 0.0])
	cap.damageable.restore()
	await _ticks(20)
	assert_eq([cap.lights.level(), cap.lights.power(), CapitalPlumes.of(cap)._lit], [1.0, 1.0, 1.0], "whole again, they are back")
