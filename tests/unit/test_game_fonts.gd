extends GutTest
## The game's two fonts (M8-T21, D87, AC17): they load, cover what the UI prints, the project theme hands them to every control,
## and a changing number keeps its width (fixed digit slots).

const FrontEndTheme: Theme = preload("res://src/frontend/theme.tres")
## Everything the UI prints beyond ASCII: the HUD's degrees, the menus' separator, ellipsis and dash.
const EXTRA: String = "°·…—"


func _has_outline(font: Font, code: int) -> bool:
	return font.get_char_size(code, 32).x > 0.0


func test_both_fonts_load_under_their_names() -> void:
	assert_eq(GameFonts.title().get_font_name(), "Babylon5")
	assert_eq(GameFonts.body().get_font_name(), "Babylon5Credits")
	assert_same(GameFonts.body(), GameFonts.body(), "one shared resource")


func test_both_fonts_cover_ascii() -> void:
	for font: Font in [GameFonts.title(), GameFonts.body()]:
		var missing: String = ""
		for code: int in range(0x20, 0x7F):
			if not font.has_char(code) or not _has_outline(font, code):
				missing += char(code)
		assert_eq(missing, "", "%s draws every ASCII character" % font.get_font_name())


func test_the_body_font_covers_the_symbols_the_ui_prints() -> void:
	for i: int in EXTRA.length():
		assert_true(GameFonts.body().has_char(EXTRA.unicode_at(i)), "Babylon5Credits has %s" % EXTRA[i])
		assert_true(_has_outline(GameFonts.body(), EXTRA.unicode_at(i)), "%s has a width" % EXTRA[i])


func test_the_fonts_have_their_own_lowercase() -> void:
	for font: Font in [GameFonts.title(), GameFonts.body()]:
		assert_ne(font.get_char_size("a".unicode_at(0), 64).x, font.get_char_size("A".unicode_at(0), 64).x,
				"%s: a is not A again" % font.get_font_name())


# --- the theme ----------------------------------------------------------------------------------------------------------


func test_the_project_theme_is_the_games() -> void:
	assert_eq(String(ProjectSettings.get_setting("gui/theme/custom")), GameFonts.THEME_PATH)
	assert_eq(String(ProjectSettings.get_setting("gui/theme/custom_font", "")), "", "the theme names the font, nothing else does")
	var theme: Theme = ThemeDB.get_project_theme()
	assert_same(theme, load(GameFonts.THEME_PATH), "the engine's project theme is that file")
	assert_eq(theme.default_font.resource_path, GameFonts.BODY_PATH, "the Fonts autoload filled it in")
	for variation: StringName in GameFonts.TITLE_VARIATIONS:
		assert_eq(theme.get_type_variation_base(variation), &"Label", "%s is a label" % variation)
		assert_eq(theme.get_font(&"font", variation).resource_path, GameFonts.TITLE_PATH, "%s is in Babylon5" % variation)


func test_the_themes_file_names_no_font_so_a_fresh_checkout_imports_cleanly() -> void:
	# The engine loads the project theme before the first import; a font file named there cannot be loaded yet (CI saw
	# "Parse Error: referenced non-existent resource").
	var text: String = FileAccess.get_file_as_string(GameFonts.THEME_PATH)
	assert_false(text.contains("ext_resource"), "nothing to load with it")
	assert_false(text.contains(".ttf"))
	assert_string_contains(FileAccess.get_file_as_string("res://project.godot"), "[autoload]\n\nFonts=\"*res://src/autoload/fonts.gd\"",
			"and the fonts go in first thing at start")


func test_installing_again_changes_nothing() -> void:
	var theme: Theme = ThemeDB.get_project_theme()
	var body: Font = theme.default_font
	GameFonts.install()
	assert_same(theme.default_font, body)
	assert_same(theme.get_font(&"font", &"Title"), GameFonts.title())


func test_any_control_gets_the_body_font_and_a_title_the_title_font() -> void:
	var label := Label.new()
	var button := Button.new()
	var rich := RichTextLabel.new()
	var title := Label.new()
	title.theme_type_variation = &"Title"
	for control: Control in [label, button, rich, title]:
		add_child_autofree(control)
	assert_eq(label.get_theme_font(&"font").resource_path, GameFonts.BODY_PATH)
	assert_eq(button.get_theme_font(&"font").resource_path, GameFonts.BODY_PATH)
	assert_eq(rich.get_theme_font(&"normal_font").resource_path, GameFonts.BODY_PATH)
	assert_eq(label.get_theme_default_font().resource_path, GameFonts.BODY_PATH, "what code that draws on a control gets")
	assert_eq(title.get_theme_font(&"font").resource_path, GameFonts.TITLE_PATH)


func test_the_menus_theme_keeps_its_sizes_and_takes_the_fonts() -> void:
	var frame := Control.new()
	frame.theme = FrontEndTheme
	add_child_autofree(frame)
	var sizes: Dictionary = {&"Title": 36, &"Headline": 26, &"Heading": 20, &"Small": 20}
	for variation: StringName in sizes:
		var label := Label.new()
		label.theme_type_variation = variation
		frame.add_child(label)
		var wanted: String = GameFonts.TITLE_PATH if GameFonts.TITLE_VARIATIONS.has(variation) else GameFonts.BODY_PATH
		assert_eq(label.get_theme_font(&"font").resource_path, wanted, "%s under the menus' theme" % variation)
		assert_eq(label.get_theme_font_size(&"font_size"), int(sizes[variation]))
	var body := Label.new()
	frame.add_child(body)
	assert_eq(body.get_theme_font(&"font").resource_path, GameFonts.BODY_PATH)
	assert_eq(body.get_theme_font_size(&"font_size"), 24)


func test_the_slanted_body_leans_to_the_right_on_a_level_baseline() -> void:
	var upright: Array[Vector2] = _stem_ends(GameFonts.body())
	var slanted: Array[Vector2] = _stem_ends(GameFonts.slanted_body())
	assert_almost_eq(upright[0].x, upright[1].x, 1.5, "the body's l stands straight")
	var lean: float = (slanted[0].x - slanted[1].x) / (slanted[1].y - slanted[0].y)
	assert_almost_eq(lean, GameFonts.ITALIC_SLANT, 0.05, "its slanted l has its top to the right of its foot")
	var widths := Vector2(GameFonts.body().get_char_size("H".unicode_at(0), 64).y, GameFonts.slanted_body().get_char_size("H".unicode_at(0), 64).y)
	assert_almost_eq(widths.x, widths.y, 1.0, "as tall as the upright one")


# The middle of an l's ink near its top and near its foot, in its glyph's picture (px).
static func _stem_ends(font: Font) -> Array[Vector2]:
	const PX: int = 128
	var server: TextServer = TextServerManager.get_primary_interface()
	var rid: RID = font.get_rids()[0]
	var at := Vector2i(PX, 0)
	var glyph: int = server.font_get_glyph_index(rid, PX, "l".unicode_at(0), 0)
	server.font_render_glyph(rid, at, glyph)
	var picture: Image = server.font_get_texture_image(rid, at, server.font_get_glyph_texture_idx(rid, at, glyph))
	var box := Rect2i(server.font_get_glyph_uv_rect(rid, at, glyph))
	var rows: Array[Vector2] = []
	for y: int in range(box.position.y, box.end.y):
		var sum: float = 0.0
		var ink: float = 0.0
		for x: int in range(box.position.x, box.end.x):
			var a: float = picture.get_pixel(x, y).a
			sum += a * x
			ink += a
		if ink > 1.0:
			rows.append(Vector2(sum / ink, y))
	return [rows[rows.size() / 5], rows[rows.size() * 4 / 5]]


# --- digit slots --------------------------------------------------------------------------------------------------------


func test_a_text_is_cut_where_digits_start_and_stop() -> void:
	assert_eq(GameFonts.pieces_of("HULL"), PackedStringArray(["HULL"]))
	assert_eq(GameFonts.pieces_of(""), PackedStringArray([""]))
	assert_eq(GameFonts.pieces_of("42"), PackedStringArray(["", "42"]))
	assert_eq(GameFonts.pieces_of("8.07 km  +61 m/s"), PackedStringArray(["", "8", ".", "07", " km  +", "61", " m/s"]))
	assert_eq(GameFonts.pieces_of("ALPHA 2"), PackedStringArray(["ALPHA ", "2"]))


func test_the_fonts_digits_are_not_one_width() -> void:
	var font: Font = GameFonts.body()
	assert_lt(font.get_char_size("1".unicode_at(0), 32).x, font.get_char_size("0".unicode_at(0), 32).x * 0.75,
			"the reason for the slots: 1 is far narrower than 0")


func test_a_number_keeps_its_width_whatever_its_digits() -> void:
	var font: Font = GameFonts.body()
	for px: int in [13, 18, 36]:
		var width: float = GameFonts.line_width(font, "111 m/s", px)
		for text: String in ["888 m/s", "104 m/s", "970 m/s"]:
			assert_almost_eq(GameFonts.line_width(font, text, px), width, 0.01, "%s at %d px" % [text, px])
		assert_almost_eq(GameFonts.line_width(font, "1111 m/s", px) - width, GameFonts.digit_slot(font, px), 0.01, "a digit more is a slot more")


func test_a_slot_is_as_wide_as_a_zero() -> void:
	var font: Font = GameFonts.body()
	assert_almost_eq(GameFonts.digit_slot(font, 20), font.get_char_size("0".unicode_at(0), 20).x, 0.001)
	assert_almost_eq(GameFonts.line_width(font, "1", 20), GameFonts.digit_slot(font, 20), 0.001)


func test_a_text_without_digits_is_as_wide_as_the_font_makes_it() -> void:
	var font: Font = GameFonts.body()
	assert_almost_eq(GameFonts.line_width(font, "NO TARGET", 20), font.get_string_size("NO TARGET", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20).x, 0.001)
	assert_eq(GameFonts.line_width(font, "", 20), 0.0)


# --- text over the game's picture -----------------------------------------------------------------------------------------


func test_a_text_that_does_not_fit_shrinks_to_its_floor_and_is_then_cut() -> void:
	var font: Font = GameFonts.body()
	var text: String = "SATURN 8 TRANSPORT"
	var width: float = GameFonts.line_width(font, text, 20)
	assert_eq(GameFonts.fit(font, text, 20, width + 1.0, 14), [text, 20], "it fits")
	var smaller: Array = GameFonts.fit(font, text, 20, width * 0.85, 14)
	assert_eq(smaller[0], text)
	assert_between(int(smaller[1]), 14, 17, "smaller, whole")
	var cut: Array = GameFonts.fit(font, text, 20, width * 0.4, 14)
	assert_eq(cut[1], 14, "never under its floor")
	assert_true(String(cut[0]).ends_with(GameFonts.ELLIPSIS), "but cut there")
	assert_lte(GameFonts.line_width(font, cut[0], 14), width * 0.4)


func test_a_line_with_a_symbol_is_measured_with_it_and_cut_beside_it() -> void:
	var font: Font = GameFonts.body()
	var before: StringName = PadLayout.active
	PadLayout.active = PadLayout.XBOX_360
	var line: String = "HOLD %s: OPEN THE HOLD" % ControlSymbols.mark("pad:start")
	var wide: float = GameFonts.line_width(font, line, 28)
	assert_eq(wide, SymbolText.of(font, line, 28).size.x)
	PadLayout.active = PadLayout.XBOX_ONE
	assert_lt(GameFonts.line_width(font, line, 28), wide, "another pad's symbol, another width")
	assert_eq(GameFonts.fit(font, line, 28, 2000.0, 20), [line, 28])
	for room: float in [60.0, 90.0, 130.0, 180.0, 230.0]:
		var cut: String = GameFonts.fit(font, line, 28, room, 28)[0]
		assert_eq(cut.count(ControlSymbols.OPEN), cut.count(ControlSymbols.CLOSE), "%.0f px: no half of a mark" % room)
		assert_lte(GameFonts.line_width(font, cut, 28), room, "%.0f px" % room)
	PadLayout.active = before


func test_the_hud_and_its_menus_share_one_dark_edge() -> void:
	for file: String in DirAccess.get_files_at("res://src/hud"):
		if file.ends_with(".gd"):
			assert_false(FileAccess.get_file_as_string("res://src/hud/" + file).contains("Vector2(1.5, 1.5)"), "%s draws no shadow of its own" % file)
