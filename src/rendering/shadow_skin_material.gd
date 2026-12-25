class_name ShadowSkinMaterial
extends RefCounted
## The living skin of a Shadow hull. A surface whose manifest entry has a `shadow_skin` draws with `hull_shadow_skin.gdshader`: the
## black film, the web of cells and the wet shine are laid in the hull's own space by the shader, over the bake's normal and
## occlusion maps. The entry's keys are the shader's uniforms. The far mesh's entry carries the same numbers, so both draw one skin.
## `settings.texture_detail` swaps the maps.
##
## Two things belong to the ship and not to the material, so they are set per drawn node: how brightly its veins glow
## (`set_vein_glow`, 0 at rest) and how far it is here (`set_phase`, 1 here, 0 gone).

const SHADER: Shader = preload("res://assets/shaders/hull_shadow_skin.gdshader")
## The same skin with transparency, worn only while a ship fades: an opaque hull keeps its depth and its shadows.
const PHASE_SHADER: Shader = preload("res://assets/shaders/hull_shadow_skin_phase.gdshader")
const KEY: String = "shadow_skin"
const VEIN_GLOW: StringName = &"vein_glow"
const PHASE: StringName = &"phase"
const MAP_KEYS: Array[String] = ["normal", "orm"]

## The materials made, with where their maps are, for `settings.texture_detail`.
static var _made: Array[Dictionary] = []
## Each skin's fading twin, by the skin.
static var _fading: Dictionary = {}


## Whether a surface entry asks for this material.
static func wants(surface: Dictionary) -> bool:
	return surface.get(KEY) is Dictionary and not (surface[KEY] as Dictionary).is_empty()


## A material for one surface (`dir` holds its maps and its manifest), in the texture set in use.
static func make(dir: String, surface: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.resource_name = String(surface.get("name", ""))
	var numbers: Dictionary = surface[KEY]
	for key: String in numbers:
		material.set_shader_parameter(StringName(key), uniform_value(key, numbers[key]))
	# The skin is laid out in the hull's authored frame; the mesh is drawn about its own middle.
	var manifest: Dictionary = MeshAssets.read_manifest(dir.get_file(), dir.get_base_dir())
	material.set_shader_parameter(&"skin_origin", _vec(manifest.get("centroid_offset", [0.0, 0.0, 0.0])))
	apply_set(material, dir, surface)
	_made.append({"material": material, "dir": dir, "surface": surface})
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	return material


## Gives a material the maps of the texture set in use.
static func apply_set(material: ShaderMaterial, dir: String, surface: Dictionary) -> void:
	for key: String in MAP_KEYS:
		var path: String = dir.path_join(MeshAssets.map_file(surface, key))
		var texture: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
		if texture == null:
			push_warning("ShadowSkinMaterial: %s is missing or not imported" % path)
		material.set_shader_parameter(StringName(key + "_map"), texture)


## How brightly the veins of the skin `node` draws glow, 0 (dark) to 1.
static func set_vein_glow(node: GeometryInstance3D, level: float) -> void:
	node.set_instance_shader_parameter(VEIN_GLOW, clampf(level, 0.0, 1.0))


## How far the ship `node` draws is here, 1 to 0 (gone): below 1 its skin ripples and thins out, in the fading shader.
static func set_phase(node: MeshInstance3D, phase: float) -> void:
	var fading: bool = phase < 1.0
	node.set_instance_shader_parameter(PHASE, clampf(phase, 0.0, 1.0))
	for i: int in node.mesh.get_surface_count() if node.mesh != null else 0:
		var skin := node.mesh.surface_get_material(i) as ShaderMaterial
		if skin != null and skin.shader == SHADER:
			node.set_surface_override_material(i, fading_twin(skin) if fading else null)


## The skin `material` in the fading shader; made once.
static func fading_twin(material: ShaderMaterial) -> ShaderMaterial:
	if not _fading.has(material):
		var twin := material.duplicate() as ShaderMaterial
		twin.shader = PHASE_SHADER
		_fading[material] = twin
	return _fading[material]


static func _on_setting_changed(key: StringName, _new: Variant) -> void:
	if key != &"texture_detail":
		return
	for entry: Dictionary in _made:
		var material := entry["material"] as ShaderMaterial
		apply_set(material, String(entry["dir"]), entry["surface"] as Dictionary)
		if _fading.has(material):
			apply_set(_fading[material] as ShaderMaterial, String(entry["dir"]), entry["surface"] as Dictionary)


## A manifest number as its uniform takes it: a color or a place as a vector, a count (`_steps`) whole.
static func uniform_value(key: String, value: Variant) -> Variant:
	if value is Array:
		return _vec(value)
	return int(value) if key.ends_with("_steps") else float(value)


static func _vec(value: Variant) -> Vector3:
	var row: Array = value
	return Vector3(float(row[0]), float(row[1]), float(row[2]))
