extends GutTest
## A Drakh carrier beside the seeded battle (`SeededBattle`) sends a wing of raiders at what its brain counts, loses one and calls the
## others home: the same brains, the same launches and landings and the same places, byte for byte, with one thread and with six.

const TICKS: int = 7200
const SHIPS: int = 40
const KILL_AT: int = 420
## After the one destroyed at `KILL_AT` can serve again (`RackHulls.SPENT_S`).
const RECALL_AT: int = 2460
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


func test_the_raiders_fly_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _battle(1)
	var six: Dictionary = await _battle(6)
	assert_eq(int(one["sent"]), 5, "one wing, and nobody for the lost one while the others fly")
	assert_gt(int(one["home"]), 0, "and some came home")
	assert_eq([one["sent"], one["home"]], [six["sent"], six["home"]])
	assert_eq(_first_difference(one["brains"], six["brains"]), -1, "every captain alike each tick")
	assert_eq(_first_difference(one["places"], six["places"]), -1, "every place alike each tick")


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
	var cap: CapitalShip = CapitalShip.create(&"drakh_carrier", Factions.EARTH_ALLIANCE, "Host", Vector3.ZERO)
	assert_not_null(cap, "generated (scripts/gen_assets.sh)")
	world.spawn(cap, world.to_universe(ships[0].ship.global_position + Vector3(0.0, 0.0, AWAY_M)), Basis.IDENTITY)
	cap.damageable.invulnerable = true
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.relief_s = 2.0
	var brains: Array[int] = []
	var places: Array[int] = []
	for t: int in TICKS:
		await get_tree().physics_frame
		if t == KILL_AT and racks.out_count() > 0:
			var gone: CapitalShip = racks.craft_out()[0]
			gone.damageable.kill()
			gone.leave_play()  # as the `DestructionDirector` does, which this battle has not
		elif t == RECALL_AT:
			racks.auto = false
			racks.recall()
		brains.append(int(sim.core.capital_digest()))
		var text: String = "%s %s" % [cap.global_position, RackConsole.describe(racks)]
		for hull: CapitalShip in racks.craft_out():
			text += "%s %s" % [hull.global_transform, hull.damageable.hull.hp]
		for c: Combatant in ships:
			if is_instance_valid(c.ship):
				text += str(c.ship.global_position)
		places.append(text.hash())
	var out: Dictionary = {"brains": brains, "places": places, "sent": racks.sent, "home": racks.recoveries}
	gut.p("%d threads: %s" % [threads, RackConsole.describe(racks)])
	await SeededBattle.finish(fight)
	return out
