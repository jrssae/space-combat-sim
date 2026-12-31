extends GutTest
## `MissionProgress`: the count on a won mission's row, and the objectives on its own page.

const MISSION: Dictionary = {"id": &"escort", "title": "Escort", "briefing": "Fly.", "objectives": [
		{"id": "ship", "text": "Escort the {civilian} to NAV BETA", "primary": true},
		{"id": "home", "text": "Bring them home", "primary": false},
		{"id": "carrier", "text": "Destroy a raider carrier", "primary": false}]}


func test_only_a_mission_won_has_a_count() -> void:
	assert_eq(MissionProgress.row_text(MISSION, {}), "Escort")
	assert_eq(MissionProgress.row_text(MISSION, {"escort": PackedStringArray(["ship", "home"])}), "Escort \u00b7 2 of 3 objectives")
	assert_false(MissionProgress.all_done(MISSION, {"escort": PackedStringArray(["ship", "home"])}))
	assert_true(MissionProgress.all_done(MISSION, {"escort": PackedStringArray(["ship", "home", "carrier"])}))


func test_the_count_goes_by_the_ids_the_mission_has_now() -> void:
	var won: Dictionary = {"escort": PackedStringArray(["ship", "an_old_one"])}
	assert_eq(MissionProgress.count(MISSION, won["escort"]), Vector2i(1, 3), "one that is gone does not count")
	var single: Dictionary = {"id": &"escort", "title": "Escort", "objectives": [{"id": "ship", "text": "Another text"}]}
	assert_eq(MissionProgress.row_text(single, won), "Escort \u00b7 1 of 1 objective")


func test_the_page_names_no_objective_the_player_has_not_met() -> void:
	var reached: Array = [{"checkpoint": {"world": {"objectives": {"ship": "active", "home": "active", "carrier": "hidden"}}}}]
	assert_eq(MissionProgress.objectives(MISSION, {}, []), [] as Array[Dictionary])
	assert_eq(MissionProgress.objectives(MISSION, {}, reached), [{"text": "Escort the civilian to NAV BETA", "done": false},
			{"text": "Bring them home (optional)", "done": false}] as Array[Dictionary])
	var rows: Array[Dictionary] = MissionProgress.objectives(MISSION, {"escort": PackedStringArray(["ship"])}, [])
	assert_eq(rows.map(func(row: Dictionary) -> bool: return row["done"]), [true, false, false], "a win's debrief has named them all")


func test_every_mission_in_the_game_reads_well() -> void:
	for mission: Dictionary in MissionCatalog.entries():
		assert_gt((mission["objectives"] as Array).size(), 0, String(mission["id"]))
		for row: Dictionary in MissionProgress.objectives(mission, {String(mission["id"]): PackedStringArray()}, []):
			assert_false(String(row["text"]).contains("{"), row["text"])
