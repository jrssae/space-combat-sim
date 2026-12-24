class_name ShipPaintView
extends Control
## A hull from straight above, bow up, lit and painted in one livery: what the ship list shows beside the turning wireframe,
## which has no paint. The hull stands in a world of its own, so nothing of the game leaks in, and it draws one frame when the
## hull, the livery or the size changes, never while it only sits there.

## Room round the hull, as a share of it.
const MARGIN: float = 1.08
## The key light comes from over the left shoulder; the paint is dark, so both lights are strong.
const KEY_ANGLES_DEG: Vector3 = Vector3(-55.0, 35.0, 0.0)
const KEY_ENERGY: float = 3.2
const AMBIENT_COLOR: Color = Color(0.72, 0.8, 0.9)
const AMBIENT_ENERGY: float = 1.1

## What shows: the ship type (&"" for none) and its livery.
var type: StringName = &""
var livery: Livery = null
## Frames asked for (tests).
var renders: int = 0

var _viewport: SubViewport = null
var _hull: MeshInstance3D = null
var _camera: Camera3D = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = ShipWireView.MIN_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS  # it draws behind the pause menu too
	_viewport = SubViewport.new()
	_viewport.name = "Paint"
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.mesh_lod_threshold = 0.0
	_viewport.positional_shadow_atlas_size = 0
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_viewport)
	_hull = MeshInstance3D.new()
	_viewport.add_child(_hull)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.basis = Basis(Vector3.RIGHT, -PI * 0.5)  # looking down, the bow up the picture
	_viewport.add_child(_camera)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = KEY_ANGLES_DEG
	key.light_energy = KEY_ENERGY
	_viewport.add_child(key)
	var surroundings := WorldEnvironment.new()
	surroundings.environment = Environment.new()
	surroundings.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	surroundings.environment.ambient_light_color = AMBIENT_COLOR
	surroundings.environment.ambient_light_energy = AMBIENT_ENERGY
	_viewport.add_child(surroundings)


## Shows `p_type`'s hull in `p_livery`; a null livery shows nothing.
func show_livery(p_type: StringName, p_livery: Livery) -> void:
	type = p_type if p_livery != null else &""
	livery = p_livery
	_hull.mesh = MeshAssets.for_asset(ShipCatalog.hull_spec(type).asset_id) if livery != null else null
	if livery != null:
		livery.apply(_hull)
	_request_render()


## The mesh showing, null for none.
func hull_mesh() -> Mesh:
	return _hull.mesh


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE, NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_RESIZED:
			_request_render()


func _draw() -> void:
	if _hull.mesh != null:
		draw_texture_rect(_viewport.get_texture(), Rect2(Vector2.ZERO, size), false)


# One frame, at the size it is drawn at, with the whole hull in it.
func _request_render() -> void:
	queue_redraw()
	if _viewport == null or not is_inside_tree() or not is_visible_in_tree() or _hull.mesh == null or size.x < 2.0 or size.y < 2.0:
		return
	_viewport.size = Vector2i(size.round())
	var box: AABB = _hull.mesh.get_aabb()
	_camera.size = maxf(box.size.z, box.size.x * size.y / size.x) * MARGIN
	_camera.position = box.get_center() + Vector3.UP * (box.size.y * 0.5 + 1.0)
	_camera.near = 0.1
	_camera.far = box.size.y + 2.0
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	renders += 1
