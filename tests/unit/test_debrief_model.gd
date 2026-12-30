extends GutTest
## DebriefModel (M5-T09, D56, AC9): what the debrief says, built from a finished mission's result: success or failure and why,
## every objective and its state, the mission time, the player's kills and assists, wing losses, shots and hits.


func _objectives() -> Array[Dictionary]:
	return [
		{"id": &"reach", "text": "Fly to NAV ALPHA", "primary": true, "state": &"done"},
		{"id": &"raiders", "text": "Destroy the raiders", "primary": true, "state": &"done"},
		{"id": &"protect", "text": "Keep NAV ALPHA in one piece", "primary": false, "state": &"failed"},
		{"id": &"report", "text": "Report to Control", "primary": true, "state": &"active"},
		{"id": &"bonus", "text": "Take no damage", "primary": false, "state": &"hidden"},
	]


func _result(overrides: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {
		"success": true, "reason": "every primary objective done", "scenario_id": &"test_mission", "title": "Test Mission",
		"objectives": _objectives(), "time_s": 252.4,
		"kills": 2, "assists": 1, "wing_losses": 1, "shots_fired": 120, "shots_hit": 54,
	}
	result.merge(overrides, true)
	return result


func _results(model: DebriefModel) -> Dictionary:
	var out: Dictionary = {}
	for row: PackedStringArray in model.results():
		out[row[0]] = row[1]
	return out


func _ids(model: DebriefModel) -> Array:
	return model.options().map(func(option: Dictionary) -> StringName: return option["id"])


func _names(model: DebriefModel) -> Array:
	return model.options().map(func(option: Dictionary) -> String: return option["text"])


# --- Reading the result ----------------------------------------------------------------------------------------


func test_a_success_reads_its_result_and_counts() -> void:
	var model := DebriefModel.from_result(_result())
	assert_true(model.success)
	assert_eq(model.headline(), "MISSION COMPLETE")
	assert_eq(model.title, "Test Mission")
	assert_eq(model.scenario_id, &"test_mission")
	assert_almost_eq(model.time_s, 252.4, 1e-6)
	assert_eq([model.kills, model.assists, model.wing_losses], [2, 1, 1])
	assert_eq([model.shots_fired, model.shots_hit], [120, 54])


func test_a_failure_says_so() -> void:
	var model := DebriefModel.from_result(_result({"success": false, "reason": "player destroyed"}))
	assert_false(model.success)
	assert_eq(model.headline(), "MISSION FAILED")
	assert_eq(model.reason_text(), "Your ship was destroyed")


func test_a_success_gives_its_reason() -> void:
	assert_eq(DebriefModel.from_result(_result()).reason_text(), "Every main objective done")


func test_a_result_with_no_reason_gives_none() -> void:
	assert_eq(DebriefModel.from_result(_result({"reason": ""})).reason_text(), "")
	assert_eq(DebriefModel.from_result(_result({"success": false, "reason": ""})).reason_text(), "")


func test_a_failed_objective_is_named_by_its_text_not_its_id() -> void:
	var model := DebriefModel.from_result(_result({"success": false, "reason": "objective failed: protect"}))
	assert_eq(model.reason_text(), "Objective failed: Keep NAV ALPHA in one piece")


func test_a_failed_objective_with_an_unknown_id_keeps_the_reason_as_given() -> void:
	var model := DebriefModel.from_result(_result({"success": false, "reason": "objective failed: ghost"}))
	assert_eq(model.reason_text(), "Objective failed: ghost")


func test_a_result_with_no_stats_reads_zeros() -> void:
	var model := DebriefModel.from_result({"success": true, "reason": "scripted", "time_s": 3.0})
	assert_eq([model.kills, model.assists, model.wing_losses, model.shots_fired, model.shots_hit], [0, 0, 0, 0, 0])
	assert_eq(model.objectives.size(), 0)
	assert_eq(model.title, "")


func test_an_empty_result_is_no_debrief() -> void:
	assert_null(DebriefModel.from_result({}), "nothing ended, nothing to show")


func test_the_model_does_not_alias_the_result() -> void:
	var result: Dictionary = _result()
	var model := DebriefModel.from_result(result)
	(result["objectives"] as Array[Dictionary])[0]["state"] = &"failed"
	assert_eq(model.objectives[0]["state"], &"done")


# --- Objectives ------------------------------------------------------------------------------------------------


func test_every_objective_is_listed_with_its_state_hidden_ones_too() -> void:
	var model := DebriefModel.from_result(_result())
	assert_eq(model.objectives.size(), 5, "the debrief shows what was never reached as well")
	var states: Array[StringName] = []
	for row: Dictionary in model.objectives:
		states.append(row["state"])
	assert_eq(states, [&"done", &"done", &"failed", &"active", &"hidden"] as Array[StringName])


func test_objective_rows_carry_a_word_for_the_state() -> void:
	var model := DebriefModel.from_result(_result())
	var words: Array[String] = []
	for row: Dictionary in model.objectives:
		words.append(row["state_text"])
	assert_eq(words, ["done", "done", "failed", "not finished", "not reached"] as Array[String])


func test_a_line_under_an_objective_says_its_state_and_that_it_was_optional() -> void:
	var lines: Array = DebriefModel.from_result(_result()).objectives.map(DebriefModel.state_line)
	assert_eq(lines, ["Done", "Done", "Failed, optional", "Not finished", "Not reached, optional"])


func test_an_objective_with_no_text_falls_back_to_its_id() -> void:
	var model := DebriefModel.from_result(_result({"objectives": [{"id": &"x", "text": "", "primary": true, "state": &"done"}] as Array[Dictionary]}))
	assert_eq(model.objectives[0]["text"], "x")


# --- Time and accuracy -----------------------------------------------------------------------------------------


func test_time_reads_minutes_and_seconds() -> void:
	assert_eq(DebriefModel.format_time(0.0), "0:00")
	assert_eq(DebriefModel.format_time(59.9), "0:59", "whole seconds, rounded down")
	assert_eq(DebriefModel.format_time(252.4), "4:12")
	assert_eq(DebriefModel.format_time(3725.0), "1:02:05", "an hour or more shows hours")
	assert_eq(DebriefModel.format_time(-5.0), "0:00", "never negative")


func test_accuracy_is_a_whole_percent() -> void:
	assert_eq(DebriefModel.from_result(_result()).accuracy_text(), "45%")
	assert_eq(DebriefModel.from_result(_result({"shots_fired": 3, "shots_hit": 1})).accuracy_text(), "33%")
	assert_eq(DebriefModel.from_result(_result({"shots_fired": 0, "shots_hit": 0})).accuracy_text(), "no shots fired")


func test_hits_never_read_above_the_shots_fired() -> void:
	var model := DebriefModel.from_result(_result({"shots_fired": 2, "shots_hit": 5}))
	assert_lte(model.accuracy(), 1.0)


# --- The results and the choices -------------------------------------------------------------------------------


func test_the_results_say_everything_the_debrief_promises() -> void:
	assert_eq(_results(DebriefModel.from_result(_result())), {"Time": "4:12", "Kills": "2", "Assists": "1", "Wing losses": "1",
			"Accuracy": "45%"})
	assert_eq(DebriefModel.from_result(_result()).shots_text(), "54 of 120 shots hit")
	assert_eq(DebriefModel.from_result(_result({"shots_fired": 2, "shots_hit": 5})).shots_text(), "2 of 2 shots hit")


func test_a_mission_with_no_shot_fired_has_no_hits_to_count() -> void:
	var model: DebriefModel = DebriefModel.from_result(_result({"shots_fired": 0, "shots_hit": 0}))
	assert_eq(_results(model)["Shots fired"], "0")
	assert_false(_results(model).has("Accuracy"))
	assert_eq(model.shots_text(), "")


func test_after_a_success_the_choices_lead_on() -> void:
	var won: DebriefModel = DebriefModel.from_result(_result({"checkpoint": {"step": &"raid", "label": "the raid's start"}}))
	assert_eq(_ids(won), [&"mission_list", &"retry", &"front_end"], "and none is a checkpoint")
	assert_eq(_names(won), ["Mission list", "Play again", "Main menu"])
	assert_eq(won.summary()["options"], "mission_list, retry, front_end")


func test_after_a_loss_the_first_choice_is_another_try() -> void:
	var plain: DebriefModel = DebriefModel.from_result(_result({"success": false, "reason": "player destroyed"}))
	assert_eq(_ids(plain), [&"retry", &"mission_list"])
	assert_eq(_names(plain), ["Restart mission", "Mission list"])
	var lost: DebriefModel = DebriefModel.from_result(_result({"success": false, "reason": "player destroyed",
			"checkpoint": {"step": &"raid", "label": "the raid's start", "notes": {}}}))
	assert_eq(_ids(lost), [&"checkpoint", &"retry", &"mission_list"])
	assert_eq(_names(lost), ["Restart from the raid's start", "Restart whole mission", "Mission list"])
	assert_eq(lost.summary()["options"], "checkpoint, retry, mission_list")


func test_the_summary_is_one_value_per_key_for_the_console() -> void:
	var summary: Dictionary = DebriefModel.from_result(_result()).summary()
	assert_eq(summary["result"], "success")
	assert_eq(summary["reason"], "every primary objective done")
	assert_eq(summary["time"], "4:12")
	assert_eq(summary["kills"], 2)
	assert_eq(summary["assists"], 1)
	assert_eq(summary["wing_losses"], 1)
	assert_eq(summary["shots_fired"], 120)
	assert_eq(summary["shots_hit"], 54)
	assert_eq(summary["accuracy"], "45%")
	assert_eq(summary["objectives"], "reach done, raiders done, protect failed, report active, bonus hidden")


# --- The mission's own lines ---------------------------------------------------------------------------------------


func test_the_missions_lines_are_kept_as_notes() -> void:
	var model: DebriefModel = DebriefModel.from_result(_result({"debrief_lines": PackedStringArray(["Buoy course: par", "Assignment: Squadron pilot"])}))
	assert_eq(model.extra_lines, PackedStringArray(["Buoy course: par", "Assignment: Squadron pilot"]))
	assert_eq(model.summary()["notes"], "Buoy course: par | Assignment: Squadron pilot")
