extends GutTest
## Fighters fly clear of a carrier that swings round among them the same with one thread and six, and threaded and delayed.

const ALL: int = 9

var _backup: Dictionary = {}


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func test_they_fly_clear_the_same_with_one_thread_and_six_threaded_and_delayed() -> void:
	var first: Dictionary = {}
	for how: Array in [[1, &"threaded"], [6, &"threaded"], [6, &"delayed"]]:
		Settings.set_value(&"perf_threads", how[0])
		Settings.set_value(&"sim_step", how[1])
		var end: Dictionary = await CarrierTurnCase.fly(self, &"ea_omega", [[&"yaw_right", ALL], [&"pitch_up", 1]], 12.0)
		if first.is_empty():
			first = end
			continue
		var apart: int = range((first["places"] as Array).size()).find_custom(
				func(t: int) -> bool: return first["places"][t] != end["places"][t])
		assert_eq(apart, -1, "%s: every fighter's place alike each tick (first apart at %d)" % [how, apart])
