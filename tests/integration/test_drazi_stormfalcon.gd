extends TestSteps
## The Drazi Stormfalcon (820 m) in the real main scene, on its generated asset: it spawns from its catalog entry with nine guns locked
## ahead, one interceptor and eight dark engines that light under thrust; it turns its bow to a warship and strikes it with its beam and
## all its guns; its 13 Sky Serpents leave the bay under its bow while the beam fires, touch neither it nor the ship, and come home the
## same way; it leaves by its own jump point and dies by its plan. How it looks is not judged here.

const FALCON: StringName = &"drazi_stormfalcon"
const DRAZI: StringName = &"drazi"
const SERPENT: StringName = &"drazi_sky_serpent"
## Half a Sky Serpent, m; and what it must keep from the beam's middle line (a beam is 4 m across).
const CRAFT_HALF_M := Vector3(6.6, 2.35, 9.55)
const BEAM_ROOM_M: float = 4.0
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


# A capital `ahead_m` along the player's nose, its bow along the player's turned by `yaw_deg`; it holds still, or its brain flies it.
func _spawn(type: StringName, faction: StringName, ahead_m: float, yaw_deg: float = 0.0, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


# A silent hostile capital that cannot die, to be shot at.
func _target(ahead_m: float) -> CapitalShip:
	var cap: CapitalShip = _spawn(&"ea_nova", Factions.RAIDERS, ahead_m, 90.0)
	if cap != null:
		cap.damageable.invulnerable = true
		_guns().hold(cap, true)
		_guns().hold_interceptors(cap, true)
		_beams().hold(cap, true)
	return cap


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)


func test_its_collar_jets_burn_as_it_turns_and_are_dark_on_course() -> void:
	var cap: CapitalShip = _spawn(FALCON, DRAZI, 5000.0)
	if cap == null:
		return
	await _fly(2.0)
	var jets: CapitalJets = CapitalJets.jets_of(cap)
	assert_eq((cap.hardpoints()["jets"] as Array).size(), 12)
	assert_eq(jets.multimesh.visible_instance_count, 0, "on its course")
	cap.set_course(cap.global_basis.x, main.world.rest_velocity())
	var most: float = 0.0
	for k: int in 60:
		await get_tree().physics_frame
		await get_tree().process_frame
		for i: int in jets.glow_count():
			most = maxf(most, jets.glow_level(i))
	assert_gt(most, 0.3, "while it comes about")


func test_it_spawns_from_its_catalog_entry_dark_and_lights_its_eight_engines_under_thrust() -> void:
	var cap: CapitalShip = _spawn(FALCON, DRAZI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [DRAZI, &"destroyer"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(FALCON))["hull"]), "the loadout's hull points")
	assert_eq(cap.damage.sections.size(), 12, "its twelve sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var count: Dictionary = {}
	for m: Dictionary in BeamMounts.of_hardpoints(cap.hardpoints(), FALCON) + CapitalGunMounts.of_hardpoints(cap.hardpoints(), FALCON):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
		assert_eq(m.get("axis", m.get("forward")), Vector3.FORWARD, "%s looks ahead" % m["name"])
	assert_eq(count, {"drazi_solar_cannon": 1, "drazi_heavy_particle": 4, "drazi_plasma_medium": 4})
	assert_eq(CapitalGunMounts.interceptors_of(cap.hardpoints(), FALCON).size(), 1, "the ball under its waist")
	assert_eq(cap.hangar.stock_from_loadout(), 13, "fully armed: thirteen Sky Serpents")
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	assert_eq(plumes.glow_count(), 8)
	await _fly(2.0)
	assert_eq(range(8).filter(func(i: int) -> bool: return plumes.glow_shown(i)), [], "coasting it shows no light")
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	await _fly(4.0)
	for i: int in 8:
		assert_almost_eq(plumes.glow_level(i), 1.0, 0.01, "engine %d burns" % i)


func test_it_turns_its_bow_to_a_warship_and_strikes_it_with_its_beam_and_every_gun() -> void:
	var cap: CapitalShip = _spawn(FALCON, DRAZI, 2000.0, 60.0, true)
	var enemy: CapitalShip = _target(5500.0)
	if cap == null or enemy == null:
		return
	enemy.damageable.invulnerable = false
	enemy.damageable.hull.max_hp = 1.0e6
	enemy.damageable.hull.hp = 1.0e6
	var fired: Dictionary = {}
	var landed: Dictionary = {}
	enemy.section_hit.connect(func(_section: String, info: HitInfo) -> void: landed[info.cause] = int(landed.get(info.cause, 0)) + 1)
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: landed[summary.cause] = int(landed.get(summary.cause, 0)) + summary.hits)
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	await _fly(240.0, func() -> bool:
		for k: int in _beams().beams_of(cap):
			if int(_beams().state(k)["phase"]) in [1, 2]:
				fired[str(_beams().state(k)["mount"]["name"])] = true
		for k: int in _guns().mounts_of(cap):
			if int(_guns().state(k)["shots"]) > 0:
				fired[str(_guns().state(k)["mount"]["name"])] = true
		return fired.size() == 9 and landed.size() >= 2)
	gut.p("%.0f m off, it had fired %s and landed %s" % [cap.global_position.distance_to(enemy.global_position), fired.keys(), landed])
	assert_eq(fired.size(), 9, "every gun ahead: %s" % [fired.keys()])
	assert_true(landed.has(HitInfo.CAUSE_BEAM) and landed.has(HitInfo.CAUSE_BOLT), "beam and bolts land")
	assert_eq(own_hits, [] as Array[String], "none strikes itself")
	assert_gt((-cap.global_basis.z).dot(cap.global_position.direction_to(enemy.global_position)), 0.99, "its bow is on it")


# How near the line from `from` along `way` comes to a Sky Serpent at `craft`, m: to its hull's box, 0 inside.
func _room(craft: Transform3D, from: Vector3, way: Vector3) -> float:
	var at: Vector3 = craft.affine_inverse() * from
	var along: Vector3 = craft.basis.inverse() * way
	var middle: float = maxf(-at.dot(along), 0.0)
	var best: float = INF
	for k: int in 65:
		var p: Vector3 = (at + along * maxf(middle - 16.0 + 0.5 * float(k), 0.0)).abs() - CRAFT_HALF_M
		best = minf(best, p.max(Vector3.ZERO).length())
	return best


# Whether a Sky Serpent at `craft` touches `cap`'s hull.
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


func test_all_13_sky_serpents_leave_and_return_while_the_beam_fires_and_touch_neither_it_nor_the_hull() -> void:
	var cap: CapitalShip = _spawn(FALCON, DRAZI, 3000.0)
	var enemy: CapitalShip = _target(8500.0)
	if cap == null or enemy == null:
		return
	_guns().hold(cap, true)
	var h: CapitalHangar = cap.hangar
	h.auto = false
	assert_eq(h.stock_from_loadout(), 13)
	h.prepare_pool()
	await wait_physics_frames(3)
	var bay: Dictionary = (cap.hardpoints()["bays"] as Array)[0]
	var mouth := Vector3(bay["exit"][0], bay["exit"][1], bay["exit"][2])
	assert_true(_touches(cap, cap.global_transform * Transform3D(Basis.IDENTITY, mouth + Vector3(0.0, 25.0, 60.0))), "the check sees a craft in the bow")
	var seen: Dictionary = {"beam_room": INF, "touched": 0, "hurt": 0, "firing_ticks": 0, "ticks": 0}
	var look: Callable = func() -> void:
		_beams().ready_now(cap)  # no cooling: the beam burns all the while
		var lines: PackedVector3Array = _beams().crossing_lines(cap, enemy)
		seen["ticks"] += 1
		for k: int in _beams().beams_of(cap):
			seen["firing_ticks"] += 1 if int(_beams().state(k)["phase"]) == CapitalBeams.PHASE_FIRING else 0
		for entry: Dictionary in h.craft_out():
			var craft: Combatant = entry["combatant"]
			var at: Transform3D = craft.ship.global_transform
			seen["hurt"] += 1 if craft.damageable.hull.fraction() < 1.0 else 0
			if (cap.global_transform.affine_inverse() * at.origin).length() > 1500.0:
				continue  # well away from the ship: in play
			seen["touched"] += 1 if _touches(cap, at) else 0
			for i: int in lines.size() / 2:
				seen["beam_room"] = minf(float(seen["beam_room"]), _room(at, lines[2 * i], lines[2 * i + 1]))
	assert_eq(_beams().crossing_lines(cap, enemy).size(), 2, "one beam: its muzzle and its way")
	var t0: float = SimClock.now()
	assert_eq([h.launch_wing(), h.launch_wing()], [7, 6])
	await _fly(90.0, func() -> bool:
		look.call()
		return h.queued_count() == 0 and h.out_count() == 13 and not h.is_launching())
	gut.p("13 out in %.0f s, no nearer the beam than %.1f m; it burned in %d of %d ticks" % [SimClock.now() - t0, seen["beam_room"], seen["firing_ticks"], seen["ticks"]])
	assert_eq(h.out_count(), 13, "all out")
	assert_gt(2 * int(seen["firing_ticks"]), int(seen["ticks"]), "the beam burned most of the time")
	assert_gt(float(seen["beam_room"]), BEAM_ROOM_M, "clear of the beam")
	assert_eq([seen["touched"], seen["hurt"]], [0, 0], "and of the hull, without a scratch")
	seen["beam_room"] = INF
	t0 = SimClock.now()
	await _fly(600.0, func() -> bool:
		if h.returning_count() < h.out_count():
			h.recall_all()  # with a foe this near the hangar forgets a recall at its next look
		look.call()
		return h.out_count() == 0, FAST)
	gut.p("home again after %.0f s, no nearer the beam than %.1f m" % [SimClock.now() - t0, seen["beam_room"]])
	assert_eq([h.out_count(), h.recoveries, int(h.stock[SERPENT])], [0, 13, 13], "all aboard again")
	assert_gt(float(seen["beam_room"]), BEAM_ROOM_M, "clear of the beam on the way in")
	assert_eq([seen["touched"], seen["hurt"]], [0, 0], "and of the hull, without a scratch")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(FALCON, DRAZI, 5000.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp  # hurt enough to want out
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(150.0, func() -> bool: return brains.withdrawing_via(cap) == CapitalWithdraw.VIA_OWN_POINT, FAST)  # clear of the fight first
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(300.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Console hits on `section` until it is lost: a hit next to one of its mounts takes the mount first.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(_exec("capital focus %s" % cap.name).ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 16:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(_exec("capital damage %s %.0f" % [section, s.max_hp + 1.0]).ok)
	assert_true(s.lost(), "%s is lost" % section)


func test_it_dies_by_its_plan_when_its_bulb_is_lost() -> void:
	var cap: CapitalShip = _spawn(FALCON, DRAZI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "bow")
	_blow(cap, "outer_pod_r")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without its bay and a pod")
	assert_almost_eq(cap.damage.engine_share(), 0.75, 1e-6, "with the other six engines")
	assert_false(cap.damage.bay_works("bay_bow"))
	_blow(cap, "bulb")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
