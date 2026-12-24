extends TestSteps
## A carrier that withdrew comes back with the fighters that got away with it (`CarrierReturn`), in the real main scene: an Omega with
## its wing in formation behind it, one of them left behind, and a strike carrier with some on its cradles. As many are aboard as
## left with it, nobody twice, none leaves it in the funnel, and it launches them at the next threat.

const SPEED_UP: float = 8.0
const OMEGA: StringName = &"ea_omega"
const STRIKE: StringName = &"raider_strike_carrier"
const QUICK: Dictionary = {"rate": 0.05, "quiet_s": 1.0, "limit_share": 0.3}

var main: Main
var brains: CapitalBrains


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	main.combatant.damageable.invulnerable = true
	main.ship.global_position += main.ship.global_basis.y * 40000.0  # clear of the station: a carrier comes out where it went
	await _ticks(3)
	brains = CapitalBrains.attach(main.world)


# Flies at `SPEED_UP` for `seconds` of the sim's time, or until `done`.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


func _capital(type: StringName, label: String, ahead_m: float, up_m: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, label, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	cap.tier_exempt = true
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.y * up_m), nose)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity())
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


# A raider that holds still beside `cap` and cannot be killed.
func _bandit(cap: CapitalShip) -> Combatant:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var at: UniversePos = main.world.to_universe(cap.global_transform * Vector3(5000.0, 1000.0, 0.0))
	var c: Combatant = main.ships.acquire("Bandit", at, Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new(), ShipPool.DEFAULT_TYPE)
	c.damageable.invulnerable = true
	return c


# `cap`, hurt, withdraws and is gone, and those that follow it too; `stray` (null: none) is far off as the others close up behind it. Returns how
# many of its fighters went `through` and were `left`.
func _send_out(cap: CapitalShip, stray: Combatant) -> Dictionary:
	var fate: Dictionary = {"through": 0, "left": 0}
	CapitalRecovery.of(main.world).join(cap, QUICK)
	cap.damage.hull_hp = 0.25 * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	cap.release_helm()
	var seen: Array[CarrierLeave] = [null]
	await _fly(240.0, func() -> bool:
		var leave: CarrierLeave = brains.leave_of(cap)
		if leave != null and leave.stage == CarrierLeave.Stage.GOING and seen[0] == null:
			seen[0] = leave
			leave.crossed.connect(func(_craft: Ship, went: bool) -> void: fate["through" if went else "left"] += 1)
			if stray != null:
				stray.ship.reset_to(Transform3D(stray.ship.global_basis, stray.ship.global_position + Vector3(0.0, 60000.0, 0.0)))
		return not cap.visible)
	assert_false(cap.visible, "it is gone")
	await _fly(GateJump.FOLLOW_WINDOW_S)
	return fate


# Repaired it comes back, and is out of its funnel. Nobody leaves it before.
func _comes_back(cap: CapitalShip) -> void:
	cap.jump_drive.charge()
	cap.damageable.restore()
	await _fly(5.0, func() -> bool: return cap.visible)
	assert_true(cap.visible, "it is back")
	var most: Array[int] = [0]
	await _fly(30.0, func() -> bool:
		most[0] = maxi(most[0], _out(cap))
		return not VortexTransits.of(main.world).is_passing(cap))
	assert_eq(most[0], 0, "none leaves it in its funnel")


func _out(cap: CapitalShip) -> int:
	return cap.hangar.out_count() if cap.type_id == OMEGA else CarrierComplement.of(cap).out_count()


func _in_play(type: StringName) -> int:
	return main.ships.alive(type).filter(func(c: Combatant) -> bool:
		return c != main.combatant and not JumpCapability.is_destroyed(c.ship)).size()


func test_an_omega_brings_back_the_fighters_that_got_away_with_it_and_no_others() -> void:
	var cap: CapitalShip = _capital(OMEGA, "EAS OMEGA", 3000.0, 1500.0)
	var hangar: CapitalHangar = cap.hangar
	hangar.auto = false
	hangar.prepare_pool()
	await _ticks(3)
	var full: int = hangar.fighters_aboard()
	assert_gt(hangar.launch_wing(0), 0)
	await _fly(120.0, func() -> bool: return not hangar.is_launching())
	var out: int = hangar.out_count()
	assert_eq(hangar.fighters_aboard(), full - out)
	var bandit: Combatant = _bandit(cap)
	hangar.auto = true
	var fate: Dictionary = await _send_out(cap, hangar.craft_out()[0]["combatant"])
	gut.p("%d out of %d: %s, aboard %d" % [out, full, fate, hangar.fighters_aboard()])
	assert_eq(fate, {"through": out - 1, "left": 1}, "one was too far off")
	assert_eq(hangar.fighters_aboard(), full - 1, "the others are aboard")
	assert_eq(hangar.out_count(), 0)
	assert_eq(_in_play(ShipPool.ALLY_TYPE), 1, "only the stray still flies")
	main.ships.release(bandit)
	await _comes_back(cap)
	assert_eq([hangar.fighters_aboard(), hangar.out_count()], [full - 1, 0], "all of them, still aboard: nothing is near")
	bandit = _bandit(cap)
	await _fly(60.0, func() -> bool: return hangar.out_count() > 0)
	assert_gt(hangar.out_count(), 0, "a hostile near it: they launch again")
	await _fly(120.0, func() -> bool: return not hangar.is_launching())
	assert_eq(hangar.fighters_aboard() + hangar.out_count() + hangar.wing_losses, full - 1, "nobody twice")
	assert_eq(_in_play(ShipPool.ALLY_TYPE), hangar.out_count() + 1)
	assert_push_error_count(0)


func test_a_strike_carrier_has_its_fighters_on_its_cradles_again() -> void:
	var cap: CapitalShip = _capital(STRIKE, "CORSAIR", 3000.0, 1500.0)
	await _ticks(5)
	var complement: CarrierComplement = CarrierComplement.of(cap)
	assert_eq(cap.pads.docked_count(), 18)
	var bandit: Combatant = _bandit(cap)
	await _fly(20.0, func() -> bool: return complement.launched_now > 0)
	await _fly(240.0, func() -> bool:
		return complement.out_count() == complement.launched_now and cap.pads.busy_count() == 0 and cap.pads.rules.queued_count() == 0)
	var out: int = complement.out_count()
	assert_between(out, 6, 18)
	complement.craft_out()[0].damageable.kill()
	var clamped: int = cap.pads.docked_count()
	var fate: Dictionary = await _send_out(cap, null)
	gut.p("%d out of 18, one lost: %s" % [out, fate])
	assert_gt(int(fate["through"]), 0)
	main.ships.release(bandit)
	assert_eq(_in_play(ShipPool.DEFAULT_TYPE), fate["left"], "those that made it are out of play")
	await _comes_back(cap)
	assert_eq([clamped + out, int(fate["through"]) + int(fate["left"])], [18, out - 1])
	assert_eq(cap.pads.docked_count(), clamped + int(fate["through"]), "those that stayed clamped and those that followed it")
	assert_eq(complement.out_count(), 0)
	bandit = _bandit(cap)
	await _fly(20.0, func() -> bool: return complement.launched_now > 0)
	assert_gt(complement.launched_now, 0, "a hostile near it: they launch again")
	assert_eq(cap.pads.docked_count() + complement.out_count(), clamped + int(fate["through"]), "nobody twice")
	assert_push_error_count(0)
