class_name NewGameSelect
extends ChoiceListScreen
## The New game list (M5-T45): the missions of the `MissionCatalog`. The scenarios built for testing are on the Test scenarios page
## (`TestScenarioSelect`). The highlighted mission's briefing shows in a box beside the list.


## `missions` are `MissionCatalog.entries`.
func setup_new_game(missions: Array[Dictionary]) -> void:
	var entries: Array[Dictionary] = []
	for mission: Dictionary in missions:
		entries.append({"id": mission["id"], "text": mission["title"],
				"info": ObjectivesModel.briefing(String(mission["title"]), String(mission["briefing"]))})
	setup("New game", entries)
	add_back_option()
	show_pad = false  # the text sits in a box of its own beside the list
	compact = true
	wide_right = true
