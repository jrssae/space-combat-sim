class_name HudClock
extends RefCounted
## A mission's timed run on the HUD (`MissionClock`): the time, and left of it the mark for how it stands, each a shape of its own and not
## only a color: a trophy, a check mark, an open circle, a cross. At the top center in both views, under the acknowledgement line and
## where a control check's hint would be; it is not shown while there is one.

## By default (`HudText`) the text's baseline and size, the mark's height and its gap to the text, at 1080 px high.
const BASELINE_PX: float = 182.0
const TEXT_PX: float = 34.0
const MARK_PX: float = 30.0
const GAP_PX: float = 14.0
## The run it is centered on: a longer one grows to the right, so the digits before the point move only as one is added.
const CENTERED_ON: String = "00.000"
const LONGEST: String = "000.000"
const COLORS: Dictionary = {
	MissionClock.BEST: Color(1.0, 0.82, 0.25),
	MissionClock.GOOD: Factions.HUD_LINE_COLOR,
	MissionClock.SLOW: Color(0.9, 0.95, 0.92),
	MissionClock.STRUCK: Color(1.0, 0.25, 0.2),
}
## The mark's lines, as shares of its height, and how far their dark edge stands out.
const LINE_SHARE: float = 0.16
const EDGE_SHARE: float = 0.1
# The trophy in a square of 1 by 1 round its middle: the bowl, the stem on its foot, and a handle's middle and radius.
const _BOWL: Array[Vector2] = [Vector2(-0.27, -0.48), Vector2(0.27, -0.48), Vector2(0.25, -0.2), Vector2(0.15, 0.02), Vector2(0.05, 0.1),
		Vector2(-0.05, 0.1), Vector2(-0.15, 0.02), Vector2(-0.25, -0.2)]
const _STEM: Rect2 = Rect2(-0.05, 0.06, 0.1, 0.28)
const _FOOT: Rect2 = Rect2(-0.24, 0.34, 0.48, 0.14)
const _HANDLE: Vector2 = Vector2(0.27, -0.27)
const _HANDLE_RADIUS: float = 0.15


## Where the mark (a square) and the text's baseline go in a window of `viewport`: `{scale, mark: Rect2, text: Vector2}`.
static func place(viewport: Vector2) -> Dictionary:
	var s: float = maxf(viewport.y / 1080.0, 0.25)
	var px: int = HudBrush.px_of(HudText.of(TEXT_PX) * s)
	var side: float = MARK_PX * HudText.grown(TEXT_PX, s) * s
	var baseline: float = HudText.stacked(BASELINE_PX, s) * s
	var width: float = side + GAP_PX * s + GameFonts.line_width(GameFonts.body(), CENTERED_ON, px)
	var left: float = (viewport.x - width) * 0.5
	var middle: float = baseline - HudBrush.CAP_HEIGHT * px * 0.5
	return {"scale": s, "mark": Rect2(left, middle - side * 0.5, side, side), "text": Vector2(left + side + GAP_PX * s, baseline)}


## The box it takes at most.
static func box(viewport: Vector2) -> Rect2:
	var at: Dictionary = place(viewport)
	var mark: Rect2 = at["mark"]
	var width: float = GameFonts.line_width(GameFonts.body(), LONGEST, HudBrush.px_of(HudText.of(TEXT_PX) * float(at["scale"])))
	return mark.expand(at["text"]).expand(Vector2((at["text"] as Vector2).x + width, mark.end.y)).grow(4.0 * float(at["scale"]))


static func paint(brush: HudBrush, f: HudFrame) -> void:
	var at: Dictionary = place(f.viewport_size)
	brush.text(f.clock_text, at["text"], HudText.of(TEXT_PX) * float(at["scale"]), HudLayout.LINE_COLOR)
	draw_mark(brush, f.clock_mark, at["mark"])


## Draws `mark` (one of `MissionClock`'s) in the square `rect`: its dark edge, then the shape.
static func draw_mark(brush: HudBrush, mark: StringName, rect: Rect2) -> void:
	var color: Color = COLORS[mark]
	var line: float = maxf(rect.size.y * LINE_SHARE, 1.5)
	_shape(brush.canvas, mark, rect, GameFonts.SHADOW_COLOR, line, maxf(rect.size.y * EDGE_SHARE, 1.0))
	_shape(brush.canvas, mark, rect, color, line, 0.0)
	if brush.record_text:
		brush.note(mark, rect, color)


# One pass over a mark, every part `grown` px larger on each side.
static func _shape(canvas: CanvasItem, mark: StringName, rect: Rect2, color: Color, line: float, grown: float) -> void:
	var mid: Vector2 = rect.get_center()
	var side: float = rect.size.y
	var w: float = line + grown * 2.0
	match mark:
		MissionClock.BEST:
			var bowl := PackedVector2Array()
			for p: Vector2 in _BOWL:
				bowl.append(mid + p * side)
			if grown > 0.0:
				bowl = Geometry2D.offset_polygon(bowl, grown)[0]
			canvas.draw_colored_polygon(bowl, color)
			for part: Rect2 in [_STEM, _FOOT]:
				canvas.draw_rect(Rect2(mid + part.position * side, part.size * side).grow(grown), color, true)
			for out: float in [-1.0, 1.0]:
				var middle: Vector2 = mid + Vector2(_HANDLE.x * out, _HANDLE.y) * side
				var from: float = -PI * 0.5 if out > 0.0 else PI * 0.5
				canvas.draw_arc(middle, _HANDLE_RADIUS * side, from, from + PI, 16, color, line * 0.55 + grown * 2.0, true)
		MissionClock.GOOD:
			_stroke(canvas, [mid + Vector2(-0.4, 0.02) * side, mid + Vector2(-0.12, 0.32) * side, mid + Vector2(0.42, -0.34) * side], color, w)
		MissionClock.SLOW:
			canvas.draw_arc(mid, side * 0.36, 0.0, TAU, 48, color, w, true)
		MissionClock.STRUCK:
			_stroke(canvas, [mid + Vector2(-0.36, -0.36) * side, mid + Vector2(0.36, 0.36) * side], color, w)
			_stroke(canvas, [mid + Vector2(0.36, -0.36) * side, mid + Vector2(-0.36, 0.36) * side], color, w)


# A line through `points` with round ends and corners.
static func _stroke(canvas: CanvasItem, points: Array[Vector2], color: Color, w: float) -> void:
	for i: int in points.size() - 1:
		canvas.draw_line(points[i], points[i + 1], color, w, true)
	for p: Vector2 in points:
		canvas.draw_circle(p, w * 0.5, color, true, -1.0, true)
