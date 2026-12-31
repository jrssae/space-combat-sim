class_name SymbolText
extends RefCounted
## A text with the symbols of the controls it names (`ControlSymbols` marks) laid out at one size: a symbol stands on the line like a word
## and wraps like one, with the full stop after it. Laid out once and kept while it is in use, so a HUD that draws every frame only
## draws; a changed device, binding or pad makes another text, and so another layout. Used by whatever draws text on a canvas: the radio
## panel, the lines at the top and the menus' footers.

const _KEPT: int = 128

## The box of the lines, px. One without a symbol is as high as the engine makes it.
var size: Vector2 = Vector2.ZERO
## From the top of the box to the first line's baseline, and from line to line.
var first_baseline: float = 0.0
var pitch: float = 0.0
var line_count: int = 0

var _font: Font = null
var _px: int = 0
# `[words, x, baseline]` and `[id, x, baseline]`, x from the anchor `draw` is given.
var _words: Array[Array] = []
var _symbols: Array[Array] = []

static var _laid_out: Dictionary[String, SymbolText] = {}


## `text` at `px`, wrapped to `room` px (0: one line however long). `align` says what the x given to `draw` is: the lines' left end, middle or
## right end.
static func of(font: Font, text: String, px: int, room: float = 0.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> SymbolText:
	var key: String = "%d %d %.1f %d %s %s" % [font.get_instance_id(), px, room, align, PadLayout.active, text]
	var kept: SymbolText = _laid_out.get(key)
	if kept == null:
		if _laid_out.size() >= _KEPT:
			_laid_out.clear()
		kept = SymbolText.new()
		kept._lay_out(font, text, px, room, align)
		_laid_out[key] = kept
	return kept


## Draws it with the box's top at `at.y`.
func draw(canvas: CanvasItem, at: Vector2, color: Color) -> void:
	draw_on_baseline(canvas, at + Vector2(0.0, first_baseline), color)


## Draws it with its first line's baseline at `at.y`, as the HUD places its lines.
func draw_on_baseline(canvas: CanvasItem, at: Vector2, color: Color) -> void:
	for run: Array in _words:
		GameFonts.draw_shadowed(canvas, _font, at + Vector2(run[1], run[2]), run[0], _px, color)
	for symbol: Array in _symbols:
		ControlGlyph.draw(canvas, _font, symbol[0], at + Vector2(symbol[1], symbol[2]), _px, color.a)


## The symbols in it with their boxes, from the anchor on the first baseline: `{id, rect}`.
func symbols() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for symbol: Array in _symbols:
		var high: float = ControlGlyph.HEIGHT * ControlGlyph.size_in(_px)
		out.append({"id": symbol[0], "rect": Rect2(symbol[1], float(symbol[2]) - ControlGlyph.CAP_HEIGHT * 0.5 * _px - high * 0.5,
				ControlGlyph.width(_font, symbol[0], _px), high)})
	return out


func _lay_out(font: Font, text: String, px: int, room: float, align: HorizontalAlignment) -> void:
	_font = font
	_px = px
	var lines: Array[Array] = [[]]  # a line's pieces: `[words, ""]`, `["", id]`
	var wide: float = 0.0
	var space: float = GameFonts.line_width(font, " ", px)
	var words: Array[Array] = _split(text)
	for i: int in words.size():
		var word: Array = words[i]
		var own: float = 0.0
		for piece: PackedStringArray in word:
			own += _width_of(piece)
		var line: Array = lines[-1]
		if i > 0 and not (room > 0.0 and wide + space + own > room and not line.is_empty()):
			line.append(PackedStringArray([" ", ""]))
			wide += space + own
		elif i > 0:
			lines.append([])
			wide = own
		else:
			wide = own
		lines[-1].append_array(word)
	line_count = lines.size()
	first_baseline = font.get_ascent(px)
	pitch = font.get_height(px)
	var below: float = font.get_descent(px)
	if text.contains(ControlSymbols.OPEN):  # room for the symbols, the same between all lines
		var half: float = ControlGlyph.HEIGHT * 0.5 * ControlGlyph.size_in(px)
		var middle: float = ControlGlyph.CAP_HEIGHT * 0.5 * px
		var with_symbol: Array = lines.map(func(line: Array) -> bool:
			return line.any(func(piece: PackedStringArray) -> bool: return not piece[1].is_empty()))
		if with_symbol[0]:
			first_baseline = maxf(first_baseline, ceilf(half + middle))
		if with_symbol[-1]:
			below = maxf(below, half - middle)
		pitch = maxf(pitch, ceilf(half + middle + font.get_descent(px)))
		for i: int in range(1, line_count):
			if with_symbol[i] and with_symbol[i - 1]:  # one may stand right under another
				pitch = maxf(pitch, ceilf(half * 2.0))
	for i: int in line_count:
		_place(lines[i], pitch * i, align)
	size.y = ceilf(first_baseline + pitch * (line_count - 1) + below) if text.contains(ControlSymbols.OPEN) else pitch * line_count


# One line's pieces from its left end: words side by side are one run.
func _place(pieces: Array, baseline: float, align: HorizontalAlignment) -> void:
	var x: float = 0.0
	var run: String = ""
	var first_word: int = _words.size()
	var first_symbol: int = _symbols.size()
	for piece: PackedStringArray in pieces + [PackedStringArray(["", "end"])]:
		if piece[1].is_empty():
			run += piece[0]
			continue
		if not run.is_empty():
			_words.append([run, x, baseline])
			x += GameFonts.line_width(_font, run, _px)
			run = ""
		if piece[1] != "end":
			_symbols.append([piece[1], x, baseline])
			x += _width_of(piece)
	size.x = maxf(size.x, x)
	var shift: float = 0.0 if align == HORIZONTAL_ALIGNMENT_LEFT else (-x if align == HORIZONTAL_ALIGNMENT_RIGHT else roundf(-x * 0.5))
	for i: int in range(first_word, _words.size()):
		_words[i][1] += shift
	for i: int in range(first_symbol, _symbols.size()):
		_symbols[i][1] += shift


func _width_of(piece: PackedStringArray) -> float:
	return GameFonts.line_width(_font, piece[0], _px) if piece[1].is_empty() else ControlGlyph.width(_font, piece[1], _px)


# The text cut at its spaces: each word the pieces it is made of, a symbol with the full stop after it.
static func _split(text: String) -> Array[Array]:
	var words: Array[Array] = [[]]
	for piece: PackedStringArray in ControlSymbols.pieces(text):
		if not piece[1].is_empty():
			words[-1].append(piece)
			continue
		var parts: PackedStringArray = piece[0].split(" ")
		for i: int in parts.size():
			if i > 0:
				words.append([])
			if not parts[i].is_empty():
				words[-1].append(PackedStringArray([parts[i], ""]))
	return words
