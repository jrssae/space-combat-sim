extends GutTest
## A pilot that attacks keeps the target under fire: after a pass it turns in at once, and around a slow or big one it circles in gun
## range with its nose on it. Four Starfuries on a freighter that shoots back, and two wingmen told ATTACK MY TARGET on a carrier:
## how long a ship goes between two bursts while it is not evading, how much of the time it fires, and that it rams nobody.
## The same fight on any number of threads.

const SPEED_UP: float = 8.0
const FIGHT_S: float = 75.0
## Silence this long ends a burst.
const BURST_GAP_S: float = 1.0
const MEDIAN_S: float = 6.0
const LONGEST_S: float = 12.0
const STARFURY_AI: Dictionary = {"type": "ai", "profile": "ally_starfury"}

var _rate_backup: int = 60
var _steps_backup: int = 8


func before_each() -> void:
	_rate_backup = Engine.physics_ticks_per_second
	_steps_backup = Engine.max_physics_steps_per_frame
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	_speed(1.0)
	ContactScan.invalidate()


func _speed(scale: float) -> void:
	Engine.time_scale = scale
	Engine.physics_ticks_per_second = roundi(_rate_backup * scale)
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(scale))


## What one attacker does tick by tick: its silences between bursts (the time it evades left out), from its first shot on.
class Gunnery extends RefCounted:
	var ship: Combatant
	var shots: int = 0
	var rams: int = 0
	var silences: Array[float] = []
	var _quiet_s: float = -1.0

	func _init(p_ship: Combatant) -> void:
		ship = p_ship
		ship.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void:
			if _quiet_s > BURST_GAP_S:
				silences.append(_quiet_s)
			_quiet_s = 0.0
			shots += 1)
		ship.damageable.hit_taken.connect(func(info: HitInfo) -> void:
			if info.cause == HitInfo.CAUSE_RAM:
				rams += 1)

	func tick(delta: float) -> void:
		var pilot := ship.driver.brain as AiPilot
		if _quiet_s >= 0.0 and (pilot.current == null or pilot.current.id != &"evade"):
			_quiet_s += delta

	## The last silence counts as well, though no shot ended it.
	func all() -> Array[float]:
		return silences + ([_quiet_s] as Array[float]) if _quiet_s > BURST_GAP_S else silences


# Flies the fight for `FIGHT_S` and checks each attacker's gunnery, and that none of them strikes anything; the silences
# between bursts.
func _fight(attackers: Array[Combatant], least_shots: int) -> int:
	var gunners: Array[Gunnery] = []
	for c: Combatant in attackers:
		gunners.append(Gunnery.new(c))
	var nearest: float = INF
	_speed(SPEED_UP)
	for i: int in roundi(FIGHT_S * _rate_backup):
		await get_tree().physics_frame
		for g: Gunnery in gunners:
			g.tick(1.0 / _rate_backup)
		for a: int in attackers.size():
			for b: int in a:
				nearest = minf(nearest, attackers[a].ship.global_position.distance_to(attackers[b].ship.global_position))
	_speed(1.0)
	var silences: Array[float] = []
	for g: Gunnery in gunners:
		silences.append_array(g.all())
		assert_gt(g.shots, least_shots, "%s keeps firing" % g.ship.display_name)
		assert_eq(g.rams, 0, "%s strikes nobody" % g.ship.display_name)
	silences.sort()
	gut.p("silences of %d ships in %.0f s: %s; shots %s; nearest to each other %.0f m" % [attackers.size(), FIGHT_S,
			silences.map(func(s: float) -> String: return "%.1f" % s), gunners.map(func(g: Gunnery) -> int: return g.shots), nearest])
	if not silences.is_empty():
		assert_lte(silences[silences.size() / 2], MEDIAN_S, "half the silences are short")
		assert_lte(silences[-1], LONGEST_S, "none is long")
	return silences.size()


func _freighter_scene(threads: int, step: StringName) -> TurretScene:
	await get_tree().process_frame
	var scene: TurretScene = TurretScene.build(self, step, threads)
	var target: Combatant = scene.ship(&"saturn_4_transport", Factions.RAIDERS, "TARGET", Vector3.ZERO, {"type": "ai", "profile": "civilian"}, 7)
	target.damageable.invulnerable = true
	for i: int in 4:
		var at := Vector3(-225.0 + 150.0 * i, 40.0 * i, 2500.0)
		scene.ship(&"starfury_aurora", Factions.EARTH_ALLIANCE, "ALPHA %d" % (i + 2), at, STARFURY_AI, 100 + i)
	scene.attach()
	await get_tree().physics_frame
	return scene


func test_four_starfuries_keep_a_freighter_under_fire() -> void:
	var scene: TurretScene = await _freighter_scene(1, &"threaded")
	await _fight(scene.ships.slice(1), 80)
	await scene.free_scene(get_tree())


# Where the attackers are every half second of thirty.
func _paths(threads: int, step: StringName) -> Array[Vector3]:
	var scene: TurretScene = await _freighter_scene(threads, step)
	var out: Array[Vector3] = []
	_speed(SPEED_UP)
	for i: int in 30 * _rate_backup:
		await get_tree().physics_frame
		if i % 30 == 0:
			for c: Combatant in scene.ships:
				out.append(c.ship.global_position)
	_speed(1.0)
	await scene.free_scene(get_tree())
	return out


func test_the_attack_is_flown_the_same_on_any_number_of_threads() -> void:
	var one: Array[Vector3] = await _paths(1, &"threaded")
	assert_true(one == await _paths(6, &"threaded"), "six threads as one")
	assert_true(one == await _paths(6, &"delayed"), "threaded as delayed")


# The player with two wingmen ahead of it, `wing_m` before the target; `target` builds what they attack and returns its mark, `away_m`
# straight ahead. Returns the wingmen.
func _order_attack(target: Callable, away_m: float, wing_m: float = 2500.0) -> Array[Combatant]:
	SimClock.reset()
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = "res://tests/fixtures/scenarios/capital_duel.json"
	main.scenario_seed = 1
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	main.combatant.damageable.invulnerable = true
	main.ships.prepare(ShipPool.ALLY_TYPE, 2)
	var nose: Basis = main.ship.global_basis
	var enemy: Targetable = target.call(main, main.world.to_universe(main.ship.global_position - nose.z * away_m), nose)
	var wing: Wing = main.wings.player_wing()
	var wingmen: Array[Combatant] = []
	for slot: int in [1, 2]:
		var at: UniversePos = main.world.to_universe(main.ship.global_position + nose.x * 150.0 * slot - nose.z * (away_m - wing_m))
		var c: Combatant = main.ships.acquire(wing.callsign(slot), at, nose, main.world.rest_velocity(),
				BrainFactory.from_behaviour(STARFURY_AI, at, 40 + slot)["brain"] as PilotBrain, ShipPool.ALLY_TYPE)
		main.wings.add_member(wing, c, slot)
		c.ship.tier_exempt = true
		c.damageable.invulnerable = true
		wingmen.append(c)
	await get_tree().physics_frame
	assert_true(main.ship.targeting.select_id(enemy.get_instance_id()))
	assert_true(main.wings.give_order(AiContext.Order.ATTACK_MY_TARGET)["ok"])
	return wingmen


# A hostile capital of `type` with an empty hangar that nothing hurts, for `_order_attack`; it goes into `built`.
func _capital(type: StringName, faction: StringName, built: Array[CapitalShip]) -> Callable:
	return func(main: Main, at: UniversePos, nose: Basis) -> Targetable:
		var stocked: bool = CapitalHangar.stocked_on_spawn
		CapitalHangar.stocked_on_spawn = false
		var capital: CapitalShip = CapitalShip.create(type, faction, "CARRIER", main.world.rest_velocity())
		CapitalHangar.stocked_on_spawn = stocked
		main.world.spawn(capital, at, nose)
		capital.damageable.invulnerable = true
		built.append(capital)
		return capital.targetable


# The Drakh carrier is 7 km long and more than a pilot's sensors away: the wing flies in all the same, and shoots at what is near it
# rather than wait for a gun at her other end.
func test_wingmen_sent_at_a_far_and_very_big_carrier_fly_in_and_fire() -> void:
	var built: Array[CapitalShip] = []
	var wingmen: Array[Combatant] = await _order_attack(_capital(&"drakh_carrier", &"drakh", built), 9000.0, 9000.0)
	var shots: Array[int] = [0, 0]
	for i: int in 2:
		wingmen[i].cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[i] += 1)
	_speed(SPEED_UP)
	for i: int in 110 * _rate_backup:
		await get_tree().physics_frame
	_speed(1.0)
	assert_gt(shots.min(), 20, "each of them fires: %s" % [shots])


# Her bow sweeps the space beside her faster than a fighter flies: the wing keeps out of its way, and none of it ends up in her hull.
func test_wingmen_around_a_very_big_carrier_that_turns_stay_out_of_her_hull() -> void:
	var built: Array[CapitalShip] = []
	var wingmen: Array[Combatant] = await _order_attack(_capital(&"drakh_carrier", &"drakh", built), 5500.0, 5500.0)
	var core: Object = SimCore.for_tree(get_tree()).core
	var shots: Array[int] = [0, 0]
	var rams: Array[int] = [0, 0]
	var inside: Array[int] = [0, 0]
	for i: int in 2:
		wingmen[i].cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[i] += 1)
		wingmen[i].damageable.hit_taken.connect(func(info: HitInfo) -> void: rams[i] += 1 if info.cause == HitInfo.CAUSE_RAM else 0)
	_speed(SPEED_UP)
	for tick: int in 90 * _rate_backup:
		await get_tree().physics_frame
		for i: int in 2:
			inside[i] += 1 if core.surface_distance(built[0].get_instance_id(), wingmen[i].ship.global_position) <= 0.0 else 0
	_speed(1.0)
	assert_eq(rams, [0, 0] as Array[int], "none strikes her")
	assert_eq(inside, [0, 0] as Array[int], "none is in her hull for a tick")
	assert_gt(shots.min(), 20, "each of them fires: %s" % [shots])


func test_wingmen_told_to_attack_my_target_stay_on_a_carrier() -> void:
	var built: Array[CapitalShip] = []
	var wingmen: Array[Combatant] = await _order_attack(_capital(&"raider_strike_carrier", Factions.RAIDERS, built), 4000.0)
	assert_gt(await _fight(wingmen, 50), 10, "near a warship they dart between short bursts")
	for c: Combatant in wingmen:
		assert_lt(c.ship.global_position.distance_to(built[0].global_position), 2000.0, "%s is still around it" % c.display_name)


func test_wingmen_told_to_attack_my_target_stay_on_a_fighter() -> void:
	var built: Array[Combatant] = []
	var wingmen: Array[Combatant] = await _order_attack(func(main: Main, at: UniversePos, nose: Basis) -> Targetable:
		main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
		var raider: Combatant = main.ships.acquire("RAIDER", at, nose, main.world.rest_velocity(),
				BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, at, 7)["brain"] as PilotBrain)
		raider.ship.tier_exempt = true
		raider.damageable.invulnerable = true
		built.append(raider)
		return raider.targetable, 4000.0)
	await _fight(wingmen, 80)
	for c: Combatant in wingmen:
		assert_lt(c.ship.global_position.distance_to(built[0].ship.global_position), 2500.0, "%s is still on it" % c.display_name)
