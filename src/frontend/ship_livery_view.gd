class_name ShipLiveryView
extends VBoxContainer
## The ship list's pictures of the highlighted ship: its turning wireframe and, for a ship with more than one livery, the painted
## hull from above to the left of it with the livery's name, and under them how to change it. The two arrows of that line can be
## clicked.

signal step_asked(by: int)

const INSTRUCTION: String = "CHANGE LIVERY"
## The keys and the pad's controls that change it (`ShipListScreen.LIVERY_STEPS`; the stick's left and right are the D-pad's).
const CONTROLS: String = "Left and Right arrow keys, D-pad left and right, or left stick"
const ARROW_SIZE: Vector2 = Vector2(38.0, 34.0)

var wire: ShipWireView = null
var paint: ShipPaintView = null

var _views: HBoxContainer = null
var _painted: VBoxContainer = null
var _name: Label = null
var _instruction: HBoxContainer = null
var _help: PanelContainer = null
var _controls: Label = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	process_mode = Node.PROCESS_MODE_ALWAYS
	_views = HBoxContainer.new()
	add_child(_views)
	_painted = VBoxContainer.new()
	_painted.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_views.add_child(_painted)
	paint = ShipPaintView.new()
	_painted.add_child(paint)
	_name = Label.new()
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_painted.add_child(_name)
	wire = ShipWireView.new()
	_views.add_child(wire)
	_help = PanelContainer.new()
	_help.add_theme_stylebox_override(&"panel", ObjectivesPanel.spacing(Vector2(ObjectivesPanel.TEXT_PAD, ObjectivesPanel.TEXT_PAD)))
	add_child(_help)
	var help := VBoxContainer.new()
	_help.add_child(help)
	_instruction = HBoxContainer.new()
	help.add_child(_instruction)
	_instruction.add_child(_arrow(-1))
	_instruction.add_child(_arrow(1))
	var words := Label.new()
	words.text = INSTRUCTION
	words.theme_type_variation = &"Instruction"
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_instruction.add_child(words)
	_controls = Label.new()
	_controls.text = CONTROLS
	_controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_controls.theme_type_variation = ObjectivesPanel.HINT_VARIATION
	help.add_child(_controls)
	show_ship(&"", "")


## Shows `type` in livery `key`; with "" (a ship with no choice) the wireframe alone.
func show_ship(type: StringName, key: String) -> void:
	var choice: bool = not key.is_empty()
	_painted.visible = choice
	_help.visible = choice
	wire.tall = choice
	_name.text = FreeFlightLivery.display_name(type, key)
	paint.show_livery(type, FreeFlightLivery.paint(type, key))
	if wire.type != type:
		wire.show_type(type)


## The most height the panel has for these views: the pictures get what the lines under them leave.
func fit_height(room: float) -> void:
	wire.fit_height(room - (get_combined_minimum_size().y - _views.get_combined_minimum_size().y))


## Its height with every line it has.
func whole_height() -> float:
	var gap: int = (_controls.get_parent() as Control).get_theme_constant(&"separation")
	return get_combined_minimum_size().y + (0.0 if _controls.visible else _controls.get_combined_minimum_size().y + gap)


## Leaves out the line that names the controls, for a panel with little room: the arrows still say what it does.
func leave_out(out: bool) -> void:
	if _controls.visible == out:
		_controls.visible = not out


## The livery's name as shown, "" for a ship with no choice.
func livery_name() -> String:
	return _name.text


## Whether the line that says how to change the livery shows.
func instructs() -> bool:
	return _help.visible


## The arrow that steps `by` (-1 left, 1 right).
func arrow(by: int) -> Button:
	return _instruction.get_child(0 if by < 0 else 1) as Button


# An arrow drawn as a triangle (the menu's fonts have none). It never takes the focus, which stays on the list.
func _arrow(by: int) -> Button:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = ARROW_SIZE
	button.pressed.connect(func() -> void: step_asked.emit(by))
	button.draw.connect(func() -> void:
		var middle: Vector2 = button.size * 0.5
		var tip := Vector2(11.0 * by, 0.0)
		var back := Vector2(-9.0 * by, 12.0)
		var color: Color = get_theme_color(&"font_color", &"Instruction")
		button.draw_colored_polygon(PackedVector2Array([middle + tip, middle + back, middle + Vector2(back.x, -back.y)]), color))
	return button
