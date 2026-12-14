extends GutTest
## The lane run in the brains' job (M10-T115, architecture §17.13): a ship with a traffic order (`ScsBrains.set_lane_orders`)
## flies it there instead of thinking, one tick behind like every think. The seeded battle with half its fighters told to run
## a gate's lane and the rest to hold gives the same rows byte for byte with one thread and six, and on the threaded step
## and the delayed one.

const TICKS: int = 240
const SETTINGS: Array[StringName] = [&"perf_threads", &"sim_step", &"perf_step_threads"]
## The packed order (`native/src/lane_run.rs`, `ORDER_FLOATS`).
const FLOATS: int = 29

var _saved: Dictionary = {}


func before_each() -> void:
	for key: StringName in SETTINGS:
		_saved[key] = Settings.get_value(key)
	Factions.reset()
	ContactScan.invalidate()


func after_each() -> void:
	for key: StringName in SETTINGS:
		Settings.set_value(key, _saved[key])
	var host: Object = NativeBrains.host(get_tree())
	if host != null:
		host.set_lane_orders(PackedFloat64Array(), PackedInt64Array())


# A run down a lane into a gate's mouth at `gate` (universe origin and World basis), or a hold at `at` (universe).
static func _order(run: bool, gate_at: UniversePos, gate_basis: Basis, at: UniversePos, facing: Vector3) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(FLOATS)
	out.fill(0.0)
	out[0] = 1.0 if run else 0.0
	out[1] = gate_at.x
	out[2] = gate_at.y
	out[3] = gate_at.z
	var cols: Array[Vector3] = [gate_basis.x, gate_basis.y, gate_basis.z]
	for k: int in 3:
		out[4 + 3 * k] = cols[k].x
		out[5 + 3 * k] = cols[k].y
		out[6 + 3 * k] = cols[k].z
	out[16] = 1198.0  # the mouth's semi-axes, m
	out[17] = 753.9
	out[18] = 120.0  # the lane, x and y
	out[19] = -40.0
	out[20] = 250.0  # the run-in's speed
	out[21] = -1.0  # the vortex shut
	out[22] = 1.0  # held short
	out[23] = at.x
	out[24] = at.y
	out[25] = at.z
	out[26] = facing.x
	out[27] = facing.y
	out[28] = facing.z
	return out


# The battle flown `TICKS` ticks with `threads` threads on step `step`, its fighters under lane orders: the rows' digest
# every tick.
func _battle(threads: int, step: StringName) -> PackedInt64Array:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"perf_step_threads", 0)
	Settings.set_value(&"sim_step", step)
	var fight: Dictionary = await SeededBattle.start(self, {SeededBattle.OPT_PLAYER: true})
	var sim: SimCore = fight["sim"]
	var world: WorldFrame = fight["world"]
	var ships: Array[Combatant] = fight["ships"]
	var gate_at: UniversePos = world.to_universe(Vector3(0.0, 0.0, 4000.0))
	var gate_basis := Basis.from_euler(Vector3(0.0, 0.4, 0.0))
	var floats := PackedFloat64Array()
	var ids := PackedInt64Array()
	for i: int in ships.size():
		var hold_at: UniversePos = world.to_universe(Vector3(1300.0 * float(i % 3 - 1), 200.0, 2500.0))
		floats.append_array(_order(i % 2 == 0, gate_at, gate_basis, hold_at, gate_basis.z))
		ids.append(ships[i].ship.get_instance_id())
	var host: Object = NativeBrains.host(get_tree())
	host.set_lane_orders(floats, ids)
	assert_eq(int(host.lane_order_count()), ships.size(), "every fighter has an order")
	var digests := PackedInt64Array()
	for tick: int in TICKS:
		await get_tree().physics_frame
		digests.append(int(sim.core.rows_digest()))
	host.set_lane_orders(PackedFloat64Array(), PackedInt64Array())
	await SeededBattle.finish(fight)
	return digests


func test_lane_orders_fly_the_same_with_one_thread_and_six() -> void:
	var one: PackedInt64Array = await _battle(1, &"threaded")
	var six: PackedInt64Array = await _battle(6, &"threaded")
	assert_eq(one.size(), TICKS)
	var first: int = SeededBattle.first_difference(one, six)
	assert_eq(first, -1, "the same rows every tick with one thread and six (first difference at tick %d)" % first)


func test_lane_orders_fly_the_same_threaded_and_delayed() -> void:
	var threaded: PackedInt64Array = await _battle(6, &"threaded")
	var delayed: PackedInt64Array = await _battle(6, &"delayed")
	var first: int = SeededBattle.first_difference(threaded, delayed)
	assert_eq(first, -1, "the same rows every tick threaded and delayed (first difference at tick %d)" % first)


func test_the_orders_move_the_ships() -> void:
	var free_flight: PackedInt64Array = await _battle_without_orders()
	var ordered: PackedInt64Array = await _battle(6, &"threaded")
	assert_ne(SeededBattle.first_difference(free_flight, ordered), -1, "the orders change how the fighters fly")


func _battle_without_orders() -> PackedInt64Array:
	Settings.set_value(&"perf_threads", 6)
	Settings.set_value(&"perf_step_threads", 0)
	Settings.set_value(&"sim_step", &"threaded")
	var fight: Dictionary = await SeededBattle.start(self, {SeededBattle.OPT_PLAYER: true})
	var sim: SimCore = fight["sim"]
	var digests := PackedInt64Array()
	for tick: int in TICKS:
		await get_tree().physics_frame
		digests.append(int(sim.core.rows_digest()))
	await SeededBattle.finish(fight)
	return digests
