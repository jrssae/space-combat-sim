class_name DriveLight
extends RefCounted
## The light of a drive painted on its own nozzles, with a plume (a civilian's burning throats) or without (a gravity drive): the faces
## it is painted on are a surface of their own (`drive`, the generator's `Material.drive`), near and on the far meshes, and
## `hull_drive.gdshader` draws their glow at the level each engine runs at. The paint is the light at full thrust. One of these a ship;
## the ship's plume node (`ThrusterVisuals`, `CapitalPlumes`) owns it and hands it the levels, only while they change. Nothing is made
## for a hull without the surface.
##
## The material is shared by every ship of the hull; the levels are the meshes' own (`LEVELS`). Where nobody sets them (the hangar's
## pictures, the low-attention tier) the light rests at `REST`: a gravity drive's dim glow, or the manifest's `rest`, 0 for a drive that
## burns. A piece broken off the hull has none (`dark`).
##
## A hull may light the surface by its beam instead (`lit_by` "beam" in the manifest's entry; `BeamChargeLight` hands it the level). That
## light is no engine's, so it goes out with the ship's outside lights.

const SURFACE: String = "drive"
const SHADER: Shader = preload("res://assets/shaders/hull_drive.gdshader")
const LEVELS: StringName = &"drive_levels"
## The levels of the engines past the fourth, on a hull that has them.
const LEVELS_MORE: StringName = &"drive_levels_more"
const OFFSET: StringName = &"drive_offset"
const REST: StringName = &"rest"
## What a light that follows the ship's beam says of itself, in the manifest and on its material.
const LIT_BY: StringName = &"lit_by"
## The light's color on a ship of its style's second coloring, in the manifest and on its material.
const VARIANT_LIGHT: StringName = &"variant_light"
## The instance uniform that puts one ship's light in it (`HullSheenMaterial.set_variant`).
const VARIANT: StringName = &"drive_variant"
const BEAM: String = "beam"
## The engines one hull can have: the shader's table.
const MAX_ENGINES: int = 8

# Each material's twin with no light, for the pieces of a broken-up hull.
static var _dark: Dictionary[Material, Material] = {}
static var _lit: Dictionary[Material, Material] = {}  # and back

## The levels last shown, engine by engine; negative before the first.
var levels: Vector4 = -Vector4.ONE
## The same of the fifth engine to the eighth; stays negative on a hull with no more than four.
var levels_more: Vector4 = -Vector4.ONE

var _nodes: Array[GeometryInstance3D] = []


## Whether a surface entry of a manifest is a drive's light.
static func wants(surface: Dictionary) -> bool:
	return String(surface.get("name", "")).begins_with(SURFACE) and not bool(surface.get("blend", false))


## Whether a surface entry of a manifest is a light that follows the ship's beam, not its engines.
static func follows_beam(surface: Dictionary) -> bool:
	return wants(surface) and String(surface.get(LIT_BY, "")) == BEAM


## The material of a surface that asks for it; `MeshAssets` gives it its maps (`textures`, called with the material).
static func make(surface: Dictionary, textures: Callable) -> ShaderMaterial:
	var made: ShaderMaterial = _material(surface, float(surface.get("emissive_strength", 1.0)), textures)
	_dark[made] = _material(surface, 0.0, textures)
	_lit[_dark[made]] = made
	return made


static func _material(surface: Dictionary, energy: float, textures: Callable) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = SHADER
	out.resource_name = String(surface.get("name", ""))
	out.set_shader_parameter(&"emission_energy", energy)
	if surface.has(String(REST)):
		out.set_shader_parameter(REST, float(surface[String(REST)]))
	out.set_meta(&"coat", surface.get("coat", {}))
	out.set_meta(LIT_BY, surface.get(LIT_BY, ""))
	var variant: Array = surface.get(VARIANT_LIGHT, [])
	if variant.size() == 3:
		out.set_shader_parameter(VARIANT_LIGHT, Vector3(float(variant[0]), float(variant[1]), float(variant[2])))
		out.set_shader_parameter(&"variant_all", float((surface.get("sheen", {}) as Dictionary).get("variant_all", 0.0)))
	textures.call(out)
	return out


## The twin with no light of a drive's material; any other material as it is.
static func dark(material: Material) -> Material:
	return _dark.get(material, material)


## The lit material a twin with no light stands for; any other material as it is.
static func lit(material: Material) -> Material:
	return _lit.get(material, material)


## The drive's surfaces of `mesh`.
static func materials_of(mesh: Mesh) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for i: int in mesh.get_surface_count() if mesh != null else 0:
		var material := mesh.surface_get_material(i) as ShaderMaterial
		if material != null and material.shader == SHADER:
			out.append(material)
	return out


## The drive's light of the hull drawn by `nodes` (its mesh or its sections, and its far meshes), whose engines stand `at` in the hull's
## frame and which keeps `rest` of its light while it coasts; null for a hull that paints none. A turning piece of a ship is a further
## call, with `at` in the piece's own frame and the light so far as `with` (null: none yet).
static func on(nodes: Array[MeshInstance3D], at: PackedVector3Array, rest: float, with: DriveLight = null) -> DriveLight:
	var out: DriveLight = with if with != null else DriveLight.new()
	for node: MeshInstance3D in nodes:
		for material: ShaderMaterial in materials_of(node.mesh):
			var places: PackedVector3Array = at.slice(0, MAX_ENGINES)
			places.resize(MAX_ENGINES)
			material.set_shader_parameter(&"engine_at", places)
			material.set_shader_parameter(&"engine_count", mini(at.size(), MAX_ENGINES))
			material.set_shader_parameter(REST, rest)
			if out._nodes.has(node):
				continue
			out._nodes.append(node)
			var origin: Variant = node.get_instance_shader_parameter(CapitalChunk.PIECE_OFFSET)
			if origin != null:  # a section of the hull
				node.set_instance_shader_parameter(OFFSET, origin)
	if out._nodes.is_empty():
		return null
	if at.size() > MAX_ENGINES:
		push_warning("DriveLight: %d engines, but the drive's surface follows %d" % [at.size(), MAX_ENGINES])
	return out


## Has `node`, a piece of the hull drawn apart from it, its frame `offset` from the hull's, show the drive's light as the hull does.
func join(node: MeshInstance3D, offset: Vector3) -> void:
	var paints: bool = false
	for i: int in node.mesh.get_surface_count() if node.mesh != null else 0:
		var own: Material = node.mesh.surface_get_material(i)
		if lit(own) != own:
			node.set_surface_override_material(i, lit(own))
			paints = true
	if not paints:
		return
	node.set_instance_shader_parameter(OFFSET, offset)
	if levels.x >= 0.0:
		_show_on(node)
	_nodes.append(node)


## Draws engine k's light at `now[k]` of its full strength; `now` may hold more than the engines.
## Every level a ship shows goes through here, so a factor on all of its outside lights is multiplied in at this place.
func show_levels(now: PackedFloat64Array) -> void:
	var next := Vector4.ZERO
	var more: Vector4 = Vector4.ZERO if now.size() > 4 else -Vector4.ONE
	for i: int in mini(now.size(), MAX_ENGINES):
		if i < 4:
			next[i] = clampf(now[i], 0.0, 1.0)
		else:
			more[i - 4] = clampf(now[i], 0.0, 1.0)
	if next == levels and more == levels_more:
		return
	levels = next
	levels_more = more
	for node: GeometryInstance3D in _nodes:
		if is_instance_valid(node):
			_show_on(node)


func _show_on(node: GeometryInstance3D) -> void:
	node.set_instance_shader_parameter(LEVELS, levels)
	if levels_more.x >= 0.0:
		node.set_instance_shader_parameter(LEVELS_MORE, levels_more)


## Engine `i`'s level as `node` shows it; -1 where nobody set it.
static func shown_on(node: GeometryInstance3D, i: int) -> float:
	var shown: Variant = node.get_instance_shader_parameter(LEVELS if i < 4 else LEVELS_MORE)
	return (shown as Vector4)[i % 4] if shown is Vector4 else -1.0
