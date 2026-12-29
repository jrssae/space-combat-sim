extends GutTest
## The guard against sparkles on distant hulls (`SparkleGuardEffect`), read back from the picture: the light of a lone bright
## pixel on a far hull is spread around it, lines and faces stay, and near hulls, lights that write no depth and an effect
## switched off are left alone.
## Needs the real renderer: headless runs have no RenderingDevice and mark these pending. Run with a window:
## `.tools/godot/godot --path . -s addons/gut/gut_cmdln.gd -gtest=res://tests/integration/test_sparkle_guard_gpu.gd -gexit`

const SIZE: int = 64
const FAR_M: float = 1000.0
const NEAR_M: float = 0.1
const DARK: float = 0.1

var guard: SparkleGuardEffect
var view: SubViewport


func before_each() -> void:
	guard = SparkleGuardEffect.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	var world := WorldEnvironment.new()
	world.environment = environment
	world.compositor = Compositor.new()
	world.compositor.compositor_effects = [guard]
	view = SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(SIZE, SIZE)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(view)
	view.add_child(world)
	var camera := Camera3D.new()
	camera.fov = 90.0
	camera.near = 0.01
	camera.far = 3000.0
	view.add_child(camera)
	camera.make_current()


# An unlit rectangle `size` pixels large with its top left corner at the pixel `at`, `distance_m` away.
func _board(at: Vector2, size: Vector2, distance_m: float, light: float, writes_depth: bool = true) -> void:
	var pixel_m: float = 2.0 * distance_m / SIZE
	var quad := QuadMesh.new()
	quad.size = size * pixel_m
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(light, light, light)
	if not writes_depth:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad.material = material
	var board := MeshInstance3D.new()
	board.mesh = quad
	board.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.add_child(board)
	var middle: Vector2 = at + size * 0.5 - Vector2(SIZE, SIZE) * 0.5
	board.position = Vector3(middle.x * pixel_m, -middle.y * pixel_m, -distance_m)


# A dark hull with a lone bright pixel at (20, 20), a bright line one pixel wide along row 30 and a bright face from (40, 40).
func _hull(distance_m: float, writes_depth: bool = true) -> void:
	_board(Vector2(4, 4), Vector2(56, 56), distance_m, DARK)
	var front: float = distance_m * 0.99
	_board(Vector2(20, 20), Vector2.ONE, front, 1.0, writes_depth)
	_board(Vector2(10, 30), Vector2(20, 1), front, 1.0)
	_board(Vector2(40, 40), Vector2(5, 5), front, 1.0)


func _picture() -> Image:
	for i: int in 4:
		await RenderingServer.frame_post_draw
	return view.get_texture().get_image()


func _gpu() -> bool:
	if RenderingServer.get_rendering_device() == null:
		pending("needs the real renderer (no RenderingDevice headless)")
		return false
	return true


func test_a_lone_bright_pixel_on_a_far_hull_is_spread_and_lines_and_faces_stay() -> void:
	if not _gpu():
		return
	_hull(FAR_M)
	var image: Image = await _picture()
	var hull: float = image.get_pixel(50, 20).srgb_to_linear().r
	var spread: float = 0.0
	for y: int in range(18, 23):
		for x: int in range(18, 23):
			spread += image.get_pixel(x, y).srgb_to_linear().r - hull
	assert_lt(image.get_pixel(20, 20).srgb_to_linear().r, hull + 0.05, "the lone pixel gave its light away")
	assert_almost_eq(spread, 0.15, 0.03, "to the pixels around it, up to the most a pixel gives")
	assert_almost_eq(image.get_pixel(20, 30).r, 1.0, 0.02, "the line stays")
	assert_almost_eq(image.get_pixel(42, 42).r, 1.0, 0.02, "the face stays")
	assert_almost_eq(image.get_pixel(40, 40).r, 1.0, 0.02, "and so does its corner")
	assert_almost_eq(image.get_pixel(50, 20).r, DARK, 0.02, "the hull keeps its own shade")


func test_the_guard_waits_for_the_samples_under_msaa() -> void:
	if not _gpu():
		return
	view.msaa_3d = Viewport.MSAA_4X
	guard.set_msaa(true)
	_hull(FAR_M)
	var image: Image = await _picture()
	assert_lt(image.get_pixel(20, 20).srgb_to_linear().r, 0.07, "the lone pixel gave its light away")
	assert_almost_eq(image.get_pixel(42, 42).r, 1.0, 0.02, "the face stays")


func test_a_broken_pixel_takes_its_neighbors_color_near_and_far() -> void:
	if not _gpu():
		return
	for value: String in ["1.0 / zero", "uintBitsToFloat(0x7fc00000u + uint(zero))"]:
		for distance_m: float in [FAR_M, NEAR_M]:
			_board(Vector2(4, 4), Vector2(56, 56), distance_m, DARK)
			_board(Vector2(20, 20), Vector2.ONE, distance_m * 0.99, 1.0)
			var shader := Shader.new()
			shader.code = "shader_type spatial;\nrender_mode unshaded;\nuniform float zero = 0.0;\nvoid fragment() { ALBEDO = vec3(%s); }" % value
			var material := ShaderMaterial.new()
			material.shader = shader
			(view.get_child(-1) as MeshInstance3D).material_override = material
			var image: Image = await _picture()
			for y: int in range(18, 23):
				for x: int in range(18, 23):
					assert_almost_eq(image.get_pixel(x, y).r, DARK, 0.02, "%s at %.1f m: pixel %d, %d" % [value, distance_m, x, y])
			for i: int in 2:
				view.get_child(-1).free()


func test_a_near_hull_keeps_its_details() -> void:
	if not _gpu():
		return
	_hull(NEAR_M)
	assert_almost_eq((await _picture()).get_pixel(20, 20).r, 1.0, 0.02)


func test_a_light_that_writes_no_depth_keeps_its_light() -> void:
	if not _gpu():
		return
	_hull(FAR_M, false)
	assert_almost_eq((await _picture()).get_pixel(20, 20).r, 1.0, 0.02, "lamps, bolts and stars are drawn after the guard")


func test_switched_off_it_changes_nothing() -> void:
	if not _gpu():
		return
	guard.enabled = false
	_hull(FAR_M)
	assert_almost_eq((await _picture()).get_pixel(20, 20).r, 1.0, 0.02)
