extends GutTest
## The Drakh carrier (7 km) in the real main scene, on its generated asset: it spawns from its catalog entry with one beam in its snout,
## six twin pulse pods and forty places for raiders under its belly; few capitals turn as slowly; it lays its one steady beam on a warship
## ahead and fires its stern pods on one beside them without hitting itself; it leaves by its own jump point and dies by its plan.

const CARRIER: StringName = &"drakh_carrier"
const DRAKH: StringName = &"drakh"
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
	Settings.set_value(&"tier_radius_m", 60000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false  # nothing launches unless a test asks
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


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)


func test_it_spawns_from_its_catalog_entry_with_one_beam_six_pods_and_forty_places() -> void:
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [DRAKH, &"dreadnought"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(CARRIER))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	var sections: Array = cap.damage.sections.keys()
	sections.sort()
	assert_eq(sections, ["arm_l", "arm_r", "belly", "bow", "stern"])
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var all: Array[Dictionary] = BeamMounts.of_hardpoints(cap.hardpoints(), CARRIER)
	var beams: Array[Dictionary] = all.filter(func(m: Dictionary) -> bool: return not m.has("pod"))
	assert_eq(beams.size(), 1, "one beam of its own")
	assert_eq(str(beams[0]["weapon"]), "drakh_beam")
	assert_almost_eq(absf((beams[0]["position"] as Vector3).x), 0.0, 1e-3, "on the middle line, in the snout")
	var pods: Array[Dictionary] = all.filter(func(m: Dictionary) -> bool: return m.has("pod"))
	assert_eq(pods.size(), 6, "six pods")
	for m: Dictionary in pods:
		assert_eq(str(m["weapon"]), "drakh_pod_beam", str(m["name"]))
		assert_eq((m["pod"]["tips"] as PackedVector3Array).size(), 2, "one beam from both its barrels")
		assert_eq(FlownWeapons.mode_of_beam(m), FlownWeapons.Mode.OWN, "it fires by itself on a pilot's ship too")
	assert_true(CapitalGunMounts.of_hardpoints(cap.hardpoints(), CARRIER).is_empty(), "no bolts left")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), CARRIER).is_empty(), "no interceptors")
	assert_eq(WarshipRacks.of(cap).cradles.count(), 40, "forty places under the belly")
	assert_eq(int((CapitalData.hull_entry(String(CARRIER))["launches"] as Dictionary)["drakh_raider"]), 40)
	assert_true(cap.can_open_jump_point())
	assert_false(CapitalData.uses_gates(CARRIER), "too big for a gate")
	assert_null(CapitalPlumes.of(cap).multimesh, "a gravity drive: no nozzle, no plume; its light follows the thrust")


func test_no_capital_but_the_asimov_and_the_great_vorlon_turns_more_slowly() -> void:
	var own: ShipSpec = load("res://assets/ships/%s.tres" % CARRIER) as ShipSpec
	for id: StringName in ShipCatalog.data().ids():
		# No captain flies the test hull, and these two are slower on purpose.
		if id in [CARRIER, &"capital_test_cruiser", &"ea_asimov", &"vorlon_heavy_cruiser"] or ShipCatalog.data().role(id) != &"capital":
			continue
		var other: ShipSpec = load("res://assets/ships/%s.tres" % id) as ShipSpec
		assert_lte(own.rate_max.x, other.rate_max.x, "pitch against %s" % id)
		assert_lte(own.rate_max.y, other.rate_max.y, "yaw against %s" % id)
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0)
	if cap == null:
		return
	var from: Vector3 = -cap.global_basis.z
	cap.set_course(cap.global_basis.x, main.world.rest_velocity())
	await _fly(60.0, Callable(), FAST)
	var turned: float = rad_to_deg(from.angle_to(-cap.global_basis.z))
	gut.p("turned %.1f degrees in 60 s" % turned)
	assert_between(turned, 5.0, 60.0 * own.rate_max.y + 1.0, "it turns, and no faster than its spec")


# A silent hostile capital at `local` in the carrier's own frame, its bow along the carrier's.
func _beside(cap: CapitalShip, type: StringName, local: Vector3) -> CapitalShip:
	var enemy: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "%s target" % type, main.world.rest_velocity())
	assert_not_null(enemy, "%s is generated (scripts/gen_assets.sh)" % type)
	if enemy == null:
		return null
	main.world.spawn(enemy, main.world.to_universe(cap.global_transform * local), cap.global_basis)
	enemy.set_course(-cap.global_basis.z, main.world.rest_velocity())
	_guns().hold(enemy, true)
	_guns().hold_interceptors(enemy, true)
	_beams().hold(enemy, true)
	return enemy


# What the carrier fired and what landed on `enemy` within `seconds`, as [mount names, causes]; `own_hits` takes its hits on itself.
func _fight(cap: CapitalShip, enemy: CapitalShip, seconds: float, enough: Callable, own_hits: Array[String]) -> Array:
	var fired: Dictionary = {}
	var landed: Dictionary = {}
	enemy.section_hit.connect(func(_section: String, info: HitInfo) -> void: landed[info.cause] = int(landed.get(info.cause, 0)) + 1)
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: landed[summary.cause] = int(landed.get(summary.cause, 0)) + summary.hits)
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	var t0: float = SimClock.now()
	await _fly(seconds, func() -> bool:
		for k: int in _beams().beams_of(cap):
			if int(_beams().state(k)["phase"]) in [1, 2]:
				fired[str(_beams().state(k)["mount"]["name"])] = true
		for k: int in _guns().mounts_of(cap):
			if int(_guns().state(k)["shots"]) > 0:
				fired[str(_guns().state(k)["mount"]["name"])] = true
		return bool(enough.call(fired, landed)) and SimClock.now() - t0 > 20.0, FAST)
	var names: Array = fired.keys()
	names.sort()
	gut.p("%.0f m off, after %.0f s it had fired %s and landed %s" % [cap.global_position.distance_to(enemy.global_position), SimClock.now() - t0, names, landed])
	return [names, landed]


func test_it_lays_its_one_steady_beam_on_a_warship_ahead() -> void:
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0, 0.0, 0.0, true)
	if cap == null:
		return
	var enemy: CapitalShip = _beside(cap, &"ea_omega", Vector3(900.0, 0.0, -8500.0))
	if enemy == null:
		return
	var own_hits: Array[String] = []
	var got: Array = await _fight(cap, enemy, 200.0, func(fired: Dictionary, landed: Dictionary) -> bool:
		return fired.has("beam_snout") and landed.has(HitInfo.CAUSE_BEAM), own_hits)
	assert_has(got[0], "beam_snout", "the snout's beam fired")
	assert_true((got[1] as Dictionary).has(HitInfo.CAUSE_BEAM), "and landed")
	assert_eq(own_hits, [] as Array[String], "and nothing on itself")
	var spec: WeaponSpec = WeaponSpec.of_weapon(&"drakh_beam")
	assert_eq(spec.beam_kind, WeaponSpec.BEAM_SUSTAINED, "one steady line")
	assert_almost_eq(spec.beam_dps * spec.beam_on_s / spec.shot_interval_s, 6.0 * 100.0 / 8.0, 1e-6, "as strong as the six pulses it replaces")


func test_its_stern_pods_fire_on_a_warship_beside_them() -> void:
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0)
	if cap == null:
		return
	var enemy: CapitalShip = _beside(cap, &"ea_hyperion", Vector3(2600.0, 500.0, 2800.0))
	if enemy == null:
		return
	var own_hits: Array[String] = []
	var got: Array = await _fight(cap, enemy, 120.0, func(fired: Dictionary, landed: Dictionary) -> bool:
		return fired.size() >= 1 and landed.has(HitInfo.CAUSE_BEAM), own_hits)
	var stern: Array = (got[0] as Array).filter(func(name: String) -> bool: return name.begins_with("beam_stern"))
	assert_gte(stern.size(), 1, "a stern pod that bears fired")
	assert_true((got[1] as Dictionary).has(HitInfo.CAUSE_BEAM), "its beam lands")
	assert_eq(own_hits, [] as Array[String], "and nothing on itself")


func test_a_pod_follows_a_fighter_and_burns_it() -> void:
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	var c: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE).back()
	c.damageable.hull.max_hp = 1.0e6
	c.damageable.hull.hp = 1.0e6
	# Down its starboard side, a good kilometer off the bow pod.
	var by: Vector3 = cap.linear_velocity + cap.global_basis.z * 150.0
	c.ship.global_transform = cap.global_transform * Transform3D(Basis.looking_at(Vector3.BACK), Vector3(1700.0, 1000.0, -2800.0))
	c.ship.linear_velocity = by
	SimCore.touch_moved(c.ship)
	var burnt: Array[float] = [0.0]
	c.damageable.hits_landed.connect(func(s: HitSummary) -> void: burnt[0] += s.damage)
	var aimed: Dictionary = {}
	await _fly(20.0, func() -> bool:
		c.ship.linear_velocity = by
		for k: int in _beams().beams_of(cap):
			var s: Dictionary = _beams().state(k)
			if s["mount"].has("pod") and int(s["phase"]) == CapitalBeams.PHASE_FIRING:
				aimed[str(s["mount"]["name"])] = int(aimed.get(str(s["mount"]["name"]), 0)) + 1
		return false)
	gut.p("%.0f hull points in 20 s, ticks of beam by pod: %s" % [burnt[0], aimed])
	assert_gt(burnt[0], 50.0, "a fighter that flies past is burnt")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(90.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(900.0, func() -> bool: return gone[0], FAST)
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
	var cap: CapitalShip = _spawn(CARRIER, DRAKH, 12000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "arm_r")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without an arm")
	assert_almost_eq(cap.damage.engine_share(), 0.5, 1e-6, "on the other arm's half of the drive")
	_blow(cap, "stern")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
