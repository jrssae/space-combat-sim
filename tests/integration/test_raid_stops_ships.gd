extends RaidCase
## Raiders steal, they do not destroy: a wing shoots out the engines of a freighter, a liner or a mining transport and leaves it
## adrift with most of its hull, near and far alike, and whoever shoots at a raider is dealt with first.

## How long a stopped ship is watched: the bolts on their way land, and none come after.
const AFTER_S: float = 6.0
const LEFT_ALONE_S: float = 10.0
const ARMED: Array[StringName] = [&"saturn_3_freighter", &"saturn_8_transport"]


func test_an_armed_freighter_is_left_adrift_near_and_far() -> void:
	for far: bool in [false, true]:
		await _check_stopped(&"saturn_3_freighter", 3, far, 60.0)


func test_an_unarmed_shuttle_is_left_adrift_near_and_far() -> void:
	for far: bool in [false, true]:
		await _check_stopped(&"ea_shuttle", 3, far, 60.0)


func test_a_big_freighter_that_shoots_back_is_left_adrift_near_and_far() -> void:
	for far: bool in [false, true]:
		await _check_stopped(&"saturn_8_transport", 4, far, 90.0)


func test_a_liner_is_left_adrift_near_on_one_thread_and_six() -> void:
	var seen: Array[Array] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		await get_tree().physics_frame  # both worlds start on the same side of a tick
		await _check_stopped(&"ea_asimov", 6, false, 180.0)
		seen.append(_engines_and_hull(tw.capitals[0]))
	assert_eq(seen[0][0], 0.0, "none of its four engines works")
	assert_eq(seen[1], seen[0], "the same engines and hull on six threads")


func test_a_liner_is_left_adrift_far() -> void:
	await _check_stopped(&"ea_asimov", 6, true, 180.0)


func test_a_mining_transport_is_left_adrift() -> void:
	await _check_stopped(&"ea_mining_transport", 6, false, 300.0)


# A wing of `raiders` stops a ship of `type` within `within_s`, and leaves it alone with most of its hull.
func _check_stopped(type: StringName, raiders: int, far: bool, within_s: float) -> void:
	var what: String = "%s %s" % [type, "far" if far else "near"]
	_open(raiders, 0, far)
	var at := Vector3(0.0, 0.0, -FAR_M if far else -8000.0)
	var prey: RigidBody3D = _prey(type, at)
	_wing(raiders, at)
	_fast()
	var took_s: float = await _until(func() -> bool: return _hull(prey).destroyed or StoppedShips.cannot_move(prey), within_s)
	assert_gt(took_s, 0.0, "%s is stopped" % what)
	assert_false(_hull(prey).destroyed, "%s: and not destroyed" % what)
	assert_eq(prey.has_meta(TierDirector.TIER_META), far, "%s: it flew where it should" % what)
	await _seconds(AFTER_S)
	var left: float = _hull(prey).hp
	assert_gt(_hull(prey).fraction(), 0.5, "%s keeps most of its hull" % what)
	var before: Vector3 = _velocity(prey)
	await _seconds(LEFT_ALONE_S)
	if type in ARMED:  # its turrets still shoot, so the raid goes for them
		assert_gt(_hull(prey).fraction(), 0.5, "%s: still most of its hull" % what)
	else:
		assert_eq(_hull(prey).hp, left, "%s is left alone" % what)
	if prey is CapitalShip:
		assert_almost_eq(_velocity(prey), before, Vector3.ONE * 0.5, "%s drifts" % what)
	else:
		assert_lt(_velocity(prey).length(), maxf(before.length() - 1.0, 1.0), "%s brakes on its thrusters" % what)
	gut.p("%s: stopped after %.0f s, hull %.0f %%" % [what, took_s, 100.0 * _hull(prey).fraction()])


static func _engines_and_hull(cap: CapitalShip) -> Array:
	return [cap.damage.engine_share(), _hull(cap).hp]


static func _velocity(body: RigidBody3D) -> Vector3:
	var pose: Array = TierDirector.row_pose(body)
	return pose[1] if not pose.is_empty() else body.linear_velocity


func test_a_raider_under_fire_turns_on_the_shooter_and_goes_back_when_the_fire_stops() -> void:
	for far: bool in [false, true]:
		var what: String = "far" if far else "near"
		_open(1, 1, far)
		var at := Vector3(0.0, 0.0, -FAR_M if far else -8000.0)
		_prey(&"ea_asimov", at)
		var raider: Combatant = _wing(1, at)[0]
		raider.damageable.invulnerable = true
		var escort: Combatant = tw.fighter(ShipPool.ALLY_TYPE, "ESCORT", at + Vector3(1500.0, 600.0, -2600.0), 5)
		escort.driver.brain = null  # it only has to be there: the shots below are its
		await _seconds(2.0)
		assert_eq(_target_of(raider), "PREY", "%s: the liner's engines, whoever flies beside it" % what)
		for i: int in 2:
			raider.damageable.apply_hit(HitInfo.new(raider.damageable.get_instance_id(), escort.ship.get_instance_id(),
					escort.faction, 1.0, raider.ship.global_position))
			await _seconds(0.5)
		var turned_s: float = await _until(func() -> bool: return _target_of(raider) == "ESCORT", 8.0)
		assert_gt(turned_s, 0.0, "%s: who shoots at it comes first, after its jink" % what)
		await _seconds(2.0)
		assert_eq(_target_of(raider), "ESCORT", "%s: and stays so for a few seconds" % what)
		var back_s: float = await _until(func() -> bool: return _target_of(raider) == "PREY", 6.0)
		assert_gt(back_s, 0.0, "%s: back to the engines once the fire is over" % what)


func test_a_raider_turns_on_a_warship_only_while_it_shoots_on_one_thread_and_six() -> void:
	for far: bool in [false, true]:
		var seen: Array[Array] = []
		for threads: int in [1, 6]:
			Settings.set_value(&"perf_threads", threads)
			await get_tree().physics_frame  # both worlds start on the same side of a tick
			seen.append(await _fired_on_by_a_warship("far" if far else "near", far))
		assert_eq(seen[1], seen[0], "the same places on six threads")


func test_a_far_warships_misses_turn_raiders_on_it_too() -> void:
	_open(6, 0, true)
	var at := Vector3(0.0, 0.0, -FAR_M)
	var warship: CapitalShip = tw.cruiser(Factions.EARTH_ALLIANCE, "WARSHIP", at)
	CapitalBeams.of(tw.world).hold(warship, true)
	var raiders: Array[Combatant] = _wing(6, at)
	for raider: Combatant in raiders:
		raider.damageable.invulnerable = true
	var turned := func() -> bool:
		return raiders.any(func(c: Combatant) -> bool:
			var pilot: AiPilotDriver = CarrierPads.driver_of(c.ship)
			return pilot.last_attacker_id == 0 and _target_of(c) == "WARSHIP")
	assert_gt(await _until(turned, 20.0), 0.0, "one that no shot has hit yet turns on it")


# A raider on its way to a liner is shot at by an Omega near by, whose own guns are held: where it was at the end.
func _fired_on_by_a_warship(what: String, far: bool) -> Array:
	_open(1, 0, far)
	var at := Vector3(0.0, 0.0, -FAR_M if far else -8000.0)
	_prey(&"ea_asimov", at)
	var warship: CapitalShip = tw.cruiser(Factions.EARTH_ALLIANCE, "WARSHIP", at + Vector3(2500.0, 1200.0, -2600.0))
	CapitalGuns.of(tw.world).hold(warship, true)
	CapitalBeams.of(tw.world).hold(warship, true)
	var raider: Combatant = _wing(1, at)[0]
	raider.damageable.invulnerable = true
	await _seconds(2.0)
	assert_eq(_target_of(raider), "PREY", "%s: it passes over a warship that leaves it alone" % what)
	for i: int in 2:
		raider.damageable.apply_hit(HitInfo.new(raider.damageable.get_instance_id(), warship.get_instance_id(),
				warship.faction, 1.0, raider.ship.global_position))
		await _seconds(0.5)
	assert_gt(await _until(func() -> bool: return _target_of(raider) == "WARSHIP", 8.0), 0.0, "%s: one that shoots at it comes first" % what)
	assert_gt(await _until(func() -> bool: return _target_of(raider) == "PREY", 8.0), 0.0, "%s: back to the engines once the fire is over" % what)
	return [TierDirector.flying_position(raider.ship), raider.ship.global_basis]


func test_the_same_raid_on_one_thread_and_six_and_on_both_schedules() -> void:
	for far: bool in [false, true]:
		var seen: Dictionary = {}
		for step: StringName in [&"threaded", &"delayed"]:
			for threads: int in [1, 6]:
				Settings.set_value(&"sim_step", step)
				Settings.set_value(&"perf_threads", threads)
				await get_tree().physics_frame  # every world starts on the same side of a tick
				_open(3, 0, far)
				var at := Vector3(0.0, 0.0, -FAR_M if far else -8000.0)
				var prey: RigidBody3D = _prey(&"saturn_3_freighter", at)
				var raiders: Array[Combatant] = _wing(3, at)
				for tick: int in 60 * 28:
					await get_tree().physics_frame
				var told := PackedStringArray([str(_hull(prey).hp), str((prey as Ship).adrift)])
				for body: RigidBody3D in [prey] + raiders.map(func(c: Combatant) -> RigidBody3D: return c.ship):
					told.append(str(TierDirector.flying_position(body)))
				seen["%s %d" % [step, threads]] = " ".join(told)
		assert_lt(float(str(seen["threaded 1"]).get_slice(" ", 0)), 640.0, "the raid had begun")
		for key: String in seen:
			assert_eq(seen[key], seen["threaded 1"], "%s, %s" % ["far" if far else "near", key])


func test_a_raiders_hull_carries_nothing_that_would_blow_a_ship_up() -> void:
	_open(1)
	var raider: Combatant = _wing(1, Vector3(0.0, 0.0, -8000.0))[0]
	assert_null(raider.missiles, "a raider has guns only")
	assert_false(raider.ship.spec.weapon.has_beam_pulses(), "that fire bolts")
	var carrier: CapitalShip = tw.cruiser(Factions.RAIDERS, "CARRIER", Vector3(0.0, 0.0, -9000.0), Vector3.ZERO, &"raider_strike_carrier")
	assert_eq((carrier.hardpoints().get("weapons", []) as Array).size(), 0, "its carrier has its fighters and no weapon")
