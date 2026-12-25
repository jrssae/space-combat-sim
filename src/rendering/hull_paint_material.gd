class_name HullPaintMaterial
extends RefCounted
## The material of a hull's plain paint, under a star: `hull_paint.gdshader`, which draws a surface's four maps, its shared detail tile
## and the clear coat as the engine's standard material does, but dulls a face seen edge-on, so a low sun ahead does not flare on it.
## `MeshAssets` gives it to every hull surface that names no material of its own; props and halls keep the standard one.

const SHADER: Shader = preload("res://assets/shaders/hull_paint.gdshader")
## The same paint for a hull that stands inside a jump vortex (the jumpgate's).
const OVER_VORTEX: Shader = preload("res://assets/shaders/hull_paint_over_vortex.gdshader")


## A material for one surface; `dress` puts its maps on it and keeps them in the texture set in use.
static func make(dir: String, surface: Dictionary, dress: Callable) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.resource_name = String(surface.get("name", ""))
	material.set_shader_parameter(&"emission_energy", maxf(float(surface.get("emissive_strength", 1.0)), 0.0))
	material.set_shader_parameter(&"specular", float((surface.get("glint", {}) as Dictionary).get("specular", 0.5)))
	material.set_meta(&"coat", surface.get("coat", {}))  # its share of the hulls' sheen, as the standard material reads it
	dress.call(material)
	_lay_detail(material, dir, surface.get("world_detail", {}) as Dictionary)
	return material


## Whether `material` is a hull's plain paint.
static func is_paint(material: Material) -> bool:
	return material is ShaderMaterial and (material as ShaderMaterial).shader in [SHADER, OVER_VORTEX]


## The map (`key` of `MeshAssets.MAP_KEYS`) a hull's `material` draws with, whichever kind of material it is; null when it has none.
static func map_on(material: Material, key: String) -> Texture2D:
	if material is ShaderMaterial:
		return (material as ShaderMaterial).get_shader_parameter(StringName(key + "_map")) as Texture2D
	var standard := material as StandardMaterial3D
	if standard == null:
		return null
	match key:
		"albedo":
			return standard.albedo_texture
		"normal":
			return standard.normal_texture
		"orm":
			return standard.roughness_texture
	return standard.emission_texture


# The hull's shared detail tile; a hull without one, or with its maps missing, is left as it is.
static func _lay_detail(material: ShaderMaterial, dir: String, detail: Dictionary) -> void:
	var tile_m: float = float(detail.get("tile_m", 0.0))
	if tile_m <= 0.0:
		return
	var albedo: Texture2D = MeshAssets.map_at(dir.path_join(String(detail.get("albedo", ""))))
	var normal: Texture2D = MeshAssets.map_at(dir.path_join(String(detail.get("normal", ""))))
	if albedo == null or normal == null:
		push_warning("HullPaintMaterial: the detail tile of %s is missing or not imported" % dir)
		return
	material.set_shader_parameter(&"detail_albedo_map", albedo)
	material.set_shader_parameter(&"detail_normal_map", normal)
	material.set_shader_parameter(&"detail_tile_m", tile_m)
