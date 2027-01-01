extends GutTest
## The wide light round a bolt runs out into the dark on every side of it, from nearly head on to right behind: no edge where the drop's
## tail ends. Reads the rendered frame, so it needs the real renderer: headless runs have no RenderingDevice and mark this pending. Run with
## a window: `.tools/godot/godot --path . -s addons/gut/gut_cmdln.gd -gtest=res://tests/integration/test_bolt_halo_gpu.gd -gexit`

const SIZE: int = 600
## Off the line to the camera, deg: 0 comes straight at it, 180 flies straight away.
const ANGLES: Array[float] = [3.0, 8.0, 15.0, 30.0, 60.0, 90.0, 150.0, 168.0, 176.0]
## The largest step from the dark to the light between two neighboring pixels, of 255: the drop's pointed tip takes 30, a light cut off
## at the mesh's rim 170 and more.
const MOST_STEP: int = 40
const LOOKS: Dictionary[String, String] = {"raiders": "", "Centauri": "res://assets/materials/capital_bolt_centauri.tres",
		"Shadows": "res://assets/materials/fighter_ball_shadow.tres", "exiles": "res://assets/materials/capital_bolt_exile_plasma.tres"}

var port: SubViewport
var bolt: MeshInstance3D


func before_each() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	port = SubViewport.new()
	port.size = Vector2i(SIZE, SIZE)
	port.own_world_3d = true
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(port)
	var world := WorldEnvironment.new()
	world.environment = environment
	port.add_child(world)
	var camera := Camera3D.new()
	camera.fov = 20.0
	port.add_child(camera)
	camera.current = true
	bolt = MeshInstance3D.new()
	port.add_child(bolt)


# The largest step from a dark pixel to its neighbor, where the bolt's own body (drawn without its light as `body`) is not.
func _step(image: Image, body: Image) -> int:
	var out: int = 0
	var data: PackedByteArray = image.get_data()
	var own: PackedByteArray = body.get_data()
	var light: Callable = func(from: PackedByteArray, i: int) -> int: return maxi(from[i], maxi(from[i + 1], from[i + 2]))
	for y: int in range(1, SIZE - 1):
		for x: int in range(1, SIZE - 1):
			var i: int = 3 * (y * SIZE + x)
			if int(light.call(data, i)) > 2:
				continue
			for other: int in [i - 3, i + 3, i - 3 * SIZE, i + 3 * SIZE]:
				if int(light.call(own, other)) == 0:
					out = maxi(out, int(light.call(data, other)))
	return out


func _picture() -> Image:
	for i: int in 3:
		await RenderingServer.frame_post_draw
	var image: Image = port.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


func test_the_light_runs_out_smoothly_from_every_side() -> void:
	if RenderingServer.get_rendering_device() == null:
		pending("needs the real renderer (no RenderingDevice headless)")
		return
	var plasma: WeaponSpec = load("res://assets/weapons/raider_plasma.tres")
	bolt.mesh = BoltShape.mesh(plasma.bolt_length_m, plasma.bolt_radius_m)
	for who: String in LOOKS:
		var material: StandardMaterial3D = plasma.bolt_material if LOOKS[who].is_empty() else load(LOOKS[who])
		var bare: StandardMaterial3D = material.duplicate()
		bare.next_pass = null
		bolt.position = Vector3(0.0, 0.0, -6.7 * float((material.next_pass as ShaderMaterial).get_shader_parameter("wide")))
		for angle: float in ANGLES:
			var to := Vector3(sin(deg_to_rad(angle)), 0.0, cos(deg_to_rad(angle)))  # the head, -Y, leads that way
			bolt.basis = Basis(to.cross(Vector3.UP), -to, Vector3.UP)
			bolt.material_override = bare
			var body: Image = await _picture()
			bolt.material_override = material
			var step: int = _step(await _picture(), body)
			assert_lte(step, MOST_STEP, "%s at %.0f deg: a step of %d" % [who, angle, step])
