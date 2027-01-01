class_name DebriefPage
extends ChoiceListScreen
## The debrief's one page (architecture §18.7): one box in the middle of the window, the verdict as a banner over its width, then the mission and
## why it ended, the objectives with the mission's notes on the left and the results as a table on the right, and the choices in one
## row at the bottom. A long middle scrolls and the choices stay in place. After the loss of Babylon 5 the middle holds one text alone.

const WON_COLOR: Color = Color(0.7, 1.0, 0.78)
const LOST_COLOR: Color = Color(1.0, 0.5, 0.44)
const STATE_COLORS: Dictionary[StringName, Color] = {&"done": ObjectivesPanel.DONE_COLOR, &"failed": ObjectivesPanel.FAILED_COLOR}
const OPEN_COLOR: Color = ObjectivesPanel.OPTIONAL_COLOR
const COLUMN_GAP: int = 72
const SECTION_GAP: int = 22  # between the page's parts
const COLUMN_SECTION_GAP: int = 34  # between the parts of a column
const PART_GAP: int = 10  # between a part's heading and its rows, and between those
const MARK_GAP: int = 14

var _banner: VerdictBanner = null
var _choices: HFlowContainer = null
var _text: ScrollText = null
var _hint: SymbolLabel = null


func setup_debrief(model: DebriefModel) -> void:
	setup(model.headline(), model.options())
	full_page = true
	show_pad = false
	show_right = false
	own_title = true
	add_theme_constant_override(&"separation", SECTION_GAP)
	_banner = VerdictBanner.new(title, model.success)
	add_child(_banner)
	move_child(_banner, 0)
	if not model.station_lost:
		var head: VBoxContainer = _column(self, PART_GAP)
		if not model.title.is_empty():
			_label(head, model.title, &"Headline")
		if not model.reason_text().is_empty():
			_label(head, model.reason_text())
		add_child(HSeparator.new())
	_text = ScrollText.new()
	add_child(_text)
	if model.station_lost:
		_label(_text, DebriefModel.TEXT_STATION_LOST, &"Headline").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		_fill(model)
	_fill_foot()


# The middle: the objectives and notes on the left, the results on the right.
func _fill(model: DebriefModel) -> void:
	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override(&"separation", COLUMN_GAP)
	_text.add_child(columns)
	_fill_left(_column(columns, COLUMN_SECTION_GAP), model)
	var right: VBoxContainer = _column(columns, PART_GAP)
	right.size_flags_horizontal = Control.SIZE_FILL
	_fill_results(right, model)


# Under it: the scroll's hint and the choices.
func _fill_foot() -> void:
	_hint = SymbolLabel.new()
	_hint.theme_type_variation = &"Small"
	add_child(_hint)
	_hint.add_theme_color_override(&"font_color", OPEN_COLOR)
	_hint.visible = false
	device_changed()
	_text.get_v_scroll_bar().changed.connect(_show_hint, CONNECT_DEFERRED)
	_choices = HFlowContainer.new()
	_choices.add_theme_constant_override(&"h_separation", 16)
	_choices.add_theme_constant_override(&"v_separation", 10)
	add_child(_choices)
	for id: StringName in option_ids():
		button_of(id).autowrap_mode = TextServer.AUTOWRAP_OFF  # side by side, each as wide as its text
		button_of(id).reparent(_choices, false)


func banner() -> VerdictBanner:
	return _banner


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


func device_changed() -> void:
	if _hint != null:
		_hint.say(ScrollText.hint(text_keys()))


# The middle's length or room changed.
func _show_hint() -> void:
	_hint.visible = _text.can_scroll()


func _fill_left(column: VBoxContainer, model: DebriefModel) -> void:
	if not model.objectives.is_empty():
		var part: VBoxContainer = _column(column, PART_GAP)
		_label(part, "OBJECTIVES", &"Heading")
		for objective: Dictionary in model.objectives:
			var color: Color = STATE_COLORS.get(objective["state"], OPEN_COLOR)
			var row := HBoxContainer.new()
			row.add_theme_constant_override(&"separation", MARK_GAP)
			part.add_child(row)
			var mark := StateMark.new(objective["state"], color)
			mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			row.add_child(mark)
			var words: VBoxContainer = _column(row, 0)
			_label(words, objective["text"])
			_label(words, DebriefModel.state_line(objective)).add_theme_color_override(&"font_color", color)
	if not model.extra_lines.is_empty():
		var part: VBoxContainer = _column(column, PART_GAP)
		_label(part, "NOTES", &"Heading")
		for line: String in model.extra_lines:
			_label(part, line)


func _fill_results(column: VBoxContainer, model: DebriefModel) -> void:
	_label(column, "RESULTS", &"Heading", false)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 28)
	grid.add_theme_constant_override(&"v_separation", PART_GAP)
	column.add_child(grid)
	for row: PackedStringArray in model.results():
		_label(grid, row[0], &"", false).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label(grid, row[1], &"", false).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if not model.shots_text().is_empty():
		var shots: Label = _label(column, model.shots_text(), &"", false)
		shots.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		shots.add_theme_color_override(&"font_color", OPEN_COLOR)


static func _column(into: Container, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override(&"separation", gap)
	into.add_child(column)
	return column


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
