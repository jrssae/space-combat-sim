class_name WirePreview
extends SubViewport
## The target preview's drawing (architecture §18.20, M5-T43): one hull as green lines on nothing, turning slowly, in a world of
## its own so nothing of the game leaks in. Per part two draws, the solid mesh for depth (`wire_solid`) and its feature edges
## tested against it (`wire_lines`), so the far side's lines are hidden; then one pass over the view outlines the hull from its
## depth (`wire_outline`), for rounded hulls with no crease at their outline. It renders only while `live`; otherwise the
## viewport is `UPDATE_DISABLED` and the node does not process. A mesh's edges are found once (`FeatureEdgeJob`, a slice a
## frame) and kept for the session.
##
## `outline_only` (an unknown contact, Q176, Q181): the parts are the hull's outline solids (`OutlineAssets.outline_mesh`), no
## lines are found or drawn, and the pass over the view draws only where the solid meets empty space (`wire_silhouette`), so
## nothing inside the outline shows.
##
## `fixed` (the HUD's damage wireframes): the hull holds still, bow toward the camera and seen from above
## (`WireFraming.FIXED_*`), and the viewport draws one frame when something changes (the hull, its lines, its colours), never
## every frame. Given a `WireDamage`, each line takes the colour of the zone its middle lies in (`set_zone_colors`), and the
## damage's marks (a capital's weapon mounts) are small crosses in their zone's colour.

const SOLID_SHADER: Shader = preload("res://assets/shaders/wire_solid.gdshader")
const LINES_SHADER: Shader = preload("res://assets/shaders/wire_lines.gdshader")
const OUTLINE_SHADER: Shader = preload("res://assets/shaders/wire_outline.gdshader")
const SILHOUETTE_SHADER: Shader = preload("res://assets/shaders/wire_silhouette.gdshader")
## An outline-only view closes gaps up to about twice this share of its height (a slot, a crack), so they draw no speckle.
const CLOSE_SHARE: float = 0.008
## What a frame may spend on finding edges, microseconds.
const BUILD_BUDGET_USEC: int = 2000
## The lines come toward the camera by this share of the hull's radius, and a depth step of this share is an outline.
const PULL_SHARE: float = 0.006
const OUTLINE_STEP_SHARE: float = 0.03

## The hull showing: its key (an asset id, with its pod count), "" for none.
var hull_key: String = ""
## Lines drawn for it, and whether some of its parts are still being worked out.
var edge_count: int = 0
var building: bool = false
## What finding the last hull's edges took in all, and the longest slice of it, milliseconds; and the frames it was spread over.
var last_build_ms: float = 0.0
var last_build_max_slice_ms: float = 0.0
var last_build_frames: int = 0
var live: bool = false
## Holds still and renders only on a change (set before `_ready`).
var fixed: bool = false
## Frames asked for while fixed (tests and the console).
var renders: int = 0
## Frames the turning hull by its own reach (`WireFraming.reach_of`) rather than its box's, once its lines are found, so it fills more of
## the view (the menus; the HUD's preview keeps the box).
var tight: bool = false
## The hull shows as its outline only (`show_hull`'s `outline_only`).
var outline_only: bool = false

# Mesh instance id -> {"mesh": Mesh (kept alive), "lines": ArrayMesh, "points": PackedVector3Array, "edges": int}: every
# hull whose edges have been found.
static var _edges: Dictionary = {}
# "<hull key>|<mesh instance id>" -> {zone: ArrayMesh}: a part's lines split by a damage's zones.
static var _zoned: Dictionary = {}
## What each hull reaches over its turn, by its key and box, once measured.
static var _reaches: Dictionary = {}

var _pivot: Node3D = null
var _holder: Node3D = null
var _camera: Camera3D = null
var _outline: MeshInstance3D = null
var _solid_material: ShaderMaterial = null
var _lines_material: ShaderMaterial = null
var _outline_material: ShaderMaterial = null
var _silhouette_material: ShaderMaterial = null
var _parts: Array[Dictionary] = []  # {"mesh": Mesh, "solid": MeshInstance3D, "lines": MeshInstance3D}
var _job: FeatureEdgeJob = null
var _job_mesh: Mesh = null
var _bounds := AABB()
var _reach := Vector2.ZERO  # the hull's, while `tight` and known
var _shown_s: float = 0.0
var _build_usec: int = 0
var _build_max_usec: int = 0
var _build_frames: int = 0
var _damage: WireDamage = null
var _zone_colors := PackedColorArray()
var _zone_materials: Dictionary = {}  # zone -> ShaderMaterial
var _marks: Array[Node] = []
var _pull_m: float = 0.0


## Hulls whose edges are kept.
static func cache_size() -> int:
	return _edges.size()


## Forgets every hull's edges (tests).
static func clear_cache() -> void:
	_edges.clear()
	_zoned.clear()
	_reaches.clear()


func _init() -> void:
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	# The whole mesh, never the importer's coarser levels: the lines are found on it and must lie on its faces.
	mesh_lod_threshold = 0.0
	positional_shadow_atlas_size = 0
	size = Vector2i(256, 256)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Nothing here moves with physics, and a fixed view draws one frame on a change: interpolated, that frame would show the
	# camera and the hull blended from the hull shown before, framed for its size.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	_solid_material = ShaderMaterial.new()
	_solid_material.shader = SOLID_SHADER
	_lines_material = ShaderMaterial.new()
	_lines_material.shader = LINES_SHADER
	_outline_material = ShaderMaterial.new()
	_outline_material.shader = OUTLINE_SHADER
	_silhouette_material = ShaderMaterial.new()
	_silhouette_material.shader = SILHOUETTE_SHADER
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	_holder = Node3D.new()
	_holder.name = "Hull"
	_pivot.add_child(_holder)
	_camera = Camera3D.new()
	_camera.name = "Camera"
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	add_child(_camera)
	_camera.current = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_outline = MeshInstance3D.new()
	_outline.name = "Outline"
	_outline.mesh = quad
	_outline.material_override = _outline_material
	_outline.extra_cull_margin = 16384.0
	_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_camera.add_child(_outline)
	set_colors(Factions.HUD_LINE_COLOR)
	set_live(false)


## The lines' colour; the ground is a dark shade of it.
func set_colors(line: Color) -> void:
	_lines_material.set_shader_parameter(&"line_color", line)
	_outline_material.set_shader_parameter(&"line_color", line)
	_silhouette_material.set_shader_parameter(&"line_color", line)
	var ground := Color(line.r * 0.03, line.g * 0.07, line.b * 0.06, 1.0)
	_solid_material.set_shader_parameter(&"ground", ground)
	_silhouette_material.set_shader_parameter(&"ground", ground)


## Renders and turns while on; off, nothing of it runs. Fixed, on draws one frame now and one on each change.
func set_live(on: bool) -> void:
	live = on
	if fixed:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		_request_render()
	else:
		render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_sync_process()


## Each zone's line colour (index = zone), fixed with a damage only; a zone past the end keeps the line colour.
func set_zone_colors(colors: PackedColorArray) -> void:
	if colors == _zone_colors:
		return
	_zone_colors = colors.duplicate()
	for zone: int in _zone_materials:
		(_zone_materials[zone] as ShaderMaterial).set_shader_parameter(&"line_color", zone_color(zone))
	_request_render()


## The viewport's size in pixels; a fixed view is framed again for it.
func set_view_size(px: Vector2i) -> void:
	if px == size:
		return
	size = px
	if fixed and has_hull():
		_frame()
		_request_render()


## Shows a hull: `parts` are its meshes in the hull's frame (`{mesh, transform}`, the hull first, then what is mounted on
## it), `key` names it. The turn starts over. With a `damage` (fixed only) the lines are split by its zones. `outline_only`:
## the parts are outline solids, drawn as their outline alone (no lines, no damage).
func show_hull(key: String, parts: Array[Dictionary], damage: WireDamage = null, p_outline_only: bool = false) -> void:
	clear()
	hull_key = key
	outline_only = p_outline_only
	_outline.material_override = _silhouette_material if outline_only else _outline_material
	_damage = damage if fixed and not outline_only else null
	_bounds = AABB()
	for part: Dictionary in parts:
		var mesh: Mesh = part.get("mesh")
		if mesh == null:
			continue
		var at: Transform3D = part.get("transform", Transform3D.IDENTITY)
		var solid := MeshInstance3D.new()
		solid.mesh = mesh
		solid.transform = at
		solid.material_override = _solid_material
		solid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(solid)
		var lines := MeshInstance3D.new()
		lines.transform = at
		lines.material_override = _lines_material
		lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(lines)
		_parts.append({"mesh": mesh, "solid": solid, "lines": lines, "transform": at, "zones": [] as Array[Node]})
		var box: AABB = at * mesh.get_aabb()
		_bounds = box if _parts.size() == 1 else _bounds.merge(box)
	_frame()
	_add_marks()
	_build_usec = 0
	_build_max_usec = 0
	_build_frames = 0
	_assign_lines()
	_request_render()


## Shows nothing.
func clear() -> void:
	for part: Dictionary in _parts:
		(part["solid"] as Node).queue_free()
		(part["lines"] as Node).queue_free()
		for zone_node: Node in part["zones"]:
			zone_node.queue_free()
	_parts.clear()
	for mark: Node in _marks:
		mark.queue_free()
	_marks.clear()
	_zone_materials.clear()
	_damage = null
	outline_only = false
	_job = null
	_job_mesh = null
	building = false
	hull_key = ""
	_reach = Vector2.ZERO
	edge_count = 0
	_shown_s = 0.0


## Whether a preview has found the lines of `mesh`, and those lines as pairs of points.
static func has_lines_of(mesh: Mesh) -> bool:
	return _edges.has(mesh.get_instance_id())


static func lines_of(mesh: Mesh) -> PackedVector3Array:
	return _edges[mesh.get_instance_id()]["points"] if has_lines_of(mesh) else PackedVector3Array()


## The hull's parts as shown (`mesh`, `transform` in the hull's frame), and the box round them.
func shown_parts() -> Array[Dictionary]:
	return _parts


func shown_bounds() -> AABB:
	return _bounds


## How far the hull reaches across and up the view over its turn, half its width and half its height.
func reach() -> Vector2:
	if _reach != Vector2.ZERO:
		return _reach
	return Vector2(WireFraming.half_width(_bounds), WireFraming.half_height(_bounds))


## Whether the hull is framed by its own lines (`tight`).
func lines_found() -> bool:
	return _reach != Vector2.ZERO


## The height of the view in the hull's meters.
func view_height() -> float:
	return _camera.size


func _turning_height(aspect: float) -> float:
	return WireFraming.height_of(reach(), aspect)


# Measures the hull's reach from its parts' lines, when all are known.
func _measure_reach() -> void:
	if not tight or building or outline_only or _reach != Vector2.ZERO:
		return
	var known: Array = [hull_key, _bounds]
	if not _reaches.has(known):
		var found := Vector2.ZERO
		for part: Dictionary in _parts:
			var points: PackedVector3Array = (part["transform"] as Transform3D) * lines_of(part["mesh"])
			found = found.max(WireFraming.reach_of(points, _bounds.get_center()))
		_reaches[known] = found
	_reach = _reaches[known]


func has_hull() -> bool:
	return not _parts.is_empty()


## The hull's yaw now, radians.
func yaw() -> float:
	return _pivot.rotation.y if _pivot != null else 0.0


func _process(delta: float) -> void:
	if not fixed:
		_shown_s += delta
		_pivot.rotation.y = WireFraming.yaw_at(_shown_s)
		if _camera != null and size.y > 0:
			_camera.size = _turning_height(float(size.x) / float(size.y))
			if outline_only:
				_silhouette_material.set_shader_parameter(&"close_px", maxi(roundi(CLOSE_SHARE * float(size.y)), 1))
	if building:
		_work()


# The camera stands off the hull's centre and the depth range holds just the hull, whatever its size.
func _frame() -> void:
	_holder.position = -_bounds.get_center()
	var r: float = WireFraming.radius(_bounds)
	var aspect: float = float(size.x) / float(maxi(size.y, 1))
	if fixed:
		_pivot.rotation.y = deg_to_rad(WireFraming.FIXED_YAW_DEG)
		_camera.position = WireFraming.camera_offset(2.0 * r, WireFraming.FIXED_ELEVATION_DEG)
		_camera.size = WireFraming.fixed_view_height(_bounds, _pivot.rotation.y, aspect)
	else:
		_pivot.rotation.y = WireFraming.yaw_at(0.0)
		_camera.position = WireFraming.camera_offset(2.0 * r)
		_camera.size = _turning_height(aspect)
	_camera.look_at(Vector3.ZERO, Vector3.UP)
	_camera.near = 0.8 * r
	_camera.far = 3.2 * r
	_pull_m = PULL_SHARE * r
	_lines_material.set_shader_parameter(&"pull_m", _pull_m)
	for zone: int in _zone_materials:
		(_zone_materials[zone] as ShaderMaterial).set_shader_parameter(&"pull_m", _pull_m)
	_outline_material.set_shader_parameter(&"step_m", OUTLINE_STEP_SHARE * r)
	_silhouette_material.set_shader_parameter(&"close_px", maxi(roundi(CLOSE_SHARE * float(size.y)), 1))


# Gives every part the lines already found and starts on the first part without them.
func _assign_lines() -> void:
	edge_count = 0
	building = false
	if outline_only:
		_sync_process()
		return
	for part: Dictionary in _parts:
		var mesh: Mesh = part["mesh"]
		var known: Dictionary = _edges.get(mesh.get_instance_id(), {})
		if known.is_empty():
			if not building:
				building = true
				_job_mesh = mesh
				_job = null
			continue
		if _damage != null:
			_zone_lines(part, known)
		else:
			(part["lines"] as MeshInstance3D).mesh = known["lines"]
		edge_count += int(known["edges"])
	_measure_reach()
	_sync_process()


# One frame's slice of the edge search; a finished mesh's lines are kept and drawn.
func _work() -> void:
	var started: int = Time.get_ticks_usec()
	if _job == null:
		_job = FeatureEdgeJob.for_mesh(_job_mesh)  # reading the mesh back is its own slice
	else:
		_job.step(BUILD_BUDGET_USEC)
	var spent: int = Time.get_ticks_usec() - started
	_build_usec += spent
	_build_max_usec = maxi(_build_max_usec, spent)
	_build_frames += 1
	if not _job.done:
		return
	var lines: PackedVector3Array = _job.lines()
	@warning_ignore("integer_division")
	_edges[_job_mesh.get_instance_id()] = {"mesh": _job_mesh, "lines": FeatureEdges.line_mesh(lines), "points": lines,
			"edges": lines.size() / 2}
	_job = null
	_job_mesh = null
	_assign_lines()
	_request_render()
	if not building:
		last_build_ms = float(_build_usec) / 1000.0
		last_build_max_slice_ms = float(_build_max_usec) / 1000.0
		last_build_frames = _build_frames


# A part's lines, one mesh a zone in the zone's colour; the split is kept per hull and mesh.
func _zone_lines(part: Dictionary, known: Dictionary) -> void:
	if not (part["zones"] as Array[Node]).is_empty():
		return
	var mesh: Mesh = part["mesh"]
	var key: String = "%s|%d" % [hull_key, mesh.get_instance_id()]
	if not _zoned.has(key):
		_zoned[key] = _damage.split(known["points"], part["transform"])
	var by_zone: Dictionary = _zoned[key]
	for zone: int in by_zone:
		var node := MeshInstance3D.new()
		node.mesh = by_zone[zone]
		node.transform = part["transform"]
		node.material_override = _zone_material(zone)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(node)
		(part["zones"] as Array[Node]).append(node)


# The damage's marks: a small cross a mark, one mesh a zone, in the hull's frame.
func _add_marks() -> void:
	if _damage == null or _damage.marks.is_empty():
		return
	var half: float = WireDamage.MARK_SHARE * WireFraming.radius(_bounds)
	for zone: int in _damage.mark_zones():
		var node := MeshInstance3D.new()
		node.mesh = FeatureEdges.line_mesh(_damage.mark_lines(zone, half))
		node.material_override = _zone_material(zone)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(node)
		_marks.append(node)


func _zone_material(zone: int) -> ShaderMaterial:
	if not _zone_materials.has(zone):
		var material := ShaderMaterial.new()
		material.shader = LINES_SHADER
		material.set_shader_parameter(&"pull_m", _pull_m)
		material.set_shader_parameter(&"line_color", zone_color(zone))
		_zone_materials[zone] = material
	return _zone_materials[zone]


## A zone's line colour now (the line colour for a zone with none set).
func zone_color(zone: int) -> Color:
	return _zone_colors[zone] if zone >= 0 and zone < _zone_colors.size() else Factions.HUD_LINE_COLOR


# Fixed: one frame on the next draw, if it is live.
func _request_render() -> void:
	if fixed and live and is_inside_tree():
		render_target_update_mode = SubViewport.UPDATE_ONCE
		renders += 1


# Turning needs every frame; fixed only while edges are being found.
func _sync_process() -> void:
	set_process(live and (building or not fixed))
