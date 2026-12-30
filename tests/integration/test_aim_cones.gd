extends GutTest
## Weapons that look ahead and aim themselves in a cone round that line (a hull's `aim_cones`): the G'Quan's two heavy lasers and two twin
## cannons reach 30 degrees off the bow, any way round. Each fires at a warship at the cone's edge while its ship holds its course, none
## at one outside it, their lines meet on one dead ahead, the shots leave the visible muzzles, and the ship's own hull stops only what
## runs into it.

const GQUAN: StringName = &"narn_gquan"
const CONE_DEG: float = 30.0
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
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 2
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


func _fly(seconds: float, each_tick: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if each_tick.is_valid():
			each_tick.call()
	_normal_speed()


# A capital at `at` holding still, its bow along the player's nose.
func _spawn(type: StringName, faction: StringName, at: Vector3) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	main.world.spawn(cap, main.world.to_universe(at), main.ship.global_basis)
	cap.set_course(-main.ship.global_basis.z, rest)
	return cap


func _shooter() -> CapitalShip:
	return _spawn(GQUAN, &"narn", main.ship.global_position - main.ship.global_basis.z * 2000.0)


# A silent hostile Hyperion that cannot die, `range_m` from `cap`, `off_deg` off its bow and `round_deg` round it from starboard.
func _target(cap: CapitalShip, range_m: float, off_deg: float, round_deg: float) -> CapitalShip:
	var foe: CapitalShip = _spawn(&"ea_hyperion", Factions.RAIDERS, cap.to_global(_way(off_deg, round_deg) * range_m))
	foe.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(foe, true)
	CapitalGuns.of(main.world).hold_interceptors(foe, true)
	CapitalBeams.of(main.world).hold(foe, true)
	return foe


static func _way(off_deg: float, round_deg: float) -> Vector3:
	var out: float = sin(deg_to_rad(off_deg))
	return Vector3(out * cos(deg_to_rad(round_deg)), out * sin(deg_to_rad(round_deg)), -cos(deg_to_rad(off_deg)))


func _mounts(cap: CapitalShip) -> Array[Dictionary]:
	return CapitalGunMounts.of_hardpoints(cap.hardpoints(), GQUAN) + BeamMounts.of_hardpoints(cap.hardpoints(), GQUAN)


# What `cap` did in `seconds`: the mounts that fired, by name.
func _fired(cap: CapitalShip, seconds: float) -> Dictionary:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var before: Dictionary = {}
	for k: int in guns.mounts_of(cap):
		before[k] = int(guns.state(k)["shots"])
	var out: Dictionary = {}
	await _fly(seconds, func() -> void:
		for k: int in beams.beams_of(cap):
			if int(beams.state(k)["phase"]) == CapitalBeams.PHASE_FIRING:
				out[str(beams.state(k)["mount"]["name"])] = rad_to_deg((beams.state(k)["aim"] as Vector3).angle_to(Vector3.FORWARD)))
	for k: int in guns.mounts_of(cap):
		if int(guns.state(k)["shots"]) > before[k]:
			out[str(guns.state(k)["mount"]["name"])] = int(guns.state(k)["shots"]) - before[k]
	return out


func test_every_gun_and_laser_has_its_cone_and_none_is_locked_ahead() -> void:
	var cap: CapitalShip = _shooter()
	if cap == null:
		return
	var mounts: Array[Dictionary] = _mounts(cap)
	assert_eq(mounts.size(), 4)
	for m: Dictionary in mounts:
		assert_eq(m.get("half_deg", m.get("arc_half_deg")), CONE_DEG, "%s" % m["name"])
		assert_eq(m["pick_half_deg"], CONE_DEG)
		assert_false(bool(m.get("on_axis", false)), "it aims itself")
	assert_eq(CapitalData.aim_cone_deg("ea_omega", "ea_heavy_laser"), 0.0, "no other hull's guns change")


## The share of each weapon's cone its own hull stands in, on rings from the bow's line to the cone's edge.
func test_its_own_hull_leaves_most_of_every_cone_free() -> void:
	var cap: CapitalShip = _shooter()
	if cap == null:
		return
	await wait_physics_frames(2)
	var space: PhysicsDirectSpaceState3D = cap.get_world_3d().direct_space_state
	for m: Dictionary in _mounts(cap):
		var from: Vector3 = m["position"]
		var lines: float = 0.0
		var blocked: float = 0.0
		var said := PackedStringArray()
		var where := PackedStringArray()
		for off: int in range(0, int(CONE_DEG) + 1, 3):
			var stopped: int = 0
			for turn: int in 72:
				var way: Vector3 = _way(float(off), 5.0 * turn)
				var ray := PhysicsRayQueryParameters3D.create(cap.to_global(from + 2.0 * way), cap.to_global(from + 4000.0 * way), cap.collision_layer)
				if space.intersect_ray(ray).get("collider") == cap:
					stopped += 1
					if off == int(CONE_DEG):
						where.append(str(5 * turn))
			said.append("%d deg %.0f %%" % [off, 100.0 * stopped / 72.0])
			var weight: float = maxf(sin(deg_to_rad(float(off))), 0.001) * (0.5 if off == int(CONE_DEG) else 1.0)
			lines += weight
			blocked += weight * stopped / 72.0
		gut.p("CONE %s: %.0f %% of it blocked by its own hull (%s); at the edge toward %s" % [m["name"], 100.0 * blocked / lines, ", ".join(said),
				",".join(where)])
		assert_true(said[0].ends_with(" 0 %"), "%s: free dead ahead" % m["name"])
		assert_lt(blocked / lines, 0.5, "%s: most of its cone is free" % m["name"])


func test_a_warship_near_the_edge_of_the_cone_is_hit_by_a_ship_that_holds_its_course(round_deg: float = use_parameters([0.0, 90.0, 180.0, 270.0])) -> void:
	var cap: CapitalShip = _shooter()
	if cap == null:
		return
	var foe: CapitalShip = _target(cap, 3200.0, 22.0, round_deg)
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	var landed: Dictionary = {}
	foe.section_hit.connect(func(_s: String, info: HitInfo) -> void: landed[info.cause] = int(landed.get(info.cause, 0)) + 1)
	foe.damageable.hits_landed.connect(func(s: HitSummary) -> void: landed[s.cause] = int(landed.get(s.cause, 0)) + s.hits)
	var fired: Dictionary = await _fired(cap, 30.0)
	gut.p("AIM %.0f round: %s, landed %s" % [round_deg, fired, landed])
	assert_gte(fired.size(), 3, "all but one that its own hull may hide it from: %s" % fired)
	assert_true(landed.has(HitInfo.CAUSE_BEAM) and landed.has(HitInfo.CAUSE_BOLT), "lasers and cannons land")
	for name: String in fired:
		if name.begins_with("laser"):
			assert_between(float(fired[name]), 18.0, CONE_DEG + 0.1, "%s turned off the bow, inside its cone" % name)
	assert_eq(own_hits, [] as Array[String], "nothing strikes the ship itself")


func test_a_warship_outside_the_cone_is_left_until_the_bow_comes_round() -> void:
	var cap: CapitalShip = _shooter()
	if cap == null:
		return
	_target(cap, 3200.0, 48.0, 0.0)
	assert_eq(await _fired(cap, 25.0), {}, "none fires")


func test_on_a_warship_dead_ahead_all_lines_meet_and_the_shots_leave_the_muzzles() -> void:
	var cap: CapitalShip = _shooter()
	if cap == null:
		return
	var foe: CapitalShip = _target(cap, 3000.0, 0.0, 0.0)
	await _fly(12.0)
	var at: Vector3 = cap.to_local(foe.global_position)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var ways: Array[Vector3] = []
	for k: int in beams.beams_of(cap):
		var from: Vector3 = beams.state(k)["mount"]["position"]
		var way: Vector3 = beams.state(k)["aim"]
		ways.append(from + way * ((at.z - from.z) / way.z))
	assert_eq(ways.size(), 2)
	for way: Vector3 in ways:
		assert_lt(absf(way.x - at.x), foe.length_m() * 53.0 / 3000.0, "both lasers meet on the warship, %.0f m ahead: %s" % [-at.z, ways])
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var fired: Dictionary = await _fired(cap, 6.0)
	assert_true(fired.has("cannon_l") and fired.has("cannon_r"), "%s" % fired)
	assert_eq(guns.mounts_of(cap).size(), 2)
