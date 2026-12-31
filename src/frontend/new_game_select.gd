class_name NewGameSelect
extends ChoiceListScreen
## The Campaign list (M5-T45): the missions of the `MissionCatalog`, one row each. A mission with checkpoints reached opens a page of
## its own once picked (`MissionStartSelect`), and so does one that was won, which has a check mark and the count of its objectives. The scenarios built for testing are on the Test scenarios page (`TestScenarioSelect`).
## The highlighted mission's briefing shows in a box beside the list.

const TITLE: String = "Campaign"
const WON_COLOR := Color(0.5, 0.88, 0.6, 0.75)
const ALL_DONE_COLOR := Color(0.95, 1.0, 0.96)
const ALL_DONE_STROKE: float = 0.17  # of the mark's size; bolder than the usual one

var _missions: Dictionary[StringName, Dictionary] = {}


## `missions` are `MissionCatalog.entries`, `won` is `Career.won`.
func setup_new_game(missions: Array[Dictionary], won: Dictionary = {}) -> void:
	var entries: Array[Dictionary] = []
	for mission: Dictionary in missions:
		_missions[mission["id"]] = mission
		entries.append({"id": mission["id"], "text": MissionProgress.row_text(mission, won),
				"info": ObjectivesModel.briefing(String(mission["title"]), String(mission["briefing"]))})
	setup(TITLE, entries)
	if missions.any(func(mission: Dictionary) -> bool: return won.has(String(mission["id"]))):
		for mission: Dictionary in missions:
			_mark(button_of(mission["id"]), won.has(String(mission["id"])), MissionProgress.all_done(mission, won))
	add_back_option()
	show_pad = false  # the text sits in a box of its own beside the list
	compact = true
	wide_right = true


## The mission of the row `id`, as it was given.
func mission_of(id: StringName) -> Dictionary:
	return _missions.get(id, {})


# The check mark of a mission won, brighter with every objective done; the others keep its room, so all titles start in one line.
func _mark(button: Button, is_won: bool, all: bool) -> void:
	BackArrow.put_picture(button, StateMark.picture(&"done" if is_won else &"", ALL_DONE_STROKE if all else StateMark.STROKE_SHARE))
	for state: String in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_color_override(StringName("icon_%s_color" % state), ALL_DONE_COLOR if all else WON_COLOR)
