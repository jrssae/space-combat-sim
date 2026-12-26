extends GutTest
## The radio calls about the player's standing: enough of them for everybody who may speak, and none twice running.

const PEOPLES: Array[String] = ["earth_alliance", "narn", "centauri", "minbari", "drazi", "brakiri", "vree", "isa"]
const CRAFT: Array[String] = ["capital", "fighter", "civilian"]

var calls: StandingCalls


func before_each() -> void:
	calls = StandingCalls.new()


func test_everybody_has_enough_lines() -> void:
	for case: String in ["stay_out", "attack_warning", "watch_fire", "last_chance", "hostile"]:
		var least: int = 12 if case == "watch_fire" else 6
		assert_gte(calls.pool(case, StandingCalls.CONTROL).size(), least, "%s by control" % case)
		for people: String in PEOPLES:
			for craft: String in CRAFT:
				assert_gte(calls.pool(case, craft, people).size(), least, "%s by a %s of %s" % [case, craft, people])
	for craft: String in CRAFT + [StandingCalls.WINGMAN, StandingCalls.CONTROL]:
		assert_gte(calls.pool("renegade", craft).size(), 6, "renegade by a %s" % craft)
	assert_gte(calls.pool("dock_refused", StandingCalls.CONTROL).size(), 6)


func test_no_line_comes_twice_running() -> void:
	for case: String in calls.cases():
		var last: String = ""
		for i: int in 60:
			var text: String = calls.next(case, "control", "", {"you": "Starfury", "ship": "Babylon 5"}, 7)
			assert_ne(text, last, case)
			assert_false(text.contains("{"), "every word is filled in: %s" % text)
			last = text


func test_the_same_seed_says_the_same() -> void:
	var again := StandingCalls.new()
	for i: int in 20:
		assert_eq(calls.next("hostile", "capital", "narn", {}, 3), again.next("hostile", "capital", "narn", {}, 3))


func test_who_never_speaks_has_no_voice() -> void:
	assert_true(calls.has_voice("narn"))
	assert_false(calls.has_voice("vorlons"))
