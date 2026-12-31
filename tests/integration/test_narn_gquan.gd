extends GutTest
## The Narn G'Quan (1 200 m) in the real main scene, on its generated asset: it spawns from its catalog entry with two lasers and two cannons
## that look ahead and aim themselves (`test_aim_cones`), two mine racks in its tails and dark engines that light and trail under thrust; it turns its bow to a warship, burns it with both
## lasers and lays no mine there, but drops them before a warship that chases it; all its 24 Frazi break off up and down out of the two halls while the lasers fire, touching neither beam
## nor hull, and come home the same way; a spawn's data say how many it carries; it leaves by its own jump point and dies by its plan.

const GQUAN: StringName = &"narn_gquan"
const NARN: StringName = &"narn"
const LASER: String = "narn_heavy_laser"
const CANNON: String = "narn_twin_particle"
## Half a Frazi at the size it is to be rebuilt to, m; and what it must keep from a beam's middle line (a beam is 4 m across).
const FRAZI_HALF_M := Vector3(5.5, 2.3, 11.0)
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

# A silent hostile capital that cannot die, to be shot at.
func _target(type: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, Factions.RAIDERS, ahead_m, side_m, yaw_deg)
	if cap != null:
		cap.damageable.invulnerable = true
		_guns().hold(cap, true)
		_guns().hold_interceptors(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	return cap

func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)



func test_it_spawns_from_its_catalog_entry_dark_and_lights_its_three_engines_under_thrust() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [NARN, &"destroyer"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(GQUAN))["hull"]), "the loadout's hull points")
	assert_eq(cap.damage.sections.size(), 14, "its fourteen sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var count: Dictionary = {}
	for m: Dictionary in BeamMounts.of_hardpoints(cap.hardpoints(), GQUAN) + CapitalGunMounts.of_hardpoints(cap.hardpoints(), GQUAN):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
		assert_eq(m.get("axis", m.get("forward")), Vector3.FORWARD, "%s looks ahead" % m["name"])
	assert_eq(count, {LASER: 2, CANNON: 2})
	assert_eq(MineLayers.of_hardpoints(cap.hardpoints(), GQUAN).size(), 2, "a mine rack a side")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), GQUAN).is_empty(), "no interceptors")
	assert_eq(cap.hangar.stock_from_loadout(), 24, "fully armed: two dozen Frazi")
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	assert_eq(plumes.glow_count(), 3)
	await _fly(2.0)
	assert_eq(range(3).filter(func(i: int) -> bool: return plumes.glow_shown(i)), [], "coasting it shows no light")
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	await _fly(4.0)
	for i: int in 3:
		assert_almost_eq(plumes.glow_level(i), 1.0, 0.01, "engine %d burns" % i)


func test_each_twin_cannon_fires_twice_a_second_for_a_captain() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 2000.0, 0.0, 0.0, true)
	var enemy: CapitalShip = _target(&"ea_nova", 5000.0, 0.0, 90.0)
	if cap == null or enemy == null:
		return
	await _fly(60.0, func() -> bool: return _cannon_shots(cap).min() > 0)
	var before: Array[int] = _cannon_shots(cap)
	var t0: float = SimClock.now()
	await _fly(12.0)
	var after: Array[int] = _cannon_shots(cap)
	assert_eq(after.size(), 2, "a twin cannon a wingtip")
	for k: int in after.size():
		var a_minute: float = 60.0 * (after[k] - before[k]) / (SimClock.now() - t0)
		gut.p("cannon %d: %.0f shots a minute" % [k, a_minute])
		assert_almost_eq(a_minute, 120.0, 8.0, "cannon %d" % k)
	var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(CANNON))
	assert_almost_eq(spec.barrels * spec.damage / spec.shot_interval_s, 32.0, 1e-6, "its damage a second is what the balance gave it")


# The shots each of `cap`'s cannons has fired.
func _cannon_shots(cap: CapitalShip) -> Array[int]:
	var out: Array[int] = []
	for k: int in _guns().mounts_of(cap):
		if str(_guns().state(k)["mount"]["weapon"]) == CANNON:
			out.append(int(_guns().state(k)["shots"]))
	return out


func test_it_turns_its_bow_to_a_warship_and_strikes_it_with_lasers_and_cannons() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 2000.0, 0.0, 60.0, true)
	var enemy: CapitalShip = _target(&"ea_nova", 9000.0, 0.0, 90.0)  # it closes through its mines' reach (4 km and more) to its cannons' (4 km)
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
	var t0: float = SimClock.now()
	var laid: Array[int] = [0]
	await _fly(240.0, func() -> bool:
		for k: int in _beams().beams_of(cap):
			if int(_beams().state(k)["phase"]) in [1, 2]:
				fired[str(_beams().state(k)["mount"]["name"])] = true
		for k: int in _guns().mounts_of(cap):
			if int(_guns().state(k)["shots"]) > 0:
				fired[str(_guns().state(k)["mount"]["name"])] = true
		laid[0] = MineField.battle(main.world).mines_laid
		return fired.size() == 4 and landed.size() >= 2)
	var names: Array = fired.keys()
	names.sort()
	gut.p("%.0f m off, after %.0f s it had fired %s and landed %s, %d mines laid" % [cap.global_position.distance_to(enemy.global_position),
			SimClock.now() - t0, names, landed, laid[0]])
	assert_eq(names, ["cannon_l", "cannon_r", "laser_l", "laser_r"])
	assert_true(landed.has(HitInfo.CAUSE_BEAM) and landed.has(HitInfo.CAUSE_BOLT), "beams and bolts land")
	assert_eq(laid[0], 0, "no mine leaves for a warship ahead")
	assert_eq(own_hits, [] as Array[String], "none strikes itself")
	assert_gt((-cap.global_basis.z).dot(cap.global_position.direction_to(enemy.global_position)), 0.99, "its bow is on it")


## A warship on its tail: the racks drop their mines behind the hull, slowly, and none ever flies.
func test_it_drops_its_mines_from_its_tails_before_a_warship_that_chases_it() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 6000.0)
	var chaser: CapitalShip = _target(&"ea_nova", 2000.0)  # 4 km astern
	if cap == null or chaser == null:
		return
	CapitalBeams.of(main.world).hold(cap, true)
	var rest: Vector3 = main.world.rest_velocity()
	var ahead: Vector3 = -cap.global_basis.z
	chaser.linear_velocity = rest + ahead * 80.0
	chaser.set_course(ahead, rest + ahead * 80.0)
	var field: MineField = MineField.battle(main.world)
	await _fly(5.0, func() -> bool: return field.mines_laid > 0)
	assert_gt(field.mines_laid, 0, "it lays at once")
	for slot: int in field.capacity:
		if not field.is_alive(slot):
			continue
		var info: Array = field.rows.info(slot)
		var at: Vector3 = cap.global_transform.affine_inverse() * (field.global_position + (info[4] as Vector3))
		assert_gt(at.z, 590.0, "it left at the hindmost point of the ship: %s" % at)
		var away: Vector3 = (info[5] as Vector3) - (cap.linear_velocity - rest)
		assert_almost_eq(away.dot(-ahead), 20.0, 1.0, "and falls behind slowly")
	await _fly(60.0, func() -> bool:
		chaser.linear_velocity = rest + ahead * 80.0  # straight on: left alone it passes its quarry at a distance
		return field.total_set_off() > 0)
	assert_gt(field.by_trigger, 0, "the chaser runs onto one")


# How near the line from `from` along `way` comes to a Frazi at `craft`, m: to its hull's box, 0 inside.
func _room(craft: Transform3D, from: Vector3, way: Vector3) -> float:
	var at: Vector3 = craft.affine_inverse() * from
	var along: Vector3 = craft.basis.inverse() * way
	var middle: float = maxf(-at.dot(along), 0.0)
	var best: float = INF
	for k: int in 65:
		var p: Vector3 = (at + along * maxf(middle - 16.0 + 0.5 * float(k), 0.0)).abs() - FRAZI_HALF_M
		best = minf(best, p.max(Vector3.ZERO).length())
	return best


# Each laser's lens and the way it points now (World), one after the other.
func _beam_lines(cap: CapitalShip) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k: int in _beams().beams_of(cap):
		out.append(cap.to_global(_beams().state(k)["mount"]["position"]))
		out.append(cap.global_basis * (_beams().state(k)["aim"] as Vector3))
	return out


# Whether a Frazi at `craft` touches `cap`'s hull.
func _touches(cap: CapitalShip, craft: Transform3D) -> bool:
	var box := BoxShape3D.new()
	box.size = 2.0 * FRAZI_HALF_M
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = craft
	query.collision_mask = cap.collision_layer
	for hit: Dictionary in cap.get_world_3d().direct_space_state.intersect_shape(query, 16):
		if hit["collider"] == cap:
			return true
	return false


func test_all_24_frazi_leave_and_return_while_both_lasers_fire_and_touch_neither_beam_nor_hull() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 3000.0)
	var enemy: CapitalShip = _target(&"ea_nova", 8500.0, 0.0, 90.0)
	if cap == null or enemy == null:
		return
	_guns().hold(cap, true)
	var h: CapitalHangar = cap.hangar
	h.auto = false
	assert_eq(h.stock_from_loadout(), 24)
	h.prepare_pool()
	await wait_physics_frames(3)
	var pose: Transform3D = cap.global_transform
	assert_true(_touches(cap, pose * Transform3D(Basis.IDENTITY, Vector3(52.6, 0.1, -400.0))), "the check sees a craft in a laser's tube")
	var seen: Dictionary = {"beam_room": INF, "touched": 0, "hurt": 0, "firing_ticks": 0, "ticks": 0, "wrong_side": 0, "top": 0, "low": 0}
	h.launched.connect(func(craft: Ship) -> void: seen["top" if (cap.global_transform.affine_inverse() * craft.global_position).y > 0.0 else "low"] += 1)
	var look: Callable = func() -> void:
		_beams().ready_now(cap)  # no cooling: the lasers burn all the while
		var lines: PackedVector3Array = _beam_lines(cap)
		seen["ticks"] += 1
		for k: int in _beams().beams_of(cap):
			seen["firing_ticks"] += 1 if int(_beams().state(k)["phase"]) == CapitalBeams.PHASE_FIRING else 0
		for entry: Dictionary in h.craft_out():
			var craft: Combatant = entry["combatant"]
			var at: Transform3D = craft.ship.global_transform
			seen["hurt"] += 1 if craft.damageable.hull.fraction() < 1.0 else 0
			var local: Vector3 = cap.global_transform.affine_inverse() * at.origin
			if local.length() > 1500.0:
				continue  # well away from the ship: in play
			seen["touched"] += 1 if _touches(cap, at) else 0
			for i: int in lines.size() / 2:
				seen["beam_room"] = minf(float(seen["beam_room"]), _room(at, lines[2 * i], lines[2 * i + 1]))
	assert_eq(_beam_lines(cap).size(), 4, "two lasers, each a lens and its way")
	var t0: float = SimClock.now()
	for wing: int in 4:
		assert_eq(h.launch_wing(), 6, "wing %d of six" % wing)
	await _fly(90.0, func() -> bool:
		look.call()
		return h.queued_count() == 0 and h.out_count() == 24 and not h.is_launching())
	gut.p("24 out in %.0f s, %d up and %d down, no nearer a beam than %.1f m; a laser burned in %d of %d ticks" % [SimClock.now() - t0,
			seen["top"], seen["low"], seen["beam_room"], seen["firing_ticks"], seen["ticks"]])
	assert_eq([h.out_count(), seen["top"], seen["low"]], [24, 12, 12], "all out, half by each hall")
	assert_gt(int(seen["firing_ticks"]), int(seen["ticks"]), "both lasers burned most of the time")
	assert_gt(float(seen["beam_room"]), BEAM_ROOM_M, "clear of both beams")
	assert_eq([seen["touched"], seen["hurt"]], [0, 0], "and of the hull, without a scratch")
	seen["beam_room"] = INF
	t0 = SimClock.now()
	await _fly(600.0, func() -> bool:
		if h.returning_count() < h.out_count():
			h.recall_all()  # with a foe this near the hangar forgets a recall at its next look
		look.call()
		return h.out_count() == 0, FAST)
	gut.p("home again after %.0f s, no nearer a beam than %.1f m" % [SimClock.now() - t0, seen["beam_room"]])
	assert_eq([h.out_count(), h.recoveries, int(h.stock[&"narn_frazi"])], [0, 24, 24], "all aboard again")
	assert_gt(float(seen["beam_room"]), BEAM_ROOM_M, "clear of both beams on the way in")
	assert_eq([seen["touched"], seen["hurt"]], [0, 0], "and of the hull, without a scratch")


func test_a_spawn_says_how_many_frazi_it_carries() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 5000.0)
	if cap == null:
		return
	cap.hangar.stock_from_loadout()
	cap.hangar.wings.keep_fighters(12)
	assert_eq(cap.hangar.fighters_aboard(), 12, "a mission later in the war")
	cap.hangar.wings.keep_fighters(24)
	assert_eq(cap.hangar.fighters_aboard(), 12, "it never adds any")
	var seen: Dictionary = {}
	for key: int in 200:
		var n: int = HangarRules.chance_fighters(GQUAN, key)
		assert_eq(HangarRules.chance_fighters(GQUAN, key), n, "the same ship always has the same")
		seen[n] = int(seen.get(n, 0)) + 1
	assert_eq(seen.keys().size(), 2, "%s" % seen)
	assert_between(int(seen.get(12, 0)), 70, 130, "12 or 24 about as often: %s" % seen)
	assert_eq(int(seen.get(12, 0)) + int(seen.get(24, 0)), 200)
	assert_eq(HangarRules.chance_fighters(&"ea_omega", 1), -1, "a hull without the list carries them all")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(GQUAN, NARN, 5000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, 90.0, 1e-6, "a destroyer's drive")
	_hurt(cap)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(150.0, func() -> bool: return brains.withdrawing_via(cap) == CapitalWithdraw.VIA_OWN_POINT, FAST)  # clear of the fight first
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(300.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Its own hull hurt enough to want out.
func _hurt(cap: CapitalShip) -> void:
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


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
	var cap: CapitalShip = _spawn(GQUAN, NARN, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "bow")
	_blow(cap, "engine_r")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without its halls and an engine")
	assert_almost_eq(cap.damage.engine_share(), 0.67, 1e-6, "with the other two engines")
	assert_eq([cap.damage.bay_works("bay_top"), cap.damage.bay_works("bay_low")], [false, false])
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_false(CapitalFlight.of(main.world).flown.has(cap), "out of the flight step")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
