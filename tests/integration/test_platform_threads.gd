extends GutTest
## Platforms on their posts with threads (architecture §17.13): four Centauri platforms among the seeded battle's fighters (`SeededBattle`),
## a Vorchan coming at them and one of them knocked off its place, stand, turn, aim, and fire the same byte for byte with one thread and six; so do
## two Aegises, whose torpedo pods turn.

const TICKS: int = 600
const PLATFORM: StringName = &"centauri_blockade_platform"
const AEGIS: StringName = &"ea_aegis"

var _threads_backup: Variant = null


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


func test_platforms_fight_the_same_with_one_thread_and_six() -> void:
	await _fight_twice(PLATFORM, 4, 20)


func test_platforms_with_turning_pods_fight_the_same_with_one_thread_and_six() -> void:
	await _fight_twice(AEGIS, 2, 5)


# Fights with `count` of `type`, which fire more than `least` shots.
func _fight_twice(type: StringName, count: int, least: int) -> void:
	var one: Dictionary = await _battle(1, type, count)
	var six: Dictionary = await _battle(6, type, count)
	assert_gt(int(one["shots"]), least, "they fire")
	assert_gt(float(one["turned"]), 0.1, "the hulls turn")
	assert_gt(float(one["off"]), 1.0, "one was pushed off its place")
	assert_eq(one["shots"], six["shots"])
	var first: int = -1
	for i: int in TICKS:
		if first < 0 and one["stands"][i] != six["stands"][i]:
			first = i
	assert_eq(first, -1, "every platform and gun alike each tick (first difference at %d)" % first)


func _battle(threads: int, type: StringName, count: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var centre: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position
	var platforms: Array[CapitalShip] = PlatformMesh.spawn(world, {"type": type, "faction": Factions.EARTH_ALLIANCE, "count": count}, world.to_universe(centre))
	assert_eq(platforms.size(), count, "%s is generated (scripts/gen_assets.sh)" % type)
	for platform: CapitalShip in platforms:
		platform.tier_exempt = true
	var comer: CapitalShip = CapitalShip.create(&"centauri_vorchan", Factions.RAIDERS, "COMER", world.rest_velocity())
	world.spawn(comer, world.to_universe(centre + Vector3(1500.0, 300.0, 1800.0)))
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
		stands.append(stand.hash())
		if is_instance_valid(platforms[0]):
			turned = maxf(turned, platforms[0].global_basis.get_rotation_quaternion().angle_to(platforms[0].post.lies.get_rotation_quaternion()))
			off = maxf(off, platforms[0].post.off_m())
	var out: Dictionary = {"stands": stands, "shots": guns.shots, "turned": turned, "off": off}
	await SeededBattle.finish(fight)
	return out
