extends GateQueueCase
## The line at a gate is the same with 1 and 6 threads: who is told what, where everybody is, and who goes through when.

const TICKS: int = 7200
const EVERY: int = 30

var _backup: Variant = null


func before_each() -> void:
	super()
	_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _backup)


func test_the_line_moves_the_same_with_one_thread_and_with_six() -> void:
	var one: PackedStringArray = await _trace(1)
	var six: PackedStringArray = await _trace(6)
	assert_eq(one.size(), six.size())
	for i: int in mini(one.size(), six.size()):
		if one[i] != six[i]:
			assert_eq(six[i], one[i], "sample %d" % i)
			return
	assert_has(crossed, "first")


# What everybody is told and where it is, twice a second, with the player's White Star behind a freighter and ahead of a Nova.
func _trace(threads: int) -> PackedStringArray:
	before_each_trace()
	Settings.set_value(&"perf_threads", threads)
	await _start(&"isa_whitestar", Vector3(300.0, 0.0, -1800.0))
	_freighter("first", Vector3(-900.0, 200.0, -3400.0))
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	_capital("nova", &"ea_nova", Vector3(-1800.0, 300.0, -4500.0), 20.0)
	_freighter("second", Vector3(100.0, 0.0, -5200.0))
	var out: PackedStringArray = []
	var tick: Array[int] = [0]
	await _fly(TICKS / 60.0, func() -> bool:
		if tick[0] % EVERY == 0:
			var line: PackedStringArray = [" ".join(crossed)]
			for label: String in bodies:
				var body: Node3D = bodies[label]
				line.append("%s %s %s" % [label, gate.traffic.instruction_of(body), gate.local_of(body.global_position).snappedf(0.1)])
			out.append(" | ".join(line))
		tick[0] += 1
		return tick[0] > TICKS)
	main.queue_free()
	await _ticks(3)
	return out


# The case's own state afresh for the second run of one test.
func before_each_trace() -> void:
	bodies = {}
	crossed = []
