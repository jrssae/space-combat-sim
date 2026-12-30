class_name HudBrush
extends RefCounted
## What the HUD's painters share on one canvas: text with its dark edge, gauges, and the record of every text drawn.

const SHADOW: Color = GameFonts.SHADOW_COLOR
## The font's capitals' height over its size.
const CAP_HEIGHT: float = 0.72
## A line too long for its place shrinks to this share of its size before it is cut.
const LEAST_SHARE: float = 0.75
## How opaque the part of a hull bar is that will heal by itself.
const PALE_ALPHA: float = 0.35

var canvas: CanvasItem = null
var font: Font = null
## With `record_text` on, every text drawn since `start`: `{text, rect}`, the rect its capitals' box (tests).
var record_text: bool = false
var text_boxes: Array[Dictionary] = []


func _init(p_canvas: CanvasItem) -> void:
	canvas = p_canvas
	font = GameFonts.body()


## A new picture begins.
func start() -> void:
	text_boxes = []


## One line of `size` px with its baseline at `pos`: its left end, middle or right end by `align`.
func text(line: String, pos: Vector2, size: float, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if line.is_empty():
		return
	var px: int = int(size)
	var width: float = GameFonts.line_width(font, line, px) if align != HORIZONTAL_ALIGNMENT_LEFT or record_text else 0.0
	var origin: Vector2 = pos
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		origin.x -= width * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		origin.x -= width
	GameFonts.draw_shadowed(canvas, font, origin, line, px, color)
	if record_text:
		text_boxes.append({"text": line, "rect": Rect2(origin.x, origin.y - CAP_HEIGHT * float(px), width, CAP_HEIGHT * float(px))})


## `line` at `size` where it fits `room` px (0: no limit), else smaller, down to `least` of its size, and then cut.
func fitted(line: String, pos: Vector2, size: float, color: Color, room: float, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
		least: float = LEAST_SHARE) -> void:
	if room <= 0.0:
		text(line, pos, size, color, align)
		return
	var shown: Array = GameFonts.fit(font, line, int(size), room, int(size * least))
	text(shown[0], pos, float(shown[1]), color, align)


func width_of(line: String, size: float) -> float:
	return GameFonts.line_width(font, line, int(size))


## A gauge filled to `fraction`; `pale` is the share past that which will fill by itself (a hull that heals).
func bar(rect: Rect2, fraction: float, color: Color, w: float, pale: float = 0.0) -> void:
	canvas.draw_rect(rect, Color(color, 0.15), true)
	var filled: float = rect.size.x * clampf(fraction, 0.0, 1.0)
	canvas.draw_rect(Rect2(rect.position, Vector2(filled, rect.size.y)), Color(color, 0.8), true)
	if pale > 0.0:
		var more: float = minf(rect.size.x * pale, rect.size.x - filled)
		canvas.draw_rect(Rect2(rect.position + Vector2(filled, 0.0), Vector2(more, rect.size.y)), Color(color, PALE_ALPHA), true)
	canvas.draw_rect(rect, color, false, w * 0.75)


## The approach cue's bar: filled to the stopping distance, a tick at the room left; braking is due when the fill meets the tick.
func cue_bar(rect: Rect2, f: HudFrame, w: float) -> void:
	bar(rect, f.cue_fill, f.cue_color, w)
	if f.cue_mark >= 0.0:
		var x: float = rect.position.x + rect.size.x * f.cue_mark
		canvas.draw_line(Vector2(x, rect.position.y - rect.size.y * 0.75), Vector2(x, rect.end.y + rect.size.y * 0.75), f.cue_color, w)
