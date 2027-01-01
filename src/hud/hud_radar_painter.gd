class_name HudRadarPainter
extends RefCounted
## The radar sphere and the drift sphere of `HudPainter`: the same canvas, the contacts as batched draws. Its few labels go through the
## painter's text callable, so the painter alone records every text drawn.

const LINE_COLOR: Color = HudLayout.LINE_COLOR
## Sides of the backings' discs.
const DOT_SEGMENTS: int = 16
## How bright the inside of a station's hull is against its edge.
const HULL_SHADE: float = 0.3
## The radar's radius its marks' sizes are given for: on a bigger radar they are larger by the same ratio.
const MARKS_RADIUS_PX: float = 78.0
## How solid the rings are: on the window, and on a screen, where a grid stands behind them.
const RING_ALPHA: float = 0.55
const SCREEN_RING_ALPHA: float = 0.7

## Where the inner ring's range stands: at its lower left, off the nose and the sides, where the contacts to fight are.
const LINEAR_LABEL_AT := Vector3(-0.7071, -0.7071, 0.0)
const LINEAR_LABEL_OFF := Vector2(-3.0, 12.0)
## Text sizes by default (`HudText`): the drift sphere's two words and the rings' ranges.
const DRIFT_PX: float = 14.0
const RING_PX: float = 17.0

static var _dot_mesh: ArrayMesh = null

# The radar's contacts as one draw per shape (`RadarMarks`): the plain marks, the hollow rim ones (broadcasts beyond
# the sensors: the tier's far allies are hundreds of them) and, on a labelled radar, the dark backings under them all.
var dots: Array[RadarDotBatch] = []
var rims: Array[RadarDotBatch] = []
var backings := RadarDotBatch.new()

var _canvas: CanvasItem = null
var _text: Callable


## `text` draws one label: (text, pos, size, color).
func _init(canvas: CanvasItem, text: Callable) -> void:
	_canvas = canvas
	_text = text
	for _shape: int in RadarMarks.COUNT:
		dots.append(RadarDotBatch.new())
		rims.append(RadarDotBatch.new())


## How many times the mark multimeshes rebuilt after Godot moved their buffers.
func rebuilds() -> int:
	var total: int = backings.rebuilds
	for shape: int in RadarMarks.COUNT:
		total += dots[shape].rebuilds + rims[shape].rebuilds
	return total


# The multimeshes' instance counts now, in `RadarModel.dot_buffers`' order.
func _held() -> PackedInt32Array:
	var plain := PackedInt32Array()
	var rim := PackedInt32Array()
	for shape: int in RadarMarks.COUNT:
		plain.append(dots[shape].instances())
		rim.append(rims[shape].instances())
	return RadarDotBuffers.held_order(plain, rim, backings.instances())


# A small sphere in the ship's frame (nose up the screen, as the radar's) with your ship at the centre and an arrow along the
# direction you are travelling: along the nose when you fly straight, off to the side when you drift, pointing at you (a short
# stalk to the equator tells above from below) when you back up. Always drawn; a dot at the centre while you are at rest.
func paint_drift(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var c: Vector2 = surface.drift_centre
	var r: float = surface.drift_radius_px
	if r <= 0.0:
		return
	var dim := Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.55)
	_canvas.draw_circle(c, r, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.06))
	_canvas.draw_arc(c, r, 0.0, TAU, 40, dim, w)
	_ring(c, r, dim, w * 0.9, 0)
	_ring(c, r, dim, w * 0.9, 1)
	_canvas.draw_polyline(PackedVector2Array([c + Vector2(0.0, -6.0 * s), c + Vector2(4.0 * s, 5.0 * s), c + Vector2(-4.0 * s, 5.0 * s), c + Vector2(0.0, -6.0 * s)]), LINE_COLOR, w * 0.75)
	_text.call("DRIFT", c + Vector2(-r, -r - 4.0 * s), HudText.of(DRIFT_PX, surface.text_most) * s, LINE_COLOR)
	if f.drift_dir == Vector3.ZERO:
		return
	var tip_point: Vector3 = f.drift_dir * 0.92
	var tip: Vector2 = RadarModel.to_screen(tip_point, c, r)
	var foot: Vector2 = RadarModel.to_screen(Vector3(tip_point.x, tip_point.y, 0.0), c, r)
	_canvas.draw_line(foot, tip, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.45), w * 0.5)
	# The shaft shades from a dim blue-green tail at your ship to a bright amber tip, so the head end is obvious at a glance.
	var tail_color := Color(0.25, 0.55, 0.7, 0.5)
	var tip_color := Color(1.0, 0.85, 0.3, 1.0)
	var segments: int = 8
	for i: int in segments:
		var t0: float = float(i) / float(segments)
		var t1: float = float(i + 1) / float(segments)
		_canvas.draw_line(c.lerp(tip, t0), c.lerp(tip, t1), tail_color.lerp(tip_color, (t0 + t1) * 0.5), w * (1.2 + 1.6 * t1))
	var along: Vector2 = (tip - c).normalized() if tip.distance_to(c) > 0.5 else Vector2.UP
	var side := Vector2(-along.y, along.x)
	var head: float = 10.0 * s
	_canvas.draw_colored_polygon(PackedVector2Array([tip, tip - along * head + side * head * 0.45, tip - along * head - side * head * 0.45]), tip_color)
	# And in words under the sphere: ahead, astern or across.
	var ahead: float = f.drift_dir.y
	var caption: String = "FWD" if ahead > 0.35 else ("AFT" if ahead < -0.35 else "SIDE")
	var caption_color: Color = tip_color if ahead > 0.35 else (Color(1.0, 0.5, 0.35) if ahead < -0.35 else LINE_COLOR)
	_text.call(caption, c + Vector2(0.0, r + (16.0 + DRIFT_PX * HudBrush.CAP_HEIGHT * (HudText.grown(DRIFT_PX, s, surface.text_most) - 1.0)) * s),
			HudText.of(DRIFT_PX, surface.text_most) * s, caption_color, HORIZONTAL_ALIGNMENT_CENTER)
	# Where you have come from: a small open circle on the far side.
	var back: Vector2 = RadarModel.to_screen(-tip_point * 0.8, c, r)
	_canvas.draw_arc(back, 3.0 * s, 0.0, TAU, 12, dim, w * 0.75)


# The radar sphere in the ship's frame with its contacts and the selection.
func paint_radar(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var c: Vector2 = surface.radar_centre
	var r: float = surface.radar_radius_px
	if r <= 0.0:
		return
	var k: float = r / MARKS_RADIUS_PX  # the same radar on every surface, only larger
	var dim := Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, SCREEN_RING_ALPHA if surface.radar_labels else RING_ALPHA)
	for outline: Dictionary in f.radar_plot.outlines:
		_station(outline, f.radar_plot.colors[int(outline["index"])], c, r, w)
	# The sphere: its outline, the equatorial ring and the forward-up meridian, all in the ship's frame.
	_canvas.draw_arc(c, r, 0.0, TAU, 48, dim, w * 0.75)
	_ring(c, r, dim, w * 0.75, 0)
	_ring(c, r, dim, w * 0.75, 1)
	if surface.radar_labels:
		# Named, with the ring where the scale turns logarithmic.
		_ring(c, r, dim, w * 0.6, 0, RadarModel.LINEAR_RADIUS)
		var ring_px: float = HudText.of(RING_PX, surface.text_most) * s
		_text.call("%d km" % int(RadarModel.MAX_RANGE_M / 1000.0), c + Vector2(r * 0.72, -r * 0.72), ring_px, LINE_COLOR)
		_text.call("%d km" % int(RadarModel.LINEAR_RANGE_M / 1000.0), RadarModel.to_screen(LINEAR_LABEL_AT * RadarModel.LINEAR_RADIUS, c, r) + LINEAR_LABEL_OFF * s, ring_px, LINE_COLOR,
				HORIZONTAL_ALIGNMENT_RIGHT)
	# The contacts in a few batched draws: every stalk in one call, then each shape's plain marks and its hollow rim ones in
	# one multimesh each, a station's rectangle first and an enemy's diamond last, then the selection.
	var plot: RadarPlot = f.radar_plot
	var to_screen: Transform2D = RadarPlot.screen_transform(c, r)
	var dot_radius: float = 3.0 * k
	var buffers: RadarDotBuffers = RadarModel.dot_buffers(plot, c, r, 6.0 * k, dot_radius, HudBrush.SHADOW, surface.radar_labels,
			_held())
	if surface.radar_labels:  # dark backings under everything, so contacts read over the octagon's grid and never hide each other
		backings.submit(_canvas, buffers.backing, buffers.backing_count, _dot_unit_mesh())
	# Own ship at the centre, nose up.
	_canvas.draw_polyline(PackedVector2Array([c + Vector2(0.0, -6.0 * k), c + Vector2(4.0 * k, 5.0 * k), c + Vector2(-4.0 * k, 5.0 * k), c + Vector2(0.0, -6.0 * k)]), LINE_COLOR, w * 0.75)
	if plot.size() == 0:
		return
	_canvas.draw_multiline_colors(to_screen * plot.stalk_units, plot.stalk_colors, w * 0.5)
	var rim_thickness: float = (w * 0.6) / dot_radius
	for shape: int in RadarMarks.COUNT:
		dots[shape].submit(_canvas, buffers.plain[shape], buffers.plain_counts[shape], RadarMarks.filled_mesh(shape))
		rims[shape].submit(_canvas, buffers.rim[shape], buffers.rim_counts[shape], RadarMarks.outline_mesh(shape, rim_thickness))
	var i: int = plot.selected_index
	if i >= 0:
		var at_selected: Vector2 = to_screen * plot.point_units[i]
		var size: float = RadarModel.mark_scale(plot, i, r, dot_radius) * RadarMarks.SELECTED_SCALE
		var place := Transform2D(0.0, Vector2(size, size), 0.0, at_selected)
		var mesh: ArrayMesh = RadarMarks.outline_mesh(plot.shapes[i], (w * 0.6) / size) if plot.rims[i] == 1 \
				else RadarMarks.filled_mesh(plot.shapes[i])
		_canvas.draw_mesh(mesh, null, place, plot.colors[i])
		_canvas.draw_arc(at_selected, 8.0 * k, 0.0, TAU, 20, plot.colors[i], w * 0.75)
	# The waypoint's contact: a square bracket pair in the waypoint's color, so no diamond means two things.
	var wp: int = f.waypoint_radar_index
	if wp >= 0 and wp < plot.point_units.size():
		for bracket: PackedVector2Array in RadarMarks.waypoint_brackets(to_screen * plot.point_units[wp], 8.0 * k):
			_canvas.draw_polyline(bracket, f.waypoint_color, w * 0.75)


# A station's hull under everything else: its shape in the category's color, bright at the edge alone and dark inside, so the rings,
# the ships near it and the point of it nearest to us read over it.
func _station(outline: Dictionary, color: Color, c: Vector2, r: float, w: float) -> void:
	for layer: Array in [[w, color], [0.0, Color(color.r * HULL_SHADE, color.g * HULL_SHADE, color.b * HULL_SHADE)]]:
		var made: Array = ClassDB.class_call_static(StationSurfaces.RADAR_CLASS, &"triangles", outline["points"], outline["counts"], c, r, layer[0])
		var points: PackedVector2Array = made[0]
		if (made[1] as PackedInt32Array).is_empty():
			return
		RenderingServer.canvas_item_add_triangle_array(_canvas.get_canvas_item(), made[1], points, PackedColorArray([layer[1]]))


# A filled unit circle, a backing.
static func _dot_unit_mesh() -> ArrayMesh:
	if _dot_mesh != null:
		return _dot_mesh
	var vertices := PackedVector2Array([Vector2.ZERO])
	var indices := PackedInt32Array()
	for i: int in DOT_SEGMENTS:
		var a: float = TAU * float(i) / float(DOT_SEGMENTS)
		vertices.append(Vector2(cos(a), sin(a)))
		indices.append_array(PackedInt32Array([0, 1 + i, 1 + (i + 1) % DOT_SEGMENTS]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	_dot_mesh = ArrayMesh.new()
	_dot_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _dot_mesh


# A ring of the radar sphere at `reach` of its radius: 0 = the equatorial plane (X/Y), 1 = the vertical plane through the nose (Y/Z).
func _ring(c: Vector2, r: float, color: Color, w: float, kind: int, reach: float = 1.0) -> void:
	var points := PackedVector2Array()
	for i: int in range(49):
		var a: float = TAU * float(i) / 48.0
		var p: Vector3 = Vector3(cos(a), sin(a), 0.0) if kind == 0 else Vector3(0.0, cos(a), sin(a))
		points.append(RadarModel.to_screen(p * reach, c, r))
	_canvas.draw_polyline(points, color, w)
