extends GutTest
## The defense grid's balance (M7-T07, D75, AC6): the grid alone beats 12 raiders, or one capital ship, a Hyperion. The raid is
## beaten when every raider is destroyed, the Hyperion when it is destroyed, disabled or gives the fight up (Q304), each within
## the fight's limit; the station is never destroyed (Q5). Seeded and headless through the native core, three seeds each, as Q31
## pinned the Saturns. A balance file, so behind `GUT_BALANCE`.
##
## - **The raid**: 12 raiders on the raider profile dive from a loose box 0.9 to 1.7 km up and forward of a point 450 m over the
##   ramp's heavy cannon, ordered to attack the station itself (M7-T10: they aim at the grid's mounts, go round the hull
##   and none may ram it or hang beside it). Their hits set the grid weapons free; the grid answers, in about a minute (Q525),
##   and some of its guns are damaged at some time in the fight (the bolts mostly land on them, so the hull may show no mark).
## - **The capital**: a real Hyperion with nothing aboard, fought by its own captain from 2.2 to 2.7 km off the bow tower (placed by
##   the seed). The interceptors' pulses take some of its shots, and some land.
## - **The interceptors' proof** (M7-T41): the same raid with the batteries parked does clearly more damage to the station, over
##   the three seeds together (one seed alone may not: the raid is chaotic).

const RAID_SIZE: int = 12
const RAID_LIMIT_S: float = 180.0
## About a minute (Q525), s: a quarter either way for the three seeds' mean, and half for one seed, since the fight is chaotic.
const RAID_MEAN_BAND_S: Vector2 = Vector2(45.0, 75.0)
const RAID_SEED_BAND_S: Vector2 = Vector2(30.0, 90.0)
const CAPITAL_LIMIT_S: float = 300.0
const SEEDS: Array[int] = [1, 2, 3]
const RAIDER: StringName = &"raider_fighter"
## Where the raid forms up: over this mount, this high. Its objective is the station (M7-T10; T07 needed a decoy here, because
## raiders near the hull stalled beside it).
const RAID_OVER: String = "S3-H"
## The bow deck in front of the bow tower, in the frame's frame: what the capital starts before.
const BOW_DECK: Vector3 = Vector3(0.0, 927.0, -9055.0)
const RAID_UP_M: float = 450.0
const RAIDER_AI: Dictionary = {"type": "ai", "profile": "raider", "orders": "attack", "objective": Station.DISPLAY_NAME}
## A raider slower than this against the station counts as hanging (the stall T07 found), m/s; and the most of the raid's
## flying time that may be spent so, and the fewest metres any raider may come to the hull without it being a scrape.
const HANG_MPS: float = 8.0
const HANG_SHARE_MAX: float = 0.05
const CAPITAL_TYPE: StringName = &"ea_hyperion"
## Ticks per real tick: the physics rate and the time scale raised together, so each step is still 1/60 s of sim time.
const SPEED_UP: float = 8.0
## The parked raid's station damage over the three seeds, at least this many times the raid's with the batteries (M7-T41).
const PROOF_MARGIN: float = 1.5

# The raid's fights by seed, and with the batteries parked: the balance and the proof tests share them.
static var _raids: Dictionary = {}
static var _parked_raids: Dictionary = {}

var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return BalanceTests.skip_reason()


func before_each() -> void:
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	add_child_autofree(JoltPace.new())  # many Jolt steps a frame: let the worker pool keep up


func after_each() -> void:
	_restore_speed()


func test_the_grid_alone_beats_twelve_raiders() -> void:
	var lines := PackedStringArray()
	var total_s: float = 0.0
	for seed_value: int in SEEDS:
		var f: Dictionary = await _raid(seed_value, false)
		if f.is_empty():
			pending("the babylon5_station_ref asset is not generated")
			return
		lines.append("seed %d %s" % [seed_value, _line(f)])
		assert_true(bool(f["won"]), "seed %d: every raider destroyed inside %.0f s (%s)" % [seed_value, RAID_LIMIT_S, _line(f)])
		assert_gt(int(f["intercepts"]), 0, "seed %d: the batteries' pulses met the raiders' bolts" % seed_value)
		assert_between(float(f["time_s"]), RAID_SEED_BAND_S.x, RAID_SEED_BAND_S.y, "seed %d: the raid lasts %.0f to %.0f s" % [
				seed_value, RAID_SEED_BAND_S.x, RAID_SEED_BAND_S.y])
		total_s += float(f["time_s"])
		assert_gt(int(f["guns_hurt"]), 0, "seed %d: the raid damages some of the station's guns" % seed_value)
		assert_eq(int(f["rammed"]), 0, "seed %d: no raider rams the station" % seed_value)
		assert_lt(float(f["hanging"]), HANG_SHARE_MAX, "seed %d: the raiders do not hang beside the hull" % seed_value)
	var mean_s: float = total_s / float(SEEDS.size())
	assert_between(mean_s, RAID_MEAN_BAND_S.x, RAID_MEAN_BAND_S.y, "the seeds' mean lasts %.0f to %.0f s" % [RAID_MEAN_BAND_S.x,
			RAID_MEAN_BAND_S.y])
	gut.p("BALANCE grid vs %d raiders (mean %.1f s):\n    %s" % [RAID_SIZE, mean_s, "\n    ".join(lines)])


func test_the_grid_alone_beats_one_capital() -> void:
	var lines := PackedStringArray()
	for seed_value: int in SEEDS:
		var f: Dictionary = await _fight(seed_value, true)
		if f.is_empty():
			pending("the babylon5_station_ref asset is not generated")
			return
		lines.append("seed %d %s" % [seed_value, _line(f)])
		assert_true(bool(f["won"]), "seed %d: the Hyperion beaten inside %.0f s (%s)" % [seed_value, CAPITAL_LIMIT_S, _line(f)])
		assert_gt(int(f["intercepts"]), 0, "seed %d: some of its shots were shot down" % seed_value)
		assert_gt(float(f["station_lost"]), 0.0, "seed %d: some of its shots got through" % seed_value)
		assert_lt(float(f["worst_section"]), 1.0, "seed %d: no section lost" % seed_value)
	gut.p("BALANCE grid vs one %s:\n    %s" % [CAPITAL_TYPE, "\n    ".join(lines)])


func test_the_interceptors_save_the_station_damage() -> void:
	var lines := PackedStringArray()
	var with_total: float = 0.0
	var parked_total: float = 0.0
	var intercepts: int = 0
	for seed_value: int in SEEDS:
		var on: Dictionary = await _raid(seed_value, false)
		var off: Dictionary = await _raid(seed_value, true)
		if on.is_empty() or off.is_empty():
			pending("the babylon5_station_ref asset is not generated")
			return
		with_total += float(on["station_lost"])
		parked_total += float(off["station_lost"])
		intercepts += int(on["intercepts"])
		assert_eq(int(off["pulses"]), 0, "seed %d: parked batteries fire nothing" % seed_value)
		lines.append("seed %d: station lost %.0f with the batteries (%d pulses, %d met), %.0f parked" % [seed_value,
				float(on["station_lost"]), int(on["pulses"]), int(on["intercepts"]), float(off["station_lost"])])
	assert_gt(intercepts, 0, "the batteries' pulses met the raiders' bolts")
	assert_gte(parked_total, PROOF_MARGIN * with_total, "parked, the batteries let the station take at least %.1f times the damage (%.0f against %.0f)" % [
			PROOF_MARGIN, parked_total, with_total])
	gut.p("PROOF interceptors: station lost %.0f with the batteries, %.0f parked (%.2f times):\n    %s" % [with_total, parked_total,
			parked_total / maxf(with_total, 1.0), "\n    ".join(lines)])


# The raid on `seed_value`, with the batteries parked or not, flown once per run of the file.
func _raid(seed_value: int, parked: bool) -> Dictionary:
	var cache: Dictionary = _parked_raids if parked else _raids
	if not cache.has(seed_value):
		var f: Dictionary = await _fight(seed_value, false, parked)
		if f.is_empty():
			return f
		cache[seed_value] = f
	return cache[seed_value]


# One fight: the station at the origin and the raid or the capital off its bow, flown until the enemy is destroyed or the limit.
# `parked`: the interceptor batteries hold still (out of play), for the proof.
func _fight(seed_value: int, capital: bool, parked: bool = false) -> Dictionary:
	await get_tree().process_frame
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, &"threaded", 1)
	var station := Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		await scene.free_scene(get_tree())
		return {}
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	var bow: Vector3 = station.to_world(BOW_DECK, StationHardpoints.FRAME)
	var enemies: Array[Node3D] = []
	var hulls: Array[Damageable] = []
	var rammed: Array[int] = [0]
	var cap: CapitalShip = null
	if capital:
		cap = CapitalShip.create(CAPITAL_TYPE, Factions.RAIDERS, "HYPERION", Vector3.ZERO)
		BenchShips.empty_hangar(cap)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var at: Vector3 = bow + Vector3(rng.randf_range(-400.0, 400.0), rng.randf_range(300.0, 700.0),
				-rng.randf_range(2200.0, 2700.0))
		scene.world.spawn(cap, scene.world.to_universe(at), Basis.looking_at((bow - at).normalized(), Vector3.UP))
		enemies.append(cap)
		hulls.append(cap.damageable)
	else:
		var over: Dictionary = station.hardpoints.mount(RAID_OVER)
		var decoy: Vector3 = station.to_world(over["position"], String(over["body"])) + Vector3.UP * RAID_UP_M
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for i: int in RAID_SIZE:
			var at: Vector3 = decoy + Vector3(rng.randf_range(-500.0, 500.0), rng.randf_range(700.0, 1300.0),
					rng.randf_range(-1100.0, -500.0))
			var c: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "RAIDER %d" % (i + 1), at, RAIDER_AI, seed_value * 100 + i,
					false, Basis.looking_at(Vector3.BACK, Vector3.UP))
			scene.park_on_death(c)
			enemies.append(c.ship)
			hulls.append(c.damageable)
			c.damageable.hit_taken.connect(func(info: HitInfo) -> void:
				rammed[0] += 1 if info != null and info.cause == HitInfo.CAUSE_RAM else 0)
	var health_before: float = _health(station)
	var hang_ticks: int = 0
	var flown_ticks: int = 0
	var nearest_m: float = INF
	# The grid's hits on the enemy by gun kind, told apart by their damage.
	var grid_hits: Array[int] = [0, 0]
	var light_damage: float = station.grid.of_kind(StationGrid.Kind.LIGHT)[0].weapon.damage
	var heavy_damage: float = station.grid.of_kind(StationGrid.Kind.HEAVY)[0].weapon.damage
	var station_id: int = station.get_instance_id()
	scene.resolver.hit_resolved.connect(func(info: HitInfo) -> void:
		if info.faction == Factions.EARTH_ALLIANCE and info.target_id != station_id:
			grid_hits[0] += 1 if info.damage == light_damage else 0
			grid_hits[1] += 1 if info.damage == heavy_damage else 0)
	scene.attach()
	TurretMount.rebind_all()
	if parked:
		for m: TurretMount in station.grid.of_kind(StationGrid.Kind.INTERCEPTOR):
			m.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().physics_frame
	var t0: float = SimClock.now()
	var limit: float = CAPITAL_LIMIT_S if capital else RAID_LIMIT_S
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var won: bool = false
	var worst: float = 0.0
	var guns_hurt: int = 0
	var in_fire_ticks: int = 0
	var ticks: int = 0
	var kills_at := PackedInt32Array()
	while SimClock.now() - t0 < limit:
		await get_tree().physics_frame
		ticks += 1
		worst = maxf(worst, _worst_section(station))
		guns_hurt = maxi(guns_hurt, _guns_hurt(station))
		var dead: int = hulls.filter(_is_out.bind(cap)).size()
		while kills_at.size() < dead:
			kills_at.append(roundi(SimClock.now() - t0))
		if dead == hulls.size():
			won = true
			break
		in_fire_ticks += 1 if _any_in_fire(station, enemies, hulls) else 0
		if cap == null and ticks % 6 == 0:
			for i: int in enemies.size():
				if hulls[i].hull.destroyed:
					continue
				var body := enemies[i] as RigidBody3D
				flown_ticks += 1
				hang_ticks += 1 if body.linear_velocity.length() < HANG_MPS else 0
				for hull_body: Node in [station, station.drum_body]:
					var d: float = scene.sim.core.surface_distance(hull_body.get_instance_id(), body.global_position)
					nearest_m = minf(nearest_m, d)
	_restore_speed()
	var r: PackedInt64Array = station.grid.readouts()
	var left: int = hulls.filter(func(h: Damageable) -> bool: return not _is_out(h, cap)).size()
	var f: Dictionary = {"won": won, "time_s": SimClock.now() - t0, "left": left, "light": r[0], "heavy": r[1],
			"intercepts": r[2], "missiles": r[3], "blocked": r[4], "pulses": r[5], "station_lost": health_before - _health(station),
			"in_fire": float(in_fire_ticks) / float(maxi(ticks, 1)),
			"capital_hull": cap.damageable.hull.fraction() if is_instance_valid(cap) else -1.0,
			"knocked_out": station.grid.knocked_out().size(), "worst_section": worst, "guns_hurt": guns_hurt,
			"light_hits": grid_hits[0], "heavy_hits": grid_hits[1], "kills_at": kills_at, "rammed": rammed[0],
			"hanging": float(hang_ticks) / float(maxi(flown_ticks, 1)), "nearest_m": nearest_m}
	await scene.free_scene(get_tree())
	return f


# Whether an enemy is out of the fight: a raider destroyed; the capital destroyed, disabled, or giving the fight up.
static func _is_out(hull: Damageable, cap: CapitalShip) -> bool:
	if cap == null or not is_instance_valid(cap) or not cap.is_inside_tree():
		return cap != null or hull.hull.destroyed
	return hull.hull.destroyed or cap.is_hulk() or TierWorld.has_given_up(cap)


# Whether some live enemy is inside a light gun's range of its mount (a capital: a heavy cannon's).
static func _any_in_fire(station: Station, enemies: Array[Node3D], hulls: Array[Damageable]) -> bool:
	for i: int in enemies.size():
		if hulls[i].hull.destroyed:
			continue
		for m: TurretMount in station.grid.mounts:
			if m.grid_kind == StationGrid.Kind.INTERCEPTOR:
				continue
			if m.global_position.distance_to(enemies[i].global_position) <= m.weapon.turret_range_m:
				return true
	return false


# The most a single damage section lost, as a share of its health: what the target box shows.
static func _worst_section(station: Station) -> float:
	var worst: float = 0.0
	for i: int in station.sections.count():
		worst = maxf(worst, 1.0 - station.sections.health[i] / station.sections.max_health[i])
	return worst


# How many of the grid's guns are below their full health now.
static func _guns_hurt(station: Station) -> int:
	var mounts: GridMountHealth = station.grid.health
	var hurt: int = 0
	for i: int in mounts.health.size():
		hurt += 1 if mounts.health[i] < mounts.max_health[i] else 0
	return hurt


# The station's hull points: since M10-T65 (Q72) a hit on a grid mount takes half off the hull and none off a section, so
# the hull, not the sections' sum, is what a raid costs the station.
static func _health(station: Station) -> float:
	return station.hull.hp


func _restore_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


static func _line(f: Dictionary) -> String:
	return "%s at %.1f s, %d left, in fire %.0f %%, light %d (%d hits), heavy %d (%d hits) shots, kills at %s s, pulses %d, shot down %d (missiles %d), blocked %d, station lost %.0f (worst section %.0f %%), guns damaged %d, knocked out %d, capital hull %.0f %%, rammed %d, hanging %.1f %%, nearest %.0f m" % [
		"WIN" if bool(f["won"]) else "LOSS", float(f["time_s"]), int(f["left"]), 100.0 * float(f["in_fire"]), int(f["light"]),
		int(f["light_hits"]), int(f["heavy"]), int(f["heavy_hits"]), f["kills_at"], int(f["pulses"]), int(f["intercepts"]), int(f["missiles"]), int(f["blocked"]),
		float(f["station_lost"]), 100.0 * float(f["worst_section"]), int(f["guns_hurt"]), int(f["knocked_out"]), 100.0 * float(f["capital_hull"]), int(f["rammed"]), 100.0 * float(f["hanging"]), float(f["nearest_m"])]
