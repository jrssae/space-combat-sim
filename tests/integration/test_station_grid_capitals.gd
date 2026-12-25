extends GutTest
## Babylon 5's defense grid and real capital ships (Q421), in the free-flight game with an Omega flown past the station's heavy
## cannon, near the player and as a far row of the low-attention tier: the grid leaves a hostile one alone until its side has
## fired on the station, then the heavy cannon fires at it and hits its hull, and `grid info` names it. An allied and a neutral
## Omega in the way are never shot at; the twin turrets and the rapid guns help while no fighter is near.

const SPEED_UP: float = 8.0
const HEAVY: String = "S3-H"
## How far over the heavy cannon the Omega passes, how far short of it it starts, m, and how fast it flies.
const OVER_M: float = 2600.0
const SHORT_M: float = 1200.0
const PASS_MPS: float = 40.0
## The low pass: this far over the cannon and this far to its side, m.
const LOW_M: float = 900.0
const ABEAM_M: float = 3000.0
## How far from the station the player waits: near enough that every ship by it is in play, or far past the tier's edge.
const PLAYER_NEAR_M: float = 3000.0
const PLAYER_FAR_M: float = 30000.0
const GRID_UP_S: float = 15.0
const HOLD_S: float = 15.0
const FIGHT_S: float = 45.0
const THREAD_TICKS: int = 900

var main: Main
var station: Station
var _engine: Array = []
# Every hit landed by the station's guns: `[the body struck, the damage]`.
var _hits: Array = []


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	_hits.clear()


func after_each() -> void:
	_pace(1.0)
	if main != null:
		main.queue_free()
		await wait_physics_frames(2)
	main = null
	station = null


func _pace(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(int(_engine[0]) * times)
	Engine.time_scale = float(_engine[1]) * times
	Engine.max_physics_steps_per_frame = maxi(int(_engine[2]), roundi(times))


# The free-flight game with nobody but the player, who waits `away_m` abeam of the heavy cannon; false without the station.
func _start(away_m: float) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child(main)
	await wait_physics_frames(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	main.combatant.damageable.invulnerable = true
	var found: Array[Node] = get_tree().root.find_children("*", "Station", true, false)
	station = found[0] as Station if not found.is_empty() else null
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return false
	main.ship.reset_to(Transform3D(Basis.IDENTITY, _over_heavy(0.0, away_m, 0.0)))
	main.services.hits.hit_resolved.connect(func(info: HitInfo) -> void:
		if info.shooter_id == station.get_instance_id():
			_hits.append([info.target_id, info.damage]))
	await wait_physics_frames(3)
	return true


# The World point `up_m` over the heavy cannon, `side_m` to the station's right of it and `aft_m` behind it.
func _over_heavy(up_m: float, side_m: float, aft_m: float) -> Vector3:
	var at: Vector3 = station.hardpoints.mount(HEAVY)["position"]
	return station.to_world(at + Vector3(side_m, up_m, aft_m), StationHardpoints.FRAME)


# An Omega of `faction` passing `up_m` over the heavy cannon toward the station's stern, its own weapons silent.
func _omega(display_name: String, faction: StringName, up_m: float = OVER_M, side_m: float = 0.0) -> CapitalShip:
	var way: Vector3 = station.global_basis.z.normalized()
	var velocity: Vector3 = main.world.rest_velocity() + way * PASS_MPS
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", faction, display_name, velocity)
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	main.world.spawn(cap, main.world.to_universe(_over_heavy(up_m, side_m, -SHORT_M)), Basis.looking_at(way, station.global_basis.y))
	cap.damageable.invulnerable = true
	cap.set_course(way, velocity, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


func _fly(seconds: float, done: Callable = Callable()) -> void:
	_pace(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_pace(1.0)


# The grid out of its bays, as the alert brings it.
func _grid_up() -> void:
	await _fly(GRID_UP_S, func() -> bool: return station.grid.deployed_count() == station.grid.bound_count())
	assert_eq(station.grid.deployed_count(), station.grid.bound_count(), "the hostile raised the alert and the grid stands out of its bays")


# `cap`'s side fires on the station: a bolt of its own, low over the bow deck, which lands on the hull.
func _fires_on_station(cap: CapitalShip) -> void:
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	main.projectiles.add_child(bolt)
	var weapon := WeaponSpec.new()
	weapon.damage = 6.0
	weapon.lifetime_s = 3.0
	bolt.configure(weapon)
	bolt.shooter_id = cap.get_instance_id()
	bolt.faction = cap.faction
	bolt.launch(_over_heavy(60.0, 0.0, 200.0), main.world.rest_velocity() - station.global_basis.y * 300.0, SimClock.now())
	await _fly(1.0)


func _shots(kind: StationGrid.Kind) -> int:
	var column: int = {StationGrid.Kind.LIGHT: 0, StationGrid.Kind.HEAVY: 1, StationGrid.Kind.RAPID: 6}[kind]
	return station.grid.readouts()[column]


func _gun_shots() -> int:
	return _shots(StationGrid.Kind.LIGHT) + _shots(StationGrid.Kind.HEAVY) + _shots(StationGrid.Kind.RAPID)


# The heavy cannon's hits on `cap`: its hull or its drum.
func _heavy_hits(cap: CapitalShip) -> int:
	var bodies: Array = [cap.get_instance_id()] + cap.rotors.map(func(r: CapitalRotor) -> int: return r.get_instance_id())
	var damage: float = station.grid.mount(HEAVY).weapon.damage
	return _hits.filter(func(h: Array) -> bool: return bodies.has(h[0]) and h[1] == damage).size()


func _is_far(cap: CapitalShip) -> bool:
	return bool(SimCore.for_tree(get_tree()).core.tier_has(cap.get_instance_id()))


# A hostile Omega past the station with the player `away_m` off: held until its side fires, then the heavy cannon's.
func _passes_a_hostile(away_m: float, far: bool) -> void:
	if not await _start(away_m):
		return
	var omega: CapitalShip = _omega("Raider Omega", Factions.RAIDERS)
	await _grid_up()
	assert_eq(_is_far(omega), far, "a far row" if far else "in play")
	await _fly(HOLD_S)
	assert_eq(_gun_shots(), 0, "the station never fires first")
	assert_eq(station.grid.free_sides().size(), 0, "and holds against every side")
	await _fires_on_station(omega)
	assert_true(station.grid.free_sides().has(String(Factions.RAIDERS)), "its hit on the station frees the grid")
	await _fly(FIGHT_S)
	var shots: int = _shots(StationGrid.Kind.HEAVY)
	var hits: int = _heavy_hits(omega)
	gut.p("%s: heavy %d shots, %d hits; twins %d, rapid %d; blocked %d; %.0f m off" % ["far" if far else "near", shots, hits,
			_shots(StationGrid.Kind.LIGHT), _shots(StationGrid.Kind.RAPID), station.grid.readouts()[4],
			TierDirector.flying_position(omega).distance_to(station.grid.mount(HEAVY).global_position)])
	assert_eq(_is_far(omega), far, "still a far row" if far else "still in play")
	assert_gte(shots, 9, "the heavy cannon fires its bursts at it")
	assert_gte(hits, ceili(shots * 0.6), "and hits its hull")
	var info: String = DebugConsole.registry.execute("grid info")[0].text()
	assert_string_contains(info, "Raider Omega", "grid info names the target")


func test_the_heavy_cannon_fires_at_a_hostile_omega_near_the_player() -> void:
	await _passes_a_hostile(PLAYER_NEAR_M, false)


func test_the_heavy_cannon_fires_at_a_hostile_omega_out_in_the_tier() -> void:
	await _passes_a_hostile(PLAYER_FAR_M, true)


func test_an_allied_and_a_neutral_omega_are_never_shot_at() -> void:
	if not await _start(PLAYER_NEAR_M):
		return
	# Both nearer the cannon than the hostile one, and the grid told to fire at everyone it may.
	var ally: CapitalShip = _omega("EAS Agamemnon", Factions.EARTH_ALLIANCE, 1500.0, 1300.0)
	var neutral: CapitalShip = _omega("Neutral Omega", Factions.NEUTRAL, 1500.0, -1300.0)
	var hostile: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 3600.0)
	await _grid_up()
	for side: StringName in [Factions.RAIDERS, Factions.NEUTRAL, Factions.EARTH_ALLIANCE]:
		station.grid.set_free(side, true)
	var seen: Dictionary = {}
	await _fly(FIGHT_S, func() -> bool:
		for m: TurretMount in station.grid.mounts:
			for slot: int in m.slots():
				seen[int(SimCore.for_tree(get_tree()).core.turret_state(slot)["target"])] = true
		return false)
	assert_true(seen.has(hostile.get_instance_id()), "the hostile one is a target")
	for cap: CapitalShip in [ally, neutral]:
		assert_false(seen.has(cap.get_instance_id()), "%s is never a target" % cap.targetable.display_name)
		assert_eq(_heavy_hits(cap), 0, "%s takes no hit of the cannon" % cap.targetable.display_name)
	assert_gt(_shots(StationGrid.Kind.HEAVY), 0, "the cannon fires past them")


func test_the_twins_and_rapid_guns_help_while_no_fighter_is_near() -> void:
	if not await _start(PLAYER_NEAR_M):
		return
	var omega: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 1500.0)
	await _grid_up()
	station.grid.set_free(Factions.RAIDERS, true)
	await _fly(20.0)
	var twins: int = _shots(StationGrid.Kind.LIGHT)
	var rapid: int = _shots(StationGrid.Kind.RAPID)
	gut.p("an Omega %.0f m off the cannon, no fighter near: twins %d shots, rapid guns %d, %d hits by all" % [
			omega.global_position.distance_to(station.grid.mount(HEAVY).global_position), twins, rapid, _hits.size()])
	assert_gt(twins, 0, "the twin turrets fire at it")
	assert_gt(rapid, 0, "and the rapid guns")


# Low and abeam, where the Omega's own interceptors would stop most of the pulses: held, they show the guns' aim alone.
func test_the_guns_hit_a_low_omega_abeam_whose_interceptors_are_held() -> void:
	if not await _start(PLAYER_NEAR_M):
		return
	var omega: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, LOW_M, ABEAM_M)
	CapitalGuns.of(main.world).hold_interceptors(omega, true)
	await _grid_up()
	station.grid.set_free(Factions.RAIDERS, true)
	await _fly(FIGHT_S)
	var shots: int = _shots(StationGrid.Kind.HEAVY)
	var hits: int = _heavy_hits(omega)
	gut.p("a low Omega abeam: heavy %d shots, %d hits; twins %d, rapid %d; %d hits by all" % [shots, hits,
			_shots(StationGrid.Kind.LIGHT), _shots(StationGrid.Kind.RAPID), _hits.size()])
	assert_gte(shots, 6, "the heavy cannon comes down to it")
	assert_gte(hits, ceili(shots * 0.6), "and hits its hull")


# An Omega over the heavy cannon with the grid free against it, `threads` threads on the `step` sim step: the turrets' digest
# every tick and the cannon's shots; empty without the station.
func _threads_run(threads: int, step: StringName) -> Dictionary:
	await get_tree().process_frame
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, step, threads)
	station = Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		station = null
		await scene.free_scene(get_tree())
		return {}
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	var way: Vector3 = station.global_basis.z.normalized()
	var omega: CapitalShip = CapitalShip.create(&"ea_omega", Factions.RAIDERS, "Raider Omega", way * PASS_MPS)
	scene.world.spawn(omega, scene.world.to_universe(_over_heavy(1800.0, 0.0, -400.0)), Basis.looking_at(way))
	omega.damageable.invulnerable = true
	scene.attach()
	omega.set_course(way, way * PASS_MPS, true)
	TurretMount.rebind_all()
	await scene.grid_up(station, false)
	station.grid.set_free(Factions.RAIDERS, true)
	var digests := PackedInt64Array()
	for t: int in THREAD_TICKS:
		await get_tree().physics_frame
		digests.append(int(scene.sim.core.turret_digest()))
	var out: Dictionary = {"digests": digests, "heavy": _shots(StationGrid.Kind.HEAVY)}
	station = null
	await scene.free_scene(get_tree())
	return out


func test_the_guns_aim_and_fire_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _threads_run(1, &"threaded")
	if one.is_empty():
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_gt(int(one["heavy"]), 0, "the heavy cannon fired")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _threads_run(other[0], other[1])
		assert_eq(SeededBattle.first_difference(one["digests"], again["digests"]), -1, "every turret alike each tick (%s)" % str(other))
