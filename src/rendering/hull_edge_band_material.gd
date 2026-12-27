class_name HullEdgeBandMaterial
extends RefCounted
## The material of a hull whose crease band the shader cuts sharp (M10-T68, Q109's v5: the EA Omega). A surface whose manifest
## entry has an `edge_band` (`tools/procgen/styles/ea_omega.EDGE_BAND`: the field's threshold, the band's shade and roughness)
## draws with `hull_edge_band.gdshader`: the four maps, the hull's shared detail tile (each cell turned its own way when its
## `world_detail` says `turns`) and the band cut from the field in the surface's `band` map. `settings.texture_detail` swaps
## the four maps; every set shares the one field. An entry with a `line_m` fades the hull's fine lines (`glb.fine_colors`) into the
## paint round them from afar and sinks them into it: their width, how far (`line_proud_m`), and that paint
## (sRGB), its roughness and its metal. A `glint` sets how strongly the skin mirrors a light (`specular`) and how rough it gets seen
## edge-on (`grazing_rough`), so a low sun ahead does not flare on it.

const SHADER: Shader = preload("res://assets/shaders/hull_edge_band.gdshader")
## Whose maps `HullMaps` keeps.
const OWNER: StringName = &"HullEdgeBandMaterial"
const MAP_KEYS: Array[String] = ["albedo", "normal", "orm", "emissive"]


## Whether a surface entry asks for this material.
static func wants(surface: Dictionary) -> bool:
	return surface.get("edge_band") is Dictionary and not (surface["edge_band"] as Dictionary).is_empty()


## A material for one surface (`dir` holds its maps), in the texture set in use, with its band.
static func make(dir: String, surface: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.resource_name = String(surface.get("name", ""))
	material.set_shader_parameter(&"emission_energy", float(surface.get("emissive_strength", 1.0)))
	var band: Dictionary = surface["edge_band"]
	material.set_shader_parameter(&"band_threshold", float(band.get("threshold", 0.5)))
	material.set_shader_parameter(&"band_shade", float(band.get("shade", 1.0)))
	material.set_shader_parameter(&"band_rough", float(band.get("rough", 0.0)))
	if float(band.get("line_m", 0.0)) > 0.0:
		var paint: Array = band["line_paint"]
		material.set_shader_parameter(&"fine_line_m", float(band["line_m"]))
		material.set_shader_parameter(&"fine_line_paint", Color(float(paint[0]), float(paint[1]), float(paint[2])))
		material.set_shader_parameter(&"fine_line_finish", Vector2(float(band["line_rough"]), float(band["line_metal"])))
		material.set_shader_parameter(&"fine_line_proud_m", float(band.get("line_proud_m", 0.0)))
	var glint: Dictionary = surface.get("glint", {})
	if not glint.is_empty():
		material.set_shader_parameter(&"specular", float(glint.get("specular", 0.5)))
		material.set_shader_parameter(&"grazing_rough", float(glint.get("grazing_rough", 0.0)))
	var field: Texture2D = MeshAssets.map_at(dir.path_join(String(surface.get("band", "")))) if not String(surface.get("band", "")).is_empty() else null
	if field == null:
		push_warning("HullEdgeBandMaterial: the band map of %s is missing or not imported" % dir)
	material.set_shader_parameter(&"band_map", field)
	if HullMaps.apply_tile(OWNER, material, dir, surface):
		material.set_shader_parameter(&"detail_turns", bool((surface["world_detail"] as Dictionary).get("turns", false)))
	material.set_meta(&"coat", surface.get("coat", {}))  # its share of the hulls' sheen, as the standard material reads it
	HullMaps.keep(OWNER, material, dir, surface, apply_set)
	return material


## Gives a material the maps of the texture set in use; a surface that does not glow binds no emissive map (an unlit 4096 map is
## about 11 MB of video memory).
static func apply_set(material: ShaderMaterial, dir: String, surface: Dictionary) -> void:
	for key: String in MAP_KEYS:
		var unlit: bool = key == "emissive" and float(surface.get("emissive_strength", 1.0)) <= 0.0
		HullMaps.bind(OWNER, material, dir, key, "" if unlit else MeshAssets.map_file(surface, key))
