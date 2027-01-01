class_name MappingLines
extends RefCounted
## How a mapping page's list is laid out (`ControlsScreen`): its lines, top first, each with its controls from left to right, and
## where each group starts. It links the focus, jumps between the groups, and gives every column one width.

const COLUMNS: int = 3  # the primary control, the alternate, and Reset
## An action's name is at most this wide with the default text, so its controls stand near it in a wide window.
const NAME_WIDTH: float = 540.0

var lines: Array[Array] = []
var _starts: Array[Dictionary] = []  # {line, heading}
var _cells: Array[Button] = []


func clear() -> void:
	lines.clear()
	_starts.clear()
	_cells.clear()


## Adds an action's line: its buttons of every column, of which the focus reaches the first `reached`.
func add_cells(cells: Array[Button], reached: int) -> void:
	_cells.append_array(cells)
	lines.append(cells.slice(0, reached))


## How wide a name is where there is room; the rows keep what is over at their end.
static func name_width() -> float:
	return ceilf(MenuText.scaled(NAME_WIDTH))


## An action's row on the page: its name, then its buttons.
static func row_of(title: String, cells: Array[Button]) -> MenuRow:
	var row := MenuRow.new()
	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.line.add_child(MenuRow.held(label))
	for button: Button in cells:
		button.reparent(row.line, false)
		row.watch(button)
	return row


## The next line is the first of a group, under `heading` (null: a group without a name).
func start_group(heading: Control) -> void:
	_starts.append({"line": lines.size(), "heading": heading})


func line_of(control: Control) -> int:
	for i: int in lines.size():
		if lines[i].has(control):
			return i
	return 0


## The first control of every line, top first.
func first_column() -> Array[Control]:
	var out: Array[Control] = []
	for line: Array in lines:
		out.append(line[0])
	return out


## Whether `control` stands in the first line (`by` -1) or the last (1).
func at_end(control: Control, by: int) -> bool:
	return not lines.is_empty() and lines[0 if by < 0 else -1].has(control)


## The start of the next group from `line` on (`by` 1) or of the one before (-1), round at the ends: {control, heading}.
func group_from(line: int, by: int) -> Dictionary:
	var at: int = 0
	for i: int in _starts.size():
		if int(_starts[i]["line"]) <= line:
			at = i
	var to: Dictionary = _starts[posmod(at + by, _starts.size())]
	return {"control": lines[to["line"]][0], "heading": to["heading"]}


## Which way a pressed `event` jumps between the groups: LB or Page Up -1, RB or Page Down 1, anything else 0.
static func jump_for(event: InputEvent) -> int:
	var pad := event as InputEventJoypadButton
	if event.is_action_pressed(&"ui_page_up", true) or (pad != null and pad.button_index == JOY_BUTTON_LEFT_SHOULDER):
		return -1
	return 1 if event.is_action_pressed(&"ui_page_down", true) or (pad != null and pad.button_index == JOY_BUTTON_RIGHT_SHOULDER) else 0


## Up and down keep to their column, round at the ends; left and right walk a line's controls.
func link() -> void:
	for i: int in lines.size():
		var line: Array = lines[i]
		var above: Array = lines[ListWrap.move(i, -1, lines.size())]
		var below: Array = lines[ListWrap.move(i, 1, lines.size())]
		for c: int in line.size():
			var control: Control = line[c]
			control.focus_neighbor_top = control.get_path_to(above[mini(c, above.size() - 1)])
			control.focus_neighbor_bottom = control.get_path_to(below[mini(c, below.size() - 1)])
			control.focus_neighbor_left = control.get_path_to(line[maxi(c - 1, 0)])
			control.focus_neighbor_right = control.get_path_to(line[mini(c + 1, line.size() - 1)])


## A group's name, over the titles of its columns.
static func heading(text: String, columns: Array[String]) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", MenuRow.PART_GAP)
	for part: String in [text.to_upper()] + columns:
		var label := Label.new()
		label.text = part
		label.theme_type_variation = &"Heading" if line.get_child_count() == 0 else &"Small"
		label.custom_minimum_size.y = SettingsScreen.HEADING_HEIGHT
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		if line.get_child_count() == 0:
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_child(MenuRow.held(label) if line.get_child_count() == 0 else label)
	return line


## Gives every control the width of the widest in its column, the primary and the alternate the same, and the titles over them too. The
## controls of `settings`, the mouse's rows on the same page, start at the same column.
func even_out(settings: SettingsScreen = null) -> void:
	var widest: PackedFloat32Array = [0.0, 0.0, 0.0]
	for cell: Button in _cells:
		cell.custom_minimum_size.x = 0.0  # the text may have become smaller
	for i: int in _cells.size():
		widest[i % COLUMNS] = maxf(widest[i % COLUMNS], (_cells[i] as SymbolButton).needed_width() if _cells[i] is SymbolButton else _cells[i].get_combined_minimum_size().x)
	widest[0] = maxf(widest[0], widest[1])
	widest[1] = widest[0]
	for i: int in _cells.size():
		_cells[i].custom_minimum_size.x = widest[i % COLUMNS]
		if i % COLUMNS == 0:
			(_cells[i].get_parent().get_child(0) as Control).custom_maximum_size.x = name_width()
	for start: Dictionary in _starts:
		var titles: Control = start["heading"]
		if titles != null:
			var edges: StyleBox = titles.get_theme_stylebox(&"panel", &"Row")  # the rows' own, which a heading has not
			(titles.get_child(0) as Control).custom_maximum_size.x = name_width() + edges.get_margin(SIDE_LEFT)
			for c: int in COLUMNS:
				(titles.get_child(c + 1) as Control).custom_minimum_size.x = widest[c] + (edges.get_margin(SIDE_RIGHT) if c == COLUMNS - 1 else 0.0)
	if settings != null:
		settings.line_up(widest[0] + widest[1] + widest[2] + MenuRow.PART_GAP * (COLUMNS - 1))
