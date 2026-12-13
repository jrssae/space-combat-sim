class_name WarmupGather
extends RefCounted
## What the shader warm-up draws (M9-T22): one item for every distinct way the scene can draw something, gathered from the
## scene itself once it is built, so every ship in the pools, the station, the props, the effects' pools and the sky are
## covered without a list to keep. Hidden nodes count: a pooled ship is hidden until it is spawned, and that is the moment its
## pipelines would otherwise compile.
##
## An item is {base, override, overlay, surfaces, layers, caster, shadow, materials, source}, and `instanced` for a multimesh
## or a particle system: the node's mesh (or multimesh, particles) RID and the materials and flags that pick its pipelines.
## Items with the same of those are one item, so a pool of 40 raiders costs one draw. A node's fade (`transparency`) and its
## render layers change in play, so neither is part of an item's identity: the warm-up draws every item opaque and faded, and
## of the layers only the key star's shadow caster layer picks a pipeline (its shadow pass). An empty multimesh or an idle
## particle system draws nothing, so `instanced` says how to draw a one-instance stand-in. `materials` is every material the
## node draws with, its meshes' own and the next passes included, for the warm-up to settle first. Pure apart from reading
## the nodes; `ShaderWarmup` draws the items.

## The item fields that pick a pipeline, in the order the key joins them.
const KEY_FIELDS: Array[String] = ["base", "override", "overlay", "surfaces", "caster", "shadow"]


## Every distinct item under `root` drawn in `world` (a node inside a SubViewport with its own world draws there, not here;
## a null `world` takes every world).
static func gather(root: Node, world: World3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		var geometry := node as GeometryInstance3D
		if geometry != null and (world == null or geometry.get_world_3d() == world):
			var item: Dictionary = item_of(geometry)
			var key: String = key_of(item)
			if not item.is_empty() and not seen.has(key):
				seen[key] = true
				out.append(item)
		stack.append_array(node.get_children(true))
	return out


## The item `node` draws, or {} when it has nothing to draw with (no mesh yet).
static func item_of(node: GeometryInstance3D) -> Dictionary:
	var base: RID = node.get_base()
	if not base.is_valid():
		return {}
	var surfaces: Array[RID] = []
	var materials: Array[Material] = [node.material_override, node.material_overlay]
	var mesh_node := node as MeshInstance3D
	if mesh_node != null:
		for i: int in mesh_node.get_surface_override_material_count():
			var material: Material = mesh_node.get_surface_override_material(i)
			surfaces.append(_rid(material))
			materials.append(material)
		_add_mesh_materials(mesh_node.mesh, materials)
	var item: Dictionary = {
		"base": base,
		"override": _rid(node.material_override),
		"overlay": _rid(node.material_overlay),
		"surfaces": surfaces,
		"layers": node.layers,
		"caster": node.layers & LightRig.SHADOW_CASTER_LAYER != 0,
		"shadow": int(node.cast_shadow),
		"source": String(node.name),
	}
	var instanced: Dictionary = instanced_of(node)
	if not instanced.is_empty():
		item["instanced"] = instanced
		for mesh: Mesh in instanced["mesh_resources"]:
			_add_mesh_materials(mesh, materials)
	var particles := node as GPUParticles3D
	if particles != null:
		materials.append(particles.process_material)
	item["materials"] = _with_next_passes(materials)
	return item


## The stand-in an instanced node is warmed with: {meshes, mesh_resources, format, colors, custom} (a particle system's per draw
## pass mesh, as its particles carry colour and custom data), or {} for a node drawn without instancing.
static func instanced_of(node: GeometryInstance3D) -> Dictionary:
	var meshes: Array[Mesh] = []
	var out: Dictionary = {}
	var multi := node as MultiMeshInstance3D
	var particles := node as GPUParticles3D
	if multi != null and multi.multimesh != null and multi.multimesh.mesh != null:
		var mm: MultiMesh = multi.multimesh
		meshes.append(mm.mesh)
		out = {"format": mm.transform_format, "colors": mm.use_colors, "custom": mm.use_custom_data}
	elif particles != null:
		for i: int in particles.draw_passes:
			if particles.get_draw_pass_mesh(i) != null:
				meshes.append(particles.get_draw_pass_mesh(i))
		out = {"format": MultiMesh.TRANSFORM_3D, "colors": true, "custom": true}
	if meshes.is_empty():
		return {}
	var rids: Array[RID] = []
	for mesh: Mesh in meshes:
		rids.append(mesh.get_rid())
	out["meshes"] = rids
	out["mesh_resources"] = meshes
	return out


## The item's identity: two items with one key compile the same pipelines.
static func key_of(item: Dictionary) -> String:
	if item.is_empty():
		return ""
	var parts := PackedStringArray()
	for field: String in KEY_FIELDS:
		var value: Variant = item[field]
		if value is RID:
			parts.append(str((value as RID).get_id()))
		elif value is Array:
			var ids := PackedStringArray()
			for rid: RID in value:
				ids.append(str(rid.get_id()))
			parts.append(",".join(ids))
		else:
			parts.append(str(value))
	return "|".join(parts)


static func _add_mesh_materials(mesh: Mesh, materials: Array[Material]) -> void:
	if mesh == null:
		return
	for i: int in mesh.get_surface_count():
		materials.append(mesh.surface_get_material(i))


# The materials without nulls or repeats, each followed by its next passes (drawn as passes of their own).
static func _with_next_passes(materials: Array[Material]) -> Array[Material]:
	var out: Array[Material] = []
	for material: Material in materials:
		var next: Material = material
		while next != null and not out.has(next):
			out.append(next)
			next = next.next_pass
	return out


static func _rid(material: Material) -> RID:
	return material.get_rid() if material != null else RID()
