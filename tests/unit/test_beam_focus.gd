extends GutTest
## What a hull's data must say of its emitters and their meeting point (`BeamFocus`), and of its parts with two poses
## (`CapitalPosedPart.problem_of`), before the game builds it.

const PosedHull = preload("res://tests/fixtures/posed_hull.gd")

var hull: CapitalSections = null


func before_all() -> void:
	hull = CapitalSections.from_manifest(MeshAssets.read_manifest(PosedHull.ASSET))
	assert_true(hull.valid, "run scripts/gen_assets.sh, then import")


func test_four_emitters_and_their_meeting_point_are_read() -> void:
	var focus: BeamFocus = BeamFocus.of_hardpoints(PosedHull.focus_entries(), hull)
	assert_eq(focus.error, "")
	assert_eq(focus.names, PackedStringArray(["emitter_1", "emitter_2", "emitter_3", "emitter_4"]))
	assert_eq(focus.positions[3], Vector3(-8.0, -5.0, -150.0))
	assert_eq(focus.forwards[0], Vector3.FORWARD)
	assert_eq(focus.sections[0], "bow")
	assert_eq(focus.meeting_name, "meeting")
	assert_eq(focus.meeting_point, Vector3(0.0, 0.0, -150.0))


func test_a_hull_with_neither_has_no_focus() -> void:
	assert_null(BeamFocus.of_hardpoints({"weapons": []}, hull))


func test_each_broken_entry_is_named() -> void:
	var cases: Dictionary = {
		"must list": func(e: Dictionary) -> void: e["emitters"] = (e["emitters"] as Array).slice(0, 1),
		"meeting_point needs": func(e: Dictionary) -> void: e.erase("meeting_point"),
		"must list 2": func(e: Dictionary) -> void: e.erase("emitters"),
		"a name each": func(e: Dictionary) -> void: e["emitters"][1]["name"] = "emitter_1",
		"emitter_2 needs a position": func(e: Dictionary) -> void: e["emitters"][1]["position"] = [1.0, 2.0],
		"emitter_3 needs a position": func(e: Dictionary) -> void: e["emitters"][2]["forward"] = [0.0, 0.0, 0.0],
		"emitter_4 must name a section": func(e: Dictionary) -> void: e["emitters"][3]["section"] = "nowhere",
		"does not turn": func(e: Dictionary) -> void: e["emitters"][3]["section"] = "habitat",
		"emitter_2 stands on another": func(e: Dictionary) -> void: e["emitters"][1]["position"] = e["emitters"][0]["position"],
		"a name of its own": func(e: Dictionary) -> void: e["meeting_point"]["name"] = "emitter_1",
		"stands on an emitter": func(e: Dictionary) -> void: e["meeting_point"]["position"] = e["emitters"][0]["position"],
	}
	for words: String in cases:
		var entries: Dictionary = PosedHull.focus_entries()
		(cases[words] as Callable).call(entries)
		var found: String = BeamFocus.of_hardpoints(entries, hull).error
		assert_true(found.contains(words), "%s: %s" % [words, found])


func test_a_part_with_two_poses_says_how_far_and_how_long() -> void:
	var good: Dictionary = {"pivot": [0.0, 0.0, 0.0], "axis": [1.0, 0.0, 0.0], "spin_rad_s": 0.0, "swing": {"closed_deg": -40.0, "move_s": 4.0}}
	assert_eq(CapitalPosedPart.problem_of({"hull": {}, "leaf": good, "drum": {"spin_rad_s": 0.2}}), "")
	var cases: Dictionary = {
		"closed_deg": {"swing": {"move_s": 4.0}}, "180 degrees": {"swing": {"closed_deg": 270.0, "move_s": 4.0}},
		"move_s": {"swing": {"closed_deg": 40.0}}, "a swing and a spin": {"spin_rad_s": 0.2}, "no axis": {"axis": [0.0, 0.0, 0.0]},
		"leaf.swing": {"swing": "open"},
	}
	for words: String in cases:
		var found: String = CapitalPosedPart.problem_of({"leaf": good.merged(cases[words], true)})
		assert_true(found.contains(words), "%s: %s" % [words, found])
	assert_string_contains(CapitalPosedPart.problem_of({"hull": good}), "no axis")
