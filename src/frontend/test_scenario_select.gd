class_name TestScenarioSelect
extends ChoiceListScreen
## The Test scenarios list: every scenario of `data/scenarios/` that is not a mission (`MissionCatalog.test_scenarios`), the arenas,
## showcases and docking drills built for testing. The highlighted entry's description shows in a box beside the list, as the
## Campaign list shows a mission's briefing.


## `scenarios` are `MissionCatalog.test_scenarios`.
func setup_test_scenarios(scenarios: Array[Dictionary]) -> void:
	var entries: Array[Dictionary] = []
	for scenario: Dictionary in scenarios:
		entries.append({"id": scenario["id"], "text": scenario["title"],
				"info": ObjectivesModel.briefing(String(scenario["title"]), String(scenario["description"]), "SCENARIO")})
	setup("Test scenarios", entries)
	add_back_option()
	show_pad = false  # the text sits in a box of its own beside the list
	compact = true
	wide_right = true
