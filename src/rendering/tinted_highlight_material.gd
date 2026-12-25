class_name TintedHighlightMaterial
extends RefCounted
## The material of a hull whose highlight has a color of its own (the Minbari Sharlin's blue sheen). A surface whose manifest entry has
## a `highlight` draws with `hull_tinted_highlight.gdshader`: the four maps and the hull's shared detail tile as the standard hull
## material draws them, without the engine's highlight or the clear coat of `settings.hull_sheen`, both of which are white. The entry:
## its `color` (linear), its `strength` (0 for none), its `roughness`, its `ceiling` (the most of the light it gives back under a low
## sun) and `dark` (the brightness of paint too dark to have one). The far mesh's entry carries the same. `settings.texture_detail`
## swaps the maps.

const SHADER: Shader = preload("res://assets/shaders/hull_tinted_highlight.gdshader")
const MAP_KEYS: Array[String] = ["albedo", "normal", "orm", "emissive"]

## The materials made, with where their maps are, for `settings.texture_detail`.
static var _made: Array[Dictionary] = []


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
	var detail: Dictionary = surface.get("world_detail", {})
	var tile_m: float = float(detail.get("tile_m", 0.0))
	if tile_m > 0.0:
		var albedo: Texture2D = _texture(dir.path_join(String(detail.get("albedo", ""))))
		var normal: Texture2D = _texture(dir.path_join(String(detail.get("normal", ""))))
		if albedo != null and normal != null:
			material.set_shader_parameter(&"detail_albedo_map", albedo)
			material.set_shader_parameter(&"detail_normal_map", normal)
			material.set_shader_parameter(&"detail_tile_m", tile_m)
		else:
			push_warning("TintedHighlightMaterial: the detail tile of %s is missing or not imported" % dir)
	apply_set(material, dir, surface)
	_made.append({"material": material, "dir": dir, "surface": surface})
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	return material


## Gives a material the maps of the texture set in use.
static func apply_set(material: ShaderMaterial, dir: String, surface: Dictionary) -> void:
	for key: String in MAP_KEYS:
		var file: String = MeshAssets.map_file(surface, key)
		var texture: Texture2D = _texture(dir.path_join(file)) if not file.is_empty() else null
		if texture == null and not file.is_empty():
			push_warning("TintedHighlightMaterial: %s is missing or not imported" % dir.path_join(file))
		material.set_shader_parameter(StringName(key + "_map"), texture)


static func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key != &"texture_detail":
		return
	for entry: Dictionary in _made:
		apply_set(entry["material"] as ShaderMaterial, String(entry["dir"]), entry["surface"] as Dictionary)


static func _texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D
