class_name HudBrush
extends RefCounted
## What the HUD's painters share on one canvas: text with its dark edge, gauges, and the record of what was drawn.

const SHADOW: Color = GameFonts.SHADOW_COLOR
## The font's capitals' height over its size.
const CAP_HEIGHT: float = 0.72
## No text is smaller than this, however small the window.
const LEAST_PX: int = 11
## A line too long for its place shrinks to this share of its size before it is cut.
const LEAST_SHARE: float = 0.75
## How opaque the part of a hull bar is that will heal by itself.
const PALE_ALPHA: float = 0.35
## How solid a gauge's filled part is, and the rest of its length.
const FILL_ALPHA: float = 0.8
const TRACK_ALPHA: float = 0.15

var canvas: CanvasItem = null
var font: Font = null
## With `record_text` on, every text drawn since `start`: `{text, rect}`, the rect its capitals' box (tests); and in drawing order the gauges'
## parts, the labels' plates and the hits' arcs: `{what, rect, color}`.
var record_text: bool = false
var text_boxes: Array[Dictionary] = []
var shapes: Array[Dictionary] = []


func _init(p_canvas: CanvasItem) -> void:
	canvas = p_canvas
	font = GameFonts.body()


## A new picture begins.
func start() -> void:
	text_boxes = []
	shapes = []


## Notes that `what` was drawn, for the tests: only with `record_text` on.
func note(what: StringName, rect: Rect2, color: Color) -> void:
	shapes.append({"what": what, "rect": rect, "color": color})


## The font size text meant for `size` px is drawn at.
static func px_of(size: float) -> int:
	return maxi(int(size), LEAST_PX)


## One line of `size` px with its baseline at `pos`: its left end, middle or right end by `align`.
func text(line: String, pos: Vector2, size: float, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if line.is_empty():
		return
	var px: int = maxi(int(size), LEAST_PX)  # `px_of`, without a call per line
	var width: float = GameFonts.line_width(font, line, px) if align != HORIZONTAL_ALIGNMENT_LEFT or record_text else 0.0
	var origin: Vector2 = pos
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		origin.x -= width * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		origin.x -= width
	GameFonts.draw_shadowed(canvas, font, origin, line, px, color)
	if record_text:
		text_boxes.append({"text": line, "rect": Rect2(origin.x, origin.y - CAP_HEIGHT * float(px), width, CAP_HEIGHT * float(px))})


## `line` at `size` where it fits `room` px (0: no limit), else smaller, down to `least` of its default size, and then cut.
func fitted(line: String, pos: Vector2, size: float, color: Color, room: float, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
		least: float = LEAST_SHARE) -> void:
	if room <= 0.0:
		text(line, pos, size, color, align)
		return
	var shown: Array = HudText.fit(font, line, px_of(size), room, px_of(size * least / HudText.larger()))
	text(shown[0], pos, float(shown[1]), color, align)


## The size for `line` in `room` px: `size`, or less where it is too wide, never under the text's default size and never cut.
func size_in(line: String, size: float, room: float) -> float:
	if HudText.scale <= 1.0 or line.is_empty():
		return size
	return minf(size, maxf(size / HudText.scale, float(px_of(size)) * room / maxf(width_of(line, size), 1.0)))


func width_of(line: String, size: float) -> float:
	return GameFonts.line_width(font, line, px_of(size))


## A gauge filled to `fraction`; `pale` is the share past that which will fill by itself (a hull that heals). A `flash` whitens what is filled
## and the outline, never the lost part, so the level reads through it; `track` is how solid that lost part is,
## `fill` what is left.
func bar(rect: Rect2, fraction: float, color: Color, w: float, pale: float = 0.0, flash: float = 0.0, track: float = TRACK_ALPHA,
		fill: float = FILL_ALPHA) -> void:
	_fill(&"track", rect, Color(color, track))
	var filled := Rect2(rect.position, Vector2(rect.size.x * clampf(fraction, 0.0, 1.0), rect.size.y))
	_fill(&"fill", filled, Color(color, fill))
	if pale > 0.0:
		var more: float = minf(rect.size.x * pale, rect.size.x - filled.size.x)
		_fill(&"pale", Rect2(Vector2(filled.end.x, rect.position.y), Vector2(more, rect.size.y)), Color(color, PALE_ALPHA))
	var edge: Color = color
	if flash > 0.0:
		_fill(&"flash", filled, Color(1.0, 1.0, 1.0, flash))
		edge = color.lerp(Color.WHITE, flash)
	canvas.draw_rect(rect, edge, false, w * 0.75)
	if record_text:
		note(&"edge", rect, edge)


func _fill(what: StringName, rect: Rect2, color: Color) -> void:
	canvas.draw_rect(rect, color, true)
	if record_text:
		note(what, rect, color)


## The approach cue's bar: filled to the stopping distance, a tick at the room left; braking is due when the fill meets the tick.
func cue_bar(rect: Rect2, f: HudFrame, w: float) -> void:
	bar(rect, f.cue_fill, f.cue_color, w)
	if f.cue_mark >= 0.0:
		var x: float = rect.position.x + rect.size.x * f.cue_mark
		canvas.draw_line(Vector2(x, rect.position.y - rect.size.y * 0.75), Vector2(x, rect.end.y + rect.size.y * 0.75), f.cue_color, w)
