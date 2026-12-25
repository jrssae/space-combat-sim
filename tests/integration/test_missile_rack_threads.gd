extends GutTest
## The missiles that brains launch: eight Thunderbolts in the seeded battle (`SeededBattle`) launch some of theirs by each ship's own
## seeded draws, the same rounds from the same ships from the same places on the same ticks with one thread and with six, and keep most
## of them.

## 40 s: each ship weighs a launch every two seconds and takes one chance in three to ten.
const TICKS: int = 2400
const TYPE: StringName = &"ea_thunderbolt"
const PER_SIDE: int = 4
const ROUNDS: int = 6
## Between the two sides at the start, m: inside the missiles' reach as they close.
const APART_M: float = 3600.0

var _threads_backup: Variant = null


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


func test_brains_launch_the_same_few_with_one_thread_and_six() -> void:
	if MeshAssets.for_asset(String(TYPE)) == null:
		pending("%s is not generated (scripts/gen_assets.sh)" % TYPE)
		return
	var one: Dictionary = await _battle(1)
	var six: Dictionary = await _battle(6)
	var log: Array = one["launched"]
	var most: int = 0
	var ships: Dictionary = {}
	for e: Array in log:
		ships[e[1]] = int(ships.get(e[1], 0)) + 1
		most = maxi(most, int(ships[e[1]]))
	gut.p("%d missiles from %d of %d ships in %d s, at most %d from one" % [log.size(), ships.size(), 2 * PER_SIDE, TICKS / 60, most])
	assert_gt(log.size(), 0, "some are launched")
	assert_lt(log.size(), PER_SIDE * ROUNDS, "and most are kept")
	assert_eq(log, six["launched"], "the same ship, tick and place for each")
	assert_eq(one["digests"], six["digests"], "every rack and round alike each tick")


# The battle with `threads` threads and two sides of Thunderbolts nose to nose above it: each launch as [tick, ship, left, place], and the
# gun rows' digest each tick.
func _battle(threads: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var index_of: Dictionary = fight["index_of"]
	var middle: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position + Vector3(0.0, 3000.0, 0.0)
	var bolts: Array[Combatant] = []
	for k: int in 2 * PER_SIDE:
		var side: float = 1.0 if k < PER_SIDE else -1.0
		var c: Combatant = ShipAssembly.build(ShipCatalog.spec_for(TYPE), world, fight["bolts"], {
			ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE if k < PER_SIDE else Factions.RAIDERS,
			ShipAssembly.OPT_DISPLAY_NAME: "BOLT %d" % k, ShipAssembly.OPT_FORCE_ASSIST: true, ShipAssembly.OPT_AI: true})
		var at: Vector3 = middle + Vector3(80.0 * float(k % PER_SIDE), 0.0, side * 0.5 * APART_M)
		world.spawn(c.ship, world.to_universe(at), Basis.IDENTITY if side > 0.0 else Basis(Vector3.UP, PI))
		c.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, world.to_universe(middle), 100 + k)["brain"] as PilotBrain
		index_of[c.ship.get_instance_id()] = 1000 + k
		index_of[c.targetable.get_instance_id()] = 1000 + k
		bolts.append(c)
	var guns: CapitalGuns = CapitalGuns.of(world)
	assert_eq(guns.racks.count(), 2 * PER_SIDE, "each has its rack")
	var tick: Array[int] = [0]
	var log: Array = []
	for c: Combatant in bolts:
		c.missiles.launched.connect(func(at: Vector3, left: int) -> void:
			log.append([tick[0], int(index_of[c.ship.get_instance_id()]), left, at]))
	var digests: Array[int] = []
	for t: int in TICKS:
		tick[0] = t
		await get_tree().physics_frame
		digests.append(guns.digest())
	await SeededBattle.finish(fight)
	return {"launched": log, "digests": digests}
