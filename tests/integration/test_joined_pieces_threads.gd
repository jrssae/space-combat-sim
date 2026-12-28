extends GutTest
## The exiles' warship beside the seeded battle (`SeededBattle`) comes apart, its lower ships fight what their brains count, take hits and
## join it again: the same captains, the same partings and joinings, the same hulls and the same places, byte for byte, with one thread
## and with six.

## The fight ends this many ticks after they have joined, or here.
const AFTER: int = 120
const TICKS: int = 9000
const SHIPS: int = 30
const PART_AT: int = 60
const HIT_AT: int = 420
const RECALL_AT: int = 700
const AWAY_M: float = 6500.0
const SPEED_UP: int = 4

var _threads_backup: Variant = null
var _pace: Array = []


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	_pace = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(int(_pace[2]), SPEED_UP)


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)
	Engine.physics_ticks_per_second = _pace[0]
	Engine.time_scale = _pace[1]
	Engine.max_physics_steps_per_frame = _pace[2]


func test_the_three_fly_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle(1)
	var six: Dictionary = await _battle(6)
	assert_eq([one["sent"], one["home"]], [2, 2], "both left and both came back")
	assert_eq([one["sent"], one["home"]], [six["sent"], six["home"]])
	assert_eq(_first_difference(one["brains"], six["brains"]), -1, "every captain alike each tick")
	assert_eq(_first_difference(one["places"], six["places"]), -1, "every hull and place alike each tick")


func _first_difference(a: Array, b: Array) -> int:
	for i: int in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return i
	return -1 if a.size() == b.size() else mini(a.size(), b.size())


func _battle(threads: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self, {SeededBattle.OPT_SHIPS: SHIPS})
	var ships: Array[Combatant] = fight["ships"]
	var world: WorldFrame = fight["world"]
	var sim: SimCore = fight["sim"]
	var cap: CapitalShip = CapitalShip.create(&"varn_exile", Factions.EARTH_ALLIANCE, "Exile", Vector3.ZERO)
	assert_not_null(cap, "generated (scripts/gen_assets.sh)")
	world.spawn(cap, world.to_universe(ships[0].ship.global_position + Vector3(0.0, 0.0, AWAY_M)), Basis.IDENTITY)
	var joined := WarshipRacks.of(cap) as JoinedPieces
	joined.auto = false
	var brains: Array[int] = []
	var places: Array[int] = []
	var left: int = AFTER
	for t: int in TICKS:
		left -= 1 if t > RECALL_AT and joined.is_whole() else 0
		if left < 0:
			break
		await get_tree().physics_frame
		if t == PART_AT:
			joined.launch()
		elif t == HIT_AT:
			for hull: CapitalShip in joined.craft_out():
				hull.damageable.hull.apply(hull.damage.hit(hull.damage.section_name(0), Vector3.ZERO, 0.1 * hull.damageable.hull.max_hp))
		elif t == RECALL_AT:
			joined.recall()
		brains.append(int(sim.core.capital_digest()))
		var text: String = "%s %s %s" % [cap.global_transform, cap.damageable.hull.hp, joined.describe()]
		for hull: CapitalShip in joined.craft_out():
			text += "%s %s" % [hull.global_transform, hull.damageable.hull.hp]
		for c: Combatant in ships:
			if is_instance_valid(c.ship):
				text += str(c.ship.global_position)
		places.append(text.hash())
	var out: Dictionary = {"brains": brains, "places": places, "sent": joined.sent, "home": joined.recoveries}
	gut.p("%d threads: %s, hull %.3f" % [threads, joined.describe(), joined.strength()])
	await SeededBattle.finish(fight)
	return out
