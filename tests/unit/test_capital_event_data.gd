extends GutTest
## Free flight's capital encounters as data: every event of the shipped file is one the scene can field, the draws are the seed's alone,
## and a wrong file says what is wrong.

const PATH: String = "res://data/encounters/capital_free_flight.json"


func _event(extra: Dictionary = {}, side: Dictionary = {}) -> Dictionary:
	var one: Dictionary = {"fleet": {"name": "F", "faction": "raiders", "capitals": [{"type": "raider_strike_carrier", "fighters": 0}]}}
	return {"id": "a", "name": "A", "switch": "raid", "weight": 1, "stay_s": 100, "sides": [one.merged(side, true)]}.merged(extra, true)


func _refused(event: Dictionary, word: String) -> void:
	var got: Variant = CapitalEventData.read({"first_s": [1, 2], "gap_s": [1, 2], "events": [event]})
	assert_true(got is String, "refused for %s" % word)
	assert_string_contains(str(got), word)


func test_the_shipped_events_can_all_be_fielded() -> void:
	var read: Variant = CapitalEventData.load_file(PATH)
	assert_true(read is Dictionary, str(read) if read is String else "")
	var switches: Dictionary = {}
	for event: Dictionary in read["events"]:
		switches[event["switch"]] = true
		assert_false(String(event["call"]).is_empty(), "%s: Control says something" % event["id"])
		for word: String in ["season", "episode", "show", "player", "game", "mission", "boss", "encounter"]:
			assert_false(String(event["call"]).to_lower().split(" ").has(word), "%s says '%s'" % [event["id"], word])
		if (event["sides"] as Array).size() == 2 and float(event["sides"][1]["share"]) >= 1.0:
			var acts: bool = (event["sides"] as Array).any(func(side: Dictionary) -> bool: return side["does"] == CapitalEventData.CHECK or side["poses_as"] != &"")
			assert_true(acts or event["feud"] or Factions.is_hostile(event["sides"][0]["faction"], event["sides"][1]["faction"]), "%s: two enemies" % event["id"])
		assert_lt(_spoken_s(event), float(event["stay_s"]), "%s: all is said while it lasts" % event["id"])
		for call: Dictionary in event["calls"]:
			assert_lt(str(call["text"]).length(), 110, "a short call: %s" % call["text"])
	assert_eq(switches.size(), 3, "each of the three switches has events")
	assert_between((read["gap_s"] as Vector2).x, 300.0, 600.0)
	assert_between((read["gap_s"] as Vector2).y, 600.0, 900.0)


# The latest a call of `event` is due after what it follows, s.
static func _spoken_s(event: Dictionary) -> float:
	var out: float = 0.0
	for call: Dictionary in event["calls"]:
		out = maxf(out, float(call["after_s"]))
	return out


func test_the_same_seed_brings_the_same_events() -> void:
	var data: Dictionary = CapitalEventData.load_file(PATH)
	var events: Array[Dictionary] = data["events"]
	var seen: Dictionary = {}
	var differs: bool = false
	for index: int in 60:
		var one: Dictionary = CapitalEventData.pick(events, 5, index)
		assert_eq(one["id"], CapitalEventData.pick(events, 5, index)["id"])
		assert_eq(CapitalEventData.wait_s(data, 5, index), CapitalEventData.wait_s(data, 5, index))
		var span: Vector2 = data["first_s"] if index == 0 else data["gap_s"]
		assert_between(CapitalEventData.wait_s(data, 5, index), span.x, span.y)
		differs = differs or one["id"] != CapitalEventData.pick(events, 6, index)["id"]
		assert_ne(CapitalEventData.pick(events, 5, index, one["id"])["id"], one["id"], "never the same one twice running")
		seen[one["id"]] = true
	assert_true(differs, "another seed, other events")
	assert_gt(seen.size(), events.size() / 2, "all sorts come")


func test_a_capitals_captain_has_a_pace_of_his_own_with_two_fights_for_each_that_passes() -> void:
	var data: Dictionary = CapitalEventData.load_file(PATH)
	var pace: Dictionary = data["capital_pilot"]
	assert_eq(pace["first_s"], Vector2(60.0, 120.0))
	assert_eq(pace["gap_s"], Vector2(180.0, 300.0))
	var passers: int = 0
	for index: int in 300:
		assert_between(CapitalEventData.wait_s(pace, 5, index), 60.0 if index == 0 else 180.0, 120.0 if index == 0 else 300.0)
		passers += 1 if CapitalEventData.passes_before(5, index, pace["fights_per_passer"]) else 0
	assert_between(passers, 120, 180, "one for two fights")
	for seed_value: int in 20:
		assert_false(CapitalEventData.passes_before(seed_value, 0, pace["fights_per_passer"]), "nobody before the first")
	var events: Array[Dictionary] = data["events"]
	for event: Dictionary in CapitalEventData.of_kind(events, true):
		assert_true(CapitalEventData.is_event(event, 1), "%s is an event" % event["id"])
	var passing: Array = CapitalEventData.of_kind(events, false).filter(func(e: Dictionary) -> bool: return not CapitalEventData.is_event(e, 2))
	assert_has(passing.map(func(e: Dictionary) -> StringName: return e["id"]), &"omega_patrol", "a patrol that passes is none")
	for id: StringName in [&"brakiri_traders", &"liner_escort"]:
		var convoy: Dictionary = events[events.find_custom(func(e: Dictionary) -> bool: return e["id"] == id)]
		assert_true(CapitalEventData.is_event(convoy, 2), "%s with raiders after it" % id)
		assert_false(CapitalEventData.is_event(convoy, 1), "%s without" % id)
	var trap: Dictionary = events[events.find_custom(func(e: Dictionary) -> bool: return e["id"] == &"false_distress")]
	assert_false(CapitalEventData.is_fight(trap), "a trap is no fight before he is in it")
	assert_true(CapitalEventData.is_event(trap, 2))
	assert_eq(CapitalEventData.of_kind([events[0]] as Array[Dictionary], true).size(), 1, "with no fight to come, what there is")


func test_a_wrong_pace_is_refused() -> void:
	for wrong: Dictionary in [{"first_s": [1, 2]}, {"first_s": [1, 2], "gap_s": [3, 2]}, {"first_s": [1, 2], "gap_s": [1, 2], "raid_room_s": -1},
			{"first_s": [1, 2], "gap_s": [1, 2], "fights": 2}]:
		var got: Variant = CapitalEventData.read({"first_s": [1, 2], "gap_s": [1, 2], "capital_pilot": wrong, "events": [_event()]})
		assert_true(got is String, str(wrong))
		assert_string_contains(str(got), "capital_pilot")


func test_a_side_with_a_share_comes_now_and_then() -> void:
	var event: Dictionary = {"sides": [{"share": 1.0}, {"share": 0.34}]}
	var both: int = 0
	for index: int in 300:
		var sides: int = CapitalEventData.sides_of(event, 5, index).size()
		assert_gt(sides, 0)
		both += 1 if sides == 2 else 0
	assert_between(both, 60, 145)


func test_wrong_events_are_refused() -> void:
	assert_true(CapitalEventData.read({"first_s": [1, 2], "gap_s": [1, 2], "events": [_event()]}) is Dictionary)
	_refused(_event({"color": 1}), "color")
	_refused(_event({"switch": "fun"}), "switch")
	_refused(_event({"weight": 0}), "weight")
	_refused(_event({"sides": []}), "one side or two")
	_refused(_event({"apart_m": 90000}), "apart_m")
	_refused(_event({}, {"arrive": "swim"}), "arrive")
	_refused(_event({}, {"does": "dance"}), "does")
	_refused(_event({}, {"faction": "nobody"}), "nobody")
	_refused(_event({}, {"fleet": "armada"}), "armada")
	_refused(_event({"calls": [{"on": "teatime", "text": "Hello."}]}), "calls[0].on")
	_refused(_event({"calls": [{"on": "start", "by": "side1", "text": "Hello."}]}), "side1")
	_refused(_event({"calls": [{"on": "start"}]}), "text")
	_refused(_event({"calls": [{"on": "here", "side": 1, "text": "Hello."}]}), "side")
	_refused(_event({}, {"joins": "later"}), "joins")
	_refused(_event({}, {"poses_as": "nobody"}), "poses_as")
	_refused(_event({}, {"fleet": "ea_line"}), "small craft")
	_refused(_event({}, {"fleet": "centauri_squadron"}), "4 capitals")
	for wrong: Dictionary in [{"side": 0}, {"text": "Support {ship}", "side": 5}, {"text": "Support {ship}", "on": "never"},
			{"text": "Support {ship}", "until": "won"}, {"text": "Support {ship}", "sides": 0}]:
		var event: Dictionary = _event()
		event["objective"] = wrong
		assert_string_contains(str(CapitalEventData.read({"first_s": [1, 2], "gap_s": [1, 2], "events": [event]})), "objective")
	assert_string_contains(str(CapitalEventData.read({"first_s": [5, 2], "gap_s": [1, 2], "events": [_event()]})), "first_s")
	assert_string_contains(str(CapitalEventData.read({"first_s": [1, 2], "gap_s": [1, 2], "events": [_event(), _event()]})), "two events")
