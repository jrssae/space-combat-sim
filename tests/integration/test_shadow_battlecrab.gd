extends GutTest
## The Shadow battlecrab in its three sizes (1 000, 1 500 and 2 000 m) in the real main scene, on its generated assets: it spawns from
## its catalog entry with its two beams alone and shows no light and no thrust; with no engine it is its own drive and holds its bow; its
## beams swing nearly all round, take nothing behind their own ship and never burn through it; its brain turns it so that a beam bears;
## three abreast do not touch; its skin rests dark; it heals and goes into shock; it leaves by no gate and no jump point; and when it dies nothing of it is left.

const CRABS: Array[StringName] = [&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000"]
const HULLS: Array[float] = [80000.0, 95000.0, 140000.0]
const CRAB: StringName = &"shadow_battlecrab"
const SHADOWS: StringName = &"shadows"
const SLICER: String = "ancient_slicer"
## What each is to do ahead, m/s2, and aside, up and back as a share of what the raider carrier does aside.
const AHEAD_MPS2: Array[float] = [24.0, 22.0, 20.0]
const ASIDE_SHARE: Array[float] = [6.0, 5.5, 5.0]
const SPEED_UP: float = 4.0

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


# A capital at `at` in the player's frame, its bow along the player's. It holds still there, or is left to its brain.
func _spawn(type: StringName, faction: StringName, at: Vector3, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + nose * at), nose)
	if not brain:
		cap.set_course(-nose.z, rest)
	return cap


# A silent hostile capital that cannot die, to be shot at.
func _target(at: Vector3) -> CapitalShip:
	var cap: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, at)
	if cap != null:
		cap.damageable.hull.max_hp = 1.0e9
		cap.damageable.hull.hp = 1.0e9
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalGuns.of(main.world).hold_interceptors(cap, true)
		_beams().hold(cap, true)
	return cap


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)


# What each of `cap`'s emitters holds, by its mount's name.
func _held(cap: CapitalShip) -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for k: int in _beams().beams_of(cap):
		var s: Dictionary = _beams().state(k)
		out[(s["mount"] as Dictionary)["name"]] = int(s["target"])
	return out


# Every node that draws the hull itself.
func _skins(cap: CapitalShip) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for node: Node in cap.find_children("*", "MeshInstance3D", true, false):
		var shown := node as MeshInstance3D
		if shown.mesh != null and shown.mesh.get_surface_count() > 0 and shown.mesh.surface_get_material(0) is ShaderMaterial \
				and (shown.mesh.surface_get_material(0) as ShaderMaterial).shader == ShadowSkinMaterial.SHADER:
			out.append(shown)
	return out


func test_each_size_spawns_from_its_catalog_entry_with_two_beams_alone_and_shows_no_light() -> void:
	for i: int in CRABS.size():
		var cap: CapitalShip = _spawn(CRABS[i], SHADOWS, Vector3(4000.0 * i, 0.0, -5000.0))
		if cap == null:
			return
		await wait_physics_frames(3)
		assert_eq([cap.spec.hull_max, cap.damageable.hull.max_hp], [HULLS[i], HULLS[i]], "%s: the decided hull points" % CRABS[i])
		assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(CRABS[i]))["hull"]))
		assert_eq(cap.damage.sections.size(), 10, "its ten sections take damage")
		assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
		var mounts: Array[Dictionary] = BeamMounts.of_hardpoints(cap.hardpoints(), CRABS[i])
		assert_eq(mounts.map(func(m: Dictionary) -> Array: return [m["name"], m["weapon"], m["arc_half_deg"]]),
				[["beam_a", SLICER, 175.0], ["beam_b", SLICER, 175.0]])
		assert_true(CapitalGunMounts.of_hardpoints(cap.hardpoints(), CRABS[i]).is_empty(), "no turrets")
		assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), CRABS[i]).is_empty(), "no interceptors")
		assert_true(MineLayers.of_hardpoints(cap.hardpoints(), CRABS[i]).is_empty(), "no mines")
		assert_eq(int((CapitalData.hull_entry(String(CRABS[i]))["launches"] as Dictionary)["shadow_fighter"]), 6)
		assert_eq(Stealth.level_for(CRABS[i]), 0, "no stealth")
		assert_false(CapitalData.healing_rule(CRABS[i]).is_empty(), "it heals")
		assert_false(CapitalData.uses_gates(CRABS[i]))
		assert_false(cap.can_open_jump_point())
		var skins: Array[MeshInstance3D] = _skins(cap)
		assert_gt(skins.size(), 0, "it wears the living skin")
		for node: MeshInstance3D in skins:
			var glow: Variant = node.get_instance_shader_parameter(ShadowSkinMaterial.VEIN_GLOW)
			assert_true(glow == null or float(glow) == 0.0, "its veins rest dark")
		cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	await _fly(4.0)
	for node: Node in main.world.find_children("*", "CapitalShip", true, false):
		assert_eq(node.find_children("*", "Light3D", true, false).size(), 0, "no lamp on it, under thrust either")
		assert_null(CapitalPlumes.of(node as CapitalShip), "no plume, and nothing that lights a nozzle")
		assert_eq(node.find_children("*", "GPUParticles3D", true, false).size(), 0, "and no exhaust")


func test_with_no_engine_each_is_its_own_drive_and_keeps_its_bow() -> void:
	var like: float = await _carrier_slide()
	for i: int in CRABS.size():
		var cap: CapitalShip = _spawn(CRABS[i], SHADOWS, Vector3(0.0, 0.0, -5000.0))
		if cap == null:
			return
		assert_true(CapitalPropulsion.is_engineless(cap.hardpoints()))
		assert_eq(cap.damage.engine_share(), 1.0, "no engine to lose")
		var bow: Vector3 = -cap.global_basis.z
		var aside: float = ASIDE_SHARE[i] * like
		for leg: Array in [[bow, AHEAD_MPS2[i], "ahead"], [-bow, aside, "back"], [cap.global_basis.x, aside, "aside"], [cap.global_basis.y, aside, "up"]]:
			var push: float = await _push(cap, leg[0])
			gut.p("%s %s: %.2f m/s2 flown (the raider carrier aside %.2f)" % [CRABS[i], leg[2], push, like])
			assert_almost_eq(push, float(leg[1]), 0.05 * float(leg[1]), "%s: %.2f m/s2 %s" % [CRABS[i], push, leg[2]])
			assert_gt((-cap.global_basis.z).dot(bow), 0.999, "it did not turn about: a gravitic drive")
		assert_true(CapitalFlight.of(main.world).flown.has(cap), "the native step flew it")
		cap.queue_free()
		await wait_physics_frames(2)


# What the raider carrier does aside with its bow held, m/s2: flown by a pilot's hand, as its own helm would turn it onto the way.
func _carrier_slide() -> float:
	assert_eq(main.ship_swap.swap_to(&"raider_strike_carrier"), "", "the carrier swaps in")
	await wait_physics_frames(3)
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	var rest: Vector3 = main.world.rest_velocity()
	cap.linear_velocity = rest
	var side: Vector3 = cap.global_basis.x
	main.services.debug_strafe = Vector2(1.0, 0.0)
	await _fly(1.0)
	var t0: float = SimClock.now()
	var was: float = (cap.linear_velocity - rest).dot(side)
	await _fly(5.0)
	var push: float = ((cap.linear_velocity - rest).dot(side) - was) / (SimClock.now() - t0)
	main.services.debug_strafe = Vector2.ZERO
	assert_gt(cap.global_basis.x.dot(side), 0.999, "its bow held")
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await wait_physics_frames(3)
	return push


# How hard `cap` really pushes along `way`, its bow held, once its drive has spun up, m/s2.
func _push(cap: CapitalShip, way: Vector3) -> float:
	var rest: Vector3 = main.world.rest_velocity()
	cap.linear_velocity = rest
	cap.set_course(-cap.global_basis.z, rest + way * 600.0)
	var at: Array[Vector2] = []
	var t0: float = SimClock.now()
	await _fly(12.0, func() -> bool:
		at.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(way)))
		return false)
	var from: Vector2 = at.filter(func(s: Vector2) -> bool: return s.x <= 5.0).back()
	return (at.back().y - from.y) / (at.back().x - from.x)

func test_its_beams_swing_past_the_beam_and_take_nothing_behind_their_own_ship() -> void:
	var cap: CapitalShip = _spawn(CRAB, SHADOWS, Vector3(0.0, 0.0, -9000.0))
	if cap == null:
		return
	# In its own frame: ahead both bear; under it the lower one; over its crown neither, its body in the way of both.
	var enemy: CapitalShip = _target(Vector3(0.0, -300.0, -13000.0))
	if enemy == null:
		return
	_beams().set_hit_log(true)
	var id: int = enemy.get_instance_id()
	await _fly(6.0)
	assert_eq(_held(cap), {"beam_a": id, "beam_b": id} as Dictionary[String, int], "ahead and a little below: both")
	assert_gt(_beams().hit_log_size(), 0, "and they struck it")
	for spot: Array in [[Vector3(0.0, -4000.0, 0.0), true, "under it"], [Vector3(0.0, 4000.0, 1500.0), false, "over its back"]]:
		cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
		enemy.global_position = cap.global_transform * (spot[0] as Vector3)
		SimCore.touch_moved(enemy)
		await _fly(5.0)
		assert_eq(_held(cap).values().has(id), spot[1], "%s: %s" % [spot[2], _held(cap)])
		_beams().set_hit_log(false)
		_beams().set_hit_log(true)
		await _fly(12.0)
		assert_eq(_beams().hit_log_size() > 0, spot[1], "%s: it strikes only what it holds" % spot[2])
	assert_eq(cap.damageable.hull.hp, cap.damageable.hull.max_hp, "its beams never touch itself")
	_beams().set_hit_log(false)


func test_its_brain_turns_it_so_that_a_beam_bears() -> void:
	var cap: CapitalShip = _spawn(CRAB, SHADOWS, Vector3(0.0, 0.0, -6000.0), true)
	if cap == null:
		return
	var enemy: CapitalShip = _target(Vector3(0.0, 3500.0, -5000.0))  # over its back, a little astern
	if enemy == null:
		return
	var bow: Vector3 = -cap.global_basis.z
	assert_false(_held(cap).values().has(enemy.get_instance_id()))
	var struck: Array[int] = [0]
	enemy.damageable.hits_landed.connect(func(_summary: HitSummary) -> void: struck[0] += 1)
	await _fly(60.0, func() -> bool: return struck[0] > 30)
	assert_gt(struck[0], 30, "it brought a beam to bear and burned it")
	assert_lt((-cap.global_basis.z).dot(bow), 0.999, "by turning")


func test_a_lost_section_sends_it_into_shock() -> void:
	var cap: CapitalShip = _spawn(CRAB, SHADOWS, Vector3(0.0, 0.0, -5000.0))
	if cap == null:
		return
	await wait_physics_frames(3)
	_blow(cap, "legs_r")
	await wait_physics_frames(3)
	assert_false(cap.damageable.hull.destroyed, "a limb is not its life")
	assert_true(cap.in_shock, "it drifts and holds its fire")


# Console hits on `section` until it is lost.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.max_hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


func test_it_blows_up_whole_and_leaves_no_pieces_and_no_hulk() -> void:
	var cap: CapitalShip = _spawn(CRAB, SHADOWS, Vector3(0.0, 0.0, -8000.0))
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(CapitalData.never_hulk(&"raiders", CRAB), "whoever flies it")
	assert_true(cap.scuttle(), "disabled, it blows up instead of drifting")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed)
	assert_false(cap.visible, "it left play")
	var wrecks: CapitalWrecks = CapitalWrecks.of(main.world)
	assert_eq(wrecks.playing().size(), 1)
	if wrecks.playing().is_empty():
		return
	var b: CapitalBreakup = wrecks.playing()[0]
	assert_gt(wrecks.chunk_count(), 0, "its parts go one after another inside the fireballs")
	await _fly(b.plan.span_s() + 1.5)
	assert_eq(b.blasts, 1, "one blast")
	assert_eq([wrecks.chunk_count(), wrecks.playing().size()], [0, 0])
	assert_eq(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "nothing is left of it")


# Three abreast on one enemy, their brains flying them: 2 km apart they turn and close in without touching, and none burns another. (Nearer
# together: `test_capitals_apart`.)
func test_three_abreast_fight_one_enemy_without_touching() -> void:
	var fleet: Array[CapitalShip] = []
	for x: float in [-2000.0, 0.0, 2000.0]:
		fleet.append(_spawn(CRAB, SHADOWS, Vector3(x, 0.0, -3000.0), true))
		if fleet.back() == null:
			return
	if _target(Vector3(900.0, 2500.0, -14000.0)) == null:
		return
	var bumps: Array[String] = []
	for ship: CapitalShip in fleet:
		ship.contact_monitor = true
		ship.body_entered.connect(func(other: Node) -> void: bumps.append("%s on %s" % [ship.name, other.name]))
	var nearest: Array[float] = [INF]
	await _fly(150.0, func() -> bool:
		for i: int in fleet.size():
			for j: int in range(i + 1, fleet.size()):
				nearest[0] = minf(nearest[0], fleet[i].global_position.distance_to(fleet[j].global_position))
		return false, 8.0)
	gut.p("three abreast for 150 s: never nearer than %.0f m" % nearest[0])
	assert_true(bumps.is_empty(), "none touched another: %s" % [bumps])
	for ship: CapitalShip in fleet:
		assert_eq(ship.damageable.hull.hp, ship.damageable.hull.max_hp, "nor did a friend's beam strike it")
