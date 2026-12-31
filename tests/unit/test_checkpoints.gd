extends GutTest
## Checkpoints without the game: when a script's `m.checkpoint` saves one, what a restart from it puts back, the file that keeps
## them, and the page of a mission that offers them.

const PATH: String = "user://test_checkpoints.json"
const DT: float = 1.0 / 60.0


class Hunt extends MissionScript:
	func steps() -> Array[StringName]:
		return [&"brief", &"first", &"second"]

	func step_brief(m: MissionApi) -> void:
		m.objective_add(&"hunt", "Hunt")
		m.objective_add(&"home", "Come home", false)
		await m.wait(10.0)

	func step_first(m: MissionApi) -> void:
		m.checkpoint("the first pack")
		await m.wait(10.0)

	func step_second(m: MissionApi) -> void:
		m.checkpoint("the second pack")
		await m.wait(10.0)
		m.objective_complete(&"hunt")


var saves: int = 0


func before_each() -> void:
	saves = 0


func after_each() -> void:
	DirAccess.remove_absolute(PATH)
	DirAccess.remove_absolute(PATH + JsonFile.TMP_SUFFIX)


func _begin() -> MissionApi:
	var api := MissionApi.new(MissionWorld.new(), ObjectiveBook.new(), null)
	api.checkpoint_saved.connect(func() -> void: saves += 1)
	assert_eq(api.begin(Hunt.new()), "")
	return api


func _tick(api: MissionApi, seconds: float) -> void:
	for _i: int in roundi(seconds / DT):
		api.tick(DT, {})


# --- the script's side ----------------------------------------------------------------------------------------------------


func test_a_played_step_saves_its_checkpoint_and_a_skipped_one_saves_none() -> void:
	var api: MissionApi = _begin()
	assert_eq(api.checkpoint_data, {}, "none before the first")
	assert_eq(api.goto(&"second"), "")
	assert_eq(saves, 1, "the skipped step saved nothing")
	assert_eq(api.checkpoint_data["step"], &"second")
	api.release()


func test_a_restart_puts_back_the_time_the_notes_and_the_objectives() -> void:
	var played: MissionApi = _begin()
	played.note(&"course", &"par")
	played.objective_fail(&"home")
	_tick(played, 10.5)
	var kept: Dictionary = played.checkpoint_data.duplicate(true)
	assert_eq(kept["step"], &"first")
	_tick(played, 5.0)
	var again: MissionApi = _begin()
	assert_eq(again.resume(kept), "")
	assert_eq(again.step_name(), &"first")
	assert_false(again.is_skipping())
	assert_almost_eq(again.time_s(), 10.0, 0.1, "the mission's clock goes on from the checkpoint")
	assert_eq(again.noted(&"course"), &"par")
	assert_eq(again.objective_state(&"home"), ObjectiveBook.FAILED, "what was lost stays lost")
	assert_eq(again.objective_state(&"hunt"), ObjectiveBook.ACTIVE)
	assert_eq(saves, 1, "the step restarted from keeps the checkpoint it came from")
	assert_eq(again.checkpoint_data["step"], &"first", "so a second loss may restart from it again")
	_tick(again, 10.5)
	assert_eq(again.checkpoint_data["step"], &"second", "and the next step saves its own")
	_tick(again, 10.5)
	assert_true(bool(again.result.get("success", false)), "played on to the end")
	played.release()
	again.release()


func test_an_objective_shown_by_a_restart_starts_its_triggers() -> void:
	var book := ObjectiveBook.new()
	assert_eq(book.declare([{"id": "hold", "success": {"kind": "timer", "seconds": 5.0}}, {"id": "gone"}]), "")
	var world := MissionWorld.new()
	world.time_s = 100.0
	book.restore({"hold": "active", "gone": "done", "unknown": "done"}, world)
	assert_eq(book.state_of(&"gone"), ObjectiveBook.DONE)
	assert_eq(book.evaluate(world), [] as Array[StringName], "its five seconds count from the restart")
	world.time_s = 106.0
	assert_eq(book.evaluate(world), [&"hold"] as Array[StringName])


# --- the file -------------------------------------------------------------------------------------------------------------


func _saved(mission: StringName = &"tutorial", step: StringName = &"raid") -> Dictionary:
	return {String(mission): [CheckpointStore.entry(GameFlow.make_request(&"mission", mission, false, 9),
			{"step": step, "label": "the raid's start", "notes": {&"course": &"exemplary"}, "counters": {"kills": 2},
			"world": {"time_s": 61.5, "objectives": {"qualify": "active"}, "ships": {"player": [1.0, 2.0, 3.0, 0.0, 0.0, -1.0]},
			"routes": {"instructor": {"points": [[0.0, 0.0, 1.0]], "cruise_mps": 100.0, "paced": false, "flown": true}},
			"lost": ["alpha 3"], "facts": {"gate_jumps": 1}, "order": AiContext.Order.COVER_ME, "carriers": [_carrier()]}})]}


func _carrier() -> Dictionary:
	return {"name": "RAIDER CARRIER 1", "class": "strike_carrier", "faction": "raiders", "at": [1.0, 2.0, 3.0, 0.0, 0.0, -1.0],
			"drive_left_s": 40.0, "hull": 900.0, "parts": {"spine": 10.0}, "options": {"name": "RAIDER CARRIER 1", "wait_s": 90.0}}


func test_a_checkpoint_survives_the_file_and_can_be_played() -> void:
	assert_eq(CheckpointStore.save_file(_saved(), PATH), "")
	var back: Dictionary = CheckpointStore.load_file(PATH)
	assert_eq(back.keys(), ["tutorial"])
	var request: Dictionary = back["tutorial"][0]["request"]
	assert_eq(GameFlow.validate_request(request), "", "the request reads back whole")
	assert_eq(int(request["seed"]), 9)
	var checkpoint: Dictionary = back["tutorial"][0]["checkpoint"]
	assert_true(checkpoint["notes"].get(&"course") == &"exemplary", "a note reads back as the script asks for it")
	assert_eq(checkpoint["world"]["ships"]["player"], [1.0, 2.0, 3.0, 0.0, 0.0, -1.0])
	var flow := GameFlow.new()
	assert_true(flow.start_loading(request, checkpoint))
	assert_eq(str(flow.request["checkpoint"]["step"]), "raid")
	assert_true(flow.start_loading(request) if flow.finish_loading() else false)
	assert_false(flow.request.has("checkpoint"), "a run from the start carries none")


func test_a_file_from_before_with_one_checkpoint_a_mission_still_loads() -> void:
	var one: Dictionary = _saved()["tutorial"][0]
	assert_eq(CheckpointStore.save_file({"tutorial": one}, PATH), "")
	var back: Dictionary = CheckpointStore.load_file(PATH)
	assert_eq((back["tutorial"] as Array).size(), 1)
	assert_eq(CheckpointStore.step_of(back["tutorial"][0]), &"raid")


func test_a_mission_keeps_one_checkpoint_a_step_in_the_order_of_its_steps() -> void:
	var kept: Array = []
	for step: StringName in [&"debrief", &"tour", &"raid", &"tour"]:
		kept = CheckpointStore.with_entry(kept, _saved(&"tutorial", step)["tutorial"][0])
	assert_eq(kept.map(CheckpointStore.step_of), [&"tour", &"raid", &"debrief"])
	var newer: Dictionary = _saved(&"tutorial", &"raid")["tutorial"][0]
	newer["checkpoint"]["label"] = "the newer one"
	kept = CheckpointStore.with_entry(kept, newer)
	assert_eq([kept.size(), kept[1]["checkpoint"]["label"]], [3, "the newer one"], "the same step again replaces its own")
	assert_eq(CheckpointStore.save_file({"tutorial": kept}, PATH), "")
	assert_eq(CheckpointStore.load_file(PATH)["tutorial"].map(CheckpointStore.step_of), [&"tour", &"raid", &"debrief"])
	kept[0]["version"] = "of last week"
	assert_eq(CheckpointStore.save_file({"tutorial": kept}, PATH), "")
	assert_eq(CheckpointStore.load_file(PATH)["tutorial"].size(), 2, "one that no_longer fits goes alone")


func test_a_checkpoint_the_game_no_longer_knows_is_dropped() -> void:
	assert_eq(CheckpointStore.load_file(PATH), {}, "no file, no checkpoint")
	var saved: Dictionary = _saved(&"civilian_escort", &"no_such_step")
	saved.merge(_saved(&"no_such_mission"))
	saved.merge(_saved())
	saved["junk"] = "text"
	assert_eq(CheckpointStore.save_file(saved, PATH), "")
	assert_eq(CheckpointStore.load_file(PATH).keys(), ["tutorial"], "a step or a mission that is gone cannot be continued")


# One damaged value and the restart would stop halfway: the whole entry goes.
func test_a_checkpoint_that_is_not_whole_is_dropped() -> void:
	var damages: Dictionary = {
		"a place": func(w: Dictionary) -> void: w["ships"]["player"] = "nowhere",
		"a place cut short": func(w: Dictionary) -> void: w["ships"]["player"] = [1.0, 2.0, 3.0],
		"a nose": func(w: Dictionary) -> void: w["ships"]["player"] = [1.0, 2.0, 3.0, 0.0, 0.0, 0.0],
		"no ships": func(w: Dictionary) -> void: w.erase("ships"),
		"the time": func(w: Dictionary) -> void: w["time_s"] = "late",
		"an objective": func(w: Dictionary) -> void: w["objectives"]["qualify"] = "perhaps",
		"a route": func(w: Dictionary) -> void: w["routes"]["instructor"]["points"] = [],
		"the lost": func(w: Dictionary) -> void: w["lost"] = {"alpha 3": true},
		"a fact": func(w: Dictionary) -> void: w["facts"]["gate_jumps"] = [],
		"the order": func(w: Dictionary) -> void: w["order"] = 99,
		"a carrier's place": func(w: Dictionary) -> void: w["carriers"][0]["at"] = null,
		"a carrier's class": func(w: Dictionary) -> void: w["carriers"][0]["class"] = "rowing_boat",
		"a carrier's damage": func(w: Dictionary) -> void: w["carriers"][0]["parts"] = {"spine": "gone"},
	}
	for what: String in damages:
		var saved: Dictionary = _saved()
		(damages[what] as Callable).call(saved["tutorial"][0]["checkpoint"]["world"])
		assert_eq(CheckpointStore.save_file(saved, PATH), "")
		assert_eq(CheckpointStore.load_file(PATH), {}, "%s is wrong" % what)


func test_a_checkpoint_of_another_version_of_the_mission_is_dropped() -> void:
	var saved: Dictionary = _saved()
	assert_ne(CheckpointStore.version_of(&"tutorial"), CheckpointStore.version_of(&"civilian_escort"), "each mission has its own")
	for version: Variant in ["of last week", null]:
		saved["tutorial"][0]["version"] = version
		assert_eq(CheckpointStore.save_file(saved, PATH), "")
		assert_eq(CheckpointStore.load_file(PATH), {}, str(version))


# --- a mission's page -----------------------------------------------------------------------------------------------------


func test_the_campaign_lists_missions_alone_and_a_missions_page_its_checkpoints() -> void:
	var page := NewGameSelect.new()
	add_child_autofree(page)
	var missions: Array[Dictionary] = [{"id": &"tutorial", "title": "Tutorial", "briefing": "Fly."},
			{"id": &"civilian_escort", "title": "Civilian escort", "briefing": "Escort."}]
	page.setup_new_game(missions)
	assert_eq(page.option_ids(), [&"tutorial", &"civilian_escort"] as Array[StringName])
	assert_eq(page.title, "Campaign")
	var where := MissionStartSelect.new()
	add_child_autofree(where)
	where.setup_mission_start(page.mission_of(&"tutorial"), _saved(&"tutorial", &"tour")["tutorial"] + _saved()["tutorial"])
	assert_eq(where.title, "Tutorial")
	var texts: Array = where.find_children("*", "Button", true, false).map(func(b: Button) -> String: return b.text)
	assert_eq(texts, ["Start over", "Continue from the raid's start", "Continue from the raid's start", "Back"])
	assert_eq(where.option_ids().map(where.step_of), [&"", &"tour", &"raid"])
	where.focus_first()
	assert_eq(where.focused_option(), where.button_of(&"from_raid"), "on the last part reached")
