extends GutTest
## Shots in play meet the drum of an Omega in the low-attention tier as they meet it near the player: a bolt at the drum's side,
## a beam from a near and from a far Omega, and a blast beside it each name the drum's body and one of its sections, and go no
## farther. The far ship has flown on from where its nodes were parked, so a hit placed by those would lie off the ship. One
## thread and six land the same hits byte for byte. The bits a bolt throws off the drum go with its turning skin, near and far. A blast beside a gun of its hull wears the gun down, as near.

const FAR_M: float = 15000.0
const NEAR_M: float = 3000.0
## The sim clock's ticks the ships spawn on and the shots begin on, by when the target has flown on some 700 m.
const SPAWN_TICK: int = 30
const START_TICK: int = 600
const BEAM_TICKS: int = 420
const CRUISE_MPS: float = 80.0
## How far beside the drum's axis the bolt leaves, and how far off where it struck the blast goes off.
const BOLT_OFF_M: float = 900.0
const BLAST_OFF_M: float = 20.0
## A launcher fixed in the hull (a gun that turns has a body of its own, which a far ship lacks), and how far above it a blast goes off.
const GUN: String = "missile_top"
const GUN_OFF_M: float = 4.0

var _backup: Dictionary = {}
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var main: Main = null
# What each run landed, by its distance and threads: the tests share runs.
var _runs: Dictionary = {}


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # no wings: nothing but the shots reaches the ships


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	_backup[&"perf_threads"] = Settings.get_value(&"perf_threads")
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Settings.set_value(&"perf_threads", _backup[&"perf_threads"])
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	DebugConsole.flags.invulnerable = false


func _pace(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(_rate_backup * times)
	Engine.time_scale = _scale_backup * times
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(times))


func test_a_bolt_and_a_blast_name_a_far_drum_as_they_name_a_near_one() -> void:
	var far: Dictionary = await _side_shots(FAR_M, 6)
	var near: Dictionary = await _side_shots(NEAR_M, 6)
	assert_true(bool(far["far"]), "out there a tier row")
	assert_false(bool(near["far"]), "in play")
	assert_gt(float(far["flown_m"]), 500.0, "it flew on from where it was parked")
	for shots: Dictionary in [near, far]:
		var where: String = "far" if bool(shots["far"]) else "near"
		for shot: String in ["bolt", "blast"]:
			var hits: Array = shots[shot]
			assert_eq(hits.size(), 1, "%s: the %s lands once" % [where, shot])
			if hits.size() != 1:
				continue
			assert_eq(hits[0]["piece"], "drum", "%s: the %s lands on the drum" % [where, shot])
			assert_true((shots["drum_sections"] as PackedStringArray).has(str(hits[0]["section"])),
					"%s: the %s names a section of the drum (%s)" % [where, shot, hits[0]["section"]])
		assert_lt(float(shots["bolt_rest_off_m"]), float(shots["drum_reach_m"]) + 1.0, "%s: and is placed on the drum, where its parts are" % where)
		assert_false(bool(shots["bolt_left"]), "%s: the bolt is spent on it" % where)


func test_a_blast_beside_a_gun_wears_it_down_on_a_far_ship_as_on_a_near_one() -> void:
	var far: Dictionary = await _side_shots(FAR_M, 6)
	var near: Dictionary = await _side_shots(NEAR_M, 6)
	assert_gt(float(near["gun_lost"]), 0.0, "in play")
	assert_almost_eq(float(far["gun_lost"]), float(near["gun_lost"]), 0.05 * float(near["gun_lost"]), "and out there")


func test_a_bolts_bits_go_with_the_drums_turning_skin() -> void:
	for shots: Dictionary in [await _side_shots(NEAR_M, 6), await _side_shots(FAR_M, 6)]:
		var where: String = "far" if bool(shots["far"]) else "near"
		var spray: Vector3 = shots.get("spray_mps", Vector3.INF)
		var turn: float = spray.distance_to(shots["ship_mps"])
		assert_gt(turn, 5.0, "%s: the drum's turn is in it (%.1f m/s)" % [where, turn])
		assert_lt(spray.distance_to(shots["skin_mps"]), 0.05 * turn + 0.5, "%s: %s as the skin moved, %s" % [where, spray, shots["skin_mps"]])


func test_beams_of_a_near_and_a_far_omega_stop_on_a_far_drum() -> void:
	for shooter_m: float in [FAR_M - 3000.0, 8500.0]:
		var got: Dictionary = await _beam_hits(shooter_m, 6)
		assert_true(bool(got["far"]), "the target is a tier row")
		assert_eq(bool(got["shooter_far"]), shooter_m > 9000.0, "the shooter %.0f m out" % shooter_m)
		assert_gt(int(got["on_drum"]), 20, "%d beam hits of %d on the drum, from %.0f m out" % [got["on_drum"], got["hits"], shooter_m])
		assert_eq(int(got["drum_sections"]), int(got["on_drum"]), "each names a section of the drum")


func test_one_thread_and_six_land_the_same_hits_on_a_far_drum() -> void:
	var one: Dictionary = await _side_shots(FAR_M, 1)
	var six: Dictionary = await _side_shots(FAR_M, 6)
	assert_eq(str(one), str(six), "the bolt and the blast")
	var beams_one: Dictionary = await _beam_hits(FAR_M - 3000.0, 1)
	var beams_six: Dictionary = await _beam_hits(FAR_M - 3000.0, 6)
	assert_gt(int(beams_one["on_drum"]), 20)
	assert_eq(str(beams_one), str(beams_six), "the beams")


func _launch(threads: int) -> void:
	Settings.set_value(&"perf_threads", threads)
	SimClock.reset()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	add_child(main)
	await get_tree().physics_frame
	DebugConsole.flags.invulnerable = true
	_pace(4.0)
	await _until(SPAWN_TICK)


func _finish() -> void:
	_pace(1.0)
	remove_child(main)
	main.free()
	main = null
	await get_tree().physics_frame


func _until(tick: int) -> void:
	while SimClock.ticks < tick:
		await get_tree().physics_frame


# An Omega `ahead_m` before the player, turned about the player's up axis by `turn`, flying along its nose at `speed`, silent.
func _omega(faction: StringName, ahead_m: float, turn: float, speed: float) -> CapitalShip:
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, turn)
	var velocity: Vector3 = main.world.rest_velocity() - basis.z * speed
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", faction, "Omega %s" % faction, velocity)
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), basis)
	cap.set_course(-basis.z, velocity)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


# Where `cap`'s drum stands now.
func _drum_pose(cap: CapitalShip) -> Transform3D:
	var drum: CapitalRotor = cap.rotors[0]
	return _core().far_pose(drum.get_instance_id()) if cap.is_tier_parked() else drum.global_transform


# A bolt from the side, and a blast beside where it struck, at the drum of an Omega `ahead_m` out: what each landed on.
func _side_shots(ahead_m: float, threads: int) -> Dictionary:
	var run: String = "side %.0f %d" % [ahead_m, threads]
	if _runs.has(run):
		return _runs[run]
	await _launch(threads)
	var cap: CapitalShip = _omega(Factions.RAIDERS, ahead_m, PI * 0.5, CRUISE_MPS)
	await _until(START_TICK)
	var drum: CapitalRotor = cap.rotors[0]
	var out: Dictionary = {"far": cap.is_tier_parked(), "bolt": [], "blast": [], "bolt_rest_off_m": INF, "gun_lost": 0.0, "drum_reach_m": drum.reach_m,
			"drum_sections": cap.surfaces.volume_sections[drum.piece_name],
			"flown_m": TierDirector.flying_position(cap).distance_to(cap.global_position)}
	var side: Vector3 = main.ship.global_basis.z
	cap.damageable.hit_taken.connect(func(info: HitInfo) -> void:
		(out["bolt"] as Array).append({"piece": "drum" if info.target_id == drum.get_instance_id() else "hull",
				"section": info.get_meta(CapitalShip.SECTION_META), "point": info.point})
		out["pose"] = _drum_pose(cap)
		out["pose_tick"] = SimClock.ticks
		out["bolt_rest_off_m"] = (info.get_meta(CapitalShip.REST_POINT_META) as Vector3).distance_to(drum.pivot))
	var core: Object = _core()
	var bolt: int = core.add_bolt(_drum_pose(cap).origin + side * BOLT_OFF_M, TierDirector.flying_velocity(cap) - side * 1500.0,
			Factions.EARTH_ALLIANCE, 0, SimCore.KIND_BOLT, 0.5, 50.0, Color.WHITE, 255, 3.0, SimClock.now())
	core.set_bolt_hits(bolt, 200)  # the near ship's batteries do not take it
	var eye := Camera3D.new()  # beside the drum: hits too far to see throw no bits
	main.world.add_child(eye)
	eye.global_position = _drum_pose(cap).origin + side * BOLT_OFF_M
	eye.make_current()
	while SimClock.ticks < START_TICK + 120 and (out["bolt"] as Array).is_empty():
		await get_tree().physics_frame
	if not (out["bolt"] as Array).is_empty():
		assert_eq(get_viewport().get_camera_3d(), eye, "(seen from beside it)")
		out["spray_mps"] = main.fx.velocity_of(main.services.hits.last_strike)
		out["ship_mps"] = TierDirector.flying_velocity(cap)
		for _i: int in 3:
			await get_tree().physics_frame
		var stood: Transform3D = out["pose"]
		var at: Vector3 = out["bolt"][0]["point"]
		var moved: Vector3 = _drum_pose(cap) * (stood.affine_inverse() * at) - at
		out["skin_mps"] = moved / ((SimClock.ticks - int(out["pose_tick"])) * SimClock.tick_s())
	var struck: Vector3 = out["bolt"][0]["point"] if not (out["bolt"] as Array).is_empty() else _drum_pose(cap).origin
	SimCore.for_tree(get_tree()).sync_now()
	var gun: CapitalMount = cap.damage.mounts[GUN]
	var hull: Transform3D = core.far_pose(cap.get_instance_id()) if cap.is_tier_parked() else cap.global_transform
	BlastResolver.set_off(BlastTable.spec(&"fighter_death"), hull * (gun.position + Vector3.UP * GUN_OFF_M))
	out["gun_lost"] = gun.max_hp - gun.hp
	cap.damageable.hits_landed.connect(func(summary: HitSummary) -> void:
		for slot: int in summary.sections:
			(out["blast"] as Array).append({"piece": "drum" if summary.target_id == drum.get_instance_id() else "hull",
					"section": cap.damage.section_name(slot), "point": summary.point}))
	BlastResolver.set_off(BlastTable.spec(&"fighter_death"), struck + side * BLAST_OFF_M)
	await _until(START_TICK + 120)
	out["bolt_left"] = (core.bolt_columns()[0] as PackedInt64Array).has(bolt)
	gut.p("%.0f m out, %d threads: the bolt %s, the blast %s, the gun lost %.1f" % [ahead_m, threads, out["bolt"], out["blast"], out["gun_lost"]])
	await _finish()
	_runs[run] = out
	return out


# The beams of an Omega `shooter_m` out at one broadside `FAR_M` out: how many land, and on its drum.
func _beam_hits(shooter_m: float, threads: int) -> Dictionary:
	var run: String = "beams %.0f %d" % [shooter_m, threads]
	if _runs.has(run):
		return _runs[run]
	await _launch(threads)
	var target: CapitalShip = _omega(Factions.RAIDERS, FAR_M, PI * 0.5, 0.0)
	var shooter: CapitalShip = _omega(Factions.EARTH_ALLIANCE, shooter_m, 0.0, 0.0)
	target.damageable.invulnerable = true
	await _until(START_TICK)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var drum: int = target.rotors[0].get_instance_id()
	beams.hold(shooter, false)
	beams.set_hit_log(true)
	await _until(START_TICK + BEAM_TICKS)
	var log: Array = beams.hit_log().filter(func(e: Array) -> bool: return int(e[1]) in [drum, target.get_instance_id()])
	var on_drum: int = log.filter(func(e: Array) -> bool: return int(e[1]) == drum).size()
	var named: int = 0
	for section: String in target.section_hits:
		named += int(target.section_hits[section]) if section in target.surfaces.volume_sections[target.rotors[0].piece_name] else 0
	var out: Dictionary = {"far": target.is_tier_parked(), "shooter_far": shooter.is_tier_parked(), "hits": log.size(), "on_drum": on_drum,
			"drum_sections": named, "places": log.map(func(e: Array) -> Array: return [int(e[1]) == drum, e[3], e[5]]).hash()}
	gut.p("a shooter %.0f m out, %d threads: %s" % [shooter_m, threads, out])
	await _finish()
	_runs[run] = out
	return out
