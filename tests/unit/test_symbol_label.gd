extends GutTest
## `SymbolLabel`: a menu's line draws the symbols of the controls it names, as wide as its box and as high as it needs, and reads as words.

const LINE: String = "Hold %s to open the target menu."

var _layout: StringName = &""
var _label: SymbolLabel = null


func before_each() -> void:
	_layout = PadLayout.active
	PadLayout.active = PadLayout.XBOX_360
	_label = SymbolLabel.new()
	add_child_autofree(_label)
	_label.size = Vector2(900.0, 10.0)


func after_each() -> void:
	PadLayout.active = _layout


func test_a_plain_line_is_the_engines_own() -> void:
	_label.say("Shuts the game.")
	assert_null(_label.layout())
	assert_eq([_label.text, _label.visible_characters, _label.autowrap_mode], ["Shuts the game.", -1, TextServer.AUTOWRAP_WORD_SMART])


func test_a_line_with_a_control_draws_it_and_reads_as_words() -> void:
	_label.say(LINE % ControlSymbols.mark("pad:b"))
	assert_eq(_label.text, "Hold B to open the target menu.", "for a screen reader")
	assert_eq(_label.visible_characters, 0, "the engine draws none of it")
	assert_eq(_label.layout().symbols()[0]["id"], "pad:b")
	assert_eq(_label.custom_minimum_size.y, _label.layout().size.y)
	_label.say("Shuts the game.")
	assert_eq([_label.visible_characters, _label.custom_minimum_size.y], [-1, 0.0], "and plain again")


func test_it_wraps_to_its_box_at_every_size() -> void:
	_label.say(LINE % ControlSymbols.key("PAGE UP"))
	for px: int in [18, 24, 36]:
		_label.add_theme_font_size_override(&"font_size", px)
		_label.size.x = 900.0
		var one: float = _label.custom_minimum_size.y
		_label.size.x = 200.0
		await wait_process_frames(2)
		assert_gt(_label.custom_minimum_size.y, one, "%d px: more lines" % px)
		assert_lte(_label.layout().size.x, 200.0, "%d px" % px)
		assert_gte(_label.size.y, _label.layout().size.y, "%d px: all of it shows" % px)
		assert_lt(_label.get_minimum_size().x, 200.0, "%d px: its box may be narrow" % px)


func test_it_is_never_lower_than_it_is_told() -> void:
	_label.least_height = 300.0
	_label.say(LINE % ControlSymbols.mark("pad:b"))
	assert_eq(_label.custom_minimum_size.y, 300.0)
	_label.say("")
	assert_eq(_label.custom_minimum_size.y, 300.0)
