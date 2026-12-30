class_name NewGameSelect
extends ChoiceListScreen
## The New game list (M5-T45): the missions of the `MissionCatalog`, and under a mission left at a checkpoint "Continue from" it.
## The scenarios built for testing are on the Test scenarios page (`TestScenarioSelect`). The highlighted mission's briefing shows
## in a box beside the list.

var _continues: Dictionary = {}  # a Continue entry's id -> its mission's


## `missions` are `MissionCatalog.entries`; `checkpoints` are `Game.checkpoints`.
func setup_new_game(missions: Array[Dictionary], checkpoints: Dictionary = {}) -> void:
	var entries: Array[Dictionary] = []
	for mission: Dictionary in missions:
		var briefing: Dictionary = ObjectivesModel.briefing(String(mission["title"]), String(mission["briefing"]))
		entries.append({"id": mission["id"], "text": mission["title"], "info": briefing})
		var saved: Dictionary = checkpoints.get(String(mission["id"]), {})
		if not saved.is_empty():
			var id := StringName("continue_%s" % mission["id"])
			_continues[id] = mission["id"]
			entries.append({"id": id, "text": "Continue from %s" % (saved["checkpoint"] as Dictionary)["label"], "info": briefing})
	setup("New game", entries)
	add_back_option()
	show_pad = false  # the text sits in a box of its own beside the list
	compact = true
	wide_right = true


## The mission the entry `id` continues, or &"" for one that starts afresh.
func continued(id: StringName) -> StringName:
	return _continues.get(id, &"")
