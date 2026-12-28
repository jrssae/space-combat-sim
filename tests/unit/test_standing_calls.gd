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
				if case != "stay_out" or craft != "civilian":
					assert_gte(calls.pool(case, craft, people).size(), least, "%s by a %s of %s" % [case, craft, people])
			for craft: String in ["capital", "fighter"]:
				assert_eq(calls.pool("join_in", craft, people).size(), 6, "join_in by a %s of %s" % [craft, people])
	for craft: String in CRAFT + [StandingCalls.WINGMAN, StandingCalls.CONTROL]:
		assert_gte(calls.pool("renegade", craft).size(), 6, "renegade by a %s" % craft)
	assert_gte(calls.pool("dock_refused", StandingCalls.CONTROL).size(), 6)
	assert_eq(calls.pool("join_in", StandingCalls.CONTROL).size(), 4)
	assert_eq(calls.pool("under_fire", "civilian", "narn", "", false, PackedStringArray(StandingCalls.FACTS)).size(), 6)
	assert_eq(calls.pool("chased_off", "fighter", "raiders").size(), 4)


func test_no_crew_claims_what_is_not_true_of_its_ship() -> void:
	var asked: Dictionary[String, int] = {}
	for case: String in calls.cases():
		for entry: Dictionary in calls._cases[case]:
			if not entry.has("if"):
				continue
			var fact: String = entry["if"]
			assert_has(StandingCalls.FACTS, fact)
			asked[fact] = asked.get(fact, 0) + 1
			var mood: String = entry.get("mood", "")
			var others := PackedStringArray(StandingCalls.FACTS.filter(func(each: String) -> bool: return each != fact))
			assert_does_not_have(Array(calls.pool(case, entry["by"], "", mood, true, others)), entry["text"])
			assert_has(Array(calls.pool(case, entry["by"], "", mood, true, PackedStringArray([fact]))), entry["text"])
	assert_eq(asked.size(), StandingCalls.FACTS.size(), "every fact has a line that asks for it")
	for word: String in ["unarmed", "running", "won't take", "can't take", "badly"]:
		for case: String in calls.cases():
			for entry: Dictionary in calls._cases[case]:
				assert_true(entry.has("if") or not String(entry["text"]).contains(word), "%s: %s" % [case, entry["text"]])


func test_a_civilian_under_fire_tells_nobody_to_stay_back() -> void:
	for entry: Dictionary in calls._cases["stay_out"]:
		assert_ne(entry["by"], "civilian")


func test_a_civilian_ship_keeps_to_one_mood() -> void:
	var moods: Dictionary = {}
	var facts := PackedStringArray(StandingCalls.FACTS)
	for ship: String in ["Tal Vara", "Lethki", "Starlight", "Pulsar", "Timov", "Trader 1", "Trader 2", "Sunburst"]:
		var mood: String = StandingCalls.mood_of(ship, 7)
		moods[mood] = true
		assert_eq(StandingCalls.mood_of(ship, 7), mood)
		for case: String in ["attack_warning", "watch_fire", "last_chance", "hostile"]:
			var plain: int = calls.pool(case, "civilian", "narn", "", false, facts).size()
			var lines: PackedStringArray = calls.pool(case, "civilian", "narn", mood, false, facts)
			assert_gte(lines.size(), plain + 3, "%s: its own lines beside the plain ones" % case)
			for entry: Dictionary in calls._cases[case]:
				if entry.has("mood"):
					assert_eq(lines.has(entry["text"]), entry["mood"] == mood, entry["text"])
	assert_eq(moods.size(), 2, "some are rude, some are frightened")


func test_a_sentence_begins_with_a_large_letter() -> void:
	var fill: Dictionary = {"you": "Starfury", "ship": "the Agamemnon"}
	assert_eq(StandingCalls.filled("{you}, Babylon Control. {ship} is not a target. Watch your fire.", fill),
			"Starfury, Babylon Control. The Agamemnon is not a target. Watch your fire.")
	assert_eq(StandingCalls.filled("{you}, Babylon Control. Fire on {ship} again and you are hostile.", fill),
			"Starfury, Babylon Control. Fire on the Agamemnon again and you are hostile.")
	assert_eq(StandingCalls.filled("{ship} is hit! {ship} calls.", fill), "The Agamemnon is hit! The Agamemnon calls.")


# Whether `craft` of `people` ever says that he was warned as `ship` turns on him.
func _says_he_was_warned(craft: String, people: String, ship: String) -> bool:
	var found: bool = false
	for i: int in 60:
		found = found or calls.next("hostile", craft, people, {"you": "Starfury", "ship": ship}, 7).contains("were warned")
	return found


func _warn(case: String, craft: String, people: String, ship: String, heard: bool = true) -> void:
	var line := DialogBook.Line.new(&"", &"", calls.next(case, craft, people, {"you": "Starfury", "ship": ship}, 7))
	if heard:
		calls.on_line(1, line)


func test_only_who_warned_him_says_that_he_was_warned() -> void:
	_warn("watch_fire", "capital", "narn", "T'Loth")
	_warn("attack_warning", "capital", "narn", "T'Loth", false)
	assert_false(_says_he_was_warned("capital", "narn", "T'Loth"), "that warning was overtaken before it was said")
	assert_false(_says_he_was_warned("control", "", "the T'Loth"))
	_warn("attack_warning", "capital", "narn", "T'Loth")
	assert_true(_says_he_was_warned("capital", "narn", "T'Loth"))
	assert_true(_says_he_was_warned("capital", "narn", "Ka'Tan"), "its side warned him")
	assert_false(_says_he_was_warned("capital", "centauri", "Valerius"))
	assert_true(_says_he_was_warned("control", "", "the T'Loth"))
	assert_false(_says_he_was_warned("control", "", "Babylon 5"), "of that ship nobody spoke")
	_warn("last_chance", "control", "", "Babylon 5")
	assert_true(_says_he_was_warned("control", "", "Babylon 5"))
	calls.forget()
	assert_false(_says_he_was_warned("capital", "narn", "T'Loth"), "a new flight")


func test_ships_of_no_side_warn_for_themselves_alone() -> void:
	_warn("attack_warning", "capital", "neutral", "Pulsar")
	assert_true(_says_he_was_warned("capital", "neutral", "Pulsar"))
	assert_false(_says_he_was_warned("capital", "neutral", "Sunburst"))


func test_no_line_comes_twice_running() -> void:
	for case: String in calls.cases():
		var last: String = ""
		for i: int in 60:
			var text: String = calls.next(case, "control", "", {"you": "Starfury", "ship": "Babylon 5"}, 7)
			if calls.pool(case, "control").is_empty():
				break
			assert_ne(text, last, case)
			assert_false(text.contains("{"), "every word is filled in: %s" % text)
			last = text
	for case: String in ["attack_warning", "under_fire", "join_in", "chased_off"]:
		var last: String = ""
		for i: int in 60:
			var text: String = calls.next(case, "fighter" if i % 2 else "civilian", "raiders", {}, 7, StandingCalls.MOODS[i % 3 % 2])
			assert_true(text.is_empty() or text != last, "%s: %s" % [case, text])
			last = text


func test_the_same_seed_says_the_same() -> void:
	var again := StandingCalls.new()
	for i: int in 20:
		assert_eq(calls.next("hostile", "capital", "narn", {}, 3), again.next("hostile", "capital", "narn", {}, 3))


func test_who_never_speaks_has_no_voice() -> void:
	assert_true(calls.has_voice("narn"))
	assert_false(calls.has_voice("vorlons"))
	assert_false(calls.has_voice("raiders"))
	assert_true(calls.has_voice("raiders", "chased_off"))
