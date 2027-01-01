extends ControlsScreenCase
## The mapping pages draw each control as its symbol: the cells, the question about a used one and what is said of a change. The words stay
## in every text, for a screen reader.

const SIZES: Array[int] = [18, 24, 36]
const WINDOW: Vector2 = Vector2(1280.0, 720.0)

var _saved_px: int = 0


func before_each() -> void:
	super.before_each()
	_saved_px = MenuText.body_px()


func after_each() -> void:
	Settings.set_value(MenuText.SETTING, _saved_px)
	MenuText.apply(_saved_px)
	super.after_each()


func _drawn(button: SymbolButton) -> Array:
	var lines: SymbolText = button.layout()
	return lines.symbols().map(func(symbol: Dictionary) -> String: return symbol["id"]) if lines != null else []


func _heading() -> SymbolLabel:
	return screen.get_node(^"%Heading") as SymbolLabel


func test_a_cell_draws_its_control_and_not_set_stays_words() -> void:
	await _open_controls()
	assert_eq(_drawn(screen.cell(InputAdapter.FIRE, 0)), ["pad:a"])
	assert_eq(_cell_text(InputAdapter.FIRE), "A", "a screen reader still says it")
	assert_eq(_drawn(screen.cell(InputAdapter.STRAFE_LEFT, 0)), ["pad:ls:l"])
	assert_eq(_drawn(screen.cell(InputAdapter.FIRE, 1)), [])
	assert_eq(_cell_text(InputAdapter.FIRE, 1), "Not set")
	await _start_capture_on(InputAdapter.FIRE)
	assert_eq([_cell_text(InputAdapter.FIRE), _drawn(screen.cell(InputAdapter.FIRE, 0))], ["Press...", []])
	assert_ne(screen.cell(InputAdapter.FIRE, 0).get_theme_color(&"font_focus_color").a, 0.0, "the words can be read again")
	await _open_controls(ControlsModel.KEYS)
	assert_eq(_drawn(screen.cell(InputAdapter.FIRE, 0)), ["mouse:1"])
	assert_eq(_cell_text(InputAdapter.FIRE), "Left mouse")
	assert_eq(_drawn(screen.cell(InputAdapter.TOGGLE_ASSIST, 0)), ["key:R"])


func test_every_symbol_fits_its_cell_and_a_row_is_as_high_with_one_as_without() -> void:
	for device: StringName in [ControlsModel.PAD, ControlsModel.KEYS]:
		await _open_controls(device)
		for px: int in SIZES:
			Settings.set_value(MenuText.SETTING, px)
			frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
			frame.size = WINDOW
			await wait_process_frames(6)
			var list: Rect2 = (frame.get_node(^"%Scroll") as Control).get_global_rect()
			var heights: Dictionary = {}
			var set_cells: int = 0
			for action: StringName in InputAdapter.ACTIONS:
				for at: int in ControlEdit.PLACES:
					var button: SymbolButton = screen.cell(action, at)
					if button == null:
						continue
					heights[button.get_combined_minimum_size().y] = true  # beside a name of two lines it is higher
					var where: String = "%s, place %d, text %d" % [action, at, px]
					assert_true(button.global_position.x >= list.position.x and button.get_global_rect().end.x <= list.end.x, "%s: in the window" % where)
					var lines: SymbolText = button.layout()
					if lines == null:
						continue
					set_cells += 1
					assert_lte(lines.size.y, button.get_combined_minimum_size().y, "%s: no higher than the cell" % where)
					assert_lte(lines.size.x + button.get_theme_stylebox(&"normal").get_minimum_size().x, button.size.x + 0.5, "%s: nor wider" % where)
			assert_gt(set_cells, 20)
			assert_eq(heights.size(), 1, "%s, text %d: one height of cell, not %s" % [device, px, heights.keys()])


func test_the_question_and_what_is_said_draw_the_control() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_A)
	screen.advance(1.0)
	assert_eq(_heading().text, "A is already used for Fire")
	assert_eq(_heading().layout().symbols()[0]["id"], "pad:a")
	assert_eq(screen._answer_help.layout().symbols()[0]["id"], "pad:a", "what the answer in focus does")
	await _pad(&"ui_accept")
	assert_string_contains(screen.status(), "A now works for Brake")
	assert_eq((frame.get_node(^"%Detail") as SymbolLabel).layout().symbols()[0]["id"], "pad:a", "and the message under the list")


func test_the_cells_follow_the_controllers_layout() -> void:
	await _open_controls()
	Settings.set_value(&"pad_layout", &"playstation")
	await wait_process_frames(2)
	assert_eq(_cell_text(InputAdapter.FIRE), "Cross")
	Settings.set_value(&"pad_layout", &"switch")
	await wait_process_frames(2)
	assert_eq(_cell_text(InputAdapter.FIRE), "B", "the letter at the bottom of that controller")
