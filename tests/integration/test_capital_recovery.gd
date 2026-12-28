extends TestSteps
## `CapitalRecovery` in the real main scene (D12.11, Q297), on test hulls: a near and a far ship heal alike and the core's hull
## fraction follows, a ship that comes back into play keeps the lowest it has been, a fighter heals its one hull, a hull that heals back over
## the limit keeps withdrawing until it is above half while an ally fights, a ship that is gone comes back then or after a repair, a Shadow ship that loses a section drifts and holds its fire for 8 s, near, far and under the player, and a
## mission's `hold` outlives the shock.

const SPEED_UP: float = 8.0
const TYPE: StringName = &"capital_test_cruiser"
const OMEGA: StringName = &"ea_omega"
const SHADOWS: StringName = &"shadows"
const NEAR_M: float = 3000.0
const FAR_M: float = 15000.0
## A short quiet time, for short tests.
const QUICK: Dictionary = {"rate": 0.002, "quiet_s": 2.0, "limit_share": 0.2}

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	_speed(false)
	DebugConsole.flags.invulnerable = false


func _start(ship: StringName = ShipCatalog.PLAYER_TYPE) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 7
	main.waves_auto_start = false
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)


func _speed(up: bool) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP) if up else _rate_backup
	Engine.time_scale = SPEED_UP if up else _scale_backup
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP)) if up else _steps_backup


func _fly(seconds: float, done: Callable = Callable()) -> void:
	_speed(true)
	var until: int = SimClock.ticks + roundi(seconds * 60.0)
	while SimClock.ticks < until and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	_speed(false)


func _ship(display_name: String, faction: StringName, ahead_m: float, type: StringName = TYPE) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, display_name, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), nose)
	return cap


# A hit of `damage` on `cap`'s section `section`, through its `Damageable` as every hit comes.
func _hit(cap: CapitalShip, section: String, damage: float) -> void:
	var info := HitInfo.new(cap.get_instance_id(), 0, &"", damage, cap.global_position)
	info.set_meta(CapitalShip.SECTION_META, section)
	info.set_meta(CapitalShip.REST_POINT_META, Vector3(0.0, 1e5, 0.0))  # no part near: the section itself
	cap.damageable.apply_hit(info)


func _recovery() -> CapitalRecovery:
	return CapitalRecovery.of(main.world)


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


func _is_far(cap: CapitalShip) -> bool:
	return bool(_core().tier_has(cap.get_instance_id()))


func _velocity(cap: CapitalShip) -> Vector3:
	return _core().tier_state(cap.get_instance_id())["velocity"] if _is_far(cap) else cap.linear_velocity


# How many of `cap`'s guns, batteries and beams may fire.
func _armed(cap: CapitalShip) -> int:
	var n: int = 0
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for k: int in guns.mounts_of(cap) + guns.interceptors_of(cap):
		n += 1 if bool(guns.state(k)["works"]) else 0
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	for k: int in beams.beams_of(cap):
		n += 1 if bool(beams.state(k)["works"]) else 0
	return n


func test_a_near_and_a_far_ship_heal_alike_and_the_core_follows() -> void:
	await _start()
	var near: CapitalShip = _ship("Near", Factions.EARTH_ALLIANCE, NEAR_M)
	var far: CapitalShip = _ship("Far", Factions.EARTH_ALLIANCE, FAR_M)
	var plain: CapitalShip = _ship("Plain", Factions.EARTH_ALLIANCE, NEAR_M + 1500.0)
	await _fly(10.0, func() -> bool: return _is_far(far))
	assert_true(_is_far(far) and not _is_far(near))
	assert_eq(_recovery().healer_count(), 0, "no hull here heals by itself")
	for cap: CapitalShip in [near, far]:
		_recovery().join(cap, QUICK)
	for cap: CapitalShip in [near, far, plain]:
		_hit(cap, "bow", 1000.0)
		_hit(cap, "bridge", 200.0)
	var hurt: float = near.damageable.hull.hp
	assert_eq(hurt, 20000.0 - 1100.0)
	await _fly(1.9)
	assert_eq(near.damageable.hull.hp, hurt, "not yet")
	await _fly(8.0)
	await _fly(1.0, func() -> bool: return far.damage.healed == near.damage.healed)  # each has its own beat
	assert_gt(near.damageable.hull.hp, hurt + 200.0)
	assert_eq(near.damageable.hull.hp, near.damage.hull_hp, "both totals")
	assert_eq(far.damageable.hull.hp, near.damageable.hull.hp, "far as near")
	assert_eq(far.damage.sections["bow"].hp, near.damage.sections["bow"].hp)
	assert_eq(plain.damageable.hull.hp, hurt, "a hull that does not heal")
	assert_almost_eq(float(_core().tier_state(far.get_instance_id())["hull_fraction"]), far.damageable.hull.fraction(), 1e-9)
	assert_almost_eq(float(_core().row_hull_fraction(_core().row_of_id(near.get_instance_id()))), near.damageable.hull.fraction(), 1e-9)
	assert_almost_eq(near.damage.healed, 40.0 * float(_healed_s(near)), 1e-6, "0.2 % of 20 000 a second")
	# Out of play and back: no fresh start, and nothing healed meanwhile.
	var healed: float = near.damage.healed
	near.stow()
	assert_eq(_recovery().healer_count(), 1)
	_recovery().heal(5.0)
	assert_eq(near.damage.healed, healed)
	near.enter_play()
	_recovery().join(near, QUICK)
	assert_eq(float(_recovery().state(near)["healed"]), healed)
	# Its shield up, it does not heal; repaired, it starts afresh.
	_recovery().pause(far, true)
	healed = far.damage.healed
	_recovery().heal(5.0)
	assert_eq(far.damage.healed, healed)
	far.damageable.restore()
	assert_eq(float(_recovery().state(far)["healed"]), 0.0)
	# A ship that comes with its shield up: the pause was told before it could heal.
	_recovery().pause(plain, true)
	_recovery().join(plain, QUICK)
	assert_true(bool(_recovery().state(plain)["paused"]))
	_recovery().heal(5.0)
	assert_eq(plain.damageable.hull.hp, hurt)
	_recovery().pause(plain, false)
	_recovery().heal(5.0)
	assert_gt(plain.damageable.hull.hp, hurt)
	assert_push_error_count(0)


# No fighter in the game heals yet: a Starfury given the rule, near and in the tier, and one without it.
func test_a_fighter_heals_its_one_hull_near_and_far() -> void:
	await _start()
	var nose: Vector3 = -main.ship.global_basis.z
	var craft: Array[Combatant] = []
	main.ships.prepare(ShipPool.ALLY_TYPE, 3)
	for ahead_m: float in [1500.0, FAR_M, 1800.0]:
		craft.append(main.ships.acquire("Craft %d" % ahead_m, main.world.to_universe(main.ship.global_position + nose * ahead_m),
				main.ship.global_basis, main.world.rest_velocity(), null, ShipPool.ALLY_TYPE))
	for c: Combatant in craft.slice(0, 2):
		CapitalRecovery.attach(main.world).join_craft(c.damageable, &"", QUICK)
	assert_eq(_recovery().healer_count(), 0, "no capital")
	await _fly(5.0, func() -> bool: return bool(_core().tier_has(craft[1].ship.get_instance_id())))
	assert_true(bool(_core().tier_has(craft[1].ship.get_instance_id())))
	var full: float = craft[0].damageable.hull.max_hp
	for c: Combatant in craft:
		c.damageable.apply_hit(HitInfo.new(c.ship.get_instance_id(), 0, &"", 0.6 * full, c.ship.global_position))
	assert_almost_eq(craft[0].damageable.hull.healable(), 0.2 * full, 1e-6)
	await _fly(20.0)
	for c: Combatant in craft.slice(0, 2):
		var healed: float = c.damageable.hull.fraction()
		assert_between(healed, 0.4 + 0.002 * 16.0, 0.4 + 0.002 * 19.0, c.display_name)
		assert_almost_eq(float(_core().row_hull_fraction(_core().row_of_id(c.ship.get_instance_id()))), healed, 0.0011, "the core follows, a step behind at most")
	assert_almost_eq(craft[2].damageable.hull.fraction(), 0.4, 1e-9, "one with no rule")
	assert_push_error_count(0)


# The seconds `cap` has healed for: whole steps.
func _healed_s(cap: CapitalShip) -> float:
	return CapitalRecovery.STEP_S * roundf(cap.damage.healed / (40.0 * CapitalRecovery.STEP_S))


func test_a_hull_that_heals_back_over_the_limit_keeps_withdrawing_until_it_is_repaired() -> void:
	await _start()
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, NEAR_M, OMEGA)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	_recovery().join(a, {"rate": 0.02, "quiet_s": 1.0, "limit_share": 0.2})
	# Its hull just under the limit, by hits spread over its sections.
	for section: String in a.damage.sections:
		var tough: float = float(CapitalData.section_toughness().get(a.damage.sections[section].kind, 1.0))
		_hit(a, section, a.damage.sections[section].max_hp * (0.85 if not a.damage.sections[section].is_subsystem() else 0.4) / tough)
	var over: float = 0.31 * a.damage.hull_max
	_set_hull(a, 0.29)
	await _fly(5.0, func() -> bool: return bool(brains.brain_state(a).get("leaving", false)))
	assert_eq(brains.brain_state(a)["state"], &"withdraw")
	await _fly(20.0, func() -> bool: return a.damageable.hull.hp > over)
	assert_gt(a.damageable.hull.hp, over, "it healed back over the limit")
	await _fly(1.0)
	assert_eq(brains.brain_state(a)["state"], &"withdraw", "and still leaves")
	a.damageable.restore()
	await _fly(1.0)
	assert_false(bool(brains.brain_state(a)["leaving"]))
	assert_ne(brains.brain_state(a)["state"], &"withdraw", "repaired, it stays")


# No gate and an empty drive: it asks for a way out, finds none and fights on; the drive charged, its brain is asked again.
func test_a_hurt_ship_with_no_way_out_stays_once_it_has_healed() -> void:
	await _start()
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, NEAR_M, OMEGA)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)
	a.jump_drive.fire(SimClock.now())
	_set_hull(a, 0.29)
	await _fly(5.0, func() -> bool: return int(brains.brain_state(a).get("exit", 0)) == 2)
	assert_eq(int(brains.brain_state(a)["exit"]), 2, "no way out")
	await _fly(1.0)
	assert_ne(brains.brain_state(a)["state"], &"withdraw", "it fights on")
	_set_hull(a, 0.45)
	a.jump_drive.charge()
	await _fly(3.0)
	assert_eq(int(brains.brain_state(a)["exit"]), 0, "it may ask again")
	assert_ne(brains.brain_state(a)["state"], &"withdraw", "healed since, it stays")
	assert_false(bool(brains.brain_state(a)["leaving"]))


func _set_hull(cap: CapitalShip, share: float) -> void:
	cap.damage.hull_hp = share * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	_core().note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


func test_a_shadow_ship_that_loses_a_section_drifts_and_holds_its_fire_for_eight_seconds() -> void:
	await _start()
	var near: CapitalShip = _ship("Near", SHADOWS, NEAR_M, OMEGA)
	var far: CapitalShip = _ship("Far", SHADOWS, FAR_M, OMEGA)
	var other: CapitalShip = _ship("Other", Factions.EARTH_ALLIANCE, NEAR_M + 1500.0, OMEGA)
	var caps: Array[CapitalShip] = [near, far, other]
	for cap: CapitalShip in caps:
		cap.damageable.invulnerable = true
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -main.ship.global_basis.z
	for cap: CapitalShip in caps:
		cap.set_course(bow.rotated(main.ship.global_basis.y, 1.0), rest + bow * 40.0)
	CapitalGuns.of(main.world).hold(other, true)  # a missile that hits would push the one that drifts
	await _fly(2.0)  # still coming about
	assert_true(_is_far(far) and not _is_far(near))
	CapitalGuns.of(main.world).hold(other, false)
	for cap: CapitalShip in caps:
		cap.damageable.invulnerable = false
		_hit(cap, "engine_r", 1e4)
		cap.damageable.invulnerable = true
	assert_eq(_recovery().shock_left_s(near), 8.0)
	assert_false(other.in_shock, "only the Shadows'")
	assert_gt(_armed(other), 0)
	CapitalGuns.of(main.world).hold(other, true)
	await _ticks(2)
	var before: Dictionary = {}
	for cap: CapitalShip in caps:
		before[cap] = _velocity(cap)
	var spin: Vector3 = near.angular_velocity
	var far_spin: Vector3 = _core().tier_state(far.get_instance_id())["angular"]
	assert_gt(spin.length(), 1e-4, "it was turning")
	await _fly(7.0)
	for cap: CapitalShip in [near, far]:
		assert_true(cap.in_shock)
		assert_eq(_armed(cap), 0, "%s holds its fire" % cap.name)
		assert_lt((_velocity(cap) - (before[cap] as Vector3)).length(), 0.05, "%s drifts" % cap.name)
	assert_almost_eq(near.angular_velocity, spin, Vector3.ONE * 1e-4, "and turns on")
	assert_almost_eq(_core().tier_state(far.get_instance_id())["angular"], far_spin, Vector3.ONE * 1e-6)
	assert_gt((_velocity(other) - (before[other] as Vector3)).length(), 1.0, "the other flies on")
	await _fly(1.0)
	for cap: CapitalShip in [near, far]:
		assert_false(cap.in_shock, "over after 8 s")
		assert_gt(_armed(cap), 0)
		assert_almost_eq((cap.helm_state()["velocity"] as Vector3), other.helm_state()["velocity"], Vector3.ONE * 1e-3, "its course kept")
	await _fly(12.0)
	for cap: CapitalShip in [near, far]:
		assert_gt((_velocity(cap) - (before[cap] as Vector3)).length(), 1.0, "%s takes its course up again" % cap.name)
	assert_push_error_count(0)


func test_a_missions_hold_outlives_the_shock_and_another_loss_starts_it_again() -> void:
	await _start()
	var cap: CapitalShip = _ship("Held", SHADOWS, NEAR_M, OMEGA)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	guns.hold(cap, true)
	guns.hold_interceptors(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	_hit(cap, "engine_r", 1e4)
	await _fly(6.0)
	assert_almost_eq(_recovery().shock_left_s(cap), 2.0, 0.1)
	_hit(cap, "engine_l", 1e4)
	assert_eq(_recovery().shock_left_s(cap), 8.0)
	await _fly(8.1)
	assert_false(cap.in_shock)
	assert_eq(_armed(cap), 0, "still told to hold")
	guns.hold(cap, false)
	guns.hold_interceptors(cap, false)
	CapitalBeams.of(main.world).hold(cap, false)
	assert_gt(_armed(cap), 0)
	# A repair ends a shock at once.
	_recovery().shock(cap, 8.0)
	assert_eq(_armed(cap), 0)
	cap.damageable.restore()
	assert_false(cap.in_shock)
	assert_gt(_armed(cap), 0)
	# So does the end of its power: a hulk has nothing to hold.
	_recovery().shock(cap, 8.0)
	cap.scuttle()
	assert_true(cap.is_hulk())
	assert_false(cap.in_shock)
	assert_eq(_recovery().shock_left_s(cap), 0.0)


func test_a_flown_ship_in_shock_drifts_whatever_its_pilot_does() -> void:
	await _start(OMEGA)
	var seat := main.ship as FlownCapital
	assert_not_null(seat)
	main.debug_throttle = 1.0
	await _ticks(30)
	var cap: CapitalShip = seat.capital
	_recovery().shock(cap, 8.0)
	await _ticks(2)
	var before: Vector3 = cap.linear_velocity
	main.debug_rot = Vector3(0.0, 1.0, 0.0)
	var spin: Vector3 = cap.angular_velocity
	await _ticks(60)
	assert_almost_eq(cap.linear_velocity, before, Vector3.ONE * 0.02, "its mains are cold")
	assert_almost_eq(cap.angular_velocity, spin, Vector3.ONE * 1e-4)
	assert_eq(_armed(cap), 0)
	await _fly(7.5)
	assert_gt((cap.linear_velocity - before).length(), 0.1, "its pilot has it back")


func test_the_console_shows_and_starts_both() -> void:
	await _start()
	var cap: CapitalShip = _ship("Console", Factions.EARTH_ALLIANCE, NEAR_M)
	assert_true(_console("capital focus Console").ok)
	assert_true(_console("recovery on").ok)
	_hit(cap, "bow", 1000.0)
	assert_true(_console("recovery heal 20").ok)
	assert_almost_eq(cap.damage.healed, 20.0 * 10.0, 1e-6)
	assert_true(_console("recovery shock 5").ok)
	assert_almost_eq(_recovery().shock_left_s(cap), 5.0, 0.1)
	assert_eq(int(DebugConsole.registry.read("recovery.healers")["value"]), 1)
	assert_true(_console("recovery off").ok)
	assert_eq(_recovery().healer_count(), 0)
