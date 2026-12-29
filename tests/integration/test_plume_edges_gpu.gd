extends GutTest
## A big ship's plume under MSAA (`capital_plume.gdshader`): a pixel at the edge of the tail is worked out at its middle, which may lie far
## outside the tube seen edge-on. The light has to stay a plume's light there: once it had no limit, went infinite, and the glow made
## a white flash with a black middle of it. Read before the picture is tone mapped (`PixelWatchEffect`).
## Needs the real renderer: headless runs have no RenderingDevice and mark these pending. Run with a window:
## `.tools/godot/godot --path . -s addons/gut/gut_cmdln.gd -gtest=res://tests/integration/test_plume_edges_gpu.gd -gexit`

const SIZE := Vector2i(640, 640)
const ACROSS: int = 16
const FRAMES: int = 24
## The brightest a few layers of tail and nozzle add up to.
const BRIGHTEST: float = 8.0

var _broken: int = 0
var _brightest: float = 0.0
var _looked: int = 0


func test_a_tail_seen_from_any_side_never_flashes_under_msaa() -> void:
	if RenderingServer.get_rendering_device() == null:
		pending("needs the real renderer (no RenderingDevice headless)")
		return
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = SIZE
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(view)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	var world := WorldEnvironment.new()
	world.environment = environment
	world.compositor = Compositor.new()
	var watch := PixelWatchEffect.new(&"plumes")
	watch.on_found = _on_found
	world.compositor.compositor_effects = [watch]
	view.add_child(world)
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.far = 5000.0
	view.add_child(camera)
	camera.make_current()
	var plumes: MultiMeshInstance3D = CapitalPlumes.stand_in()
	plumes.visible = true
	plumes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	plumes.custom_aabb = AABB(Vector3(-2000, -2000, -2000), Vector3(4000, 4000, 4000))
	plumes.multimesh.instance_count = ACROSS * ACROSS
	plumes.multimesh.visible_instance_count = -1
	view.add_child(plumes)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for frame: int in FRAMES:
		for i: int in ACROSS * ACROSS:
			var facing := Basis.from_euler(Vector3(rng.randf_range(-PI, PI), rng.randf_range(-PI, PI), 0.0))
			var at := Vector3((i % ACROSS - 7.5) * 45.0, (i / ACROSS - 7.5) * 45.0, -1400.0)
			plumes.multimesh.set_instance_transform(i, Transform3D(facing * Basis.from_scale(Vector3(6.0, 22.0, 6.0)), at))
			plumes.multimesh.set_instance_color(i, Color(0.85, 0.2, 0.0, rng.randf_range(0.05, 1.0)))
		await RenderingServer.frame_post_draw
	await wait_process_frames(6)
	watch.on_found = Callable()
	assert_gt(_looked, FRAMES / 2, "the picture was looked at")
	assert_gt(_brightest, 0.3, "the plumes are in it")
	assert_eq(_broken, 0, "frames with a pixel that is no number or infinite")
	assert_lt(_brightest, BRIGHTEST, "no pixel is brighter than a plume can be")


func _on_found(finding: Dictionary) -> void:
	_looked += 1
	_broken += 1 if finding["broken"] > 0 else 0
	_brightest = maxf(_brightest, finding["brightest"])
