extends GutTest
## A capital's turning guns with threads (architecture §17.13): two hostile Novas across the seeded battle from each
## other (`SeededBattle`), every gun and interceptor pair free, turn, fire and land the same byte for byte with one thread and
## six, and their bodies stand the same: once with one Nova higher, whose bolts come in over the roof or the keel the interceptor pairs
## stand on, and once with the two level, where the pairs have to dip below level to meet them. Reports the guns' cost there.

const TICKS: int = 900
const TYPE: StringName = &"ea_nova"
const GAP_M: float = 1200.0
## How much higher the second Nova flies, m: enough for each to fire at the other from beyond its roof or keel.
const RISE_M: float = 450.0

var _threads_backup: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # its capitals are alone here: their hangars stay empty


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


func test_two_novas_turn_fire_and_land_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle_guns(1)
	var six: Dictionary = await _battle_guns(6)
	var hits: Array = one["hits"]
	assert_gt(hits.size(), 20, "the guns land (%d hits)" % hits.size())
	assert_gt(int(one["pulses"]), 0, "the interceptor pairs fire")
	assert_gt(float(one["turned"]), 1.0, "and pairs turn: %.2f rad at most from rest" % float(one["turned"]))
	gut.p("capital gun hits: %d (on fighters %d), shots %d, missiles %d" % [hits.size(),
			hits.filter(func(e: Array) -> bool: return int(e[0]) >= 0).size(), int(one["shots"]), int(one["missiles"])])
	assert_eq(one["digests"], six["digests"], "every mount's aim, target, gate and shots alike each tick")
	assert_eq(hits.size(), (six["hits"] as Array).size(), "the same count of hits")
	var first: int = -1
	for i: int in mini(hits.size(), (six["hits"] as Array).size()):
		if hits[i] != six["hits"][i]:
			first = i
			break
	assert_eq(first, -1, "the same hits, damage and points byte for byte (first difference at %d)" % first)
	gut.p("one higher: pulses %d, met %d" % [int(one["pulses"]), int(one["met"])])


func test_two_level_novas_meet_each_others_bolts_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle_guns(1, 0.0)
	var six: Dictionary = await _battle_guns(6, 0.0)
	gut.p("level: pulses %d, met %d" % [int(one["pulses"]), int(one["met"])])
	assert_gt(int(one["pulses"]), 0, "the interceptor pairs fire")
	assert_gt(int(one["met"]), 0, "and meet bolts")
	assert_eq([one["pulses"], one["met"]], [six["pulses"], six["met"]], "the same pulses and meetings")
	assert_eq(one["digests"], six["digests"], "every mount's aim, target, gate and shots alike each tick")
	assert_eq(one["hits"], six["hits"], "the same hits, damage and points byte for byte")


# The seeded battle with `threads` threads and an Earth Alliance and a raider Nova either side of its first fight, one `rise_m` higher:
# every hit a Nova lands as [the hull's place in the battle (-1, -2 the Novas), the tick, cause, damage, point], a hash of the
# guns' digest and every pair's body each tick, and the shots and pulses fired, and the pulses that met a shot.
func _battle_guns(threads: int, rise_m: float = RISE_M) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var ships: Array[Combatant] = fight["ships"]
	var index_of: Dictionary = fight["index_of"]
	var world: WorldFrame = fight["world"]
	var centre: Vector3 = ships[0].ship.global_position
	var a: CapitalShip = _nova(world, Factions.EARTH_ALLIANCE, "Nova A", centre + Vector3(GAP_M, 0.0, 0.0))
	var b: CapitalShip = _nova(world, Factions.RAIDERS, "Nova B", centre + Vector3(-GAP_M, rise_m, 0.0))
	var nova_ids: Array[int] = [a.get_instance_id(), b.get_instance_id()]
	var log: Array = []
	var tick: Array[int] = [0]
	var note: Callable = func(place: int, info: HitInfo) -> void:
		if nova_ids.has(info.shooter_id):
			log.append([place, tick[0], info.cause, info.damage, info.point])
	for c: Combatant in ships:
		c.damageable.hit_taken.connect(func(info: HitInfo) -> void: note.call(int(index_of.get(info.target_id, -3)), info))
	for pair: Array in [[a, -1], [b, -2]]:
		var cap: CapitalShip = pair[0]
		cap.damageable.invulnerable = true
		CapitalBeams.of(world).hold(cap, true)
		cap.damageable.hit_taken.connect(func(info: HitInfo) -> void: note.call(int(pair[1]), info))
	var guns: CapitalGuns = CapitalGuns.of(world)
	guns.reset_stats()
	var digests: Array[int] = []
	var turned: float = 0.0
	var cost: Array[float] = []
	var kernel: Array[float] = []
	for t: int in TICKS:
		tick[0] = t
		await get_tree().physics_frame
		var stand: Array = [guns.digest()]
		for cap: CapitalShip in [a, b]:
			for pair: CapitalGunPair in cap.gun_pairs:
				stand.append(pair.global_transform)
				turned = maxf(turned, absf(pair.aimed.x - pair.rest))
		digests.append(stand.hash())
		cost.append(guns.step_us)
		kernel.append(guns.kernel_us)
	if threads == 1:
		cost.sort()
		kernel.sort()
		gut.p("capital guns among %d rows, 36 mounts of which 20 turn, median (max) us: step %.1f (%.1f), its kernel %.1f (%.1f)" % [
				int((fight["sim"] as SimCore).core.row_count()), cost[cost.size() / 2], cost.back(), kernel[kernel.size() / 2],
				kernel.back()])
	var out: Dictionary = {"hits": log, "digests": digests, "shots": guns.shots, "missiles": guns.missiles_launched, "pulses": guns.pulses,
			"met": guns.intercept_readouts()[1], "turned": turned}
	await SeededBattle.finish(fight)
	return out


func _nova(world: WorldFrame, faction: StringName, label: String, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(TYPE, faction, label, Vector3.ZERO)
	assert_not_null(cap, "the Nova is generated (scripts/gen_assets.sh)")
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, Vector3.ZERO)
	return cap
