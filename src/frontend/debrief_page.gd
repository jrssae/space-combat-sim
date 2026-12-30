class_name DebriefPage
extends ChoiceListScreen
## The debrief's one page (architecture §18.7): over the whole window, the verdict as its title, then the mission and why it ended,
## the objectives with the mission's notes on the left and the results as a table on the right, and the choices in one row at the
## bottom. A long middle scrolls and the choices stay in place.

const WON_COLOR: Color = Color(0.7, 1.0, 0.78)
const LOST_COLOR: Color = Color(1.0, 0.5, 0.44)
const STATE_COLORS: Dictionary[StringName, Color] = {&"done": ObjectivesPanel.DONE_COLOR, &"failed": ObjectivesPanel.FAILED_COLOR}
const OPEN_COLOR: Color = ObjectivesPanel.OPTIONAL_COLOR
const COLUMN_GAP: int = 72
const PART_SPACE: float = 14.0  # above the second part of a column
const OBJECTIVES_SHARE: float = 2.2  # of the width, to the results' 1

var _choices: HFlowContainer = null
var _text: ScrollText = null
var _hint: Label = null


func setup_debrief(model: DebriefModel) -> void:
	setup(model.headline(), model.options())
	full_page = true
	show_pad = false
	show_right = false
	title_color = WON_COLOR if model.success else LOST_COLOR
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 10)
	if not model.title.is_empty():
		_label(self, model.title, &"Headline")
	if not model.reason_text().is_empty():
		_label(self, model.reason_text())
	add_child(HSeparator.new())
	_text = ScrollText.new()
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_text)
	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override(&"separation", COLUMN_GAP)
	_text.add_child(columns)
	_fill_left(_column(columns, OBJECTIVES_SHARE), model)
	_fill_results(_column(columns, 1.0), model)
	_hint = _label(self, "", &"Small")
	_hint.add_theme_color_override(&"font_color", OPEN_COLOR)
	_choices = HFlowContainer.new()
	_choices.add_theme_constant_override(&"h_separation", 16)
	_choices.add_theme_constant_override(&"v_separation", 10)
	add_child(_choices)
	for id: StringName in option_ids():
		button_of(id).reparent(_choices, false)


func text_area() -> ScrollText:
	return _text


## The choices stand side by side, so left and right walk them; up and down do too, as in every other menu.
func link_rows() -> void:
	var column: Array[Control] = focus_column()
	for i: int in column.size():
		var before: NodePath = column[i].get_path_to(column[ListWrap.move(i, -1, column.size())])
		var after: NodePath = column[i].get_path_to(column[ListWrap.move(i, 1, column.size())])
		column[i].focus_neighbor_left = before
		column[i].focus_neighbor_top = before
		column[i].focus_neighbor_right = after
		column[i].focus_neighbor_bottom = after


## Every text on the page above the choices, top first, for tests.
func shown_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for label: Node in find_children("*", "Label", true, false):
		out.append((label as Label).text)
	return out


func _process(_delta: float) -> void:
	if _hint != null:  # its line keeps its room, so the text does not move when it comes and goes
		_hint.text = ScrollText.HINT % text_keys() if _text.can_scroll() else ""


func _fill_left(column: VBoxContainer, model: DebriefModel) -> void:
	if not model.objectives.is_empty():
		_label(column, "OBJECTIVES", &"Heading")
		var grid: GridContainer = _grid(column)
		for row: Dictionary in model.objectives:
			var word: Label = _label(grid, String(row["state_text"]).to_upper(), &"", false)
			word.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			word.add_theme_color_override(&"font_color", STATE_COLORS.get(row["state"], OPEN_COLOR))
			_label(grid, String(row["text"]) if row["primary"] else "%s (optional)" % row["text"])
	if not model.extra_lines.is_empty():
		var space := Control.new()
		space.custom_minimum_size.y = PART_SPACE
		column.add_child(space)
		_label(column, "NOTES", &"Heading")
		for line: String in model.extra_lines:
			_label(column, line)


func _fill_results(column: VBoxContainer, model: DebriefModel) -> void:
	_label(column, "RESULTS", &"Heading")
	var grid: GridContainer = _grid(column)
	for row: PackedStringArray in model.results():
		_label(grid, row[0])
		_label(grid, row[1], &"", false).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


static func _column(into: Container, share: float) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = share
	column.add_theme_constant_override(&"separation", 10)
	into.add_child(column)
	return column


static func _grid(into: Container) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 28)
	grid.add_theme_constant_override(&"v_separation", 8)
	into.add_child(grid)
	return grid


# A line of text; one that `fills` takes the width left and wraps.
static func _label(into: Container, text: String, variation: StringName = &"", fills: bool = true) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	if fills:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	into.add_child(label)
	return label
