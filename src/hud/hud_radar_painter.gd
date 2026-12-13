class_name HudRadarPainter
extends RefCounted
## The radar sphere and the drift sphere of `HudPainter`: the same canvas, the contacts as batched draws. Its few labels go through the
## painter's text callable, so the painter alone records every text drawn.

const LINE_COLOR: Color = HudLayout.LINE_COLOR
## Sides of the radar's batched dots: round at their few pixels.
const DOT_SEGMENTS: int = 16

static var _dot_mesh: ArrayMesh = null
# Hollow rim dots' rings, by their thickness over their radius.
static var _ring_meshes: Dictionary = {}

# The radar's contacts as one draw each: the dots and, on a labelled radar, their dark backings.
var dots := RadarDotBatch.new()
var backings := RadarDotBatch.new()
# The hollow rim dots (broadcasts beyond the sensors) as one draw too: the tier's far allies are hundreds of them.
var rims := RadarDotBatch.new()

var _canvas: CanvasItem = null
var _text: Callable


## `text` draws one label: (text, pos, size, color).
func _init(canvas: CanvasItem, text: Callable) -> void:
	_canvas = canvas
	_text = text


## How many times the dot multimeshes rebuilt after Godot moved their buffers.
func rebuilds() -> int:
	return dots.rebuilds + rims.rebuilds + backings.rebuilds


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
	_text.call("DRIFT", c + Vector2(-r, -r - 4.0 * s), 12.0 * s, LINE_COLOR)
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
	_text.call(caption, c + Vector2(0.0, r + 16.0 * s), 12.0 * s, caption_color, HORIZONTAL_ALIGNMENT_CENTER)
	# Where you have come from: a small open circle on the far side.
	var back: Vector2 = RadarModel.to_screen(-tip_point * 0.8, c, r)
	_canvas.draw_arc(back, 3.0 * s, 0.0, TAU, 12, dim, w * 0.75)


# The radar sphere in the ship's frame with its contacts and the selection.
func paint_radar(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var c: Vector2 = surface.radar_centre
	var r: float = surface.radar_radius_px
	if r <= 0.0:
		return
	var k: float = r / HudLayout.RADAR_RADIUS_UNITS  # the same radar on every surface, only larger
	var dim := Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7 if surface.radar_labels else 0.35)
	# The sphere: its outline, the equatorial ring and the forward-up meridian, all in the ship's frame.
	_canvas.draw_arc(c, r, 0.0, TAU, 48, dim, w * 0.75)
	_ring(c, r, dim, w * 0.75, 0)
	_ring(c, r, dim, w * 0.75, 1)
	if surface.radar_labels:
		# Named, with the ring where the scale turns logarithmic.
		_ring(c, r, dim, w * 0.6, 0, RadarModel.LINEAR_RADIUS)
		_text.call("%d km" % int(RadarModel.MAX_RANGE_M / 1000.0), c + Vector2(r * 0.72, -r * 0.72), 14.0 * s, LINE_COLOR)
		_text.call("%d km" % int(RadarModel.LINEAR_RANGE_M / 1000.0), RadarModel.to_screen(Vector3(RadarModel.LINEAR_RADIUS, 0.0, 0.0), c, r) + Vector2(4.0, -3.0) * s, 14.0 * s, LINE_COLOR)
	# The contacts in a few batched draws: every stalk in one call, every plain dot in one multimesh, every hollow rim
	# dot in another, then the selection.
	var plot: RadarPlot = f.radar_plot
	var to_screen: Transform2D = RadarPlot.screen_transform(c, r)
	var buffers: RadarDotBuffers = RadarModel.dot_buffers(plot, c, r, 5.5 * k, 3.0 * k, HudPainter.TEXT_SHADOW, surface.radar_labels,
			PackedInt32Array([dots.instances(), rims.instances(), backings.instances()]))
	if surface.radar_labels:  # dark backings under everything, so contacts read over the octagon's grid and never hide each other
		backings.submit(_canvas, buffers.backing, buffers.backing_count, _dot_unit_mesh())
	# Own ship at the centre, nose up.
	_canvas.draw_polyline(PackedVector2Array([c + Vector2(0.0, -6.0 * k), c + Vector2(4.0 * k, 5.0 * k), c + Vector2(-4.0 * k, 5.0 * k), c + Vector2(0.0, -6.0 * k)]), LINE_COLOR, w * 0.75)
	if plot.size() == 0:
		return
	_canvas.draw_multiline_colors(to_screen * plot.stalk_units, plot.stalk_colors, w * 0.5)
	dots.submit(_canvas, buffers.plain, buffers.plain_count, _dot_unit_mesh())
	# A broadcast beyond the sensors is hollow, on the rim: every one but the selection in one ring multimesh.
	rims.submit(_canvas, buffers.rim, buffers.rim_count, _ring_unit_mesh((w * 0.6) / (3.0 * k)))
	var i: int = plot.selected_index
	if i >= 0:
		var at_selected: Vector2 = to_screen * plot.point_units[i]
		if plot.rims[i] == 1:
			_canvas.draw_arc(at_selected, 4.5 * k, 0.0, TAU, 12, plot.colors[i], w * 0.6)
		else:
			_canvas.draw_circle(at_selected, 4.5 * k, plot.colors[i])
		_canvas.draw_arc(at_selected, 8.0 * k, 0.0, TAU, 20, plot.colors[i], w * 0.75)
	# The waypoint's contact: a diamond in the HUD's own colour, as its marker in the view.
	var wp: int = f.waypoint_radar_index
	if wp >= 0 and wp < plot.point_units.size():
		var at_waypoint: Vector2 = to_screen * plot.point_units[wp]
		var d: float = 9.0 * k
		_canvas.draw_polyline(PackedVector2Array([at_waypoint + Vector2(0.0, -d), at_waypoint + Vector2(d, 0.0), at_waypoint + Vector2(0.0, d),
				at_waypoint + Vector2(-d, 0.0), at_waypoint + Vector2(0.0, -d)]), LINE_COLOR, w * 0.75)


# A filled unit circle, the radar's dot.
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


# A unit ring of `thickness` (over its radius), centred on the radius: a hollow rim dot. Kept per thickness.
static func _ring_unit_mesh(thickness: float) -> ArrayMesh:
	var key: int = roundi(thickness * 1000.0)
	if _ring_meshes.has(key):
		return _ring_meshes[key]
	var inner: float = maxf(1.0 - thickness * 0.5, 0.0)
	var outer: float = 1.0 + thickness * 0.5
	var vertices := PackedVector2Array()
	var indices := PackedInt32Array()
	for i: int in DOT_SEGMENTS:
		var a: float = TAU * float(i) / float(DOT_SEGMENTS)
		vertices.append(Vector2(cos(a), sin(a)) * inner)
		vertices.append(Vector2(cos(a), sin(a)) * outer)
		var j: int = (i + 1) % DOT_SEGMENTS
		indices.append_array(PackedInt32Array([2 * i, 2 * i + 1, 2 * j + 1, 2 * i, 2 * j + 1, 2 * j]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_ring_meshes[key] = mesh
	return mesh


# A ring of the radar sphere at `reach` of its radius: 0 = the equatorial plane (X/Y), 1 = the vertical plane through the nose (Y/Z).
func _ring(c: Vector2, r: float, color: Color, w: float, kind: int, reach: float = 1.0) -> void:
	var points := PackedVector2Array()
	for i: int in range(49):
		var a: float = TAU * float(i) / 48.0
		var p: Vector3 = Vector3(cos(a), sin(a), 0.0) if kind == 0 else Vector3(0.0, cos(a), sin(a))
		points.append(RadarModel.to_screen(p * reach, c, r))
	_canvas.draw_polyline(points, color, w)
