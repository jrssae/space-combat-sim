class_name TintedHighlightMaterial
extends RefCounted
## The material of a hull whose highlight has a color of its own (the Minbari Sharlin's blue sheen). A surface whose manifest entry has
## a `highlight` draws with `hull_tinted_highlight.gdshader`: the four maps and the hull's shared detail tile as the standard hull
## material draws them, without the engine's highlight or the clear coat of `settings.hull_sheen`, both of which are white. The entry:
## its `color` (linear), its `strength` (0 for none), its `roughness`, its `ceiling` (the most of the light it gives back under a low
## sun) and `dark` (the brightness of paint too dark to have one). The far mesh's entry carries the same. `settings.texture_detail`
## swaps the maps.

const SHADER: Shader = preload("res://assets/shaders/hull_tinted_highlight.gdshader")
## Whose maps `HullMaps` keeps.
const OWNER: StringName = &"TintedHighlightMaterial"
const MAP_KEYS: Array[String] = ["albedo", "normal", "orm", "emissive"]


## Whether a surface entry asks for this material.
static func wants(surface: Dictionary) -> bool:
	return surface.get("highlight") is Dictionary and not (surface["highlight"] as Dictionary).is_empty() \
			and not bool(surface.get("blend", false))


## A material for one surface (`dir` holds its maps), in the texture set in use, with its highlight.
static func make(dir: String, surface: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.resource_name = String(surface.get("name", ""))
	material.set_shader_parameter(&"emission_energy", float(surface.get("emissive_strength", 1.0)))
	var highlight: Dictionary = surface["highlight"]
	var color: Array = highlight.get("color", [1.0, 1.0, 1.0])
	material.set_shader_parameter(&"highlight_color", Vector3(float(color[0]), float(color[1]), float(color[2])))
	material.set_shader_parameter(&"highlight_strength", float(highlight.get("strength", 0.0)))
	material.set_shader_parameter(&"highlight_roughness", float(highlight.get("roughness", 0.5)))
	material.set_shader_parameter(&"highlight_dark", float(highlight.get("dark", 0.0)))
	material.set_shader_parameter(&"highlight_ceiling", maxf(float(highlight.get("ceiling", 1.0)), 1e-3))
	HullMaps.apply_tile(OWNER, material, dir, surface)
	HullMaps.keep(OWNER, material, dir, surface, apply_set)
	return material


## Gives a material the maps of the texture set in use.
static func apply_set(material: ShaderMaterial, dir: String, surface: Dictionary) -> void:
	HullMaps.apply(OWNER, material, dir, surface, MAP_KEYS)
