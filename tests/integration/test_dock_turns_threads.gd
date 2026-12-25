extends GutTest
## Fighters coming home to a carrier that turns among them, into bays and onto pads, fly the same with one thread and six, and threaded and
## delayed.

var _backup: Dictionary = {}


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func _same(type: StringName, turns: Array) -> void:
	var first: Dictionary = {}
	for how: Array in [[1, &"threaded"], [6, &"threaded"], [6, &"delayed"]]:
		Settings.set_value(&"perf_threads", how[0])
		Settings.set_value(&"sim_step", how[1])
		var end: Dictionary = await DockTurnCase.fly(self, type, turns, 70.0, true)
		if first.is_empty():
			first = end
			assert_eq(first["home"], first["out"], "all home")
			continue
		assert_eq(end["home_s"], first["home_s"], "%s: home at the same moment" % [how])
		var apart: int = range((first["places"] as Array).size()).find_custom(
				func(t: int) -> bool: return first["places"][t] != end["places"][t])
		assert_eq(apart, -1, "%s: every fighter's place alike each tick (first apart at %d)" % [how, apart])


func test_into_bays() -> void:
	await _same(&"ea_hyperion", [[&"yaw_right", 9.5, PI], [&"yaw_left", 11.5, PI]])


func test_onto_pads() -> void:
	await _same(&"raider_strike_carrier", [[&"yaw_right", 7.0, PI]])
