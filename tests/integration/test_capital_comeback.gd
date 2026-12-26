extends TestSteps
## A computer-flown capital that withdrew comes back (`CapitalComeback`, Q308) in the real main scene: healed above half its hull it
## turns back while an ally fights and not before, gone through its own point it comes out of another behind the ally, a repair
## brings any ship back, and one that left on orders or opens no point of its own stays away.

const SPEED_UP: float = 8.0
const OMEGA: StringName = &"ea_omega"
const NOVA: StringName = &"ea_nova"
const QUICK: Dictionary = {"rate": 0.05, "quiet_s": 1.0, "limit_share": 0.3}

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
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 7
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)


func after_each() -> void:
	_speed(false)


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


# A ship `ahead_m` before the player and `aside_m` beside, whose weapons are held, so that nothing here is hurt but by the test.
func _ship(display_name: String, faction: StringName, ahead_m: float, aside_m: float = 0.0, type: StringName = OMEGA) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, display_name, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.x * aside_m), nose)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


func _set_hull(cap: CapitalShip, share: float) -> void:
	cap.damage.hull_hp = share * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	for name: String in cap.damage.sections:  # every section wounded, so that healing has somewhere to go
		var s: CapitalSection = cap.damage.sections[name]
		if not s.is_subsystem():
			s.hp = 0.3 * s.max_hp
			s.state = CapitalSection.State.DAMAGED


func _recovery() -> CapitalRecovery:
	return CapitalRecovery.of(main.world)


func _brains() -> CapitalBrains:
	return CapitalBrains.of(main.world)


func _state(cap: CapitalShip) -> StringName:
	return StringName(_brains().brain_state(cap).get("state", &""))


# `cap`, hurt, leaves through its own point.
func _send_out(cap: CapitalShip) -> void:
	_set_hull(cap, 0.25)
	await _fly(240.0, func() -> bool: return not cap.visible)
	assert_false(cap.visible, "%s is gone" % cap.name)


func test_on_its_way_out_it_turns_back_once_healed_above_half_and_an_ally_fights() -> void:
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	a.jump_drive.fire(SimClock.now())  # no point of its own: it makes for the gate
	_recovery().join(a, QUICK)
	_set_hull(a, 0.25)
	await _fly(10.0, func() -> bool: return _brains().withdrawing_via(a) == CapitalWithdraw.VIA_GATE)
	assert_eq(_brains().withdrawing_via(a), CapitalWithdraw.VIA_GATE)
	await _fly(20.0, func() -> bool: return a.damageable.hull.fraction() > 0.54)
	assert_almost_eq(a.damageable.hull.fraction(), 0.55, 0.011, "as far as it heals")
	await _fly(2.0)
	assert_eq(_brains().withdrawing_via(a), CapitalWithdraw.VIA_GATE, "nobody fights: it goes on")
	var foe: CapitalShip = _ship("Raider Omega", Factions.RAIDERS, 9000.0)
	await _fly(3.0)
	assert_true(_state(a) in [&"approach", &"engage"], "back into the fight (%s)" % _state(a))
	assert_eq(_brains().withdrawing_via(a), &"")
	assert_eq(int(_brains().brain_state(a)["target"]), foe.get_instance_id())
	assert_eq(_recovery().comeback.turned_back, 1)
	for node: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		assert_null((node as Jumpgate).traffic.ticket_of(a), "its place at the gate is free")
	assert_push_error_count(0)


# A brain runs with no weapon left against its enemies, however whole its hull is: turned back, it would run again at once, for ever.
func test_with_no_weapon_left_it_goes_though_its_hull_is_whole() -> void:
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	_recovery().join(a, QUICK)
	assert_false(CapitalBrainSpec.is_disarmed(a))
	_ship("Omega B", Factions.EARTH_ALLIANCE, 3000.0, 4000.0)
	_ship("Raider Omega", Factions.RAIDERS, 9000.0, 4000.0)
	assert_true(CapitalComeback.fit(a))
	for name: String in a.damage.mounts:
		(a.damage.mounts[name] as CapitalMount).alive = false
	_brains().refresh(a)
	assert_true(CapitalBrainSpec.is_disarmed(a))
	await _fly(8.0)
	assert_eq(_state(a), &"withdraw")
	assert_eq(_recovery().comeback.turned_back, 0, "nobody turns it back")
	assert_lte(_brains().calls.made, 1, "and it calls its jump once")


func test_gone_it_comes_back_behind_the_ally_that_fights() -> void:
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	_recovery().join(a, QUICK)
	var tubes: CapitalTubes = CapitalGuns.of(main.world).tubes
	tubes.put(a, PackedInt32Array([7]))
	await _send_out(a)
	assert_eq(_recovery().comeback.away(), [a] as Array[CapitalShip])
	a.jump_drive.charge()
	await _fly(15.0)
	assert_gt(a.damageable.hull.fraction(), 0.5, "it heals out of play")
	assert_false(a.visible, "no ally fights")
	var ally: CapitalShip = _ship("Omega B", Factions.EARTH_ALLIANCE, 3000.0, 4000.0)
	var foe: CapitalShip = _ship("Raider Omega", Factions.RAIDERS, 9000.0, 4000.0)
	await _fly(5.0, func() -> bool: return a.visible)
	assert_true(a.visible, "it is back")
	assert_eq(tubes.rounds(a), PackedInt32Array([7]), "with the missiles it had left, no more")
	await _fly(20.0, func() -> bool: return not VortexTransits.of(main.world).is_passing(a))
	assert_gt(a.global_position.distance_to(foe.global_position), 6000.0, "not among its enemies")
	assert_gt(a.global_position.distance_to(ally.global_position), 2000.0)
	assert_gt((-a.global_basis.z).dot((foe.global_position - a.global_position).normalized()), 0.5, "its bow to them")
	await _fly(3.0)
	assert_true(_state(a) in [&"approach", &"engage"], "and it fights (%s)" % _state(a))
	assert_false(bool(_brains().brain_state(a)["leaving"]))
	assert_true(_recovery().comeback.away().is_empty())
	assert_eq(_recovery().comeback.came_back, 1)
	assert_false(ally.is_hulk() or foe.is_hulk(), "its point hurt nobody")
	# Hurt again it leaves again.
	_set_hull(a, 0.25)
	await _fly(5.0, func() -> bool: return _state(a) == &"withdraw")
	assert_eq(_state(a), &"withdraw")
	assert_push_error_count(0)


func test_a_repair_brings_a_ship_back_and_nothing_else_one_that_does_not_heal() -> void:
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	await _send_out(a)
	a.jump_drive.charge()
	var _foe: CapitalShip = _ship("Raider Omega", Factions.RAIDERS, 9000.0, 4000.0)
	await _fly(5.0)
	assert_false(a.visible, "its allies fight on without it")
	a.damageable.restore()
	await _fly(3.0)
	assert_true(a.visible)
	assert_eq(a.damageable.hull.fraction(), 1.0)


func test_a_ship_that_left_by_a_gate_and_opens_no_point_of_its_own_stays_away() -> void:
	var a: CapitalShip = _ship("Nova A", Factions.EARTH_ALLIANCE, 3000.0, 0.0, NOVA)
	var gate: Transform3D = main.gates.gate().global_transform
	a.global_transform = Transform3D(Basis.looking_at(gate.basis.z, gate.basis.y), gate * Vector3(300.0, 200.0, -2800.0))  # before its mouth
	_recovery().join(a, QUICK)
	assert_false(a.can_open_jump_point())
	_set_hull(a, 0.25)
	await _fly(10.0, func() -> bool: return _brains().withdrawing_via(a) == CapitalWithdraw.VIA_GATE)
	assert_eq(_brains().withdrawing_via(a), CapitalWithdraw.VIA_GATE)
	await _fly(300.0, func() -> bool: return not a.visible)
	assert_false(a.visible, "it is gone")
	assert_eq(_recovery().comeback.away(), [a] as Array[CapitalShip])
	assert_false(JumpCapability.is_destroyed(a), "and whole")
	var _ally: CapitalShip = _ship("Omega B", Factions.EARTH_ALLIANCE, 3000.0, 4000.0)
	var _foe: CapitalShip = _ship("Raider Omega", Factions.RAIDERS, 9000.0, 4000.0)
	await _fly(15.0)
	assert_true(CapitalComeback.fit(a), "healed above half")
	assert_false(_recovery().comeback.fight_of(a).is_empty(), "and its allies fight")
	assert_false(a.visible)
	a.damageable.restore()
	await _fly(5.0)
	assert_false(a.visible, "nor does a repair bring it back")
	assert_eq(_recovery().comeback.came_back, 0)
	assert_push_error_count(0)


func test_a_ship_that_left_on_orders_stays_away() -> void:
	var a: CapitalShip = _ship("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	_recovery().join(a, QUICK)
	SimCore.for_tree(get_tree()).core.capital_set_orders(a.get_instance_id(), 0, 0, false, true)  # jump out
	await _fly(240.0, func() -> bool: return not a.visible)
	assert_false(a.visible)
	assert_true(_recovery().comeback.away().is_empty())
