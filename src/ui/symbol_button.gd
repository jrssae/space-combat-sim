class_name SymbolButton
extends Button
## A menu's button that may show a control: `show_control` draws its symbol (`ControlSymbols`) where the words would stand, and `text` keeps
## the words, for a screen reader and the tests. `show_words` makes it a plain button. Either way it has the same height, so a list does not
## move when a control is set or cleared.

## The least room over and under a symbol, px.
const EDGE: float = 5.0
const _WORD_COLORS: Array[StringName] = [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color",
		&"font_hover_pressed_color", &"font_disabled_color"]

var _marked: String = ""
var _colors: Dictionary[StringName, Color] = {}  # the letters' own, while the engine's are hidden


## Shows `marked`, which `words` says.
func show_control(words: String, marked: String) -> void:
	show_words(words)
	_marked = marked
	for color: StringName in _WORD_COLORS:
		_colors[color] = get_theme_color(color)
		add_theme_color_override(color, Color.TRANSPARENT)
	queue_redraw()


func show_words(words: String) -> void:
	text = words
	if _marked.is_empty():
		return
	_marked = ""
	for color: StringName in _WORD_COLORS:
		remove_theme_color_override(color)


## What it draws, laid out, or null while it shows words.
func layout() -> SymbolText:
	return SymbolText.of(get_theme_font(&"font"), _marked, symbol_px()) if not _marked.is_empty() else null


## The size the symbol is drawn at: the text's, or as large as the button's height has room for.
func symbol_px() -> int:
	var px: int = get_theme_font_size(&"font_size")
	var room: float = get_theme_font(&"font").get_height(px) + get_theme_stylebox(&"normal").get_minimum_size().y - 2.0 * EDGE
	return mini(px, floori(room / ControlGlyph.HEIGHT))


## The least width that holds what it shows.
func needed_width() -> float:
	var lines: SymbolText = layout()
	return maxf(get_combined_minimum_size().x, lines.size.x + get_theme_stylebox(&"normal").get_minimum_size().x if lines != null else 0.0)


func _draw() -> void:
	var lines: SymbolText = layout()
	if lines == null:
		return
	var box: StyleBox = get_theme_stylebox(&"normal")
	var color: StringName = &"font_color"
	if get_draw_mode() == DRAW_PRESSED or get_draw_mode() == DRAW_HOVER_PRESSED:
		color = &"font_pressed_color"
	elif has_focus():
		color = &"font_focus_color"
	elif is_hovered():
		color = &"font_hover_color"
	lines.draw(self, Vector2(box.get_offset().x, (size.y - lines.size.y) * 0.5), _colors[color], false)
