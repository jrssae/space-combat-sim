class_name HullSheenMaterial
extends RefCounted
## The material of a hull with a sheen layer (M10-T06, D12.2): the Vorlons' and the Shadows' organic skins and the semi-organic
## hulls'. A surface whose manifest entry has a `sheen` (the style's numbers, `tools/procgen/core/sheen.py`) draws with
## `hull_organic.gdshader`: the four maps, the hull's shared detail tile where it names one, and the sheen layer over them.
## `settings.texture_detail` swaps the atlas maps between the sets as the ships' maps swap.

const SHADER: Shader = preload("res://assets/shaders/hull_organic.gdshader")
## The same for a skin of brushed metal: its highlights are drawn out across the brushing.
const BRUSHED: Shader = preload("res://assets/shaders/hull_brushed.gdshader")
## The same for a skin that can open (a surface with an `opening`: where, how wide, and how far round it the skin gives way).
const OPENS: Shader = preload("res://assets/shaders/hull_opening.gdshader")
## The same skin seen from within, for a pilot who looks out through it (`set_inside`).
const INSIDE_SHADER: Shader = preload("res://assets/shaders/hull_organic_inside.gdshader")
## And over it, solid as from outside, the prongs such a pilot sees ahead (a surface with `prongs`: where they are).
const PRONGS: Shader = preload("res://assets/shaders/hull_prongs.gdshader")
const PRONG_KEYS: Array[String] = ["from_z", "whole_z", "over_from_z", "over_whole_z", "out_m", "narrows", "half_m"]
const MAP_KEYS: Array[String] = ["albedo", "normal", "orm", "emissive"]
## The layer's numbers by kind; each is a uniform of the same name (`hull_sheen_layer.gdshaderinc`).
const SCALARS: Array[String] = ["iri_strength", "iri_base", "iri_power", "iri_view", "iri_metal", "iri_wave", "iri_wave_s",
		"pattern_scale_m", "pattern_cells", "pattern_edge", "pattern_cover", "pattern_dark", "pattern_iri", "pattern_rough",
		"pattern_speed_mps", "pattern_spots", "pattern_pulse", "pattern_pulse_s", "pattern_relief", "liquid", "liquid_flow_mps", "liquid_dish",
		"glow_energy", "glow_veins", "glow_rim", "glow_pulse_s", "glow_pulse", "brush", "brush_width_m",
		"brush_length_m", "brush_rough", "brush_dark", "brush_stretch", "coat", "variant_all"]
const COLOURS: Array[String] = ["pattern_tint", "liquid_tint", "glow_colour", "variant_tint", "variant_glow"]
## What a surface entry says of its own gloss beside the style's sheen; each is a uniform of the same name.
const GLOSS: Array[String] = ["glint_fade", "matte", "pattern_dims_glow", "skin_metal"]
## The meta of a skin with prongs: where its maps are and its surface entry.
const PRONGS_META: StringName = &"prongs"
## The colours by direction: nine spherical-harmonic coefficients each.
const HARMONICS: Array[String] = ["iri_sh", "variant_sh"]
const SH_COUNT: int = 9
## The share of a style's ships that wear its second colouring (a manifest number the game reads; no uniform).
const VARIANT_SHARE: String = "variant_share"
## The instance uniform that puts one ship in the second colouring.
const VARIANT_PARAMETER: StringName = &"skin_variant"
## The instance uniform that says where a piece drawn by itself stands in its hull.
const PIECE_PARAMETER: StringName = &"piece_offset"
## The instance uniform that says how far the skin is open to starboard and to port, 0 to 1.
const OPENING_PARAMETER: StringName = &"opening_share"

## The materials made, with where their maps are, for `settings.texture_detail`.
static var _made: Array[Dictionary] = []
# The `mesh` entry of each asset whose ships differ in color, empty for any other; read once per asset.
static var _varied: Dictionary[String, Dictionary] = {}
## Each skin's twin seen from within, by the skin.
static var _inside: Dictionary[ShaderMaterial, ShaderMaterial] = {}


## Whether a surface entry asks for this material.
static func wants(surface: Dictionary) -> bool:
	return surface.get("sheen") is Dictionary and not (surface["sheen"] as Dictionary).is_empty()


## A material for one surface (`dir` holds its maps), in the texture set in use, wearing the surface's sheen.
static func make(dir: String, surface: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = BRUSHED if float((surface["sheen"] as Dictionary).get("brush", 0.0)) > 0.0 else OPENS if surface.has("opening") else SHADER
	if surface.has("opening"):
		_apply_opening(material, surface["opening"] as Dictionary)
	material.resource_name = String(surface.get("name", ""))
	material.set_shader_parameter(&"emission_energy", float(surface.get("emissive_strength", 1.0)))
	for key: String in GLOSS:
		material.set_shader_parameter(StringName(key), float(surface.get(key, 0.0)))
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
			push_warning("HullSheenMaterial: the detail tile of %s is missing or not imported" % dir)
	apply_sheen(material, surface["sheen"] as Dictionary)
	apply_set(material, dir, surface)
	_made.append({"material": material, "dir": dir, "surface": surface})
	if surface.has("prongs"):
		material.set_meta(PRONGS_META, {"dir": dir, "surface": surface})
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	return material


## Gives a material a sheen's numbers (a manifest `sheen` entry); a number the entry leaves out keeps the shader's default.
static func apply_sheen(material: ShaderMaterial, sheen: Dictionary) -> void:
	for key: String in SCALARS:
		if sheen.has(key):
			material.set_shader_parameter(StringName(key), float(sheen[key]))
	for key: String in COLOURS:
		var colour: Variant = sheen.get(key)
		if colour is Array and (colour as Array).size() == 3:
			material.set_shader_parameter(StringName(key), Vector3(float(colour[0]), float(colour[1]), float(colour[2])))
	for key: String in HARMONICS:
		var rows: Variant = sheen.get(key)
		if rows is Array and (rows as Array).size() == SH_COUNT:
			var coefficients := PackedVector3Array()
			for row: Array in rows:
				coefficients.append(Vector3(float(row[0]), float(row[1]), float(row[2])))
			material.set_shader_parameter(StringName(key), coefficients)


static func _apply_opening(material: ShaderMaterial, opening: Dictionary) -> void:
	var at: Array = opening["at"]
	material.set_shader_parameter(&"opening_at", Vector3(float(at[0]), float(at[1]), float(at[2])))
	material.set_shader_parameter(&"opening_radius_m", float(opening["radius_m"]))
	material.set_shader_parameter(&"opening_reach_m", float(opening["reach_m"]))


## Whether the ship called `ship_key` wears its style's second colouring: 1 for the sheen's `variant_share` of all names, else
## 0. A seeded hash of the ship's own name, so the same ship is the same colour in every run and no shared generator is drawn on.
static func variant_for(sheen: Dictionary, ship_key: String) -> float:
	var share: float = float(sheen.get(VARIANT_SHARE, 0.0))
	if share <= 0.0:
		return 0.0
	return 1.0 if float(hash([VARIANT_SHARE, ship_key]) & 0xFFFFFF) / 16777216.0 < share else 0.0


## The same for a hull's mesh entry (a manifest `mesh` section): its first sheen-wearing surface's answer, or for a hull with
## band liveries (M10-T53) the ship's livery and bar count (`BandTintMaterial.variant`); 0 with neither.
static func variant_of_mesh(mesh_entry: Dictionary, ship_key: String) -> float:
	for surface: Dictionary in mesh_entry.get("surfaces", []):
		if wants(surface):
			return variant_for(surface["sheen"] as Dictionary, ship_key)
	return float(BandTintMaterial.variant_of_mesh(mesh_entry, ship_key))


## Whether the ships of an asset differ in color: a sheen with a second coloring, or bands in liveries.
static func varies(asset_id: String) -> bool:
	if not _varied.has(asset_id):
		var entry: Dictionary = MeshAssets.read_manifest(asset_id).get("mesh", {})
		_varied[asset_id] = entry if (entry.get("surfaces", []) as Array).any(func(surface: Dictionary) -> bool:
			return BandTintMaterial.wants(surface) or (wants(surface) and float(surface["sheen"].get(VARIANT_SHARE, 0.0)) > 0.0)) else {}
	return not _varied[asset_id].is_empty()


## The coloring of the ship called `ship_key` of an asset whose ships differ (`varies`), else 0.
static func variant_of_asset(asset_id: String, ship_key: String) -> float:
	return variant_of_mesh(_varied[asset_id], ship_key) if varies(asset_id) else 0.0


## Puts one drawn copy of a hull (its mesh node, a chunk's) in the colouring `variant` (0 or 1).
static func set_variant(node: GeometryInstance3D, variant: float) -> void:
	node.set_instance_shader_parameter(VARIANT_PARAMETER, variant)
	node.set_instance_shader_parameter(DriveLight.VARIANT, variant)


## Has a piece of a hull drawn by itself (a chunk `offset` from the hull's own origin) wear the pattern where the whole hull has it.
static func set_piece(node: GeometryInstance3D, offset: Vector3) -> void:
	node.set_instance_shader_parameter(PIECE_PARAMETER, offset)


## Draws a living skin from within, see-through, for the pilot's view. A surface without this material is left as it is; the caller
## clears the overrides for the view from outside. Returns whether the hull has such a skin.
static func set_inside(node: MeshInstance3D) -> bool:
	var worn: bool = false
	for i: int in node.mesh.get_surface_count() if node.mesh != null else 0:
		var skin := node.mesh.surface_get_material(i) as ShaderMaterial
		if skin != null and skin.shader == SHADER:
			node.set_surface_override_material(i, inside_twin(skin))
			worn = true
	return worn


## The skin `material` as seen from within; made once.
static func inside_twin(material: ShaderMaterial) -> ShaderMaterial:
	if not _inside.has(material):
		_inside[material] = _twin(material, INSIDE_SHADER)
		if material.has_meta(PRONGS_META):
			_inside[material].next_pass = _prong_twin(material)
	return _inside[material]


# A copy of `material` that draws with another shader.
static func _twin(material: ShaderMaterial, shader: Shader) -> ShaderMaterial:
	var twin := ShaderMaterial.new()
	twin.shader = shader
	for uniform: Dictionary in shader.get_shader_uniform_list():
		var key := StringName(String(uniform["name"]))
		var value: Variant = material.get_shader_parameter(key)
		if value != null:
			twin.set_shader_parameter(key, value)
	return twin


# The skin as its prongs wear it for the pilot, its maps swapped with the others'.
static func _prong_twin(material: ShaderMaterial) -> ShaderMaterial:
	var twin: ShaderMaterial = _twin(material, PRONGS)
	var made: Dictionary = material.get_meta(PRONGS_META)
	var prongs: Dictionary = (made["surface"] as Dictionary)["prongs"]
	for key: String in PRONG_KEYS:
		twin.set_shader_parameter(StringName("prong_" + key), float(prongs[key]))
	_made.append({"material": twin, "dir": made["dir"], "surface": made["surface"]})
	return twin


## Gives a material the maps of the texture set in use.
static func apply_set(material: ShaderMaterial, dir: String, surface: Dictionary) -> void:
	for key: String in MAP_KEYS:
		var file: String = MeshAssets.map_file(surface, key)
		var texture: Texture2D = _texture(dir.path_join(file)) if not file.is_empty() else null
		if texture == null and not file.is_empty():
			push_warning("HullSheenMaterial: %s is missing or not imported" % dir.path_join(file))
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
