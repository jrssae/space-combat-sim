extends GutTest
## A side turned on the player with threads: across the seeded battle an Earth Alliance Nova goes over to the player's own side, the
## Earth Alliance turns on it, and the other Nova opens fire on it. Guns, hits and hulls are the same byte for byte with one thread and six.

const TYPE: StringName = &"ea_nova"
const SIDE: StringName = PlayerStanding.SIDE
const TICKS: int = 900
const TURNS_AT: int = 60
const GAP_M: float = 1200.0

var _threads_backup: Variant = null


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)
	CapitalHangar.stocked_on_spawn = true
	Factions.table().stand_together()


func test_a_turned_side_fights_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle(1)
	var six: Dictionary = await _battle(6)
	assert_eq(int(one["before"]), 0, "no shot between the two before it turns")
	assert_gt((one["hits"] as Array).size(), 0, "then the hits land (%d)" % (one["hits"] as Array).size())
	assert_eq(one["digests"], six["digests"], "every mount alike each tick")
	assert_eq(one["hits"], six["hits"], "the same hits, damage and points byte for byte")


func _battle(threads: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var centre: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position
	var a: CapitalShip = _nova(world, "Nova A", centre + Vector3(GAP_M, 0.0, 0.0))
	var b: CapitalShip = _nova(world, "Nova B", centre + Vector3(-GAP_M, 450.0, 0.0))
	var hits: Array = []
	var tick: Array[int] = [0]
	for pair: Array in [[a, b], [b, a]]:
		var cap: CapitalShip = pair[0]
		var foe: int = (pair[1] as CapitalShip).get_instance_id()
		cap.damageable.invulnerable = true
		cap.damageable.hit_taken.connect(func(info: HitInfo) -> void:
			if info.shooter_id == foe:
				hits.append([cap == a, tick[0], info.cause, info.damage, info.point]))
	var guns: CapitalGuns = CapitalGuns.of(world)
	var digests: Array[int] = []
	var before: int = 0
	for t: int in TICKS:
		tick[0] = t
		if t == TURNS_AT:
			before = hits.size()
			Factions.table().stand_apart(SIDE, Factions.EARTH_ALLIANCE)
			Factions.table().turn_on(Factions.EARTH_ALLIANCE)
			PlayerSide.give_capital(a, SIDE)
		await get_tree().physics_frame
		digests.append(guns.digest())
	await SeededBattle.finish(fight)
	Factions.table().stand_together()
	return {"hits": hits, "digests": digests, "before": before}


func _nova(world: WorldFrame, label: String, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, label, Vector3.ZERO)
	assert_not_null(cap, "the Nova is generated (scripts/gen_assets.sh)")
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, Vector3.ZERO)
	return cap
