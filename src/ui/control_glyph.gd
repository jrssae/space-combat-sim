class_name ControlGlyph
extends RefCounted
## Draws one control's symbol (`ControlSymbols` ids) at a text's size, in line art of our own: what is on the pad is round and solid (a
## letter in a circle, shoulders, triggers, the D-pad, a stick's cap), a key is a box with its name, and the mouse is a mouse. The shape
## alone tells them apart; a face button's tint only helps. Every symbol has a dark ground and edge, so it reads over stars, a planet and
## the station.
##
## A stick to press down (L3, R3) moves by itself: its poses are drawn once, each as a slice of the canvas's own animation, so nothing
## redraws the text while it runs. Measures are shares of the text's size.

## The height of a symbol, from the middle of the capitals half up and half down.
const HEIGHT: float = 1.56
## The height of the font's capitals.
const CAP_HEIGHT: float = 0.72
const INK: Color = Color(0.94, 0.98, 0.96)
const GROUND: Color = Color(0.03, 0.07, 0.07, 0.94)
## The letters' tints of an Xbox pad, which has them; the other pads' letters are plain.
const TINTS: Dictionary[StringName, Color] = {&"a": Color(0.56, 0.9, 0.5), &"b": Color(1.0, 0.56, 0.5), &"x": Color(0.55, 0.78, 1.0),
		&"y": Color(1.0, 0.86, 0.42)}
const _TINTED: Array[StringName] = [PadLayout.XBOX_360, PadLayout.XBOX_ONE, PadLayout.GENERIC]
## A symbol in smaller text than this keeps this size: its letter would be lost.
const LEAST_PX: int = 15
## The free room at either side of a symbol.
const SIDE: float = 0.06
const _ARROW_KEYS: Dictionary[String, Vector2] = {"UP": Vector2.UP, "DOWN": Vector2.DOWN, "LEFT": Vector2.LEFT, "RIGHT": Vector2.RIGHT}
## What a keyboard prints on its long-named keys.
const _CAPS: Dictionary[String, String] = {"PAGE UP": "PGUP", "PAGE DOWN": "PGDN", "DELETE": "DEL"}
const _WAYS: Dictionary[String, Vector2] = {"u": Vector2.UP, "d": Vector2.DOWN, "l": Vector2.LEFT, "r": Vector2.RIGHT}
## A sign's stroke in a button, over the button's own rim.
const SIGN_WIDTHS: float = 1.4
# The room an arrow beside a stick takes.
const _AROUND: float = 0.26
## The press: how long one round takes, s, and its poses, `[until (share of the round), how far down]`.
const PRESS_S: float = 1.1
const PRESS_POSES: Array[Vector2] = [Vector2(0.4, 0.0), Vector2(0.44, 0.3), Vector2(0.48, 0.7), Vector2(0.78, 1.0), Vector2(0.84, 0.7),
		Vector2(0.9, 0.35), Vector2(0.95, 0.12), Vector2(1.0, 0.0)]

## Whether a stick's press runs; off, its cap stands still under its arrow.
static var moving: bool = true


## The room symbol `id` takes in a line of text of `px`, its sides' free room with it.
static func width(font: Font, id: String, px: int) -> float:
	var size: int = size_in(px)
	return ceilf(_body_width(font, id, float(size)) + 2.0 * SIDE * size)


## The size a symbol is drawn at in text of `px`.
static func size_in(px: int) -> int:
	return maxi(px, LEAST_PX)


## Draws symbol `id` with its left end at `at.x` in a line whose baseline is `at.y`.
static func draw(canvas: CanvasItem, font: Font, id: String, at: Vector2, px: int, alpha: float = 1.0) -> void:
	var size: int = size_in(px)
	var pen := Pen.new(canvas, font, float(size), alpha)
	var wide: float = width(font, id, px)
	var body: float = wide - 2.0 * SIDE * size
	var middle := Vector2(at.x + wide * 0.5, at.y - CAP_HEIGHT * 0.5 * px)
	var parts: PackedStringArray = id.split(":", true, 1)
	if parts[0] == "key":
		_draw_key(pen, middle, body, parts[1])
		return
	parts = id.split(":")
	var ways: String = parts[2] if parts.size() == 3 else ""
	if parts[0] == "mouse":
		_draw_mouse(pen, middle, parts[1], ways)
		return
	match parts[1]:
		"dpad":
			_draw_dpad(pen, middle, ways)
		"ls", "rs":
			_draw_stick(pen, middle, parts[1], ways)
		"l3", "r3":
			_draw_press(pen, middle, parts[1])
		_:
			_draw_button(pen, middle, body, StringName(parts[1]))


static func _body_width(font: Font, id: String, u: float) -> float:
	var parts: PackedStringArray = id.split(":", true, 1)
	if parts[0] == "key":
		return maxf(1.3 * u, _text_width(font, _CAPS.get(parts[1], parts[1]), 0.82 * u) + 0.62 * u) if not _ARROW_KEYS.has(parts[1]) else 1.3 * u
	parts = id.split(":")
	if parts[0] == "mouse":
		return 1.62 * u if parts[1] == "move" else (1.02 + (0.42 if parts[1] == "wheel" else 0.0) + (0.16 if parts[1].to_int() > 3 else 0.0)) * u
	match parts[1]:
		"dpad":
			return 1.4 * u
		"ls", "rs":
			var ways: String = parts[2] if parts.size() == 3 else ""
			return (1.4 + _AROUND * (int(ways.contains("l")) + int(ways.contains("r")))) * u
		"l3", "r3":
			return maxf(1.5 * u, _text_width(font, _tag(parts[1]), 0.8 * u) + 0.6 * u)
	var tag: String = _tag(parts[1])
	if tag.length() == 1 or _is_mark(StringName(parts[1])) or has_sign(StringName(parts[1])):
		return 1.4 * u
	return _text_width(font, tag, 0.8 * u) + (0.8 if _is_shoulder(parts[1]) else 0.95 + (0.4 if _has_arrow(parts[1]) else 0.0)) * u


static func _tag(part: String) -> String:
	return PadLegend.tag_of(StringName(part)).to_upper()


static func _is_shoulder(part: String) -> bool:
	return part in ["lb", "rb", "lt", "rt"]


## A PlayStation pad's four buttons have a sign and no letter.
static func has_sign(part: StringName) -> bool:
	return PadLayout.active == PadLayout.PLAYSTATION and part in [&"a", &"b", &"x", &"y"]


# The Xbox One's View and Menu have a mark and no word.
static func _is_mark(part: StringName) -> bool:
	return PadLayout.active == PadLayout.XBOX_ONE and (part == &"back" or part == &"start")


# The Xbox 360's Back and Start have an arrow beside the word.
static func _has_arrow(part: String) -> bool:
	return part in ["back", "start"] and PadLayout.active in [PadLayout.XBOX_360, PadLayout.GENERIC]


static func _text_width(font: Font, text: String, size: float) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, roundi(size)).x


# A letter in a circle, a word in a pill, a shoulder or a trigger.
static func _draw_button(pen: Pen, at: Vector2, wide: float, part: StringName) -> void:
	var u: float = pen.u
	var tag: String = _tag(part)
	if part == &"lb" or part == &"rb":
		var high: float = 1.08 * u
		pen.box(Rect2(at - Vector2(wide, high) * 0.5, Vector2(wide, high)), _mirrored(part == &"rb", 0.62 * u, 0.2 * u, 0.2 * u))
		pen.word(tag, at, 0.8 * u)
	elif part == &"lt" or part == &"rt":
		var high: float = 1.44 * u
		pen.box(Rect2(at - Vector2(wide, high) * 0.5, Vector2(wide, high)), _mirrored(part == &"rt", 0.85 * u, 0.5 * u, 0.1 * u))
		pen.word(tag, at + Vector2(0.0, 0.2 * u), 0.8 * u)
	elif _is_mark(part) and part == &"start":
		pen.disc(at, 0.68 * u, GROUND, INK)
		for y: float in [-0.24, 0.0, 0.24]:
			pen.line(at + Vector2(-0.32, y) * u, at + Vector2(0.32, y) * u)
	elif _is_mark(part):
		pen.disc(at, 0.68 * u, GROUND, INK)
		var pane := Vector2(0.42, 0.36) * u
		pen.frame(Rect2(at + Vector2(-0.34, -0.3) * u, pane), GROUND)
		pen.frame(Rect2(at + Vector2(-0.08, -0.06) * u, pane), GROUND)
	elif has_sign(part):
		pen.disc(at, 0.7 * u, GROUND, INK)
		_draw_sign(pen, at, part)
	elif tag == "+" or tag == "-":
		pen.disc(at, 0.7 * u, GROUND, INK)
		pen.line(at - Vector2(0.34 * u, 0.0), at + Vector2(0.34 * u, 0.0), 1.4)
		if tag == "+":
			pen.line(at - Vector2(0.0, 0.34 * u), at + Vector2(0.0, 0.34 * u), 1.4)
	elif tag.length() == 1:
		var tint: Color = TINTS.get(part, INK) if _TINTED.has(PadLayout.active) else INK
		pen.disc(at, 0.7 * u, GROUND, tint)
		pen.word(tag, at, 0.92 * u, tint)
	else:
		var high: float = 1.24 * u
		pen.box(Rect2(at - Vector2(wide, high) * 0.5, Vector2(wide, high)), _mirrored(false, high * 0.5, high * 0.5, high * 0.5))
		if _has_arrow(part):
			var way: float = -1.0 if part == &"back" else 1.0
			pen.arrow(at + Vector2(way * (wide * 0.5 - 0.42 * u), 0.0), Vector2(way, 0.0), 0.3 * u)
			at.x -= way * 0.18 * u
		pen.word(tag, at, 0.8 * u)


## The sign of such a button alone, in `ink`, for text of `px`: the controller's drawing has the button itself.
static func draw_sign(canvas: CanvasItem, part: StringName, at: Vector2, px: float, ink: Color) -> void:
	var pen := Pen.new(canvas, null, px, 1.0)
	pen.ink = ink
	_draw_sign(pen, at, part)


# A cross, circle, square or triangle: plain strokes, heavier than the button's rim and well inside it, so that the circle too is a sign
# on the button.
static func _draw_sign(pen: Pen, at: Vector2, part: StringName) -> void:
	var u: float = pen.u
	var points := PackedVector2Array()
	match part:
		&"a":
			for way: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
				pen.line(at - way * 0.26 * u, at + way * 0.26 * u, SIGN_WIDTHS)
		&"b":
			pen.ring(at, 0.28 * u, SIGN_WIDTHS)
		&"x":
			points = [Vector2(-0.25, -0.25), Vector2(0.25, -0.25), Vector2(0.25, 0.25), Vector2(-0.25, 0.25)]
		&"y":
			points = [Vector2(0.0, -0.36), Vector2(0.33, 0.21), Vector2(-0.33, 0.21)]
	if not points.is_empty():
		for i: int in points.size():
			points[i] = at + points[i] * u
		pen.outline(points, SIGN_WIDTHS)


# Corner radii: top left, top right, bottom right, bottom left. `outer` is the pad's outside corner, the left one unless `right`.
static func _mirrored(right: bool, outer: float, inner: float, bottom: float) -> Vector4:
	return Vector4(inner, outer, bottom, bottom) if right else Vector4(outer, inner, bottom, bottom)


# A cross; the arms pressed are solid.
static func _draw_dpad(pen: Pen, at: Vector2, ways: String) -> void:
	var u: float = pen.u
	var half: float = 0.68 * u
	var arm: float = 0.235 * u
	var cross := PackedVector2Array()
	for corner: Vector2 in [Vector2(-arm, -half), Vector2(arm, -half), Vector2(arm, -arm), Vector2(half, -arm), Vector2(half, arm),
			Vector2(arm, arm), Vector2(arm, half), Vector2(-arm, half), Vector2(-arm, arm), Vector2(-half, arm), Vector2(-half, -arm),
			Vector2(-arm, -arm)]:
		cross.append(at + corner)
	pen.shape(cross, GROUND)
	for way: String in ways:
		var to: Vector2 = _WAYS[way]
		var across := Vector2(absf(to.y), absf(to.x)) * arm
		pen.block(Rect2(at + to * arm * 0.9 - across, Vector2.ZERO).expand(at + to * half + across), INK)


# A stick from above: its solid cap with the letter, inside the ring it moves in, pushed the way of the arrow outside the ring.
static func _draw_stick(pen: Pen, at: Vector2, part: String, ways: String) -> void:
	var u: float = pen.u
	var lean := Vector2.ZERO
	for way: String in ways:
		lean += _WAYS.get(way, Vector2.ZERO)
	var aside: bool = ways.contains("l") or ways.contains("r")
	var up_down: bool = ways.contains("u") or ways.contains("d")
	var ring: float = (0.52 if up_down else 0.64) * u
	at.x += (int(ways.contains("l")) - int(ways.contains("r"))) * 0.5 * _AROUND * u
	pen.disc(at, ring, GROUND, INK)
	pen.dot(at + lean * 0.07 * u, ring - 0.13 * u)
	pen.word(part.left(1).to_upper(), at + lean * 0.07 * u, (0.68 if up_down else 0.8) * u, GROUND)
	if aside or up_down:
		for way: String in ways:
			pen.arrow(at + (_WAYS[way] as Vector2) * (ring + 0.17 * u), _WAYS[way], 0.24 * u)
	elif ways == ControlSymbols.DIAGONALS:
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			pen.arrow(at + corner * 0.6 * u, corner.normalized(), 0.24 * u)


# A stick from the side, pressed down: the arrow pushes the cap onto its base and lets it up again.
static func _draw_press(pen: Pen, at: Vector2, part: String) -> void:
	if not moving:
		_draw_pressed(pen, at, part, 0.0)
		return
	var from: float = 0.0
	for pose: Vector2 in PRESS_POSES:
		pen.canvas.draw_animation_slice(PRESS_S, from * PRESS_S, pose.x * PRESS_S)
		_draw_pressed(pen, at, part, pose.y)
		pen.canvas.draw_end_animation()
		from = pose.x


static func _draw_pressed(pen: Pen, at: Vector2, part: String, down: float) -> void:
	var u: float = pen.u
	var tag: String = _tag(part)
	var wide: float = _body_width(pen.font, "pad:" + part, u)
	var drop: float = 0.24 * u * down
	var base: float = at.y + 0.7 * u
	var cap := Rect2(at.x - wide * 0.5, at.y - 0.5 * u + drop, wide, 0.86 * u)
	pen.block(Rect2(at.x - 0.2 * u, cap.end.y - 0.1 * u, 0.4 * u, base - cap.end.y + 0.1 * u), INK.darkened(0.35))
	pen.edged_line(Vector2(at.x - wide * 0.5, base), Vector2(at.x + wide * 0.5, base), 1.5)
	pen.arrow(Vector2(at.x, cap.position.y - 0.17 * u), Vector2.DOWN, 0.24 * u)
	pen.box(cap, _mirrored(false, 0.3 * u, 0.3 * u, 0.3 * u), INK)
	pen.word(tag, cap.get_center(), 0.8 * u, GROUND)


# The key's name on its cap; the lower edge shows the key's front.
static func _draw_key(pen: Pen, at: Vector2, wide: float, text: String) -> void:
	var u: float = pen.u
	var high: float = 1.34 * u
	var cap := Rect2(at - Vector2(wide, high) * 0.5, Vector2(wide, high))
	pen.box(cap, _mirrored(false, 0.2 * u, 0.2 * u, 0.2 * u), GROUND, INK, 0.18 * u)
	var face: Vector2 = at - Vector2(0.0, 0.07 * u)
	if _ARROW_KEYS.has(text):
		pen.arrow(face, _ARROW_KEYS[text], 0.5 * u)
	else:
		pen.word(_CAPS.get(text, text), face, 0.82 * u)


# The mouse from above, the button meant solid; the two at its side stand out of its left edge, with the number.
static func _draw_mouse(pen: Pen, at: Vector2, what: String, ways: String) -> void:
	var u: float = pen.u
	var button: int = what.to_int()
	var move: bool = what == "move"
	var size: Vector2 = (Vector2(0.7, 0.96) if move else Vector2(0.98, 1.46)) * u
	if button > 3:
		at.x += 0.08 * u
	elif what == "wheel":
		at.x -= 0.21 * u
	var body := Rect2(at - size * 0.5, size)
	var round_px: float = size.x * 0.5
	if button > 3:
		for i: int in 2:  # 5 is the front one
			var nub := Rect2(body.position + Vector2(-0.16, 0.36 + 0.36 * i) * u, Vector2(0.24, 0.3) * u)
			pen.box(nub, Vector4.ONE * 0.08 * u, INK if button == 5 - i else GROUND)
	pen.box(body, _mirrored(false, round_px, round_px, round_px))
	if button > 3:
		pen.word(str(button), at, 0.84 * u)
		return
	var split: float = body.position.y + size.y * 0.44
	var edge: float = pen.stroke
	if button == 1:
		pen.box(Rect2(body.position, Vector2(size.x * 0.5, size.y * 0.44)), Vector4(round_px, 0.0, 0.0, 0.0), INK)
	elif button == 2:
		pen.box(Rect2(at.x, body.position.y, size.x * 0.5, size.y * 0.44), Vector4(0.0, round_px, 0.0, 0.0), INK)
	pen.line(Vector2(body.position.x + edge, split), Vector2(body.end.x - edge, split))
	pen.line(Vector2(at.x, body.position.y + edge), Vector2(at.x, split))
	if button == 3 or what == "wheel":
		var wheel := Vector2(0.32, 0.5) * u
		pen.box(Rect2(Vector2(at.x, body.position.y + size.y * 0.27) - wheel * 0.5, wheel), Vector4.ONE * 0.16 * u, INK, GROUND)
	if what == "wheel":  # rolled one way, or either
		for way: String in (ways if not ways.is_empty() else "ud"):
			var apart: Vector2 = (_WAYS[way] as Vector2) * (0.0 if ways.length() == 1 else 0.24 * u)
			pen.arrow(Vector2(body.end.x + 0.24 * u, at.y) + apart, _WAYS[way], 0.34 * u)
	if move:
		for way: Vector2 in _WAYS.values():
			pen.arrow(at + way * (size * 0.5 + Vector2.ONE * 0.18 * u), way, 0.24 * u)


## The strokes one symbol is drawn with: its canvas, its size and how solid it is.
class Pen extends RefCounted:
	# The boxes drawn so far, by their looks: a few dozen, shared by every symbol.
	static var _boxes: Dictionary[Array, StyleBoxFlat] = {}

	var canvas: CanvasItem = null
	var font: Font = null
	var u: float = 0.0
	var alpha: float = 1.0
	var ink: Color = INK
	## A line's width, and the dark edge's round every shape.
	var stroke: float = 1.0
	var edge: float = 1.0

	func _init(p_canvas: CanvasItem, p_font: Font, size: float, p_alpha: float) -> void:
		canvas = p_canvas
		font = p_font
		u = size
		alpha = p_alpha
		stroke = maxf(size * 0.085, 1.25)
		edge = maxf(size * 0.08, 1.5)

	func _seen(color: Color) -> Color:
		return Color(color, color.a * alpha)

	## A rounded box (`corners`: top left, top right, bottom right, bottom left) with its dark edge; `front`: a thicker lower rim.
	func box(rect: Rect2, corners: Vector4, fill: Color = GROUND, rim: Color = INK, front: float = 0.0) -> void:
		var grown := corners + Vector4.ONE * edge
		canvas.draw_style_box(_box(grown, _seen(GameFonts.SHADOW_COLOR), Color.TRANSPARENT, 0.0, 0.0), rect.grow(edge))
		canvas.draw_style_box(_box(corners, _seen(fill), _seen(rim), stroke, maxf(front, stroke)), rect)

	func disc(at: Vector2, radius: float, fill: Color, rim: Color) -> void:
		box(Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), Vector4.ONE * radius, fill, rim)

	## A solid round without a rim or an edge.
	func dot(at: Vector2, radius: float) -> void:
		canvas.draw_style_box(_box(Vector4.ONE * radius, _seen(INK), Color.TRANSPARENT, 0.0, 0.0),
				Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0))

	func ring(at: Vector2, radius: float, widths: float) -> void:
		canvas.draw_arc(at, radius, 0.0, TAU, 32, _seen(ink), stroke * widths, true)

	## A closed outline whose corners meet: it begins and ends in the middle of a side.
	func outline(points: PackedVector2Array, widths: float) -> void:
		var start: Vector2 = (points[-1] + points[0]) * 0.5
		canvas.draw_polyline(PackedVector2Array([start]) + points + PackedVector2Array([start]), _seen(ink), stroke * widths, true)

	func frame(rect: Rect2, fill: Color) -> void:
		canvas.draw_style_box(_box(Vector4.ZERO, _seen(fill), _seen(INK), stroke, stroke), rect)

	func block(rect: Rect2, color: Color) -> void:
		canvas.draw_rect(rect, _seen(color), true)

	func line(from: Vector2, to: Vector2, widths: float = 1.0) -> void:
		canvas.draw_line(from, to, _seen(ink), stroke * widths, true)

	## A line on open ground, with the dark edge.
	func edged_line(from: Vector2, to: Vector2, widths: float) -> void:
		var past: Vector2 = (to - from).normalized() * edge
		canvas.draw_line(from - past, to + past, _seen(GameFonts.SHADOW_COLOR), stroke * widths + 2.0 * edge, true)
		line(from, to, widths)

	func shape(points: PackedVector2Array, fill: Color) -> void:
		var closed: PackedVector2Array = points.duplicate()
		closed.append(points[0])
		canvas.draw_polyline(closed, _seen(GameFonts.SHADOW_COLOR), stroke + 2.0 * edge, true)
		canvas.draw_colored_polygon(points, _seen(fill))
		canvas.draw_polyline(closed, _seen(INK), stroke, true)

	## A solid arrowhead `size` long with its middle at `at`.
	func arrow(at: Vector2, way: Vector2, size: float) -> void:
		var across: Vector2 = way.orthogonal() * size * 0.72
		var head := PackedVector2Array([at + way * size * 0.5, at - way * size * 0.5 + across, at - way * size * 0.5 - across])
		var closed := PackedVector2Array([head[0], head[1], head[2], head[0]])
		canvas.draw_polyline(closed, _seen(GameFonts.SHADOW_COLOR), edge * 2.0, true)
		canvas.draw_colored_polygon(head, _seen(INK))
		canvas.draw_polyline(closed, _seen(INK), 1.0, true)

	## Capitals of `size` with their middle at `at`.
	func word(text: String, at: Vector2, size: float, color: Color = INK) -> void:
		var px: int = roundi(size)
		var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
		canvas.draw_string(font, at + Vector2(-wide * 0.5, CAP_HEIGHT * 0.5 * px), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, _seen(color))

	static func _box(corners: Vector4, fill: Color, rim: Color, rim_px: float, front_px: float) -> StyleBoxFlat:
		var key: Array = [corners, fill, rim, rim_px, front_px]
		var made: StyleBoxFlat = _boxes.get(key)
		if made != null:
			return made
		made = StyleBoxFlat.new()
		made.bg_color = fill
		made.border_color = rim
		made.set_border_width_all(roundi(rim_px))
		made.border_width_bottom = roundi(front_px)
		made.corner_radius_top_left = roundi(corners.x)
		made.corner_radius_top_right = roundi(corners.y)
		made.corner_radius_bottom_right = roundi(corners.z)
		made.corner_radius_bottom_left = roundi(corners.w)
		made.corner_detail = 10
		if _boxes.size() >= 512:  # a fading line makes a box for every step
			_boxes.clear()
		_boxes[key] = made
		return made
