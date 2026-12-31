class_name MissionStartSelect
extends ChoiceListScreen
## The page of one mission of the Campaign list, shown once the mission was won or a checkpoint of it reached: its objectives with a tick
## for each done in a won run, then start over, go on from any of the checkpoints, or back to the list. The mission's briefing stays in
## the box beside it.

const START_OVER: StringName = &"start_over"
const OPEN_COLOR: Color = ObjectivesPanel.OPTIONAL_COLOR
const ROW_GAP: int = 10
const MARK_GAP: int = 14
const PART_GAP: int = 22  # between the objectives and the choices

var _steps: Dictionary[StringName, StringName] = {}  # a row that goes on -> the step it begins at


## `mission` is one of `MissionCatalog.entries`, `reached` its entries in `Game.checkpoints`, `won` is `Career.won`.
func setup_mission_start(mission: Dictionary, reached: Array, won: Dictionary = {}) -> void:
	_add_objectives(MissionProgress.objectives(mission, won, reached))
	var briefing: Dictionary = ObjectivesModel.briefing(String(mission["title"]), String(mission["briefing"]))
	var entries: Array[Dictionary] = [{"id": START_OVER, "text": "Start over", "info": briefing}]
	for saved: Dictionary in reached:
		var step: StringName = CheckpointStore.step_of(saved)
		var id := StringName("from_%s" % step)
		_steps[id] = step
		entries.append({"id": id, "text": "Continue from %s" % saved["checkpoint"]["label"], "info": briefing})
	setup(String(mission["title"]), entries)
	add_back_option()
	show_pad = false
	compact = true
	wide_right = true


## The step the row `id` goes on from, or &"" for the mission's start.
func step_of(id: StringName) -> StringName:
	return _steps.get(id, &"")


## The page opens on the last part reached.
func focus_first() -> void:
	focus_option(option_ids().back())


func _add_objectives(objectives: Array[Dictionary]) -> void:
	if objectives.is_empty():
		return
	var part := VBoxContainer.new()
	part.add_theme_constant_override(&"separation", ROW_GAP)
	add_child(part)
	var heading := Label.new()
	heading.text = "OBJECTIVES"
	heading.theme_type_variation = &"Heading"
	part.add_child(heading)
	for objective: Dictionary in objectives:
		var color: Color = ObjectivesPanel.DONE_COLOR if objective["done"] else OPEN_COLOR
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", MARK_GAP)
		part.add_child(row)
		var mark := StateMark.new(&"done" if objective["done"] else &"box", color)
		mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(mark)
		var label := Label.new()
		label.text = objective["text"]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
	var gap := Control.new()
	gap.custom_minimum_size.y = PART_GAP - get_theme_constant(&"separation")
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gap)
