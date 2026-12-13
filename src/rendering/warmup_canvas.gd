class_name WarmupCanvas
extends RefCounted
## The 2D half of the shader warm-up (M9-T22): one of every kind of shape the HUD draws (lines and polylines thin and thick,
## plain and antialiased; multilines, rectangles, circles, polygons, points, a nine-patch panel and the radar's 2D multimesh),
## so the canvas pipelines the HUD's first frame would compile are compiled behind the loading screen. The shapes go straight
## to the renderer: a node's `_draw` would run after the warm-up's frames.

const SIZE: float = 64.0


## Adds the shapes to the canvas item `item`. Returns what they draw with, to be kept until the frames are drawn.
static func fill(item: RID) -> Array[Resource]:
	var white := Color.WHITE
	var corner := Vector2(SIZE, SIZE)
	var points := PackedVector2Array([Vector2.ZERO, Vector2(SIZE, 0.0), corner, Vector2(0.0, SIZE)])
	var colors := PackedColorArray([white, white, white, white])
	RenderingServer.canvas_item_add_rect(item, Rect2(Vector2.ZERO, corner), white)
	RenderingServer.canvas_item_add_rect(item, Rect2(Vector2.ZERO, corner), white, true)
	RenderingServer.canvas_item_add_circle(item, corner * 0.5, SIZE * 0.25, white)
	RenderingServer.canvas_item_add_circle(item, corner * 0.5, SIZE * 0.25, white, true)
	RenderingServer.canvas_item_add_polygon(item, points, colors)
	for width: float in [-1.0, 2.0]:
		# Thin (line strip) polylines and multilines have no antialiased form.
		for antialiased: bool in [false, true] if width > 0.0 else [false]:
			RenderingServer.canvas_item_add_line(item, Vector2.ZERO, corner, white, width, antialiased)
			RenderingServer.canvas_item_add_polyline(item, points, colors, width, antialiased)
			RenderingServer.canvas_item_add_multiline(item, points, PackedColorArray([white]), width, antialiased)
	for count: int in [1, 2, 3, 4]:
		RenderingServer.canvas_item_add_primitive(item, points.slice(0, count), colors.slice(0, count), PackedVector2Array(), RID())
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(white)
	var texture := ImageTexture.create_from_image(image)
	RenderingServer.canvas_item_add_nine_patch(item, Rect2(Vector2.ZERO, corner), Rect2(0.0, 0.0, 4.0, 4.0), texture.get_rid(),
			Vector2.ONE, Vector2.ONE)
	RenderingServer.canvas_item_add_texture_rect(item, Rect2(Vector2.ZERO, corner), texture.get_rid())
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2.ZERO, Vector2(1.0, 0.0), Vector2(0.0, 1.0)])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = 1
	multimesh.set_instance_transform_2d(0, Transform2D.IDENTITY)
	multimesh.set_instance_color(0, white)
	RenderingServer.canvas_item_add_multimesh(item, multimesh.get_rid())
	return [texture, mesh, multimesh]
