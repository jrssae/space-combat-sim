class_name RenderPiece
extends Node3D
## One big stand-in piece (M4-T27, Q24; textured in M4-T30d, architecture §17.17): the textured mesh of a generator's piece entry
## (`tools/procgen/core/pieces.py`: `mesh`, `aabb_min`, `aabb_max`). The station's drum and frame and the capital hulls are pieces.
## The mesh's levels of detail are the engine's (the importer built them).
##
## A piece whose mesh lists sections (M7-T19, `PieceSections`) is drawn as one child mesh per section instead of one mesh, so the
## part near the camera draws full detail and the far end coarse, and its near-only props as instanced meshes under their
## sections. The sections are rigid children: a turning piece turns them as one. A piece drawn whole with an `interior_file` (a
## capital's bay halls, M10-T72) draws those faces as a child of its mesh on `LightRig.INTERIOR_LAYER`, out of the sun's light.
## A piece whose mesh lists a far level (a capital's, M10-T89) draws that far away instead (`FarMeshRange`): the full mesh, or
## every section of a sliced one (the Omega's, M10-T68), and whatever else hangs on the piece are the far mesh's visibility dependents.

## What of the piece casts the key star's shadow by `set_hull_shadows`: nothing, the hull as it is drawn, or its far mesh at any
## distance, by a copy that is never drawn (the cheap form).
enum HullShadows { NONE, DRAWN, FAR_MESH }

const NOTHING_SHADER: Shader = preload("res://assets/shaders/nothing.gdshader")

## The surfaces of a hull's mesh that are its bay's shut door (the White Star's), by the start of their names.
const DOOR_SURFACE: String = "door"
## The interior node's key for a piece drawn whole (a capital's bays, M10-T72).
const WHOLE: String = ""
## The level of detail of a hull whose skin stands open: the finest at any distance, or too few corners are left round the opening to part.
const OPEN_LOD_BIAS: float = 100.0

## The piece's bounding radius about its own origin, m.
var radius_m: float = 0.0
## The sections and props, or null for a piece drawn whole.
var sections: PieceSections = null
## The piece's far levels (M10-T89), the nearest first, each drawn past its own swap distance, and their manifest entries.
var far_nodes: Array[MeshInstance3D] = []
var far_levels: Array[Dictionary] = []
## The last of them, which is what "the far mesh" means (the wireframes, the shadows), or null when the piece has none; and its entry.
var far_node: MeshInstance3D = null
var far_lod: Dictionary = {}
## Whether the sections cast the key star's shadow (set before `build`): the station's do; a capital's draw as its whole hull
## would, with none.
var section_shadows: bool = true

## What casts now; a capital's (`CapitalShadows`), never the station's, whose sections cast by `section_shadows`.
var hull_shadows: HullShadows = HullShadows.NONE

## Draws nothing: worn by the shut door's surfaces while the door is not shut.
static var _nothing: ShaderMaterial = null

## Whether the ship's outside lights are off (`CapitalLights`): the shut door's skin comes back dark.
var lights_out: bool = false

## How far the hull's skin is open to starboard and to port (`set_skin_opening`).
var skin_opening: Vector2 = Vector2.ZERO

var _mesh_node: MeshInstance3D = null
var _far_ids: PackedInt64Array = []  # the far levels' nodes, for when they are gone before the piece
var _dir: String = ""
var _mesh_entry: Dictionary = {}
var _worn: Array = []  # what it is to be drawn with in place of its own: the folder and the mesh entry
var _wire: Array = []  # the same for the damage wireframe, where it is drawn from another mesh than the piece's far one
## Each section's mesh node, by name.
var _section_nodes: Dictionary = {}
## The mesh nodes of the sections' interior faces, by section name (only the sections that have any).
var _interior_nodes: Dictionary = {}
var _prop_nodes: Array[MultiMeshInstance3D] = []
# The far mesh's copy that only casts, made on first ask. No mesh node, so what takes a hull apart into its meshes leaves it out.
var _shadow_copy: GeometryInstance3D = null


## Builds the mesh from `entry`, files under `dir`.
func build(dir: String, entry: Dictionary) -> void:
	var mesh_entry: Dictionary = entry.get("mesh", {})
	_dir = dir
	_mesh_entry = mesh_entry
	sections = PieceSections.from_entry(mesh_entry, entry.get("props", {}))
	if sections != null:
		_build_sections(dir, mesh_entry)
		_add_far(dir, mesh_entry)
	else:
		_mesh_node = MeshInstance3D.new()
		_mesh_node.name = "HullMesh"
		if entry.has("mesh"):
			_mesh_node.mesh = MeshAssets.load_textured(dir, mesh_entry)
		_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(_mesh_node)
		_add_whole_interior(dir, mesh_entry)
		_add_far(dir, mesh_entry)
	var lo: Array = entry.get("aabb_min", [0.0, 0.0, 0.0])
	var hi: Array = entry.get("aabb_max", [0.0, 0.0, 0.0])
	for corner: Vector3 in [Vector3(lo[0], lo[1], lo[2]), Vector3(hi[0], hi[1], hi[2])]:
		radius_m = maxf(radius_m, corner.length())


## Puts the piece in its style's second colouring (1) or its first (0): a hull with a sheen layer (M10-T06), per ship.
func set_skin_variant(variant: float) -> void:
	if _mesh_node != null:
		HullSheenMaterial.set_variant(_mesh_node, variant)
	if _interior_nodes.has(WHOLE):
		HullSheenMaterial.set_variant(_interior_nodes[WHOLE] as MeshInstance3D, variant)
	for node: MeshInstance3D in _section_nodes.values():
		HullSheenMaterial.set_variant(node, variant)
	for node: MeshInstance3D in far_nodes:
		HullSheenMaterial.set_variant(node, variant)


## Draws the piece with the meshes of `mesh_entry`, files under `dir`, in place of its own from the next frame on: a hull some of which is
## gone (`PartedHull`). What it wears stays as it is, its surfaces being the same. For a piece drawn whole.
func wear(dir: String, mesh_entry: Dictionary) -> void:
	if _mesh_node == null:
		return
	_worn = [dir, mesh_entry]
	if is_inside_tree() and not get_tree().process_frame.is_connected(_put_on_worn):
		get_tree().process_frame.connect(_put_on_worn, CONNECT_ONE_SHOT)


## The piece is drawn with its own meshes again.
func wear_own() -> void:
	wear(_dir, _mesh_entry)


# What hides behind a far level is let go of for a frame: the engine does not find it there while the level's mesh is new.
func _put_on_worn() -> void:
	for child: Node in get_children():
		if child is Node3D and child != _shadow_copy:
			(child as Node3D).visibility_parent = NodePath("")
	var lods: Array[Dictionary] = FarMeshRange.levels_of(_worn[1])
	for k: int in mini(far_nodes.size(), lods.size()):
		far_nodes[k].mesh = MeshAssets.load_textured(_worn[0], lods[k])
	_mesh_node.mesh = MeshAssets.load_textured(_worn[0], _worn[1])
	if _shadow_copy != null and far_node.mesh != null:
		_shadow_copy.set_base(far_node.mesh.get_rid())
	get_tree().process_frame.connect(_hide_again, CONNECT_ONE_SHOT)


func _hide_again() -> void:
	for k: int in far_nodes.size() - 1:
		far_nodes[k].visibility_parent = far_nodes[k].get_path_to(far_nodes[k + 1])
	hide_when_far()


## Has the hull's own skin stand open that far, 0 to 1, to starboard (x) and to port (y): a skin that can open (`SkinDoorNode`). The far mesh keeps
## its skin whole.
func set_skin_opening(share: Vector2) -> void:
	skin_opening = share
	for node: MeshInstance3D in _outside_nodes():
		if not far_nodes.has(node):
			node.set_instance_shader_parameter(HullSheenMaterial.OPENING_PARAMETER, share)
			node.lod_bias = 1.0 if share.is_zero_approx() else OPEN_LOD_BIAS


## Draws the hull's own skin over its bay (the surfaces of a mesh that has its shut door in it), or leaves it out while the door's plates
## stand in its place (`PlateDoorNode`). The far mesh keeps its door.
func show_shut_door(shown: bool) -> void:
	var near: Array[Node] = [_mesh_node]
	near.append_array(_section_nodes.values())
	near.append_array(interior_nodes())  # a door under a roof is out of the sun, as the hall behind it is
	for node: MeshInstance3D in near:
		if node == null or node.mesh == null:
			continue
		for i: int in node.mesh.get_surface_count():
			var material: Material = node.mesh.surface_get_material(i)
			if material == null or not material.resource_name.begins_with(DOOR_SURFACE):
				continue
			var left_out: bool = node.get_surface_override_material(i) == nothing_material()
			if left_out == shown:  # a hulk's dimmed skin keeps its own material
				node.set_surface_override_material(i, nothing_material() if not shown else LightsOut.twin(material) if lights_out else null)


## The material that draws nothing: every corner lies at one point.
static func nothing_material() -> ShaderMaterial:
	if _nothing == null:
		_nothing = ShaderMaterial.new()
		_nothing.shader = NOTHING_SHADER
	return _nothing


## Has `how` of the piece's outside cast the star's shadow; its bays and halls never do. A piece with no far mesh casts as drawn.
func set_hull_shadows(how: HullShadows) -> void:
	if how == hull_shadows:
		return
	hull_shadows = how
	var copy: bool = how == HullShadows.FAR_MESH and far_node != null
	for node: MeshInstance3D in _outside_nodes():
		LightRig.set_caster(node, how != HullShadows.NONE and not copy)
	if copy and _shadow_copy == null:
		_shadow_copy = GeometryInstance3D.new()
		_shadow_copy.name = "ShadowCopy"
		_shadow_copy.set_base(far_node.mesh.get_rid())
		_shadow_copy.layers = LightRig.SHADOW_CASTER_LAYER
		_shadow_copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_shadow_copy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(_shadow_copy)
	if _shadow_copy != null:
		_shadow_copy.visible = copy


## The nodes that draw the piece's outside: the whole mesh's or the sections', and the far levels'.
func outside_nodes() -> Array[MeshInstance3D]:
	return _outside_nodes()


## The meshes the piece's outside is drawn with: the whole one or the sections', and the far levels.
func hull_meshes() -> Array[Mesh]:
	var out: Array[Mesh] = []
	for node: MeshInstance3D in _outside_nodes():
		if node.mesh != null:
			out.append(node.mesh)
	return out


func _outside_nodes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if _mesh_node != null:
		out.append(_mesh_node)
	out.append_array(_section_nodes.values())
	out.append_array(far_nodes)
	return out


## Whether `node` draws one of the piece's far levels (a typed array may not be asked about a node of another type).
func is_far_level(node: Node) -> bool:
	return node is MeshInstance3D and far_nodes.has(node)


## Makes everything on the piece but its far levels (the full mesh, and what was added since: marks, doors) draw only while the
## nearest of them does not (M10-T89). Call it again after adding children.
func hide_when_far() -> void:
	if far_nodes.is_empty():
		return
	for child: Node in get_children():
		if child is Node3D and not is_far_level(child) and child != _shadow_copy:
			(child as Node3D).visibility_parent = (child as Node3D).get_path_to(far_nodes[0])


## Has the piece drawn by its own mesh or sections at any distance from now on, its far levels and shadow gone: a hull that comes apart.
func drop_far() -> void:
	set_hull_shadows(HullShadows.NONE)
	for child: Node in get_children():
		if is_far_level(child):
			FarSwaps.drop(child.get_instance_id())  # else the next change of lens would show it again
			(child as Node3D).visible = false
		elif child is Node3D and not far_nodes.is_empty():
			(child as Node3D).visibility_parent = NodePath()


## Draws the damage wireframe from the meshes of `mesh_entry`, files under `dir`, whatever the piece is drawn with: a ship some of
## which flies by itself shows what it still has, what it lost in its place.
func wire_from(dir: String, mesh_entry: Dictionary) -> void:
	_wire = [dir, mesh_entry]


## The wireframe is drawn from the piece's own meshes again, all of it.
func wire_from_own() -> void:
	wire_from(_dir, _mesh_entry)


## Names the mesh the wireframe is drawn from in place of the piece's own, "" for its own.
func wire_name() -> String:
	return "" if _wire.is_empty() or _wire[1] == _mesh_entry else String((_wire[1] as Dictionary).get("file", "")).get_basename()


## The mesh the HUD's damage wireframe is drawn from: the piece's own wire mesh, which a few hulls have, else the far mesh (a
## capital's or Babylon 5's, a rotating piece's too), else the whole piece's mesh, which a piece drawn in sections loads once on
## first ask; null for none.
func wire_mesh() -> Mesh:
	if not _wire.is_empty():
		var lods: Array[Dictionary] = FarMeshRange.levels_of(_wire[1])
		var made: Mesh = OutlineAssets.wire_mesh(_wire[0], _wire[1])
		return made if made != null else MeshAssets.load_textured(_wire[0], lods.back() if not lods.is_empty() else _wire[1])
	var own: Mesh = OutlineAssets.wire_mesh(_dir, _mesh_entry)
	if own != null:
		return own
	if far_node != null and far_node.mesh != null:
		return far_node.mesh
	if _mesh_node != null and _mesh_node.mesh != null:
		return _mesh_node.mesh
	return MeshAssets.load_textured(_dir, _mesh_entry) if _mesh_entry.has("file") else null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for id: int in _far_ids:
			FarSwaps.drop(id)


# The far levels (M10-T89) on the hull's own material pipeline, swapped in by Godot's visibility ranges (`FarSwaps`). Each is the
# visibility parent of the one before it, and the nearest that of all else: the engine hides a node only behind an opaque parent, so
# a level needs no end of its own and there is never a gap.
func _add_far(dir: String, mesh_entry: Dictionary) -> void:
	for lod: Dictionary in FarMeshRange.levels_of(mesh_entry):
		var mesh: Mesh = MeshAssets.load_textured(dir, lod)
		if mesh == null:
			continue
		far_lod = lod
		far_node = MeshInstance3D.new()
		far_node.name = "FarMesh" if far_nodes.is_empty() else "FarMesh%d" % (far_nodes.size() + 1)
		far_node.mesh = mesh
		far_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		far_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(far_node)
		if not far_nodes.is_empty():
			far_nodes.back().visibility_parent = far_nodes.back().get_path_to(far_node)
		far_nodes.append(far_node)
		far_levels.append(lod)
		_far_ids.append(far_node.get_instance_id())
	for k: int in far_nodes.size():
		FarSwaps.add(far_nodes[k], far_levels[k], k, far_nodes.size())
	hide_when_far()


## The textured mesh (null before it is generated, or for a piece drawn in sections).
func mesh() -> Mesh:
	return _mesh_node.mesh if _mesh_node != null else null


## The whole piece as one mesh, also for a piece drawn in sections (loaded once and shared): what a capital's far proxy in the
## low-attention tier draws. Null before it is generated.
func whole_mesh() -> Mesh:
	if _mesh_node != null:
		return _mesh_node.mesh
	if sections == null or String(_mesh_entry.get("file", "")).is_empty():
		return null
	return MeshAssets.load_textured(_dir, _mesh_entry)


## The piece's outline solid (`OutlineAssets.outline_mesh`), in its far mesh's frame when it has one; null without one.
func outline_mesh() -> Mesh:
	return OutlineAssets.outline_mesh(_dir, _mesh_entry)


## The drawn meshes' box in the piece's frame: the whole mesh's, or every section's together.
func bounds() -> AABB:
	if _mesh_node != null and _mesh_node.mesh != null:
		return _mesh_node.mesh.get_aabb()
	var out := AABB()
	var first: bool = true
	for node: MeshInstance3D in _section_nodes.values():
		if node.mesh == null:
			continue
		var box: AABB = node.transform * node.mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func is_mesh_shown() -> bool:
	if _mesh_node != null:
		return _mesh_node.is_visible_in_tree()
	for node: MeshInstance3D in _section_nodes.values():
		if node.mesh != null and node.is_visible_in_tree():
			return true
	return false


## The mesh node of the section named `name`, or null.
func section_node(name: String) -> MeshInstance3D:
	return _section_nodes.get(name) as MeshInstance3D


## The mesh node that draws the hull at `z` (the piece's frame): a section's, or the whole one's.
func mesh_node_at(z: float) -> MeshInstance3D:
	return section_node(sections.section_at(z)) if sections != null else _mesh_node


## The mesh node of a section's interior faces (on `LightRig.INTERIOR_LAYER`), or null; `WHOLE` for a piece drawn whole.
func interior_node(name: String) -> MeshInstance3D:
	return _interior_nodes.get(name) as MeshInstance3D


## The meshes of the piece's bay halls.
func interior_nodes() -> Array[Node]:
	return Array(_interior_nodes.values(), TYPE_OBJECT, &"Node", null)


## The near-only props' instanced meshes.
func prop_nodes() -> Array[MultiMeshInstance3D]:
	return _prop_nodes


func _build_sections(dir: String, mesh_entry: Dictionary) -> void:
	for s: Dictionary in sections.sections:
		var node := MeshInstance3D.new()
		node.name = "Sec_%s" % String(s["name"]).to_pascal_case()
		node.position = s["origin"]
		node.mesh = MeshAssets.section_mesh(dir, mesh_entry, String(s["file"]))
		# The station hull's tiles run in the piece's space (M7-T24), unbroken across the section joints.
		node.set_instance_shader_parameter(&"piece_offset", s["origin"])
		node.cast_shadow = PieceSections.CAST_SHADOW if section_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.layers = 1 | (LightRig.SHADOW_CASTER_LAYER if section_shadows else 0)
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(node)
		var shadow_m: float = float((mesh_entry.get("shadow_lod_m", {}) as Dictionary).get(String(s["name"]), 0.0))
		if section_shadows and shadow_m > 0.0 and node.mesh != null:
			ShadowLod.attach(node, shadow_m)  # a lighter twin casts the section's shadow
		_section_nodes[String(s["name"])] = node
		if not String(s["interior_file"]).is_empty():
			_add_interior(dir, mesh_entry, node, s)
		for group: Dictionary in sections.groups_in(String(s["name"])):
			_add_props(dir, node, group)


# The section's faces inside a hall or a bay: the same material, drawn on the layer the sun's light leaves out.
func _add_interior(dir: String, mesh_entry: Dictionary, section: MeshInstance3D, s: Dictionary) -> void:
	var node := MeshInstance3D.new()
	node.name = "Interior"
	node.mesh = MeshAssets.section_mesh(dir, mesh_entry, String(s["interior_file"]))
	node.set_instance_shader_parameter(&"piece_offset", s["origin"])
	node.layers = LightRig.INTERIOR_LAYER | (LightRig.SHADOW_CASTER_LAYER if section_shadows else 0)
	node.cast_shadow = PieceSections.CAST_SHADOW if section_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	section.add_child(node)
	_interior_nodes[String(s["name"])] = node


# A whole hull's bays: their halls drawn on the layer the sun's light leaves out, with the hull's own materials.
func _add_whole_interior(dir: String, mesh_entry: Dictionary) -> void:
	var node: MeshInstance3D = MeshAssets.interior_node(dir, mesh_entry, _mesh_node.mesh)
	if node == null:
		return
	_mesh_node.add_child(node)
	_interior_nodes[WHOLE] = node


# One group of props as an instanced mesh under its section, shown only near.
func _add_props(dir: String, section: MeshInstance3D, group: Dictionary) -> void:
	var kind: String = String(group["kind"])
	var detail: Dictionary = sections.prop_detail if sections.prop_detailed.has(kind) else {}
	var mesh: Mesh = MeshAssets.prop_mesh(dir, sections.prop_surface, String(sections.prop_files[kind]), detail)
	if mesh == null:
		return
	var transforms: Array[Transform3D] = group["transforms"]
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for k: int in transforms.size():
		multimesh.set_instance_transform(k, transforms[k])
	var node := MultiMeshInstance3D.new()
	node.name = "Props_%s" % String(group["kind"]).to_pascal_case()
	node.multimesh = multimesh
	var range_: Dictionary = sections.prop_range(String(group["kind"]))
	node.visibility_range_end = float(range_["end"])
	node.visibility_range_end_margin = float(range_["end_margin"])
	node.visibility_range_fade_mode = range_["fade"] as GeometryInstance3D.VisibilityRangeFadeMode
	node.cast_shadow = PieceSections.CAST_SHADOW
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var inside: bool = sections.prop_interior.has(String(group["kind"]))
	node.layers = (LightRig.INTERIOR_LAYER if inside else 1) | LightRig.SHADOW_CASTER_LAYER
	section.add_child(node)
	_prop_nodes.append(node)
