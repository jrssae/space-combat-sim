class_name GameFonts
extends RefCounted
## The game's two fonts (M8-T21, D87): Babylon5 for titles and headlines, Babylon5Credits for body text and the whole HUD.
## Controls get them from the project theme (`THEME_PATH`, filled by `install`); code that draws its own text asks here, so
## no other font is loaded.
##
## A line may name controls (`ControlSymbols` marks): it is measured, cut and drawn with their symbols like any other.
##
## Neither font has digits of one width, so a changing number would shift its neighbours: `draw_line` gives every digit a slot
## as wide as "0", and `line_width` measures that.
##
## The body font's comma is a period with a tail of a twentieth of the text's size, under two pixels on a radio line and lost in the dark
## edge: "bay, on" read as "bay. on". `draw_line` and `draw_shadowed` draw a longer tail under it.

const TITLE_PATH: String = "res://assets/fonts/babylon5.ttf"
const BODY_PATH: String = "res://assets/fonts/babylon5_credits.ttf"
const THEME_PATH: String = "res://src/ui/game_theme.tres"
## How far the slanted body font leans, as a share of a letter's height.
const ITALIC_SLANT: float = 0.2
## The label variations of the theme that use the title font.
const TITLE_VARIATIONS: Array[StringName] = [&"Title", &"Headline", &"Heading", &"Verdict"]
## The dark edge round text drawn over the game's picture, and its width as a share of the text's size (the engine draws a quarter of
## it outside the letters).
const SHADOW_COLOR: Color = Color(0.0, 0.0, 0.0, 0.85)
const OUTLINE_SHARE: float = 0.45
const ELLIPSIS: String = "…"
const _ZERO: int = 48
const _NINE: int = 57
const _LINES_KEPT: int = 512
# A comma's tail as shares of the text's size, from the glyph's left end on the baseline: from and to, and how wide.
const _TAIL_FROM: Vector2 = Vector2(0.182, -0.03)
const _TAIL_TO: Vector2 = Vector2(0.1, 0.15)
const _TAIL_WIDTH: float = 0.075

## With `recording` on, every line `draw_shadowed` drew: `{text, rect, px}`, the rect its capitals' box (tests).
static var recording: bool = false
static var recorded: Array[Dictionary] = []

static var _title: Font = null
static var _body: Font = null
# The lines laid out lately by font and size, then by text: the HUD draws the same captions every frame.
static var _lines: Dictionary = {}


## A line of text laid out: what it is drawn in, `[string, x]` (other text whole, each digit by itself), and its width. One that names
## controls is laid out as `symbols`, for the pad `made_for`.
class Line extends RefCounted:
	var runs: Array[Array] = []
	var width: float = 0.0
	var symbols: SymbolText = null
	var made_for: StringName = &""
	## Where each comma of the body font starts.
	var commas := PackedFloat32Array()


## Puts the two fonts into the project theme: the body font for every control, the title font for the title variations.
## Done when the game starts (the `Fonts` autoload) rather than in the theme's file, which the engine loads before a fresh
## checkout's first import, when a font file cannot be loaded yet.
static func install() -> void:
	var theme: Theme = ThemeDB.get_project_theme()
	if theme == null:
		push_error("GameFonts: no project theme (gui/theme/custom should be %s)" % THEME_PATH)
		return
	if theme.default_font == body():
		return
	theme.default_font = body()
	for variation: StringName in TITLE_VARIATIONS:
		theme.set_type_variation(variation, &"Label")
		theme.set_font(&"font", variation, title())


## Babylon5: titles and headlines.
static func title() -> Font:
	if _title == null:
		_title = load(TITLE_PATH) as Font
	return _title


## Babylon5Credits: body text and the HUD.
static func body() -> Font:
	if _body == null:
		_body = load(BODY_PATH) as Font
	return _body


## The body font leaning to the right: neither of the two has an italic of its own.
static func slanted_body() -> Font:
	var out := FontVariation.new()
	out.base_font = body()
	# The engine reads the lean from the x axis' second number; on the other axis it would tip each letter's baseline instead.
	out.variation_transform = Transform2D(Vector2(1.0, ITALIC_SLANT), Vector2(0.0, 1.0), Vector2.ZERO)
	return out


## The width of one digit's slot at `px`.
static func digit_slot(font: Font, px: int) -> float:
	return font.get_char_size(_ZERO, px).x


## How wide `draw_line` draws `text`.
static func line_width(font: Font, text: String, px: int) -> float:
	return _laid_out(font, text, px).width


## Draws one line from `baseline`, every digit centered in its slot, so a number keeps its width whatever its digits.
static func draw_line(canvas: CanvasItem, font: Font, baseline: Vector2, text: String, px: int, color: Color) -> void:
	var line: Line = _laid_out(font, text, px)
	if line.symbols != null:
		line.symbols.draw_on_baseline(canvas, baseline, color, false)
		return
	for run: Array in line.runs:
		_draw_run(canvas, font, baseline, run, px, color)
	_draw_tails(canvas, baseline, line.commas, px, color)


## `draw_line` with a dark edge round the letters, so it reads over a bright station as over black space.
static func draw_shadowed(canvas: CanvasItem, font: Font, baseline: Vector2, text: String, px: int, color: Color) -> void:
	var line: Line = _laid_out(font, text, px)
	if recording:
		recorded.append({"text": text, "px": px, "rect": Rect2(baseline.x, baseline.y - ControlGlyph.CAP_HEIGHT * px, line.width, ControlGlyph.CAP_HEIGHT * px)})
	if line.symbols != null:
		line.symbols.draw_on_baseline(canvas, baseline, color)
		return
	var edge := Color(SHADOW_COLOR, SHADOW_COLOR.a * color.a)
	var outline: int = outline_px(px)
	for run: Array in line.runs:  # every edge first, so none lies on a letter
		_draw_run(canvas, font, baseline, run, px, edge, outline)
	_draw_tails(canvas, baseline, line.commas, px, edge, outline)
	for run: Array in line.runs:
		_draw_run(canvas, font, baseline, run, px, color)
	_draw_tails(canvas, baseline, line.commas, px, color)


# Where the commas (and semicolons, which end in one) of `text` start.
static func _commas_in(font: Font, text: String, px: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i: int in text.length():
		if text[i] == "," or text[i] == ";":
			out.append(font.get_string_size(text.left(i), HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x)
	return out


static func _draw_tails(canvas: CanvasItem, baseline: Vector2, commas: PackedFloat32Array, px: int, color: Color, outline: int = 0) -> void:
	var out := Vector2(-1.0, 2.0).normalized() * float(outline) * 0.25  # a quarter of an outline stands outside the letters
	for x: float in commas:
		var from: Vector2 = baseline + Vector2(x, 0.0) + _TAIL_FROM * float(px)
		var to: Vector2 = baseline + Vector2(x, 0.0) + _TAIL_TO * float(px) + out
		canvas.draw_line(from, to, color, maxf(_TAIL_WIDTH * float(px), 1.0) + float(outline) * 0.5, true)


# One run of a line, or with an `outline` (px) its edge alone. A single letter needs no shaping.
static func _draw_run(canvas: CanvasItem, font: Font, baseline: Vector2, run: Array, px: int, color: Color, outline: int = 0) -> void:
	var text: String = run[0]
	var at := Vector2(baseline.x + float(run[1]), baseline.y)
	if text.length() == 1:
		if outline > 0:
			canvas.draw_char_outline(font, at, text, px, outline, color)
		else:
			canvas.draw_char(font, at, text, px, color)
	elif outline > 0:
		canvas.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, outline, color)
	else:
		canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, color)


# `text` laid out at `px`, kept while it is in use: most of a HUD's lines are the same from frame to frame.
static func _laid_out(font: Font, text: String, px: int) -> Line:
	var key: int = font.get_instance_id() * 1024 + px
	var kept: Dictionary = _lines.get(key, {})
	var line: Line = kept.get(text)
	if line != null and (line.symbols == null or line.made_for == PadLayout.active):
		return line
	if kept.size() >= _LINES_KEPT:
		kept.clear()
	line = Line.new()
	kept[text] = line
	_lines[key] = kept
	if text.contains(ControlSymbols.OPEN):
		line.symbols = SymbolText.of(font, text, px)
		line.width = line.symbols.size.x
		line.made_for = PadLayout.active
		return line
	var pieces: PackedStringArray = pieces_of(text)
	var slot: float = digit_slot(font, px) if pieces.size() > 1 else 0.0
	for i: int in pieces.size():
		var piece: String = pieces[i]
		if i % 2 == 1:
			for at: int in piece.length():
				line.runs.append([piece[at], line.width + (slot - font.get_char_size(piece.unicode_at(at), px).x) * 0.5])
				line.width += slot
		elif not piece.is_empty():
			line.runs.append([piece, line.width])
			if font == body():
				for x: float in _commas_in(font, piece, px):
					line.commas.append(line.width + x)
			line.width += font.get_string_size(piece, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
	return line


static func outline_px(px: int) -> int:
	return maxi(roundi(float(px) * OUTLINE_SHARE), 4)


## `[text, px]`: `text` at `px`, or smaller down to `least` px, or cut with an ellipsis there, so that it fits `room` px.
static func fit(font: Font, text: String, px: int, room: float, least: int) -> Array:
	var width: float = line_width(font, text, px)
	if width <= room:
		return [text, px]
	var size: int = clampi(int(float(px) * room / width), mini(least, px), px)
	if line_width(font, text, size) <= room:
		return [text, size]
	var cut: String = text
	while cut.length() > 1 and line_width(font, cut + ELLIPSIS, size) > room:
		cut = cut.left(cut.length() - 1).strip_edges(false, true)
		if cut.count(ControlSymbols.OPEN) > cut.count(ControlSymbols.CLOSE):  # a symbol goes whole
			cut = cut.left(cut.rfind(ControlSymbols.OPEN)).strip_edges(false, true)
	return [cut + ELLIPSIS, size]


## `text` cut where digits start and stop: other text at even places (the first may be empty), runs of digits at odd ones.
static func pieces_of(text: String) -> PackedStringArray:
	var pieces := PackedStringArray()
	var start: int = 0
	var in_digits: bool = false
	for i: int in text.length():
		var code: int = text.unicode_at(i)
		var digit: bool = code >= _ZERO and code <= _NINE
		if digit != in_digits:
			pieces.append(text.substr(start, i - start))
			start = i
			in_digits = digit
	pieces.append(text.substr(start))
	return pieces
