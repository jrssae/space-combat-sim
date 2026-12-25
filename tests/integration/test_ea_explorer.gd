extends GutTest
## The Explorer (6 103 m) in the real main scene, on its generated asset: it spawns from its catalog entry unarmed, its eight engines dark
## until it thrusts and its wheel turning; all its 24 Starfuries leave the two open bays and come home without touching the hull; it leaves
## by its own jump point and dies by its plan.

const EXPLORER: StringName = &"ea_explorer"
const NOZZLES: int = 8
const STARFURY: StringName = &"starfury_ally"
## Half the box a Starfury is watched by, m.
const CRAFT_HALF_M := Vector3(5.0, 3.0, 5.0)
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
	Settings.set_value(&"tier_radius_m", 40000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false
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


# The Explorer `ahead_m` along the player's nose, its bow the same way. It holds still there, or is left to its brain.
func _spawn(ahead_m: float, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(EXPLORER, Factions.EARTH_ALLIANCE, "EXPLORER", rest)
	assert_not_null(cap, "the Explorer is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), nose)
	if not brain:
		cap.set_course(-nose.z, rest)
	return cap


func test_it_spawns_unarmed_and_dark_lights_eight_engines_under_thrust_and_turns_its_wheel() -> void:
	var cap: CapitalShip = _spawn(8000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [Factions.EARTH_ALLIANCE, &"dreadnought"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(EXPLORER))["hull"]), "the loadout's hull points")
	assert_eq(cap.damage.sections.size(), 13, "its thirteen sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	assert_true(BeamMounts.of_hardpoints(cap.hardpoints(), EXPLORER).is_empty(), "no beams")
	assert_true(CapitalGunMounts.of_hardpoints(cap.hardpoints(), EXPLORER).is_empty(), "no guns")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), EXPLORER).is_empty(), "no interceptors")
	assert_eq(cap.hangar.stock_from_loadout(), 24, "two dozen Starfuries are its defense")
	assert_eq(cap.rotors.size(), 1, "the wheel turns on its own body")
	var was: float = cap.rotors[0].angle
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	assert_eq(plumes.glow_count(), NOZZLES)
	await _fly(2.0)
	assert_eq(range(NOZZLES).filter(func(i: int) -> bool: return plumes.glow_shown(i)), [], "coasting it shows no light")
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	await _fly(4.0)
	for i: int in NOZZLES:
		assert_almost_eq(plumes.glow_level(i), 1.0, 0.01, "engine %d burns" % i)
	assert_gt(absf(angle_difference(was, cap.rotors[0].angle)), 0.1, "the wheel has turned")


# Whether a Starfury at `craft` touches `cap`'s hull.
func _touches(cap: CapitalShip, craft: Transform3D) -> bool:
	var box := BoxShape3D.new()
	box.size = 2.0 * CRAFT_HALF_M
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = craft
	query.collision_mask = cap.collision_layer
	for hit: Dictionary in cap.get_world_3d().direct_space_state.intersect_shape(query, 16):
		if hit["collider"] == cap:
			return true
	return false


func test_all_24_starfuries_leave_the_two_bays_and_come_home_without_touching_the_hull() -> void:
	var cap: CapitalShip = _spawn(8000.0)
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	h.auto = false
	assert_eq(h.stock_from_loadout(), 24)
	h.prepare_pool()
	await wait_physics_frames(3)
	var bay: Dictionary = (cap.hardpoints()["bays"] as Array)[0]
	var mouth: Array = bay["exit"]
	var side := Vector3(float(mouth[0]) + 0.5 * float(bay["mouth_m"][0]) + 3.0, float(mouth[1]), float(mouth[2]) + 20.0)
	assert_true(_touches(cap, cap.global_transform * Transform3D(Basis.IDENTITY, side)), "the check sees a craft in a bay's wall")
	var seen: Dictionary = {"touched": 0, "hurt": 0, "top": 0, "low": 0}
	h.launched.connect(func(craft: Ship) -> void:
		seen["top" if (cap.global_transform.affine_inverse() * craft.global_position).y > -210.0 else "low"] += 1)
	var look: Callable = func() -> void:
		for entry: Dictionary in h.craft_out():
			var craft: Combatant = entry["combatant"]
			seen["hurt"] += 1 if craft.damageable.hull.fraction() < 1.0 else 0
			seen["touched"] += 1 if _touches(cap, craft.ship.global_transform) else 0
	for wing: int in 2:
		assert_eq(h.launch_wing(), 12, "wing %d of twelve" % wing)
	var t0: float = SimClock.now()
	await _fly(120.0, func() -> bool:
		look.call()
		return h.queued_count() == 0 and h.out_count() == 24 and not h.is_launching())
	gut.p("24 out in %.0f s, %d from the upper bay, %d from the lower" % [SimClock.now() - t0, seen["top"], seen["low"]])
	assert_eq([h.out_count(), seen["top"], seen["low"]], [24, 12, 12], "all out, half by each bay")
	assert_eq([seen["touched"], seen["hurt"]], [0, 0], "clear of the hull, without a scratch")
	t0 = SimClock.now()
	h.recall_all()
	await _fly(600.0, func() -> bool:
		look.call()
		return h.out_count() == 0, FAST)
	gut.p("home again after %.0f s" % (SimClock.now() - t0))
	assert_eq([h.out_count(), h.recoveries, int(h.stock[STARFURY])], [0, 24, 24], "all aboard again")
	assert_eq([seen["touched"], seen["hurt"]], [0, 0], "clear of the hull on the way in too")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(12000.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, 120.0, 1e-6, "a dreadnought's drive")
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(150.0, func() -> bool: return brains.withdrawing_via(cap) == CapitalWithdraw.VIA_OWN_POINT, FAST)
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(300.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Console hits on `section` until it is lost.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.max_hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


func test_it_dies_by_its_plan_when_its_reactor_is_lost() -> void:
	var cap: CapitalShip = _spawn(8000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "hangar")
	_blow(cap, "engine_r")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without its bays and half its engines")
	assert_almost_eq(cap.damage.engine_share(), 0.5, 1e-6, "with the other side's engines")
	assert_eq([cap.damage.bay_works("bay_top"), cap.damage.bay_works("bay_low")], [false, false])
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
