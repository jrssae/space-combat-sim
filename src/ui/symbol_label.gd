class_name SymbolLabel
extends Label
## A menu's line that may name controls: `say` takes the text with its marks (`ControlSymbols`), and the label draws it with their
## symbols, wrapped to its own width. `text` always holds the same line in words, for a screen reader and the tests. Without a mark in it
## this is a plain wrapping label.

## The label is never lower than this, whatever it says.
var least_height: float = 0.0:
	set(value):
		least_height = value
		_fit()

var _marked: String = ""


func _init() -> void:
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Shows `line`, its controls marked.
func say(line: String) -> void:
	_marked = line
	text = ControlSymbols.in_menu_words(line)
	_fit()


## What it draws, laid out, or null while it names no control.
func layout() -> SymbolText:
	if not _marked.contains(ControlSymbols.OPEN):
		return null
	return SymbolText.of(get_theme_font(&"font"), _marked, get_theme_font_size(&"font_size"),
			maxf(size.x - get_theme_stylebox(&"normal").get_minimum_size().x, 1.0))


## How high `lines` lines are, the last with a symbol in it.
func height_of(lines: int) -> float:
	return SymbolText.of(get_theme_font(&"font"), "\n".repeat(lines - 1) + ControlSymbols.key("ESC"), get_theme_font_size(&"font_size")).size.y


## How high it would be `width` px wide.
func height_in(width: float) -> float:
	var lines: SymbolText = SymbolText.of(get_theme_font(&"font"), _marked, get_theme_font_size(&"font_size"), width)
	var gaps: int = (lines.line_count - 1) * get_theme_constant(&"line_spacing") if not _marked.contains(ControlSymbols.OPEN) else 0
	return lines.size.y + float(gaps) if not _marked.is_empty() else 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_THEME_CHANGED:
		_fit()


# With a symbol in the line the engine's own letters stay hidden, and the height is that of what is drawn instead.
func _fit() -> void:
	var lines: SymbolText = layout()
	visible_characters = -1 if lines == null else 0
	clip_text = lines != null
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if lines == null else TextServer.AUTOWRAP_OFF
	var high: float = lines.size.y + get_theme_stylebox(&"normal").get_minimum_size().y if lines != null else 0.0
	custom_minimum_size.y = maxf(least_height, high)
	queue_redraw()


func _draw() -> void:
	var lines: SymbolText = layout()
	if lines != null:
		lines.draw(self, get_theme_stylebox(&"normal").get_offset(), get_theme_color(&"font_color"), false)
