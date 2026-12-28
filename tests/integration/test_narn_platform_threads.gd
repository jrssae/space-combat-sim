extends GutTest
## Platforms on their posts with threads (architecture §17.13): two Narn platforms among the seeded battle's fighters
## (`SeededBattle`), a Vorchan coming at them and one of them knocked off its place: their gun houses, crescents, lasers, and rounds go the same
## byte for byte with one thread and six.

const TICKS: int = 600
const PLATFORM: StringName = &"narn_defense_platform"

var _threads_backup: Variant = null


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


func test_platforms_fight_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle(1)
	var six: Dictionary = await _battle(6)
	assert_gt(int(one["launched"]), 4, "their missiles and rockets leave")
	assert_gt(float(one["turned"]), 0.1, "the gun houses turn")
	assert_gt(float(one["off"]), 1.0, "one was pushed off its place")
	assert_eq(one["launched"], six["launched"])
	var first: int = -1
	for i: int in TICKS:
		if first < 0 and one["stands"][i] != six["stands"][i]:
			first = i
	assert_eq(first, -1, "every platform and gun alike each tick (first difference at %d)" % first)


func _battle(threads: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var middle: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position
	var platforms: Array[CapitalShip] = PlatformMesh.spawn(world, {"type": PLATFORM, "faction": Factions.EARTH_ALLIANCE, "count": 2}, world.to_universe(middle))
	assert_eq(platforms.size(), 2, "%s is generated (scripts/gen_assets.sh)" % PLATFORM)
	for platform: CapitalShip in platforms:
		platform.tier_exempt = true
	var comer: CapitalShip = CapitalShip.create(&"centauri_vorchan", Factions.RAIDERS, "COMER", world.rest_velocity())
	world.spawn(comer, world.to_universe(middle + Vector3(1500.0, 300.0, 1800.0)))
	comer.damageable.invulnerable = true
	platforms[0].linear_velocity += Vector3(3.0, 1.0, 0.0)
	var guns: CapitalGuns = CapitalGuns.of(world)
	guns.reset_stats()
	var stands: Array[int] = []
	var turned: float = 0.0
	var off: float = 0.0
	for t: int in TICKS:
		await get_tree().physics_frame
		var stand: Array = [guns.digest()]
		for platform: CapitalShip in platforms:
			stand.append(platform.global_transform if is_instance_valid(platform) else null)
			if is_instance_valid(platform):
				stand.append(guns.fold_lines(platform))
				for pair: CapitalGunPair in platform.gun_pairs:
					stand.append([pair.global_transform, pair.angle])
				for beam: int in CapitalBeams.of(world).beams_of(platform):
					stand.append(CapitalBeams.of(world).state(beam)["phase"])
		stands.append(stand.hash())
		if is_instance_valid(platforms[0]):
			turned = maxf(turned, absf(guns.fold_lines(platforms[0])[4]))
			off = maxf(off, platforms[0].post.off_m())
	var out: Dictionary = {"stands": stands, "launched": guns.missiles_launched, "turned": turned, "off": off}
	await SeededBattle.finish(fight)
	return out
