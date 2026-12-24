extends GutTest
## The locks on stealthy ships are the same tick by tick with one worker thread and six, and with the AI step threaded and
## delayed, in the seeded battle (`SeededBattle`) with a fifth of its fighters stealthy, at lock distances short enough for the sides
## to gain the locks one by one as they close. Reports what the step costs there.

const TICKS: int = 300
const EVERY: int = 5
## A warship's and a fighter's lock distance on a big ship, then on a small one, m.
const SHORT_M: Array[float] = [900.0, 800.0, 900.0, 700.0]
const SETTINGS: Array[StringName] = [&"perf_threads", &"sim_step"]

var _saved: Dictionary = {}


func before_each() -> void:
	for key: StringName in SETTINGS:
		_saved[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in SETTINGS:
		Settings.set_value(key, _saved[key])


func test_a_seeded_battle_gives_the_same_locks_with_one_thread_and_six_threaded_and_delayed() -> void:
	var first: Dictionary = await _battle(1, "threaded")
	assert_gt((first["locks"] as Dictionary).size(), 10, "ships are locked one after another (%d different states)" % (first["locks"] as Dictionary).size())
	for run: Array in [[6, "threaded"], [6, "delayed"], [1, "delayed"]]:
		var other: Dictionary = await _battle(run[0], run[1])
		assert_eq(SeededBattle.first_difference(first["digests"], other["digests"]), -1,
				"%d threads, %s: the same locks, rows and shots every tick" % run)


# The battle with every `EVERY`th fighter stealthy: per tick a digest of its rows and of the shared locks, ships by their place.
func _battle(threads: int, mode: String) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", mode)
	var fight: Dictionary = await SeededBattle.start(self)
	var ships: Array[Combatant] = fight["ships"]
	var index_of: Dictionary = fight["index_of"]
	var core: Object = (fight["sim"] as SimCore).core
	core.set_stealth_rules(PackedFloat64Array(SHORT_M), 300.0, 0.9)
	for k: int in range(0, ships.size(), EVERY):
		ships[k].targetable.set_stealth(Stealth.Level.SHARED if k % (2 * EVERY) == 0 else Stealth.Level.SMALL)
	var digests := PackedInt64Array()
	var seen: Dictionary = {}
	var cost: Array[int] = []
	for t: int in TICKS:
		await get_tree().physics_frame
		var locks: Array = []
		var flat: PackedInt64Array = core.shared_locks()
		for i: int in range(0, flat.size(), 3):
			locks.append([index_of.get(flat[i], -1), flat[i + 1], index_of.get(flat[i + 2], -1)])
		locks.sort()  # the core lists them by body id, which differs from run to run
		var spotted: Array = []
		for k: int in range(0, ships.size(), EVERY):
			spotted.append(core.spotted(ships[k].ship.get_instance_id()))
		seen[str([locks, spotted])] = true
		digests.append(hash([core.rows_digest(), locks, spotted]))
		cost.append(Stealth.step_us)
	cost.sort()
	gut.p("%d threads, %s: %d rows, the locks' step %d us median, %d us worst" % [threads, mode, int(core.row_count()), cost[cost.size() / 2], cost.back()])
	await SeededBattle.finish(fight)
	return {"digests": digests, "locks": seen}
