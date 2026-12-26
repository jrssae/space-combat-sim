extends GutTest
## Hostile vessels attack Babylon 5, in the free-flight game: an Omega and a raider wing with no orders choose the station
## by themselves, near the player and as far rows of the low-attention tier, and once the defense grid has hit them shoot at a gun
## that fires at them. Ships come first: a raider keeps to a freighter, an Omega to a warship that fights it. An ally's and a
## neutral's guns stay silent, and the station never fires first.

const SPEED_UP: float = 8.0
const HEAVY: String = "S3-H"
const RAIDER_AI: Dictionary = {"type": "ai", "profile": "raider"}
## How far from the station the player waits: near enough that every ship by it is in play, or far past the tier's edge.
const PLAYER_NEAR_M: float = 3000.0
const PLAYER_FAR_M: float = 30000.0
## A raider goes for a player it can see before the station: for its attack the player waits out of its sight, yet near enough.
const PLAYER_UNSEEN_M: float = 7000.0
## How far over the heavy cannon the attackers start, m.
const OMEGA_UP_M: float = 3500.0
const RAIDERS_UP_M: float = 2200.0
const THREAD_TICKS: int = 1500

var main: Main
var station: Station
var _engine: Array = []


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]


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
	await wait_physics_frames(3)
	return true


# The World point `up_m` over the heavy cannon, `side_m` to the station's right of it and `aft_m` behind it.
func _over_heavy(up_m: float, side_m: float, aft_m: float) -> Vector3:
	var at: Vector3 = station.hardpoints.mount(HEAVY)["position"]
	return station.to_world(at + Vector3(side_m, up_m, aft_m), StationHardpoints.FRAME)


# An Omega of `faction` at rest over the heavy cannon with its own captain, that cannot be killed.
func _omega(display_name: String, faction: StringName, up_m: float = OMEGA_UP_M, side_m: float = 0.0) -> CapitalShip:
	var way: Vector3 = station.global_basis.z.normalized()
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", faction, display_name, main.world.rest_velocity())
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	main.world.spawn(cap, main.world.to_universe(_over_heavy(up_m, side_m, 0.0)), Basis.looking_at(way, station.global_basis.y))
	cap.damageable.invulnerable = true
	return cap


# `count` raiders with no orders over the heavy cannon, nose down.
func _raiders(count: int) -> Array[Combatant]:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, count)
	var out: Array[Combatant] = []
	for k: int in count:
		var at: Vector3 = _over_heavy(RAIDERS_UP_M, 60.0 * (float(k) - 0.5 * float(count - 1)), 0.0)
		var made: Dictionary = BrainFactory.from_behaviour(RAIDER_AI, main.world.to_universe(at), 90 + k)
		var c: Combatant = main.ships.acquire("RAIDER %d" % (k + 1), main.world.to_universe(at),
				Basis.looking_at(-station.global_basis.y, station.global_basis.z), main.world.rest_velocity(), made["brain"] as PilotBrain,
				ShipPool.DEFAULT_TYPE)
		c.damageable.invulnerable = true
		out.append(c)
	return out


# Flies until `done` says so, `seconds` at most; how long it took, or -1.
func _until(seconds: float, done: Callable) -> float:
	_pace(SPEED_UP)
	var t0: float = SimClock.now()
	var took: float = -1.0
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if bool(done.call()):
			took = SimClock.now() - t0
			break
	_pace(1.0)
	return took


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


func _gun_shots() -> int:
	var counts: Array = Array(station.grid.readouts())
	return int(counts[0]) + int(counts[1]) + int(counts[6])


func _hurt() -> bool:
	return station.damage.hull_hp < station.damage.hull_max


# What the ship `cap` orders its guns at, and where on it: `[body, aim or null]`.
func _order(cap: CapitalShip) -> Array:
	var raw: Array = _core().capital_brain_state(cap.get_instance_id())
	return [int(raw[8]), raw[2]]


# The grid's guns that hold `body` as their target now, by index.
func _guns_on(body: int) -> Array[int]:
	var out: Array[int] = []
	for k: int in station.grid.mounts.size():
		for slot: int in station.grid.mounts[k].slots():
			if slot >= 0 and int(_core().turret_state(slot)["target"]) == body:
				out.append(k)
				break
	return out


# The mount whose place in the station's frame lies nearest `at`, and how far off it is, m.
func _mount_at(at: Vector3) -> Array:
	var best: Array = ["", INF]
	for k: int in station.grid.health.count():
		var d: float = station.grid.health.positions[k].distance_to(at)
		if d < float(best[1]):
			best = [station.grid.health.names[k], d]
	return best


# The most a mount has lost, by name and points.
func _worn() -> Array:
	var best: Array = ["", 0.0]
	for k: int in station.grid.health.count():
		var lost: float = station.grid.health.max_health[k] - station.grid.health.health[k]
		if lost > float(best[1]):
			best = [station.grid.health.names[k], lost]
	return best


func _omega_attacks(away_m: float, far: bool) -> void:
	if not await _start(away_m):
		return
	var omega: CapitalShip = _omega("Raider Omega", Factions.RAIDERS)
	await wait_physics_frames(3)
	var id: int = omega.get_instance_id()
	var before: Array[int] = [0]
	var hurt_s: float = await _until(90.0, func() -> bool:
		if not _hurt():
			before[0] = _gun_shots()
		return _hurt())
	assert_eq(bool(_core().tier_has(id)), far, "a far row" if far else "in play")
	assert_eq(_order(omega)[0], station.get_instance_id(), "its captain takes the station by itself")
	assert_gt(hurt_s, 0.0, "and its guns hit it")
	assert_eq(before[0], 0, "the station did not fire first")
	var hit_s: float = await _until(60.0, func() -> bool: return _core().attacker_pairs().has(id) and _told_of(omega))
	assert_gt(hit_s, -1.0, "the grid answers and hits it")
	var aimed: Array = ["", INF]
	var aim_s: float = await _until(20.0, func() -> bool:
		var order: Array = _order(omega)
		if order[1] == null:
			return false
		aimed.assign(_mount_at(order[1]))
		return float(aimed[1]) < 5.0 and _guns_on(id).has(station.grid.health.index_of(aimed[0])))
	assert_gt(aim_s, -1.0, "then it aims at a gun that fires at it (%s)" % str(aimed))
	var worn_s: float = await _until(60.0, func() -> bool: return float(_worn()[1]) > 0.0)
	assert_gt(worn_s, -1.0, "and hits one")
	await _until(60.0, func() -> bool: return false)
	gut.p("%s Omega: first hit after %.1f s, the grid's after %.1f s more, aims at %s after %.1f s, a mount worn after %.1f s; 60 s on %s, out %s, hull %.0f of %.0f, %.0f m off" % [
			"far" if far else "near", hurt_s, hit_s, str(aimed), aim_s, worn_s, str(_worn()), str(_out()), station.damage.hull_hp,
			station.damage.hull_max, _core().surface_distance(station.get_instance_id(), TierDirector.flying_position(omega))])


# Whether the station is among those `cap` remembers being hit by.
func _told_of(cap: CapitalShip) -> bool:
	var pairs: PackedInt64Array = _core().attacker_pairs()
	for k: int in range(0, pairs.size(), 2):
		if pairs[k] == cap.get_instance_id() and pairs[k + 1] == station.get_instance_id():
			return true
	return false


func _out() -> Array:
	var names: Array = []
	for k: int in station.grid.health.count():
		if station.grid.health.is_out(k):
			names.append(station.grid.health.names[k])
	return names


func test_a_hostile_omega_attacks_the_station_and_then_a_gun_that_hit_it() -> void:
	await _omega_attacks(PLAYER_NEAR_M, false)


func test_a_far_omega_attacks_the_station_and_then_a_gun_that_hit_it() -> void:
	await _omega_attacks(PLAYER_FAR_M, true)


func _raiders_attack(away_m: float, far: bool) -> void:
	if not await _start(away_m):
		return
	var wing: Array[Combatant] = _raiders(4)
	await wait_physics_frames(3)
	# The grid opens up at the first bolt that comes at the hull, before it lands.
	var before: Array[int] = [-1]
	var first_shot := func(_muzzle: int, _at: Vector3) -> void:
		if before[0] < 0:
			before[0] = _gun_shots()
	for c: Combatant in wing:
		for cannon: Node in c.ship.find_children("*", "PulseCannon", true, false):
			(cannon as PulseCannon).shot_fired.connect(first_shot)
	var hurt_s: float = await _until(60.0, func() -> bool:
		if before[0] < 0 and int(_core().tier_shots()) > 0:
			before[0] = _gun_shots()
		return _hurt())
	assert_eq(bool(_core().tier_has(wing[0].ship.get_instance_id())), far, "far rows" if far else "in play")
	assert_gt(hurt_s, 0.0, "a wing with no orders takes the station by itself and hits it")
	assert_eq(before[0], 0, "the station did not fire first")
	var worn_s: float = await _until(60.0, func() -> bool: return float(_worn()[1]) > 0.0)
	assert_gt(worn_s, -1.0, "and wears down a gun")
	var alive: int = wing.filter(func(c: Combatant) -> bool: return not c.damageable.hull.destroyed).size()
	gut.p("%s raiders: first hit after %.1f s, a mount worn after %.1f s more (%s), hull %.0f of %.0f, %d of 4 left" % [
			"far" if far else "near", hurt_s, worn_s, str(_worn()), station.damage.hull_hp, station.damage.hull_max, alive])


func test_a_raider_wing_with_no_orders_attacks_the_station() -> void:
	await _raiders_attack(PLAYER_UNSEEN_M, false)


func test_a_far_raider_wing_with_no_orders_attacks_the_station() -> void:
	await _raiders_attack(PLAYER_FAR_M, true)


func test_a_raider_the_grid_has_hit_goes_for_a_gun_that_fires_at_it() -> void:
	if not await _start(PLAYER_NEAR_M):
		return
	var raider: Combatant = _raiders(1)[0]
	var id: int = raider.ship.get_instance_id()
	await _until(20.0, func() -> bool: return station.grid.deployed_count() == station.grid.bound_count())
	station.grid.set_free(Factions.RAIDERS, true)
	var slots: Array = []
	var took_s: float = await _until(60.0, func() -> bool:
		var at: int = int((raider.driver.brain as AiPilot).describe().get("aim_mount", -1))
		slots = _guns_on(id)
		if at < 0 or not _was_hit(id):
			return false
		return slots.any(func(k: int) -> bool: return station.grid.mounts[k].slots().has(at)))
	assert_gt(took_s, -1.0, "it aims at a gun that fires at it (guns on it %s)" % str(slots))
	gut.p("a raider hit by the grid turned on a gun that fires at it after %.1f s" % took_s)


func _was_hit(id: int) -> bool:
	var pairs: PackedInt64Array = _core().attacker_pairs()
	for k: int in range(0, pairs.size(), 2):
		if pairs[k] == id and pairs[k + 1] == station.get_instance_id():
			return true
	return false


func test_an_ally_and_a_neutral_never_fire_at_the_station() -> void:
	if not await _start(PLAYER_NEAR_M):
		return
	var ally: CapitalShip = _omega("EAS Agamemnon", Factions.EARTH_ALLIANCE, OMEGA_UP_M, 1300.0)
	var neutral: CapitalShip = _omega("Neutral Omega", Factions.NEUTRAL, OMEGA_UP_M, -1300.0)
	await _until(45.0, func() -> bool: return false)
	for cap: CapitalShip in [ally, neutral]:
		assert_ne(_order(cap)[0], station.get_instance_id(), "%s leaves the station alone" % cap.targetable.display_name)
	assert_false(_hurt(), "and nothing hit it")


func test_an_omega_keeps_to_a_warship_that_fights_it() -> void:
	if not await _start(PLAYER_NEAR_M):
		return
	var hostile: CapitalShip = _omega("Raider Omega", Factions.RAIDERS)
	var ally: CapitalShip = _omega("EAS Agamemnon", Factions.EARTH_ALLIANCE, OMEGA_UP_M, 6000.0)
	await _until(10.0, func() -> bool: return false)
	assert_eq(_order(hostile)[0], ally.get_instance_id(), "the warship comes first, the station as near")


func test_a_raider_keeps_to_a_freighter_beside_the_station() -> void:
	await get_tree().process_frame
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, &"threaded", 6)
	station = _bare_station(scene)
	if station == null:
		await scene.free_scene(get_tree())
		return
	var over: Vector3 = _over_heavy(1500.0, 0.0, 0.0)
	var freighter: Combatant = scene.ship(&"saturn_4_transport", Factions.EARTH_ALLIANCE, "FREIGHTER", over + Vector3(900.0, 300.0, 0.0), {}, 1, true)
	freighter.damageable.invulnerable = true
	var raider: Combatant = scene.ship(&"raider_fighter", Factions.RAIDERS, "RAIDER", over, RAIDER_AI, 40)
	scene.attach()
	_pace(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 30.0:
		await get_tree().physics_frame
	_pace(1.0)
	assert_gt(scene.hits_on(freighter, raider), 0, "it fires at the freighter")
	assert_false(_hurt(), "and never at the station beside it")
	station = null
	await scene.free_scene(get_tree())


# A station of its own at the origin of `scene`, or null (a pending test) without the asset.
func _bare_station(scene: TurretScene) -> Station:
	var made := Station.new()
	made.name = "Station"
	if not made.build():
		made.free()
		pending("the babylon5_station_ref asset is not generated")
		return null
	scene.world.spawn(made, scene.world.to_universe(Vector3.ZERO))
	return made


# An Omega and three raiders at the station with its grid up, `threads` threads on the `step` sim step: every tick's digests, and
# whether both hit the station; empty without the station.
func _threads_run(threads: int, step: StringName) -> Dictionary:
	await get_tree().process_frame
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, step, threads)
	station = _bare_station(scene)
	if station == null:
		await scene.free_scene(get_tree())
		return {}
	var omega: CapitalShip = CapitalShip.create(&"ea_omega", Factions.RAIDERS, "Raider Omega", Vector3.ZERO)
	scene.world.spawn(omega, scene.world.to_universe(_over_heavy(3000.0, 600.0, 0.0)), Basis.looking_at(station.global_basis.z))
	omega.damageable.invulnerable = true
	var raiders: Array[int] = []
	for k: int in 3:
		var c: Combatant = scene.ship(&"raider_fighter", Factions.RAIDERS, "RAIDER %d" % (k + 1), _over_heavy(1100.0, 80.0 * k, 0.0), RAIDER_AI, 60 + k,
				false, Basis.looking_at(Vector3.DOWN, Vector3.FORWARD))
		c.damageable.invulnerable = true
		raiders.append(c.ship.get_instance_id())
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station, false)
	var out: Dictionary = {"rows": PackedInt64Array(), "commands": PackedInt64Array(), "turrets": PackedInt64Array(), "capitals": PackedInt64Array()}
	for t: int in THREAD_TICKS:
		await get_tree().physics_frame
		(out["rows"] as PackedInt64Array).append(int(scene.sim.core.rows_digest()))
		(out["commands"] as PackedInt64Array).append(int(scene.sim.core.commands_digest()))
		(out["turrets"] as PackedInt64Array).append(int(scene.sim.core.turret_digest()))
		(out["capitals"] as PackedInt64Array).append(int(scene.sim.core.capital_digest()))
	var on_station: Array = scene.hits.filter(func(h: Array) -> bool:
		return h[0] == station.get_instance_id() or h[0] == station.drum_body.get_instance_id())
	out["omega"] = on_station.any(func(h: Array) -> bool: return h[1] == omega.get_instance_id())
	out["raiders"] = on_station.any(func(h: Array) -> bool: return raiders.has(h[1]))
	out["hull"] = station.damage.hull_hp
	station = null
	await scene.free_scene(get_tree())
	return out


func test_the_attack_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _threads_run(1, &"threaded")
	if one.is_empty():
		return
	assert_true(one["omega"], "the Omega's guns hit the station")
	assert_true(one["raiders"], "and the raiders'")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _threads_run(other[0], other[1])
		for key: String in ["rows", "commands", "turrets", "capitals"]:
			assert_eq(SeededBattle.first_difference(one[key], again[key]), -1, "%s alike each tick (%s)" % [key, str(other)])
		assert_eq(again["hull"], one["hull"], "and the station as hurt")
