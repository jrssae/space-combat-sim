extends GutTest
## Guns and beams locked ahead whose shots cross at the target's range, on the hulls that have them (the Avioki's heavy
## pulse lasers, the exile ship's plasma guns, the Nova's fixed pairs, the Omega's bow pods, the Hyperion's beams): both sides' lines meet on the ship's middle line at the target's
## range, close, middling and far; nearer than the ship's nearest safe crossing they stay there; with no target they run straight
## ahead; and a hull narrower than the guns stand apart, bow-on at the guns' height, is hit from both sides.

const SPEED_UP: float = 4.0
## Per hull: its catalog id, its faction, its mounts that cross (by the start of their names) and how many there are, the ranges (m) its shots are flown
## at, how far below its middle those guns stand, how many hits each of its beams lands at least in one flight (a sustained one's
## by default), and `flight_s`, how long a flight is watched when 16 s are too short for its beams' cycle or for beams that fire in turn;
## `at_point`: its guns stand high and low, and their lines turn up and down too, onto the bow's own line.
const HULLS: Dictionary = {
	&"brakiri_avioki": {"faction": &"brakiri", "mounts": ["pulse_heavy"], "count": 4, "ranges": [1200.0, 2500.0, 5000.0], "drop_m": 123.0},
	&"ea_nova": {"faction": &"earth_alliance", "mounts": ["pulse_bow", "pulse_wing"], "count": 4,
			"ranges": [1800.0, 2600.0, 3600.0], "drop_m": 0.0},
	&"ea_omega": {"faction": &"earth_alliance", "mounts": ["beam_fore", "pulse_bow"], "count": 4, "ranges": [1400.0, 2400.0, 3600.0], "drop_m": 0.0},
	&"ea_hyperion": {"faction": &"earth_alliance", "mounts": ["particle"], "count": 2, "ranges": [1400.0, 2400.0, 5000.0], "drop_m": 45.0, "beam_hits": 1},
	&"isa_victory": {"faction": &"isa", "mounts": ["beam_slit", "beam_low"], "count": 4, "ranges": [2400.0, 5000.0, 10000.0], "drop_m": 60.0, "beam_hits": 1,
			"flight_s": 32.0},
	&"isa_whitestar": {"faction": &"isa", "mounts": ["neutron", "fusion"], "count": 5, "ranges": [1400.0, 2400.0, 5000.0], "drop_m": 0.0, "beam_hits": 1},
	&"narn_gquan": {"faction": &"narn", "mounts": ["laser", "cannon"], "count": 4, "ranges": [1400.0, 2400.0, 3600.0], "drop_m": 0.0},
	&"drazi_stormfalcon": {"faction": &"drazi", "mounts": ["solar", "heavy", "plasma"], "count": 9, "ranges": [1400.0, 2400.0, 3600.0], "drop_m": 0.0, "flight_s": 30.0},
	&"varn_exile": {"faction": &"exiles", "mounts": ["plasma"], "count": 4, "ranges": [2000.0, 3600.0, 5000.0], "drop_m": 0.0, "flight_s": 24.0, "at_point": true},
}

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


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


# A capital holding still at `at`, its bow along the player's nose or, `facing_back`, toward the player.
func _spawn(type: StringName, faction: StringName, at: Vector3, facing_back: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var basis: Basis = main.ship.global_basis
	if facing_back:
		basis = basis.rotated(basis.y, PI)
	main.world.spawn(cap, main.world.to_universe(at), basis)
	cap.set_course(-basis.z, rest)
	return cap


func _shooter(type: StringName) -> CapitalShip:
	return _spawn(type, HULLS[type]["faction"], main.ship.global_position - main.ship.global_basis.z * 2000.0)


# Every line `cap`'s crossing mounts would fire along at `target`, as [start, way] in the ship's own frame.
func _lines(cap: CapitalShip, target: Node3D) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var to_ship: Transform3D = cap.global_transform.affine_inverse()
	for pairs: PackedVector3Array in [CapitalGuns.of(main.world).crossing_lines(cap, target), CapitalBeams.of(main.world).crossing_lines(cap, target)]:
		for i: int in range(0, pairs.size(), 2):
			out.append(PackedVector3Array([to_ship * pairs[i], to_ship.basis * pairs[i + 1]]))
	return out


# Where `line` is at `ahead_m` along the bow.
func _at(line: PackedVector3Array, ahead_m: float) -> Vector3:
	return line[0] + line[1] * ((-ahead_m - line[0].z) / line[1].z)


# A line that meets the middle plane at `ahead_m`, whichever side it starts on: kept level, or on the bow's own line for a hull that crosses at a point.
func _assert_meets(line: PackedVector3Array, ahead_m: float, what: String) -> void:
	assert_almost_eq(_at(line, ahead_m).x, 0.0, 0.5, "%s: on the middle line %.0f m ahead" % [what, ahead_m])
	if HULLS[StringName(what)].get("at_point", false):
		assert_almost_eq(_at(line, ahead_m).y, 0.0, 0.5, "%s: on the bow's line" % what)
	else:
		assert_almost_eq(line[1].y, 0.0, 1e-4, "%s: turned side to side only" % what)
	assert_almost_eq(line[1].length(), 1.0, 1e-4)


func _nearest(cap: CapitalShip) -> float:
	for raw: Variant in cap.hardpoints()["weapons"]:
		if (raw as Dictionary).has("nearest_crossing_m"):
			return float((raw as Dictionary)["nearest_crossing_m"])
	return 0.0


func test_both_sides_meet_at_the_targets_range_never_nearer_than_is_safe_and_run_parallel_with_none(type: StringName = use_parameters(HULLS.keys())) -> void:
	var cap: CapitalShip = _shooter(type)
	if cap == null:
		return
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	await wait_physics_frames(2)
	var safe: float = _nearest(cap)
	assert_gt(safe, 0.0, "the build worked out how near they may cross")
	var barrels: int = 0
	for raw: Variant in cap.hardpoints()["weapons"]:
		barrels += int((raw as Dictionary).get("barrels", 1)) if (raw as Dictionary).get("crosses_ahead", false) else 0
	var straight: Array[PackedVector3Array] = _lines(cap, null)
	assert_eq(straight.size(), barrels, "a line for every barrel")
	var sides: Dictionary = {}
	for line: PackedVector3Array in straight:
		if absf(line[0].x) > 1.0:  # a gun on the middle line has no side
			sides[signf(line[0].x)] = true
		assert_almost_eq(line[1].distance_to(Vector3.FORWARD), 0.0, 1e-5, "no target: straight ahead")
	assert_eq(sides.size(), 2, "guns on both sides")
	for ahead_m: float in [safe + 50.0, 2.0 * safe, 6000.0, 20000.0]:
		await _put(raider, cap, Vector3(0.0, 0.0, -ahead_m))
		for line: PackedVector3Array in _lines(cap, raider.ship):
			_assert_meets(line, ahead_m, type)
	# Off the bow line only the distance ahead counts, and nearer than the ship's own limit it stays at the limit.
	await _put(raider, cap, Vector3(300.0, -200.0, -3000.0))
	for line: PackedVector3Array in _lines(cap, raider.ship):
		_assert_meets(line, 3000.0, type)
	for ahead_m: float in [safe - 100.0, -2000.0]:
		await _put(raider, cap, Vector3(0.0, 900.0, -ahead_m))
		for line: PackedVector3Array in _lines(cap, raider.ship):
			_assert_meets(line, safe, type)


# Places `c` at `local` in the frame of `cap`, at rest beside it, and waits for the core to see it there.
func _put(c: Combatant, cap: CapitalShip, local: Vector3) -> void:
	c.ship.global_position = cap.global_transform * local
	c.ship.linear_velocity = main.world.rest_velocity()
	SimCore.touch_moved(c.ship)
	await wait_physics_frames(2)


func test_its_shots_land_from_both_sides_on_a_narrow_hull_at_every_range_and_never_on_itself(type: StringName = use_parameters(HULLS.keys())) -> void:
	var hull: Dictionary = HULLS[type]
	var cap: CapitalShip = _shooter(type)
	var ahead: Vector3 = -cap.global_basis.z if cap != null else Vector3.FORWARD
	var up: Vector3 = main.ship.global_basis.y
	var target: CapitalShip = _spawn(&"ea_hyperion", Factions.RAIDERS, main.ship.global_position + ahead * 12000.0, true)
	if cap == null or target == null:
		return
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	target.damageable.invulnerable = true
	guns.hold(target, true)
	guns.hold_interceptors(target, true)
	beams.hold(target, true)
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	var rows: Array[int] = []
	for k: int in guns.mounts_of(cap):
		if _crosses(guns.state(k)["mount"], hull):
			rows.append(k)
		else:
			guns._rows.set_works(k, false, 0.0)  # every other gun is still: what lands is theirs
	var emitters: Array[int] = []
	for k: int in beams.beams_of(cap):
		if _crosses(beams.state(k)["mount"], hull):
			emitters.append(k)
		else:
			beams._rows.set_works(k, false, 0.0)
	assert_eq(rows.size() + emitters.size(), int(hull["count"]))
	var landed: Array[int] = [0, 0]  # bolts, beam hits
	target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
		landed[0] += 1 if info.shooter_id == cap.get_instance_id() and info.cause == HitInfo.CAUSE_BOLT else 0)
	target.damageable.hits_landed.connect(func(summary: HitSummary) -> void:
		landed[1] += summary.hits if summary.cause == HitInfo.CAUSE_BEAM else 0)
	guns.reset_stats()
	for range_m: float in hull["ranges"]:
		target.global_position = cap.global_position + ahead * range_m - up * float(hull["drop_m"])
		target.linear_velocity = main.world.rest_velocity()
		SimCore.touch_moved(target)
		await _fly(0.5)
		landed.fill(0)
		var shots: Dictionary = {}
		for k: int in rows:
			shots[k] = int(guns.state(k)["shots"])
		var lit: Dictionary = {}
		await _fly(float(hull.get("flight_s", 16.0)), func() -> bool:
			for k: int in emitters:
				if int(beams.state(k)["phase"]) in [1, 2]:  # charging or firing: a pulse is over in a tick
					lit[k] = true
			return false)
		var fired: Dictionary = {}
		for k: int in rows:
			if int(guns.state(k)["shots"]) > int(shots[k]):
				fired[signf((guns.state(k)["mount"]["position"] as Vector3).x)] = true
		if not rows.is_empty():
			assert_eq(fired.size(), 2, "%s: guns on both sides fire at %.0f m" % [type, range_m])
			assert_gt(landed[0], 4, "%s: their bolts land at %.0f m" % [type, range_m])
		assert_eq(lit.size(), emitters.size(), "%s: every locked beam lights at %.0f m" % [type, range_m])
		assert_gte(landed[1], int(hull.get("beam_hits", 60)) * emitters.size(), "%s: and land at %.0f m" % [type, range_m])
		gut.p("%s at %.0f m: %d bolts landed, %d beam hits, %d of %d guns fired, %d of %d beams" % [type, range_m, landed[0], landed[1],
				rows.filter(func(k: int) -> bool: return int(guns.state(k)["shots"]) > int(shots[k])).size(), rows.size(), lit.size(), emitters.size()])
	assert_eq(own_hits, [] as Array[String], "nothing it fires hits itself")


func _crosses(mount: Dictionary, hull: Dictionary) -> bool:
	return (hull["mounts"] as Array).any(func(start: String) -> bool: return str(mount["name"]).begins_with(start))
