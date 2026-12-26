extends TestSteps
## A capital's launch tubes and its stock of missiles or torpedoes (`CapitalTubes`) in the real main scene: a press is one round from the
## next loaded tube, each tube reloads by itself, what is fired is gone until there is a new ship, the HUD counts them, and a captain fires
## the same tubes one after another and fights on with its guns. The kernel's own rules: `capital_gun_kernels/tests/one_by_one.rs`.

const SPEED_UP: float = 8.0
const OMEGA: StringName = &"ea_omega"

var main: Main
var _launched_at: PackedFloat64Array = PackedFloat64Array()


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	_speed(false)
	DebugConsole.flags.invulnerable = false


func _speed(up: bool) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP) if up else 60
	Engine.time_scale = SPEED_UP if up else 1.0
	Engine.max_physics_steps_per_frame = 8


func _fly(seconds: float, done: Callable = Callable()) -> void:
	_speed(true)
	var until: int = SimClock.ticks + roundi(seconds * 60.0)
	while SimClock.ticks < until and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	_speed(false)


func _main(hull: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.player_ship = hull
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	_launched_at = PackedFloat64Array()
	_guns().missile_launched.connect(func(_at: Vector3, _weapon: String, _ship: int) -> void: _launched_at.append(SimClock.now()))


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


# The player's `hull` with its weapon switch on the missiles or torpedoes.
func _seat(hull: StringName) -> FlownCapital:
	await _main(hull)
	var seat := main.ship as FlownCapital
	while seat.weapons.mode != FlownWeapons.Mode.MISSILES:
		(main.input_source as FakeInputSource).hold(InputAdapter.WEAPON_NEXT)
		await _ticks(2)
		(main.input_source as FakeInputSource).release(InputAdapter.WEAPON_NEXT)
		await _ticks(2)
	return seat


func _click(times: int) -> void:
	for k: int in times:
		(main.input_source as FakeInputSource).hold(InputAdapter.FIRE)
		await _ticks(2)
		(main.input_source as FakeInputSource).release(InputAdapter.FIRE)
		await _ticks(2)


func _said() -> String:
	return HudLayout.compute(main._build_hud_input()).charge_text


## `presses` clicks one behind the other empty every tube, a pause apart; one more finds none loaded; then each is loaded a reload after
## it fired.
func test_quick_presses_empty_the_tubes_and_each_reloads_by_itself(p: Array = use_parameters([
		[OMEGA, "MISSILES", 4, 40, 12.0], [&"ea_hyperion", "TORPEDOES", 4, 40, 20.0], [&"ea_warlock", "TORPEDOES", 4, 40, 20.0],
		[&"drazi_sunhawk", "MISSILES", 12, 60, 12.0], [&"drazi_warbird", "MISSILES", 12, 60, 12.0]])) -> void:
	var seat: FlownCapital = await _seat(p[0])
	var all: int = p[2]
	assert_eq(_said(), "%s  %d/%d  %d LEFT" % [p[1], all, all, p[3]])
	await _click(all)
	await _ticks(all * 16)
	assert_eq(_launched_at.size(), all, "one a press")
	for k: int in range(1, all):
		assert_between(_launched_at[k] - _launched_at[k - 1], 0.24, 0.35, "a short pause between two")
	assert_eq(seat.weapons.tubes(), Vector3i(0, all, int(p[3]) - all))
	await _click(1)
	await _ticks(10)
	assert_eq(_launched_at.size(), all, "no tube is loaded")
	assert_eq(_said(), "%s  0/%d  %d LEFT" % [p[1], all, int(p[3]) - all])
	assert_between(seat.weapons.readiness(), 0.01, 0.99, "the bar fills up for the first of them")
	await _fly(float(p[4]), func() -> bool: return seat.weapons.tubes().x == 1)
	assert_almost_eq(SimClock.now() - _launched_at[0], float(p[4]), 0.2, "a reload after it fired")
	assert_eq(seat.weapons.readiness(), 1.0)
	await _click(1)
	assert_eq(_launched_at.size(), all + 1)


func test_holding_the_trigger_launches_one() -> void:
	var _seated: FlownCapital = await _seat(OMEGA)
	(main.input_source as FakeInputSource).hold(InputAdapter.FIRE)
	await _fly(14.0)
	assert_eq(_launched_at.size(), 1)


## What is fired stays gone: a repair, a mended hull and a jump bring none; a new ship, alive or after a death, has them all.
func test_an_empty_ship_stays_empty_until_there_is_a_new_one() -> void:
	var seat: FlownCapital = await _seat(OMEGA)
	_guns().tubes.put(seat.capital, PackedInt32Array([2]))
	assert_eq(_said(), "MISSILES  2/4  2 LEFT", "no more tubes are loaded than there are rounds")
	await _click(3)
	await _ticks(40)
	assert_eq(_launched_at.size(), 2)
	assert_eq([_said(), seat.weapons.readiness()], ["MISSILES  EMPTY", 0.0])
	assert_string_contains(_exec("state flown_weapons").text(), "rounds_left")
	await _fly(13.0)
	await _click(1)
	assert_eq(_launched_at.size(), 2, "the tubes stay empty")
	DockingPassage._restore(main.combatant)
	await _ticks(2)
	assert_eq(_said(), "MISSILES  EMPTY", "a repair brings none")
	main.respawn()
	await _ticks(2)
	assert_eq(seat.weapons.tubes(), Vector3i(4, 4, 40), "a new ship")
	await _click(1)
	assert_eq(seat.weapons.tubes(), Vector3i(3, 4, 39))
	DebugConsole.flags.invulnerable = false
	seat.capital.damageable.kill()
	await _ticks(3)
	main.respawn()
	await _ticks(3)
	assert_eq(seat.weapons.tubes(), Vector3i(4, 4, 40), "and one after a death")


## The dock that fills a fighter's racks has nothing for a big ship.
func test_a_warbird_has_no_more_rounds_after_a_repair() -> void:
	var seat: FlownCapital = await _seat(&"drazi_warbird")
	_guns().tubes.put(seat.capital, PackedInt32Array([30]))
	await _click(5)
	await _ticks(80)
	assert_eq(seat.weapons.tubes().z, 25)
	DockingPassage._restore(main.combatant)
	MissileRack.docked(main.ship)
	await _ticks(2)
	assert_eq(seat.weapons.tubes().z, 25, "what it fired stays gone")


func test_a_lost_launcher_takes_its_tubes_along() -> void:
	var seat: FlownCapital = await _seat(OMEGA)
	var names: Array = []
	for k: int in _guns().mounts_of(seat.capital):
		if int(_guns().mount_entry(k).get("tubes", 0)) > 0:
			names.append(_guns().mount_entry(k)["name"])
	(seat.capital.damage.mounts[names[0]] as CapitalMount).alive = false
	_guns().refresh(seat.capital)
	assert_eq(_said(), "MISSILES  2/2  40 LEFT")
	await _click(3)
	await _ticks(40)
	assert_eq(_launched_at.size(), 2)
	(seat.capital.damage.mounts[names[1]] as CapitalMount).alive = false
	_guns().refresh(seat.capital)
	assert_eq([_said(), seat.weapons.readiness()], ["MISSILES  TUBES LOST", 0.0])


## A captain's rounds go one after another at its weapon's pace, no more than it brought; empty, its launchers count as no weapon for its
## brain and its guns fire on.
func test_a_captain_fires_in_turn_runs_dry_and_fights_on(p: Array = use_parameters([[OMEGA, 1.0], [&"drazi_sunhawk", 1.0]])) -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var at: Vector3 = main.ship.global_position + Vector3(0.0, 9000.0, 0.0)
	var pair: Array[CapitalShip] = []
	for type: StringName in [p[0], OMEGA]:
		var cap: CapitalShip = CapitalShip.create(type, Factions.RAIDERS if pair.is_empty() else Factions.EARTH_ALLIANCE, "Ship %d" % pair.size(),
				main.world.rest_velocity())
		main.world.spawn(cap, main.world.to_universe(at - Vector3(0.0, 0.0, 3000.0 * pair.size())), Basis.IDENTITY)
		cap.damageable.invulnerable = true
		pair.append(cap)
	_guns().hold(pair[1], true)
	_guns().hold_interceptors(pair[1], true)
	CapitalBeams.of(main.world).hold(pair[1], true)
	pair[1].set_course(-pair[1].global_basis.z, main.world.rest_velocity())
	var tubes: CapitalTubes = _guns().tubes
	assert_false(CapitalBrainSpec.is_disarmed(pair[0]))
	tubes.put(pair[0], PackedInt32Array([6]))
	await _fly(40.0, func() -> bool: return tubes.of(pair[0]).z == 0)
	assert_eq(tubes.of(pair[0]).z, 0)
	assert_eq(_launched_at.size(), 6)
	for k: int in range(1, _launched_at.size()):
		assert_gte(_launched_at[k] - _launched_at[k - 1], float(p[1]) - 0.02, "in turn")
	var launchers: PackedStringArray = tubes.dry(pair[0])
	assert_eq(launchers.size(), 2 if p[0] == OMEGA else 12)
	var stands: PackedByteArray = CapitalBrainSpec.works(pair[0], launchers, PackedStringArray())[0]
	assert_eq(stands.count(CapitalBrainSpec.DRY), launchers.size(), "no weapon for its brain")
	assert_false(CapitalBrainSpec.is_disarmed(pair[0]), "its guns are")
	var shots: int = _guns().shots
	await _fly(14.0)
	assert_eq(_launched_at.size(), 6, "no more")
	assert_gt(_guns().shots, shots, "its guns fire on")
