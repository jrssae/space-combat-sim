extends GutTest
## `SymbolText` and `ControlGlyph`: a symbol stands in a line like a word, wraps with it and never touches the lines round it.

const SIZES: Array[int] = [13, 18, 26, 36, 52]
const IDS: Array[String] = ["pad:a", "pad:lb", "pad:rt", "pad:dpad:u", "pad:ls", "pad:ls:l", "pad:rs:ud", "pad:rs:x", "pad:l3", "pad:back",
		"pad:start", "key:W", "key:NUMPAD ENTER", "key:LEFT", "mouse:1", "mouse:4", "mouse:wheel:d", "mouse:move"]

var font: Font = null


func before_all() -> void:
	font = GameFonts.body()


func before_each() -> void:
	PadLayout.active = PadLayout.XBOX_360


func after_all() -> void:
	PadLayout.active = PadLayout.XBOX_360
	ControlGlyph.moving = true


func _mark(id: String) -> String:
	return ControlSymbols.mark(id)


func test_a_symbol_stands_between_its_words() -> void:
	for px: int in SIZES:
		var before: float = GameFonts.line_width(font, "Tap ", px)
		var text: SymbolText = SymbolText.of(font, "Tap %s now." % _mark("pad:x"), px)
		var box: Rect2 = text.symbols()[0]["rect"]
		assert_almost_eq(box.position.x, before, 0.01, "%d px: after the word" % px)
		assert_almost_eq(text.size.x, before + box.size.x + GameFonts.line_width(font, " now.", px), 0.01, "%d px: and the rest after it" % px)
		assert_almost_eq(box.get_center().y, -ControlGlyph.CAP_HEIGHT * 0.5 * px, 0.01, "%d px: level with the capitals" % px)


func test_it_wraps_like_a_word_with_its_full_stop() -> void:
	var text: String = "Hold %s." % _mark("key:NUMPAD ENTER")
	var wide: float = SymbolText.of(font, text, 26).size.x
	assert_eq(SymbolText.of(font, text, 26, wide + 1.0).line_count, 1)
	var wrapped: SymbolText = SymbolText.of(font, text, 26, wide - 1.0)
	assert_eq(wrapped.line_count, 2, "the full stop takes the symbol with it")
	assert_eq(float(wrapped.symbols()[0]["rect"].position.x), 0.0)


func test_no_line_is_wider_than_its_room() -> void:
	var text: String = "Fly to NAV 12 and hold %s or tap %s there, then wait for 44 seconds." % [_mark("key:W"), _mark("pad:x")]
	for px: int in SIZES:
		for share: float in [0.3, 0.45, 0.7]:
			var room: float = SymbolText.of(font, text, px).size.x * share
			assert_lte(SymbolText.of(font, text, px, room).size.x, room, "%d px" % px)


func test_a_line_break_in_the_text_and_a_wide_gap_at_a_wrap() -> void:
	var text: SymbolText = SymbolText.of(font, "Tap %s.\n\nThen wait" % _mark("pad:x"), 26, 900.0)
	assert_eq(text.line_count, 3, "the empty line stays")
	var gapped: String = "%s: back     %s: next" % [_mark("pad:b"), _mark("pad:a")]
	var whole: float = SymbolText.of(font, gapped, 26).size.x
	for less: float in [1.0, 60.0]:
		var wrapped: SymbolText = SymbolText.of(font, gapped, 26, whole - less)
		assert_eq(wrapped.line_count, 2)
	var under: SymbolText = SymbolText.of(font, gapped, 26, SymbolText.of(font, _mark("pad:b") + ": back  ", 26).size.x)
	assert_eq(under.line_count, 2)
	assert_eq(float(under.symbols()[1]["rect"].position.x), 0.0, "the gap is not carried to the next line")


func test_no_symbol_leaves_its_box_or_touches_another() -> void:
	for px: int in SIZES:
		var marks: String = " ".join(IDS.map(_mark))
		var text: SymbolText = SymbolText.of(font, marks, px, 16.0 * px)
		assert_gt(text.line_count, 2)
		var boxes: Array[Dictionary] = text.symbols()
		assert_eq(boxes.size(), IDS.size())
		for i: int in boxes.size():
			var box: Rect2 = boxes[i]["rect"]
			box.position.y += text.first_baseline
			assert_true(box.position.y >= -0.5 and box.end.y <= text.size.y + 0.5, "%d px: %s inside" % [px, boxes[i]["id"]])
			for j: int in range(i + 1, boxes.size()):
				assert_false((boxes[i]["rect"] as Rect2).grow(-0.01).intersects(boxes[j]["rect"]), "%d px: %s, %s" % [px, IDS[i], IDS[j]])


func test_text_without_a_symbol_is_as_high_as_it_was() -> void:
	var text: SymbolText = SymbolText.of(font, "Hold your course", 26)
	assert_eq(text.size.y, font.get_height(26))
	assert_eq(text.first_baseline, font.get_ascent(26))


func test_the_ends_of_a_line_follow_its_alignment() -> void:
	var line: String = "TAP " + _mark("pad:x")
	var wide: float = SymbolText.of(font, line, 20).size.x
	var end_of: Callable = func(align: HorizontalAlignment) -> float:
		return (SymbolText.of(font, line, 20, 0.0, align).symbols()[0]["rect"] as Rect2).end.x
	assert_almost_eq(float(end_of.call(HORIZONTAL_ALIGNMENT_CENTER)), wide * 0.5, 0.51)
	assert_almost_eq(float(end_of.call(HORIZONTAL_ALIGNMENT_RIGHT)), 0.0, 0.01)


func test_a_line_is_laid_out_once_until_the_pad_or_the_text_changes() -> void:
	var line: String = "TAP " + _mark("pad:start")
	var first: SymbolText = SymbolText.of(font, line, 20)
	assert_same(SymbolText.of(font, line, 20), first)
	PadLayout.active = PadLayout.XBOX_ONE
	assert_ne(SymbolText.of(font, line, 20), first, "another pad, another symbol")
	assert_lt(SymbolText.of(font, line, 20).size.x, first.size.x)


func test_a_small_text_keeps_symbols_that_can_be_read() -> void:
	assert_eq(ControlGlyph.width(font, "pad:a", 11), ControlGlyph.width(font, "pad:a", ControlGlyph.LEAST_PX))


func test_a_playstation_pads_signs_are_as_wide_as_a_letter_button() -> void:
	var letter: float = ControlGlyph.width(font, "pad:a", 26)
	PadLayout.active = PadLayout.PLAYSTATION
	for id: String in ["pad:a", "pad:b", "pad:x", "pad:y"]:
		assert_eq(ControlGlyph.width(font, id, 26), letter, id)


func test_the_press_goes_down_and_comes_back_within_its_round() -> void:
	var last: float = 0.0
	var deepest: float = 0.0
	for pose: Vector2 in ControlGlyph.PRESS_POSES:
		assert_gt(pose.x, last)
		last = pose.x
		deepest = maxf(deepest, pose.y)
	assert_eq(last, 1.0)
	assert_eq(deepest, 1.0)
	assert_eq(ControlGlyph.PRESS_POSES[0].y, 0.0)
	assert_eq(ControlGlyph.PRESS_POSES[-1].y, 0.0)


## Draws one text and counts how often it was asked to.
class Page extends Control:
	var text: SymbolText = null
	var draws: int = 0

	func _draw() -> void:
		draws += 1
		text.draw(self, Vector2.ZERO, Color.WHITE)


func test_every_symbol_draws_and_a_moving_one_asks_for_no_redraw() -> void:
	var page := Page.new()
	for layout: StringName in PadLayout.LAYOUTS:
		PadLayout.active = layout
		page.text = SymbolText.of(font, " ".join((IDS + ["pad:r3", "mouse:wheel"] as Array).map(_mark)), 26, 600.0)
		if not page.is_inside_tree():
			add_child_autofree(page)
		page.queue_redraw()
		await wait_process_frames(2)
	var before: int = page.draws
	assert_gte(before, PadLayout.LAYOUTS.size())
	await wait_process_frames(10)
	assert_eq(page.draws, before)
