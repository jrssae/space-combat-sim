extends GutTest
## A side turned on the player with threads: across the seeded battle an Earth Alliance Nova goes over to the player's own side, the
## Earth Alliance turns on it, and the other Nova opens fire on it. Guns, hits and hulls are the same byte for byte with one thread and six.

const TYPE: StringName = &"ea_nova"
const SIDE: StringName = PlayerStanding.SIDE
const TICKS: int = 900
const TURNS_AT: int = 60
const JOINS_AT: int = 640
## Shots in flight when the two become allies have landed after this many ticks more.
const LANDED: int = 120
## Bolts that may still meet the ally later: misses at a fighter, which a gun holds only for a friend close behind it (`PAST_M`).
const STRAYS: int = 2
const GAP_M: float = 1200.0

var _threads_backup: Variant = null


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)
	CapitalHangar.stocked_on_spawn = true
	Factions.reset()


func test_a_turned_side_fights_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle(1)
	var six: Dictionary = await _battle(6)
	assert_eq(int(one["before"]), 0, "no shot between the two before it turns")
	assert_gt((one["hits"] as Array).size(), 0, "then the hits land (%d)" % (one["hits"] as Array).size())
	assert_eq(one["digests"], six["digests"], "every mount alike each tick")
	assert_eq(one["hits"], six["hits"], "the same hits, damage and points byte for byte")


func test_an_ally_holds_its_fire_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle(1, true)
	var six: Dictionary = await _battle(6, true)
	assert_gt(int(one["before"]), 0, "they fight until he joins them")
	var late: int = (one["hits"] as Array).filter(func(hit: Array) -> bool: return hit[1] > JOINS_AT + LANDED).size()
	assert_lte(late, STRAYS, "then nobody aims at the other (%d hits, a stray bolt or so)" % late)
	assert_eq(one["digests"], six["digests"], "every mount alike each tick")
	assert_eq(one["hits"], six["hits"], "the same hits, damage and points byte for byte")


# With `allies`, Nova B flies for the raiders until A's side becomes their ally.
func _battle(threads: int, allies: bool = false) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var centre: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position
	var a: CapitalShip = _nova(world, "Nova A", centre + Vector3(GAP_M, 0.0, 0.0))
	var b: CapitalShip = _nova(world, "Nova B", centre + Vector3(-GAP_M, 450.0, 0.0), Factions.RAIDERS if allies else Factions.EARTH_ALLIANCE)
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
		if t == (JOINS_AT if allies else TURNS_AT):
			before = hits.size()
			Factions.table().stand_apart(SIDE, Factions.EARTH_ALLIANCE)
			if allies:
				Factions.table().befriend(Factions.RAIDERS)
			else:
				Factions.table().turn_on(Factions.EARTH_ALLIANCE)
			PlayerSide.give_capital(a, SIDE)
		await get_tree().physics_frame
		digests.append(guns.digest())
	await SeededBattle.finish(fight)
	Factions.reset()
	return {"hits": hits, "digests": digests, "before": before}


func _nova(world: WorldFrame, label: String, at: Vector3, faction: StringName = Factions.EARTH_ALLIANCE) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(TYPE, faction, label, Vector3.ZERO)
	assert_not_null(cap, "the Nova is generated (scripts/gen_assets.sh)")
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, Vector3.ZERO)
	return cap
