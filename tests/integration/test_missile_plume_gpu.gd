extends GutTest
## A missile's and a torpedo's plume can be followed with the eye: from right behind, where the pilot who fired it looks from, from the
## side and from ahead, as far off as it can hit. Reads the rendered frame, so it needs the real renderer: headless runs have no
## RenderingDevice and mark these pending. Run with a window:
## `.tools/godot/godot --path . -s addons/gut/gut_cmdln.gd -gtest=res://tests/integration/test_missile_plume_gpu.gd -gexit`

const WAYS: Dictionary[String, Vector3] = {"behind": Vector3.FORWARD, "the side": Vector3.RIGHT, "ahead": Vector3.BACK}
## A pixel this bright stands out from the dark, and at least so many of them are asked for; and the most of the picture's height one may
## burn white, 200 m off.
const BRIGHT: float = 0.35
const LEAST_PIXELS: int = 40
const MOST_WHITE_SHARE: float = 0.02


## Stands in for the core: one round of one look, flying along `way`.
class OneRound:
	extends RefCounted
	var look: int = -1
	var origin: Vector3 = Vector3.ZERO
	var way: Vector3 = Vector3.FORWARD

	func bolt_instances(p_look: int) -> int:
		return 1 if p_look == look else 0

	func bolt_transforms(_look: int, _fraction: float, scale: float, child: Basis, min_instances: int, _tail_m: float) -> PackedFloat32Array:
		var b: Basis = Basis.looking_at(way, Vector3.UP) * child * scale
		var out := PackedFloat32Array([b.x.x, b.y.x, b.z.x, origin.x, b.x.y, b.y.y, b.z.y, origin.y, b.x.z, b.y.z, b.z.z, origin.z])
		out.resize(maxi(min_instances, 1) * 12)
		return out


var camera: Camera3D
var bolts: BoltMesh
var source: OneRound


func before_each() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child_autofree(world)
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.far = 50000.0
	camera.rotation.y = -0.5  # the round stands left of GUT's own panel, which covers the middle of a small window
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child_autofree(camera)
	camera.current = true
	source = OneRound.new()
	bolts = BoltMesh.new(null)
	add_child_autofree(bolts)
	if FramePasses.current() != null:
		FramePasses.current().remove_bolt_mesh(bolts)  # drawn from here, not from the game's frame pass


func _render() -> Image:
	for i: int in 4:
		bolts.update_from(source, true)
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


# How many pixels round the round are brighter than `level`.
func _brighter(image: Image, level: float) -> int:
	var out: int = 0
	var middle := Vector2i(camera.unproject_position(source.origin) * Vector2(image.get_size()) / get_viewport().get_visible_rect().size)
	for y: int in range(-60, 60):
		for x: int in range(-60, 60):
			var c: Color = image.get_pixelv(middle + Vector2i(x, y))
			out += 1 if (minf(c.r, minf(c.g, c.b)) if level >= 0.99 else maxf(c.r, maxf(c.g, c.b))) >= level else 0
	return out


func test_it_is_seen_from_every_side_out_to_its_range_and_does_not_blind_close_by() -> void:
	if RenderingServer.get_rendering_device() == null:
		pending("needs the real renderer (no RenderingDevice headless)")
		return
	for id: StringName in [&"ea_missile", &"ea_torpedo", &"drazi_missile", &"narn_tactical_missile", &"narn_rocket", &"centauri_missile"]:
		var spec: WeaponSpec = WeaponSpec.of_weapon(id)
		source.look = BoltMesh.look_for(spec)
		for from: String in WAYS:
			source.way = WAYS[from]
			for away: float in [500.0, 1000.0, 3000.0, spec.turret_range_m]:
				source.origin = Vector3(0.0, 0.0, -away)
				var seen: int = _brighter(await _render(), BRIGHT)
				assert_gte(seen, LEAST_PIXELS, "%s from %s at %.0f m: %d px" % [id, from, away, seen])
		source.way = Vector3.FORWARD
		source.origin = Vector3(0.0, 0.0, -200.0)
		var image: Image = await _render()
		var across: float = sqrt(float(_brighter(image, 0.99)))
		assert_lt(across, MOST_WHITE_SHARE * float(image.get_height()), "%s leaves what it flies at in sight: %.0f px white" % [id, across])
