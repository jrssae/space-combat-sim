extends TestSteps
## A fight against the Sharlin and the Nial, in the main scene with the Minbari hostile to the Earth Alliance: a computer-flown
## Omega with the Sharlin inside its guns' range fires nothing and closes until it has the lock, near and in the low-attention tier,
## and one friend close by lets it fire from where it is; a pilot without a lock still fires, with no lead, auto-track or part.

const MINBARI: StringName = &"minbari"
const SHARLIN: StringName = &"minbari_sharlin"
const NIAL: StringName = &"minbari_nial"
const OMEGA: StringName = &"ea_omega"
const KM: float = 1000.0
const SPEED_UP: float = 4.0
## Inside the reach of the Omega's heavy guns and beams, outside its own lock distance.
const APART_M: float = 6500.0

var main: Main
var core: Object
var _tier_backup: Variant = null
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_tier_backup = Settings.get_value(&"tier_radius_m")
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	_speed(false)
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	Factions.apply_overrides([] as Array[Dictionary])
	ContactScan.invalidate()


func _start(tier_radius_m: float = 200.0 * KM) -> void:
	Settings.set_value(&"tier_radius_m", tier_radius_m)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	Factions.apply_overrides([{"a": MINBARI, "b": Factions.EARTH_ALLIANCE, "relation": Factions.Relation.HOSTILE}] as Array[Dictionary])
	DebugConsole.flags.invulnerable = true
	core = SimCore.for_tree(get_tree()).core


func _speed(up: bool) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP) if up else _rate_backup
	Engine.time_scale = SPEED_UP if up else _scale_backup
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP)) if up else _steps_backup


# Flies on for `seconds`, or until `done`; whether that came.
func _fly(seconds: float, done: Callable = Callable()) -> bool:
	_speed(true)
	var until: int = SimClock.ticks + roundi(seconds * 60.0)
	var came: bool = false
	while SimClock.ticks < until and not came:
		await get_tree().physics_frame
		came = done.is_valid() and bool(done.call())
	_speed(false)
	return came


# A point `ahead_m` past the player's nose and `aside_m` to its right, World-local.
func _at(ahead_m: float, aside_m: float = 0.0) -> Vector3:
	var nose: Basis = main.ship.global_basis
	return main.ship.global_position - nose.z * ahead_m + nose.x * aside_m


func _capital(type: StringName, faction: StringName, label: String, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, label, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(at), main.ship.global_basis)
	cap.damageable.invulnerable = true
	return cap


func _craft(type: StringName, label: String, at: Vector3) -> Combatant:
	main.ships.prepare(type, 1)
	var c: Combatant = main.ships.acquire(label, main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new(), type)
	c.damageable.invulnerable = true
	return c


# How many of `ship`'s guns, launchers and beams hold `target`.
func _aiming(ship: CapitalShip, target: CapitalShip) -> int:
	var id: int = target.get_instance_id()
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var count: int = 0
	for i: int in guns.mounts_of(ship):
		count += int(int(guns.state(i)["target"]) == id)
	for i: int in beams.beams_of(ship):
		count += int(int(beams.state(i)["target"]) == id)
	return count


func _apart(a: CapitalShip, b: CapitalShip) -> float:
	return TierDirector.flying_position(a).distance_to(TierDirector.flying_position(b))


# An Omega whose brain is ordered at a Sharlin that drifts `APART_M` off it, both `aside_m` from the player.
func _duel(aside_m: float) -> Array[CapitalShip]:
	var omega: CapitalShip = _capital(OMEGA, Factions.EARTH_ALLIANCE, "EAS TEST", _at(0.0, aside_m))
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(APART_M, aside_m))
	CapitalBrains.of(main.world).leave(sharlin)
	CapitalGuns.of(main.world).hold(sharlin, true)
	CapitalBeams.of(main.world).hold(sharlin, true)
	return [omega, sharlin] as Array[CapitalShip]


func test_an_omega_closes_on_the_sharlin_and_fires_once_it_has_the_lock() -> void:
	await _start()
	await _closes_and_fires(await _duel(30.0 * KM))


func test_the_same_in_the_low_attention_tier() -> void:
	await _start(3.0 * KM)
	var duel: Array[CapitalShip] = await _duel(60.0 * KM)
	await _fly(3.0)
	for ship: CapitalShip in duel:
		assert_true(bool(core.tier_has(ship.get_instance_id())), "%s is a row" % ship.name)
	await _closes_and_fires(duel)


func _closes_and_fires(duel: Array[CapitalShip]) -> void:
	var omega: CapitalShip = duel[0]
	var sharlin: CapitalShip = duel[1]
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var early: Array[float] = []
	var locked: Callable = func() -> bool:
		var has: bool = Stealth.lock_state(omega.get_instance_id(), sharlin.targetable.get_instance_id())[Stealth.Lock.LOCKED] != 0
		if not has and _aiming(omega, sharlin) > 0:
			early.append(_apart(omega, sharlin))
		return has
	assert_true(await _fly(120.0, locked), "it closes to its lock distance (%.0f m, %s)" % [_apart(omega, sharlin), brains.brain_state(omega)])
	assert_eq(early, [] as Array[float], "nothing of it aims at a ship it has no lock on")
	assert_almost_eq(_apart(omega, sharlin), 6.0 * KM, 60.0)
	assert_eq(int(brains.brain_state(omega)["target"]), sharlin.get_instance_id(), "it fought for its place all along")
	assert_true(await _fly(30.0, func() -> bool: return _aiming(omega, sharlin) > 0), "then its weapons take it")
	assert_push_error_count(0)


func test_a_friend_close_by_lets_the_omega_fire_from_where_it_is() -> void:
	await _start()
	var duel: Array[CapitalShip] = await _duel(30.0 * KM)
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", duel[1].global_position + main.ship.global_basis.y * 2.5 * KM)
	assert_true(await _fly(20.0, func() -> bool: return _aiming(duel[0], duel[1]) > 0), "the scout's lock serves it")
	assert_gt(_apart(duel[0], duel[1]), 6.0 * KM, "farther than its own")
	assert_true(scout.ship.is_inside_tree())


func test_a_pilot_without_a_lock_fires_by_eye() -> void:
	await _start()
	var nial: Combatant = _craft(NIAL, "NIAL 1", _at(1400.0))
	await _ticks(5)
	var targeting: TargetingController = main.ship.targeting
	assert_true(targeting.select_id(nial.targetable.get_instance_id()))
	for step: Array in [[1400.0, false], [1000.0, true]]:
		nial.ship.global_position = _at(step[0], 20.0)
		nial.ship.linear_velocity = main.world.rest_velocity() + main.ship.global_basis.x * 40.0
		await _ticks(3)
		var note: String = "%.0f m off" % step[0]
		assert_eq(targeting.selected_id(), nial.targetable.get_instance_id(), "it stays selected, " + note)
		var readout: TargetReadout = targeting.selected_readout()
		assert_eq(readout.is_locked(), step[1], note)
		assert_eq(not main.ship._lead_offset().is_zero_approx(), step[1], "the auto-track, " + note)
		var input := HudInput.new()
		input.camera_transform = main.ship.global_transform
		input.projection = Projection.create_perspective(60.0, 16.0 / 9.0, 0.1, 10000.0)
		input.muzzle_position = main.ship.global_position
		input.own_velocity = main.ship.linear_velocity
		input.target = readout
		var frame: HudFrame = HudLayout.compute(input)
		assert_true(frame.target_present, note)
		assert_eq([frame.lead_visible, frame.target_locked], [step[1], step[1]], "the lead, " + note)
	nial.ship.global_position = _at(1400.0, 20.0)
	await _ticks(3)
	var most: int = 0
	(main.input_source as FakeInputSource).hold(&"fire")
	for i: int in 30:
		await get_tree().physics_frame
		most = maxi(most, int(core.bolt_count()))
	assert_gt(most, 0, "the guns still fire")
	assert_push_error_count(0)
