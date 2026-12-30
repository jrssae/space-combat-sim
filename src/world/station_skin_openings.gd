class_name StationSkinOpenings
extends RefCounted
## Openings in the station's skin over grid turrets whose housing is wider than the bay cut there (a layout's `open_skin`): the hull
## sections they stand in are drawn with `station_hull_opened.gdshader`, which leaves the skin out over each housing, so the turret
## sits in the hull as in a bay of its own. The station's mesh stays as generated, and a station without such a mount is untouched.

const SHADER: Shader = preload("res://assets/shaders/station_hull_opened.gdshader")
const MAX_OPENINGS: int = 4
## How far in from the housing's front the skin is left out, m: past the skin and the collar of the bay cut there.
const DEPTH_M: float = 4.0


## Opens the frame's skin over every mount of `grid` whose entry asks for it. Call once the hull's sections have their materials.
static func open(grid: StationGrid, piece: RenderPiece) -> void:
	var boxes: Array[Transform3D] = []
	for i: int in grid.mounts.size():
		if bool(grid.points[i].get("open_skin", false)):
			var box: AABB = housing_of(grid.mounts[i])
			if box.has_volume():
				boxes.append(grid.mounts[i].transform * _unit_to(box))
	if boxes.is_empty() or piece.sections == null:
		return
	for section: Dictionary in piece.sections.sections:
		_open_section(piece.section_node(String(section["name"])), boxes)


## A turret's housing at its mouth, in the mount's frame: as wide and high as it is drawn, `DEPTH_M` deep.
static func housing_of(mount: TurretMount) -> AABB:
	var holder: Node3D = mount.rig.node(mount, "housing") if mount.rig != null else null
	var part: MeshInstance3D = holder.get_node_or_null(^"Mesh") as MeshInstance3D if holder != null else null
	if part == null or part.mesh == null:
		return AABB()
	var box: AABB = holder.transform * part.mesh.get_aabb()
	box.size.z = DEPTH_M
	return box


## The transform that takes the cube from -1 to 1 onto `box`.
static func _unit_to(box: AABB) -> Transform3D:
	return Transform3D(Basis.from_scale(box.size * 0.5), box.get_center())


static func _open_section(node: MeshInstance3D, boxes: Array[Transform3D]) -> void:
	if node == null or node.mesh == null:
		return
	var bounds: AABB = Transform3D(Basis.IDENTITY, node.position) * node.mesh.get_aabb()
	var rows := PackedVector4Array()
	for box: Transform3D in boxes:
		if bounds.intersects(box * AABB(-Vector3.ONE, Vector3.ONE * 2.0)) and rows.size() < MAX_OPENINGS * 3:
			var to_unit: Transform3D = box.affine_inverse()
			for axis: int in 3:
				rows.append(Vector4(to_unit.basis.x[axis], to_unit.basis.y[axis], to_unit.basis.z[axis], to_unit.origin[axis]))
	if rows.is_empty():
		return
	var count: int = rows.size() / 3
	rows.resize(MAX_OPENINGS * 3)
	for k: int in node.mesh.get_surface_count():
		var worn := node.get_active_material(k) as ShaderMaterial
		if worn == null or worn.shader != StationHullMaterial.SHADER:
			continue
		if node.get_surface_override_material(k) == null:  # the mesh's own is shared between sections
			worn = StationHullMaterial.copy_of(worn)
			node.set_surface_override_material(k, worn)
		worn.shader = SHADER
		worn.set_shader_parameter(&"opening_count", count)
		worn.set_shader_parameter(&"opening_rows", rows)
