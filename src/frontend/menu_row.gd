class_name MenuRow
extends PanelContainer
## A menu line of several parts (a name, a slider, a value) that lights as a whole while the control in it has the focus, and
## takes the focus when the mouse moves over any of it.

## How much of a row that changes nothing now shows.
const DIM: float = 0.45
const PART_GAP: int = 16  # between two parts

## The parts, side by side.
var line: HBoxContainer = null

var _watched: Array[Control] = []


func _init() -> void:
	theme_type_variation = &"Row"
	mouse_filter = Control.MOUSE_FILTER_PASS
	line = HBoxContainer.new()
	line.add_theme_constant_override(&"separation", PART_GAP)
	add_child(line)


## `control` in a box that takes the room there is up to its maximum width, set later. A text that wraps cannot have the maximum itself: the
## engine then measures it on one line for a moment, which pushes the page out of its window.
static func held(control: Control) -> MarginContainer:
	var box := MarginContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.propagate_maximum_size = false
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(control)
	return box


## The row `control` is in, or null.
static func of(control: Control) -> MenuRow:
	var at: Node = control
	while at is Control and not at is MenuRow:
		at = at.get_parent()
	return at as MenuRow


## `control`, one of the parts, has the focus of the row.
func watch(control: Control) -> void:
	_watched.append(control)
	control.focus_entered.connect(_light)
	control.focus_exited.connect(_light)
	if _watched.size() == 1:
		MenuScreen.focus_on_motion(self, control)


## Grays the row out: it can be read and focused, but changes nothing now.
func set_dim(dim: bool) -> void:
	modulate.a = DIM if dim else 1.0


func is_dim() -> bool:
	return modulate.a < 1.0


# Every row is as tall as one with a button in it, so a list of sliders and buttons keeps one step.
func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and line != null:
		var text: float = get_theme_font(&"font", &"Button").get_height(get_theme_font_size(&"font_size", &"Button"))
		line.custom_minimum_size.y = text + get_theme_stylebox(&"normal", &"Button").get_minimum_size().y


func _light() -> void:
	var lit: bool = _watched.any(func(control: Control) -> bool: return control.has_focus())
	theme_type_variation = &"RowFocus" if lit else &"Row"
