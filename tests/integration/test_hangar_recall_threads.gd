extends HangarRecallCase
## A recall, a hard turn in the middle of it, a relaunch and a second recall fly the same with one thread and six, byte for byte.

const TICKS: int = 5400
const CRAB: StringName = &"shadow_battlecrab_2000"

var _backup: Variant = null


func before_each() -> void:
	super.before_each()
	_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _backup)
	super.after_each()


func test_the_white_star_recalls_the_same_with_one_thread_and_six() -> void:
	_same(await _flight(&"isa_whitestar", 1), await _flight(&"isa_whitestar", 6))


func test_the_omega_recalls_the_same_with_one_thread_and_six() -> void:
	await _flight(&"ea_omega", 6)  # a process' first scene starts a tick early on the clock: fly that one off
	_same(await _flight(&"ea_omega", 1), await _flight(&"ea_omega", 6))


## Eighteen through six ways in, one at a time each, and two shot down that grow again: who waits, who is called next, and when a new
## one is there are alike too.
func test_the_battlecrab_recalls_the_same_with_one_thread_and_six() -> void:
	var one: Dictionary = await _flight(CRAB, 1)
	assert_eq(one["grown"], 2, "both are back")
	var six: Dictionary = await _flight(CRAB, 6)
	_same(one, six)
	assert_eq(one["grown"], six["grown"])


func _same(one: Dictionary, six: Dictionary) -> void:
	assert_gt(int(one["home"]), 0, "some came home")
	assert_eq(one["home"], six["home"])
	var first: int = -1
	for t: int in TICKS:
		if one["places"][t] != six["places"][t]:
			first = t
			break
	assert_eq(first, -1, "every craft's place alike each tick (first at %d)" % first)


func _flight(type: StringName, threads: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	await _start(type)
	var input := main.input_source as FakeInputSource
	var places := PackedInt64Array()
	main.debug_throttle = 0.5
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	wings.launch(-1 if type == CRAB else 0)
	for t: int in TICKS:
		if type == CRAB and t == 500:
			cap.hangar.options["regrow_s"] = 20.0
			for entry: Dictionary in cap.hangar.craft_out().slice(0, 2):
				(entry["combatant"] as Combatant).damageable.kill(HitInfo.CAUSE_CONSOLE)
		match t:
			600, 4500:
				wings.give(-1, Order.RECALL)
			700:
				input.hold(&"yaw_right")
			760:
				input.release_all()
			3600:
				wings.launch(0)
		await get_tree().physics_frame
		var text: String = str(cap.global_transform)
		for entry: Dictionary in cap.hangar.craft_out():
			text += str((entry["ship"] as Ship).global_transform)
		places.append(text.hash())
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	var out: Dictionary = {"home": cap.hangar.recoveries, "places": places, "grown": cap.hangar.growth.grown}
	main.queue_free()
	await _ticks(3)
	return out
