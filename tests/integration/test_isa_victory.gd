extends GutTest
## The ISA Victory (2 990 m) in the real main scene, on its generated asset: it spawns from its catalog entry with its beams, its big gun and
## fifteen folded turrets; it pushes on a gravitic drive with its bow held; its forward and rear beams fire in turn at capitals; its turrets
## rise for a fight, their beams on fighters and their interceptors on missiles, and fold again after it; its big gun destroys a mighty ship
## with one shot and leaves it a minute without power, which an AI captain spends on no small one; its Starfuries and Kestrels use the
## hall behind the slatted door; it leaves by its own jump point, and dies by its plan.

const VICTORY: StringName = &"isa_victory"
const ISA: StringName = &"isa"
const MAIN_BEAM: String = "isa_fusion_beam"
const TURRET_BEAM: String = "isa_turret_beam"
const BIG_GUN: String = "isa_main_gun"
## What it is to do ahead, back and sideways, m/s2.
const AHEAD_MPS2: float = 8.0
const BACK_MPS2: float = 4.0
const ASIDE_MPS2: float = 1.7
## How far its forward beams lie under its middle, m.
const BEAMS_LOW_M: float = 60.0
const SPEED_UP: float = 4.0
const FAST: float = 8.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false  # its targets launch nothing
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_normal_speed()
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _fly(seconds: float, done: Callable = Callable(), speed_up: float = SPEED_UP) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * speed_up)
	Engine.time_scale = speed_up
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(speed_up))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


# A capital `ahead_m` along the player's nose and `side_m` to its right, its bow along the player's turned by `yaw_deg`. It holds
# still there, or is left to its brain.
func _spawn(type: StringName, faction: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.x * side_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


# A silent hostile capital to be shot at, level with the forward beams, which lie under the ship's middle.
func _target(type: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, Factions.RAIDERS, ahead_m, side_m, yaw_deg)
	if cap != null:
		cap.global_position -= main.ship.global_basis.y * BEAMS_LOW_M
		_guns().hold(cap, true)
		_guns().hold_interceptors(cap, true)
		_beams().hold(cap, true)
	return cap


# A raider fighter that sits still and cannot die, at `at` in `cap`'s frame.
func _raider(cap: CapitalShip, at: Vector3) -> Combatant:
	var before: Array[Combatant] = main.ships.alive(ShipPool.DEFAULT_TYPE).duplicate()
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if not before.has(c):
			c.damageable.hull.max_hp = 1.0e6
			c.damageable.hull.hp = 1.0e6
			c.ship.global_transform = Transform3D(main.ship.global_basis, cap.global_transform * at)
			c.ship.linear_velocity = main.world.rest_velocity()
			c.ship.angular_velocity = Vector3.ZERO
			SimCore.touch_moved(c.ship)
			return c
	return null


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)


# The states of `cap`'s emitters of `weapon`, by their mounts' names.
func _states(cap: CapitalShip, weapon: String) -> Dictionary[String, Dictionary]:
	var out: Dictionary[String, Dictionary] = {}
	for k: int in _beams().beams_of(cap):
		var s: Dictionary = _beams().state(k)
		if (s["mount"] as Dictionary)["weapon"] == weapon:
			out[str((s["mount"] as Dictionary)["name"])] = s
	return out


# How many of `cap`'s main beams burn now.
func _firing(cap: CapitalShip) -> int:
	return _states(cap, MAIN_BEAM).values().filter(func(s: Dictionary) -> bool: return int(s["phase"]) == CapitalBeams.PHASE_FIRING).size()


# How far up `cap`'s turrets are, the lowest and the highest.
func _raised(cap: CapitalShip) -> Vector2:
	var out := Vector2(1.0, 0.0)
	for pair: CapitalGunPair in cap.gun_pairs:
		if not pair.turns_only:
			out = Vector2(minf(out.x, pair.raised), maxf(out.y, pair.raised))
	return out


func test_it_spawns_from_its_catalog_entry_with_its_beams_and_folded_turrets() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq(cap.faction, ISA)
	assert_eq(cap.capital_class, &"dreadnought")
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(VICTORY))["hull"]), "the loadout's hull points")
	assert_eq(CapitalPropulsion.main_count(cap.layout), 4, "a nozzle each low pod, two for the one on the middle line")
	assert_eq(cap.damage.sections.size(), 14, "its fourteen sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var count: Dictionary = {}
	for m: Dictionary in BeamMounts.of_hardpoints(cap.hardpoints(), VICTORY):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
	assert_eq(count, {MAIN_BEAM: 8, BIG_GUN: 1, TURRET_BEAM: 15})
	assert_true(CapitalGunMounts.of_hardpoints(cap.hardpoints(), VICTORY).is_empty(), "no guns that fire bolts")
	assert_eq(CapitalGunMounts.interceptors_of(cap.hardpoints(), VICTORY).size(), 15, "an interceptor a turret")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), VICTORY).is_empty(), "no mines")
	assert_eq(cap.gun_pairs.filter(func(p: CapitalGunPair) -> bool: return not p.turns_only).size(), 15, "and its model on each")
	assert_eq(_raised(cap), Vector2.ZERO, "folded in peace")
	assert_eq(cap.hangar.stock_from_loadout(), 14, "twelve Starfuries and two Kestrels")


func test_it_pushes_hardest_ahead_half_as_hard_back_and_less_aside_with_its_bow_held() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 5000.0)
	if cap == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	var least_bow: Array[float] = [1.0]
	for leg: Array in [[bow, AHEAD_MPS2], [-bow, BACK_MPS2], [cap.global_basis.x, ASIDE_MPS2]]:
		var way: Vector3 = leg[0]
		cap.linear_velocity = rest
		cap.set_course(bow, rest + way * 400.0)
		var at: Array[Vector2] = []
		var t0: float = SimClock.now()
		await _fly(25.0, func() -> bool:
			at.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(way)))
			least_bow[0] = minf(least_bow[0], (-cap.global_basis.z).dot(bow))
			return false)
		var a: Vector2 = at.filter(func(s: Vector2) -> bool: return s.x <= 5.0).back()  # the drive spun up
		var push: float = (at.back().y - a.y) / (at.back().x - a.x)
		assert_almost_eq(push, float(leg[1]), 0.05 * float(leg[1]), "%.2f m/s2 along %s" % [push, way.round()])
	assert_gt(least_bow[0], 0.999, "it never turned about: a gravitic drive")


func test_its_four_beams_ahead_and_its_four_astern_fire_in_turn() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 2000.0, -9000.0)
	var ahead: CapitalShip = _target(&"ea_nova", 7000.0, -9000.0, 90.0)
	var astern: CapitalShip = _target(&"ea_nova", -3000.0, -9000.0, 90.0)
	if cap == null or ahead == null or astern == null:
		return
	for each: CapitalShip in [ahead, astern]:
		each.damageable.invulnerable = true
		each.damageable.hull.hp = 10000.0  # too worn to be worth the big gun
	var lit: Dictionary[String, int] = {}
	var most: Array[int] = [0, 0]
	var on_before: Dictionary[String, bool] = {}
	await _fly(50.0, func() -> bool:
		var on: Array[int] = [0, 0]
		for name: String in _states(cap, MAIN_BEAM):
			var fires: bool = int(_states(cap, MAIN_BEAM)[name]["phase"]) == CapitalBeams.PHASE_FIRING
			if fires:
				on[1 if name.contains("stern") else 0] += 1
				if not on_before.get(name, false):
					lit[name] = lit.get(name, 0) + 1
			on_before[name] = fires
		most[0] = maxi(most[0], on[0])
		most[1] = maxi(most[1], on[1])
		return false)
	assert_eq(lit.size(), 8, "each of the eight had its turn: %s" % lit)
	assert_eq(most, [1, 1] as Array[int], "one at a time ahead and one astern, while the others recharge")
	for name: String in lit:
		assert_between(lit[name], 1, 3, "%s: once a cycle" % name)


func test_its_turrets_rise_for_a_fight_fire_at_the_fighter_and_fold_after_it() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 2000.0)
	if cap == null:
		return
	await _fly(3.0)
	assert_eq(_raised(cap), Vector2.ZERO, "nothing near: folded")
	var raider: Combatant = _raider(cap, Vector3(900.0, 300.0, -900.0))
	var struck: Array[float] = [0.0]
	raider.damageable.hits_landed.connect(func(summary: HitSummary) -> void: struck[0] += summary.applied)
	await _fly(1.2)
	assert_between(_raised(cap).y, 0.05, 0.95, "on the way up")
	assert_eq(struck[0], 0.0, "no shot before it is up")
	await _fly(10.0)
	assert_eq(_raised(cap), Vector2.ONE, "all of them up")
	var id: int = raider.ship.get_instance_id()
	var on_it: Array = _states(cap, TURRET_BEAM).values().filter(func(s: Dictionary) -> bool: return int(s["target"]) == id)
	assert_gt(on_it.size(), 2, "the turrets of that side take the fighter")
	assert_gt(struck[0], 0.0, "and hit it")
	main.ships.release(raider)
	await _fly(60.0, func() -> bool: return _raised(cap) == Vector2.ZERO)
	assert_eq(_raised(cap), Vector2.ZERO, "folded again")


func test_its_big_gun_destroys_a_nova_and_leaves_it_without_power_for_a_minute() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 2000.0, -9000.0)
	var nova: CapitalShip = _target(&"ea_nova", 9000.0, -9000.0)
	if cap == null or nova == null:
		return
	var gun: MainGun = MainGun.of(cap)
	assert_not_null(gun)
	var charged: Array[float] = [0.0]
	await _fly(20.0, func() -> bool:
		charged[0] = maxf(charged[0], gun.charge)
		return gun.out)
	assert_gt(charged[0], 0.9, "its arcs form first")
	assert_true(nova.damageable.hull.destroyed, "one shot")
	assert_true(cap.in_shock, "no power")
	assert_almost_eq(gun.left_s(), 60.0, 1.0)
	assert_string_contains(str(DebugConsole.registry.read("beams.big_guns")["value"]), "no power", "the console says so")
	var enemy: CapitalShip = _target(&"ea_hyperion", 8000.0, -9000.0, 90.0)
	enemy.damageable.invulnerable = true
	var velocity: Vector3 = cap.linear_velocity
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	var shots: Array[int] = [0]
	var count: Callable = func() -> bool:
		shots[0] += _firing(cap)
		return false
	await _fly(1.0)
	await _fly(50.0, count, FAST)
	assert_eq(shots[0], 0, "it fires nothing")
	assert_lt(cap.linear_velocity.distance_to(velocity), 0.5, "and drifts")
	await _fly(30.0, func() -> bool: return not gun.out)
	assert_false(cap.in_shock, "its power is back")
	await _fly(30.0, count)
	assert_gt(shots[0], 0, "and it fires again")
	assert_false(gun.out, "but spends no such shot on a Hyperion")
	assert_false(enemy.damageable.hull.destroyed)


func test_its_starfuries_and_a_kestrel_leave_by_the_slatted_door_and_come_home() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 3000.0)
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	h.auto = false
	assert_eq(h.stock_from_loadout(), 14)
	h.prepare_pool()
	var lowest: Array[float] = [1.0]
	var health: Callable = func() -> void:
		for entry: Dictionary in h.craft_out():
			lowest[0] = minf(lowest[0], (entry["combatant"] as Combatant).damageable.hull.fraction())
	assert_false(cap.bay_door_open("bay_aft"), "shut in peace")
	for wing: int in 2:
		assert_eq(h.launch_wing(), 6, "wing %d of six" % wing)
		await _fly(90.0, func() -> bool:
			health.call()
			return h.queued_count() == 0 and h.out_count() == 6 * (wing + 1) and not h.is_launching())
	assert_eq(h.launch(&"ea_atmo_shuttle", 1), 1)
	await _fly(60.0, func() -> bool:
		health.call()
		return h.out_count() == 13 and not h.is_launching())
	assert_eq(h.out_count(), 13, "all out")
	await _fly(10.0)
	assert_eq(h.recall_all(), 13)
	await _fly(500.0, func() -> bool:
		health.call()
		return h.out_count() == 0, FAST)
	assert_eq([h.out_count(), h.recoveries], [0, 13], "all aboard again")
	# Two craft may brush each other in the line at the door; touching the ship itself would cost far more.
	assert_gt(lowest[0], 0.95, "none hit the ship or its door")
	await _fly(30.0, func() -> bool: return not cap.bay_door_open("bay_aft"))
	assert_false(cap.bay_door_open("bay_aft"), "and the door shuts behind them")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 5000.0, 0.0, 0.0, true)
	var nova: CapitalShip = _target(&"ea_nova", 5000.0, 60000.0)
	if cap == null or nova == null:
		return
	await wait_physics_frames(3)
	assert_true(MainGun.of(cap).worth_it(nova.get_instance_id()), "a ship to spend the big gun on")
	assert_true(cap.can_open_jump_point())
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(90.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	assert_false(MainGun.of(cap).worth_it(nova.get_instance_id()), "a minute without power would keep it here")
	await _fly(600.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Console hits on `section` until it is lost: a hit next to one of its mounts takes the mount first.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.max_hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


func test_it_dies_by_its_plan_when_its_reactor_is_lost() -> void:
	var cap: CapitalShip = _spawn(VICTORY, ISA, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var reactor: String = ""
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
		if (cap.damage.sections[section] as CapitalSection).kind == CapitalSection.REACTOR:
			reactor = section
	_blow(cap, "pod_l")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without a pod")
	assert_almost_eq(cap.damage.engine_share(), 2.0 / 3.0, 1e-6, "with two of its three engines")
	_blow(cap, reactor)
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_false(cap.visible, "it left play")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
