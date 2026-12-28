extends GutTest
## ObjectiveBook (architecture §18 D52, M5-T05): objectives move hidden -> active -> done | failed, their success and fail triggers
## are evaluated while active (fail first), a forced success completes, the result rules read primaries only, and `snapshot`
## is what the pause menu and the debrief list.

var book: ObjectiveBook
var world: MissionWorld


func before_each() -> void:
	book = ObjectiveBook.new()
	world = MissionWorld.new()
	world.set_actor("PLAYER", UniversePos.new())
	world.set_actor("NAV ALPHA", UniversePos.new(0.0, 0.0, -2000.0))
	world.set_actor("RAIDER 1", UniversePos.new(0.0, 0.0, -6000.0))


func _declare_objectives() -> void:
	var error: String = book.declare([
		{"id": "protect", "text": "Protect NAV ALPHA", "primary": true,
				"fail": {"kind": "destroyed", "name": "NAV ALPHA"}},
		{"id": "raiders", "text": "Destroy the raiders", "primary": true,
				"success": {"kind": "destroyed", "names": ["RAIDER 1"]}},
		{"id": "home", "text": "Bring Alpha wing home", "primary": false, "active": true},
	])
	assert_eq(error, "")


func test_declared_objectives_start_hidden_unless_marked_active() -> void:
	_declare_objectives()
	assert_eq(book.state_of(&"protect"), ObjectiveBook.HIDDEN)
	assert_eq(book.state_of(&"raiders"), ObjectiveBook.HIDDEN)
	assert_eq(book.state_of(&"home"), ObjectiveBook.ACTIVE)
	assert_eq(book.state_of(&"nothing"), &"", "unknown id")


func test_snapshot_lists_every_objective_in_order() -> void:
	_declare_objectives()
	book.activate(&"protect", world)
	var snap: Array[Dictionary] = book.snapshot()
	assert_eq(snap.size(), 3)
	assert_eq_deep(snap[0], {"id": &"protect", "text": "Protect NAV ALPHA", "primary": true, "state": &"active"})
	assert_eq_deep(snap[2], {"id": &"home", "text": "Bring Alpha wing home", "primary": false, "state": &"active"})
	assert_true(snap[1]["id"] is StringName and snap[1]["state"] is StringName)


func test_success_trigger_completes_an_active_objective() -> void:
	_declare_objectives()
	book.activate(&"raiders", world)
	assert_eq(book.evaluate(world), [] as Array[StringName])
	world.set_alive("RAIDER 1", false)
	assert_eq(book.evaluate(world), [&"raiders"] as Array[StringName])
	assert_eq(book.state_of(&"raiders"), ObjectiveBook.DONE)
	assert_eq(book.evaluate(world), [] as Array[StringName], "done stays done; it is reported once")


func test_fail_trigger_fails_an_active_objective() -> void:
	_declare_objectives()
	book.activate(&"protect", world)
	world.set_alive("NAV ALPHA", false)
	assert_eq(book.evaluate(world), [&"protect"] as Array[StringName])
	assert_eq(book.state_of(&"protect"), ObjectiveBook.FAILED)


func test_fail_wins_over_success_in_the_same_tick() -> void:
	book.add(&"race", "Reach the buoy first", true, TriggerSpec.timer(0.0), TriggerSpec.timer(0.0))
	book.activate(&"race", world)
	book.evaluate(world)
	assert_eq(book.state_of(&"race"), ObjectiveBook.FAILED)


func test_a_json_objective_declared_before_its_ships_spawn_waits_for_them() -> void:
	assert_eq(book.declare([
		{"id": "wave", "text": "Destroy the second wave", "active": true,
				"success": {"kind": "destroyed", "names": ["RAIDER 5", "RAIDER 6"]}},
		{"id": "escort", "text": "Keep ALPHA 2 alive", "active": true, "fail": {"kind": "destroyed", "name": "ALPHA 2"}},
	]), "")
	assert_eq(book.evaluate(world), [] as Array[StringName], "tick 1: none of them has arrived")
	assert_eq(book.state_of(&"wave"), ObjectiveBook.ACTIVE)
	assert_eq(book.state_of(&"escort"), ObjectiveBook.ACTIVE, "the escort that jumps in later has not failed")
	world.set_actor("RAIDER 5", UniversePos.new(0.0, 0.0, -7000.0))
	world.set_actor("RAIDER 6", UniversePos.new(0.0, 0.0, -7100.0))
	world.set_actor("ALPHA 2", UniversePos.new(50.0, 0.0, 0.0))
	assert_eq(book.evaluate(world), [] as Array[StringName], "all in play")
	world.set_alive("RAIDER 5", false)
	world.set_alive("RAIDER 6", false)
	assert_eq(book.evaluate(world), [&"wave"] as Array[StringName])
	world.set_alive("ALPHA 2", false)
	assert_eq(book.evaluate(world), [&"escort"] as Array[StringName])
	assert_eq(book.state_of(&"escort"), ObjectiveBook.FAILED)


func test_hidden_objectives_are_not_evaluated() -> void:
	_declare_objectives()
	world.set_alive("RAIDER 1", false)
	assert_eq(book.evaluate(world), [] as Array[StringName])
	assert_eq(book.state_of(&"raiders"), ObjectiveBook.HIDDEN)


func test_script_can_complete_and_fail_and_finished_ones_stay_finished() -> void:
	_declare_objectives()
	assert_true(book.complete(&"home"))
	assert_false(book.fail(&"home"), "done is final")
	assert_string_contains(book.error, "already done")
	assert_true(book.fail(&"protect"), "a hidden objective may fail outright")
	assert_false(book.activate(&"protect", world))
	assert_false(book.complete(&"nothing"))
	assert_string_contains(book.error, "no objective")


func test_forced_success_makes_the_trigger_true_and_completes() -> void:
	_declare_objectives()
	book.activate(&"raiders", world)
	assert_true(book.force_success(&"raiders", world))
	assert_eq(book.state_of(&"raiders"), ObjectiveBook.DONE)
	assert_false(world.is_alive("RAIDER 1"), "the raider was released, as the step would have left it")


func test_forced_success_without_a_trigger_just_completes() -> void:
	_declare_objectives()
	assert_true(book.force_success(&"home", world))
	assert_eq(book.state_of(&"home"), ObjectiveBook.DONE)


func test_an_objective_can_be_added_by_the_script() -> void:
	assert_true(book.add(&"roll", "Roll right", false))
	assert_false(book.add(&"roll", "Again", false), "ids are unique")
	assert_eq(book.state_of(&"roll"), ObjectiveBook.HIDDEN)


func test_result_rules_read_the_primaries() -> void:
	_declare_objectives()
	assert_false(book.all_primaries_done(), "nothing done yet")
	book.complete(&"raiders")
	assert_false(book.all_primaries_done())
	book.complete(&"protect")
	assert_true(book.all_primaries_done(), "the optional one does not count")
	assert_eq(book.failed_primary(), &"")


func test_a_failed_optional_is_not_a_failed_mission() -> void:
	_declare_objectives()
	book.fail(&"home")
	assert_eq(book.failed_primary(), &"")
	book.fail(&"protect")
	assert_eq(book.failed_primary(), &"protect")


func test_a_book_without_primaries_is_never_all_done() -> void:
	book.add(&"roll", "Roll right", false)
	book.complete(&"roll")
	assert_false(book.all_primaries_done(), "success needs at least one primary (or the script ends it)")


func test_live_triggers_are_those_of_active_objectives() -> void:
	_declare_objectives()
	assert_eq(book.live_triggers().size(), 0)
	book.activate(&"protect", world)
	book.activate(&"raiders", world)
	assert_eq(book.live_triggers().size(), 2)
	book.complete(&"raiders")
	assert_eq(book.live_triggers().size(), 1)


func test_activation_arms_a_timer_from_that_moment() -> void:
	book.add(&"hold", "Hold for 30 s", true, TriggerSpec.timer(30.0))
	world.time_s = 100.0
	book.activate(&"hold", world)
	world.time_s = 129.0
	assert_eq(book.evaluate(world), [] as Array[StringName])
	world.time_s = 130.0
	assert_eq(book.evaluate(world), [&"hold"] as Array[StringName])


func test_declare_refuses_bad_entries() -> void:
	assert_string_contains(book.declare([{"text": "x"}]), "id")
	assert_string_contains(ObjectiveBook.new().declare([{"id": "a"}, {"id": "a"}]), "twice")
	assert_string_contains(ObjectiveBook.new().declare([{"id": "a", "primary": "yes"}]), "primary")
	assert_string_contains(ObjectiveBook.new().declare([{"id": "a", "success": {"kind": "nope"}}]), "success")
	assert_string_contains(ObjectiveBook.new().declare("x"), "array")


func test_describe_lines_mark_state_and_optional() -> void:
	_declare_objectives()
	book.complete(&"raiders")
	var lines: PackedStringArray = book.describe_lines()
	assert_eq(lines.size(), 3)
	assert_string_contains(lines[1], "done")
	assert_string_contains(lines[2], "optional")


# --- what an objective is about (M5-T25: the target menu's objectives ring) --------------------------------------------


func test_an_objectives_subject_is_its_triggers_actors_and_place() -> void:
	var error: String = book.declare([
		{"id": "reach", "success": {"kind": "proximity", "actor": "player", "to": "NAV ALPHA", "radius_m": 400}},
		{"id": "gate", "success": {"kind": "area", "actor": "player", "centre": [0, 0, -5000], "radius_m": 300}},
		{"id": "escort", "success": {"kind": "arrived", "actor": "SATURN 4"}, "fail": {"kind": "destroyed", "names": ["SATURN 4", "ALPHA 2"]}},
		{"id": "report", "text": "Report to Control"},
	])
	assert_eq(error, "")
	var reach: Dictionary = book.subject(&"reach")
	assert_eq(reach["actors"], PackedStringArray(["NAV ALPHA"]), "the player is never its own waypoint")
	assert_null(reach["point"])
	var gate: Dictionary = book.subject(&"gate")
	assert_eq((gate["actors"] as PackedStringArray).size(), 0)
	assert_almost_eq((gate["point"] as UniversePos).z, -5000.0, 1e-9, "an area names a place")
	assert_eq(book.subject(&"escort")["actors"], PackedStringArray(["SATURN 4", "ALPHA 2"]), "success first, then fail, once each")
	var report: Dictionary = book.subject(&"report")
	assert_eq((report["actors"] as PackedStringArray).size(), 0, "an objective with no trigger names nothing")
	assert_null(report["point"])
	assert_eq((book.subject(&"nonsense")["actors"] as PackedStringArray).size(), 0)
	assert_eq(book.error, "", "asking is not a refused call")


func test_an_objective_leads_to_the_names_it_is_given_which_may_change() -> void:
	assert_eq(book.declare([{"id": "one", "subject": " NAV BETA "}, {"id": "two", "subject": ["ESCORT", "NAV BETA"]},
			{"id": "none"}]), "")
	assert_eq(book.subject(&"one")["leads"], PackedStringArray(["NAV BETA"]))
	assert_eq(book.subject(&"two")["leads"], PackedStringArray(["ESCORT", "NAV BETA"]))
	assert_eq(book.subject(&"none")["leads"], PackedStringArray())
	assert_true(book.set_subject(&"one", PackedStringArray(["JUMPGATE"])))
	assert_eq(book.subject(&"one")["leads"], PackedStringArray(["JUMPGATE"]))
	assert_true(book.set_subject(&"one", PackedStringArray()))
	assert_eq(book.subject(&"one")["leads"], PackedStringArray(), "back to what its triggers name")
	assert_false(book.set_subject(&"nothing", PackedStringArray()))
	assert_eq(book.error, "no objective 'nothing'")
	for bad: Variant in [3, ["ESCORT", ""], ["ESCORT", 3]]:
		assert_string_contains(ObjectiveBook.new().declare([{"id": "bad", "subject": bad}]), "subject must be", str(bad))


func test_an_objectives_subject_is_kept_apart_from_its_triggers_actors() -> void:
	# What the objective was given to lead to comes first in the menu; the triggers' actors stand in when none of it is in play.
	var book := ObjectiveBook.new()
	assert_eq(book.declare([{"id": "escort", "text": "Escort the SATURN 4 to NAV BETA", "active": true, "subject": "NAV BETA",
			"fail": {"kind": "destroyed", "name": "SATURN 4"}}]), "")
	assert_eq(book.subject(&"escort")["leads"], PackedStringArray(["NAV BETA"]))
	assert_eq(book.subject(&"escort")["actors"], PackedStringArray(["SATURN 4"]))
