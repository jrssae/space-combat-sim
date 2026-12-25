extends TierHandoverCase
## A far capital's missile dies with the flight it was fired at: a pooled ship that leaves play and is flown again by
## somebody else, far away, is not hit by the rounds still on their way to it. The same far hits with one thread and six.

const TYPE: StringName = &"saturn_3_freighter"
const FAR_M: float = 20000.0
## The second flight starts here from the first one's place: out of every gun's reach.
const AWAY_M: float = 60000.0
## Longer than a round flies to a target 3 km off.
const WATCH_TICKS: int = 15 * 60


func test_a_far_round_is_lost_when_its_target_goes_back_to_the_pool() -> void:
	var one: Dictionary = await _flown_again(1)
	await _rebuild()
	var six: Dictionary = await _flown_again(6)
	assert_eq(one["log"], six["log"], "the same far hits on the same ticks")
	assert_eq(one["counts"], six["counts"], "and the same counts")


# A far Hyperion fires at a far freighter until a round is on its way; the freighter's body is then released and flown again.
func _flown_again(threads: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	SimClock.reset()
	assert_eq(pool.prepare(TYPE, 1), 1)
	var target: Combatant = _freighter("FIRST", Vector3(0.0, 0.0, -FAR_M))
	var shooter: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "SHOOTER", world.rest_velocity())
	world.spawn(shooter, world.to_universe(Vector3(0.0, 0.0, -FAR_M - 3000.0)), Basis.IDENTITY)
	shooter.damageable.invulnerable = true
	var guns: CapitalGuns = CapitalGuns.of(world)
	var ticks: int = 0
	while guns.far_readouts()[7] == 0 and ticks < 60 * 60:
		await get_tree().physics_frame
		ticks += 1
	assert_gt(guns.far_readouts()[7], 0, "a round is on its way with %d threads" % threads)
	guns.hold(shooter, true)
	var body: Ship = target.ship
	pool.release(target)
	target = _freighter("SECOND", Vector3(0.0, 0.0, -FAR_M - AWAY_M))
	assert_same(target.ship, body, "the same body flies again")
	guns._native().set_far_log(true)
	var log: Array[String] = []
	var on_second: int = 0
	for i: int in WATCH_TICKS:
		await get_tree().physics_frame
		var hits: Array = guns._native().far_log()
		for id: int in hits[1] as PackedInt64Array:
			on_second += int(id == body.get_instance_id() or id == target.damageable.get_instance_id())
		if not (hits[1] as PackedInt64Array).is_empty():
			log.append("%d %s %s" % [i, hits[3], hits[4]])
		guns._native().set_far_log(true)
	assert_eq(on_second, 0, "no round fired at the first flight lands on the second, with %d threads" % threads)
	assert_eq(target.damageable.hull.hp, target.damageable.hull.max_hp, "it is unhurt")
	return {"log": log, "counts": guns.far_readouts()}


func _freighter(display_name: String, at: Vector3) -> Combatant:
	var c: Combatant = pool.acquire(display_name, world.to_universe(at), Basis.IDENTITY, world.rest_velocity(), IdleBrain.new(), TYPE)
	c.damageable.invulnerable = display_name == "FIRST"
	return c
