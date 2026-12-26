class_name MeshAssets
extends RefCounted
## Loads a hull's mesh (M4-T30a, architecture §7, §17.18): the textured mesh the generator wrote under the manifest's `mesh` section
## (`<asset>.glb` with its UV atlas and the four maps), the break-up chunks too (`chunk_mesh`, on their parent's materials). One
## material per surface per asset, so the renderer instances every copy of a hull. Godot's importer builds the levels of detail.

const LIVERY_SHADER: Shader = preload("res://assets/shaders/hull_livery.gdshader")
const HULL_GLASS_SHADER: Shader = preload("res://assets/shaders/hull_glass.gdshader")
## The station hull's material (M7-T24), by path so an import cache without its class still loads.
const STATION_HULL := preload("res://src/rendering/station_hull_material.gd")
## The material of a hull with a sheen layer (M10-T06: organic and semi-organic skins), by path for the same reason.
const HULL_SHEEN := preload("res://src/rendering/hull_sheen_material.gd")
## The shader's table sizes (`hull_livery.gdshader`).
const MAX_STRIPES: int = 48
const MAX_PATTERNS: int = 12
const MAX_FIELDS: int = 8
const MAX_MARKERS: int = 6
const MAX_MARKS: int = 24

const GLASS_SURFACE: String = "glass"
const MAP_KEYS: Array[String] = ["albedo", "normal", "orm", "emissive"]
## The maps a texture detail set replaces (`settings.texture_detail`, M5-T40); the glow is the same in every set; glass has no normal map.
const DETAIL_KEYS: Array[String] = ["albedo", "normal", "orm"]
const GLASS_DETAIL_KEYS: Array[String] = ["albedo", "orm"]
## Every map a glass surface draws: a set written smaller names its own glow map too (M10-T50).
const GLASS_KEYS: Array[String] = ["albedo", "orm", "emissive"]

static var _cache: Dictionary = {}
## The textured meshes' glass materials and their manifest strengths, for `settings.cabin_glow_level` (Q36).
static var _glass: Array[ShaderMaterial] = []
static var _glass_strength: Array[float] = []
static var _livery_sections: Dictionary = {}
static var _band_tints: Dictionary = {}
static var _far_lods: Dictionary = {}
## The hulls' paint materials, for `settings.hull_sheen`: a clear coat so painted metal catches the light.
static var _sheen: Array[Material] = []
## Each asset's longest side, m, by the directory of its files.
static var _sizes: Dictionary[String, float] = {}
## The materials whose surface names a second texture set, with where their maps are, for `settings.texture_detail`.
static var _detailed: Array[Dictionary] = []
## How sharp the sheen's highlight and reflection are.
const SHEEN_ROUGHNESS: float = 0.35


## The parsed `manifest.json` of `asset_id`, or {} when it is missing or unreadable.
static func read_manifest(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> Dictionary:
	var file := FileAccess.open(asset_root.path_join(asset_id).path_join("manifest.json"), FileAccess.READ)
	if file == null:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	return data if data is Dictionary else {}


## The textured mesh of a ship asset (its manifest's `mesh`), null when nothing was generated.
static func for_asset(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> Mesh:
	var textured: Dictionary = read_manifest(asset_id, asset_root).get("mesh", {})
	if textured.is_empty():
		return null
	return load_textured(asset_root.path_join(asset_id), textured)


## A break-up chunk's textured mesh (M4-T30d): `file` (the chunk's glb, under `dir`) drawn with its parent's materials, so it shares
## the parent's maps and instances with the hull. `dir` is the parent asset's directory. Null when either mesh is missing.
## A chunk of another piece than the hull (a capital's rotating section, M10-T07) passes that piece's `mesh` entry as `piece`
## and is drawn with that piece's maps instead. A model with its own texture set in the manifest (the Bokmai's cargo pod, `pod`)
## is drawn with its own maps without being asked (M10-T97: on the hull's, its faces read the hull's atlas as camouflage).
static func chunk_mesh(dir: String, file: String, piece: Dictionary = {}) -> Mesh:
	var path: String = dir.path_join(file)
	if _cache.has(path):
		return _cache[path]
	var manifest: Dictionary = read_manifest(dir.get_file(), dir.get_base_dir())
	var hull: Dictionary = manifest.get("mesh", {})
	var own: Dictionary = (manifest.get("pod", {}) as Dictionary).get("mesh", {})
	if piece.is_empty() and not file.is_empty() and String(own.get("file", "")) == file:
		piece = own
	if not piece.is_empty() and piece != hull:
		return section_mesh(dir, piece, file, true)
	var parent: Mesh = load_textured(dir, hull) if not hull.is_empty() else null
	var mesh: Mesh = imported_mesh(path) if parent != null else null
	if mesh == null:
		push_warning("MeshAssets: %s or its parent's mesh is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
		return null
	var torn: Array = range(mesh.get_surface_count()).filter(func(i: int) -> bool:
		var own_material: Material = mesh.surface_get_material(i)
		return own_material != null and TornMetalMaterial.wants(String(own_material.resource_name)))
	MeshMaterials.paint_as(mesh, parent)
	for i: int in mesh.get_surface_count():
		# The drive's light went out with the ship.
		mesh.surface_set_material(i, TornMetalMaterial.of(dir.get_file()) if torn.has(i) else DriveLight.dark(mesh.surface_get_material(i)))
	_cache[path] = mesh
	return mesh


## One section of a big piece (M7-T19): its glb (`file`, under `dir`) drawn with the piece's materials (one set per piece, made
## from the piece's `mesh` entry as `load_textured` makes them), so every section shares the piece's maps. Null when missing.
## `broken_off`: a break-up chunk of the piece, whose drive's light went out with the ship.
static func section_mesh(dir: String, entry: Dictionary, file: String, broken_off: bool = false) -> Mesh:
	var path: String = dir.path_join(file)
	if _cache.has(path):
		return _cache[path]
	var mesh: Mesh = imported_mesh(path)
	if mesh == null:
		push_warning("MeshAssets: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
		return null
	var by_name: Dictionary = piece_materials(dir, entry)
	for i: int in mesh.get_surface_count():
		var current: Material = mesh.surface_get_material(i)
		var name: String = String(current.resource_name) if current != null else ""
		if by_name.has(name):
			mesh.surface_set_material(i, DriveLight.dark(by_name[name]) if broken_off else by_name[name])
		elif TornMetalMaterial.wants(name):
			mesh.surface_set_material(i, TornMetalMaterial.of(dir.get_file()))
	_cache[path] = mesh
	return mesh


## A whole hull's interior faces (`interior_file`, M10-T72), drawn with the materials of `hull` (its loaded mesh): both meshes
## start with the opaque surface, so the halls change texture set with the hull.
static func interior_mesh(dir: String, entry: Dictionary, hull: Mesh) -> Mesh:
	var path: String = dir.path_join(String(entry.get("interior_file", "")))
	if _cache.has(path):
		return _cache[path]
	var mesh: Mesh = imported_mesh(path)
	if mesh == null:
		push_warning("MeshAssets: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
		return null
	for i: int in mini(mesh.get_surface_count(), hull.get_surface_count() if hull != null else 0):
		mesh.surface_set_material(i, hull.surface_get_material(i))
	_cache[path] = mesh
	return mesh


## A whole hull's interior faces as a node to put under its mesh node, on the layer the sun's light leaves out (M10-T72); null
## when its `mesh` entry has none. `hull` is the hull's loaded mesh, whose materials it shares.
static func interior_node(dir: String, entry: Dictionary, hull: Mesh) -> MeshInstance3D:
	if String(entry.get("interior_file", "")).is_empty():
		return null
	var mesh: Mesh = interior_mesh(dir, entry, hull)
	if mesh == null:
		return null
	var node := MeshInstance3D.new()
	node.name = "Interior"
	node.mesh = mesh
	node.layers = LightRig.INTERIOR_LAYER
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return node


## `interior_node` for an asset's hull as `for_asset` loads it.
static func interior_for_asset(asset_id: String, hull: Mesh, asset_root: String = ShipSpec.ASSET_ROOT) -> MeshInstance3D:
	return interior_node(asset_root.path_join(asset_id), read_manifest(asset_id, asset_root).get("mesh", {}), hull)


## A big piece's materials by surface name, made once from its `mesh` entry (paint with the hull sheen, glass without).
static func piece_materials(dir: String, entry: Dictionary) -> Dictionary:
	var key: String = dir.path_join(String(entry.get("file", ""))) + "#materials"
	if _cache.has(key):
		return _cache[key]
	var out: Dictionary = {}
	for surface: Dictionary in entry.get("surfaces", []):
		# The station's tiers draw with its own hull material (M7-T24); other pieces with the standard one.
		var material: Material = paint_material(dir, surface, not bool(surface.get("blend", false)))
		out[String(surface.get("name", ""))] = _with_sheen(material, not bool(surface.get("blend", false)), dir)
	_cache[key] = out
	return out


## A near-only prop's mesh (M7-T19): its glb (`file`, under `dir`) drawn with the prop atlas's material (`surface`, a textured
## mesh surface entry, made once per atlas), with the hull sheen as the hull's paint has it; with `world_detail` (the piece's detail
## tile) laid over it as over the hull, for a prop among the piece's plating. Null when missing.
static func prop_mesh(dir: String, surface: Dictionary, file: String, world_detail: Dictionary = {}) -> Mesh:
	var path: String = dir.path_join(file)
	if _cache.has(path):
		return _cache[path]
	var mesh: Mesh = imported_mesh(path)
	if mesh == null:
		push_warning("MeshAssets: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
		return null
	# A prop among the piece's plating takes the piece's detail tile too (M7-T25): its own material, the same maps.
	var key: String = dir.path_join(String(surface.get("albedo", ""))) + ("#prop_detail" if not world_detail.is_empty() else "#prop")
	if not _cache.has(key):
		var with_detail: Dictionary = surface.merged({"world_detail": world_detail}, true) if not world_detail.is_empty() else surface
		_cache[key] = _with_sheen(textured_material(dir, with_detail), true, dir)
	for i: int in mesh.get_surface_count():
		mesh.surface_set_material(i, _cache[key])
	_cache[path] = mesh
	return mesh


## Whether an asset's manifest names a textured mesh.
static func is_textured(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> bool:
	return not (read_manifest(asset_id, asset_root).get("mesh", {}) as Dictionary).is_empty()


## The textured mesh a manifest `mesh` section names, under `dir`, each surface with its own material from the maps;
## cached per file. Null when the glb is missing or not imported. A hull's paint takes `settings.hull_sheen`; pass `sheen` false
## for what is not painted metal (rocks).
static func load_textured(dir: String, entry: Dictionary, sheen: bool = true) -> Mesh:
	var path: String = dir.path_join(String(entry.get("file", "")))
	if _cache.has(path):
		return _cache[path]
	var mesh: Mesh = imported_mesh(path)
	if mesh == null:
		push_warning("MeshAssets: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
		return null
	var surfaces: Array = entry.get("surfaces", [])
	var livery: Dictionary = entry.get("livery", {})
	for i: int in mesh.get_surface_count():
		var current: Material = mesh.surface_get_material(i)
		var name: String = String(current.resource_name) if current != null else ""
		var surface: Dictionary = _surface_named(surfaces, name, i)
		var material: Material = _surface_material(dir, surface, livery, sheen)
		mesh.surface_set_material(i, material)
	_cache[path] = mesh
	return mesh


# One textured surface's material: glass, a livery hull's paint or the plain paint.
static func _surface_material(dir: String, surface: Dictionary, livery: Dictionary, sheen: bool) -> Material:
	if bool(surface.get("blend", false)) and not livery.is_empty():
		return glass_material(dir, surface)
	if not livery.is_empty():
		return _with_sheen(livery_material(dir, surface, livery), sheen, dir)
	var starlit: bool = sheen and not bool(surface.get("blend", false))
	return _with_sheen(paint_material(dir, surface, starlit), starlit, dir)


# The manifest surface whose name the imported material carries, else the one at the primitive's index.
static func _surface_named(surfaces: Array, name: String, index: int) -> Dictionary:
	for surface: Dictionary in surfaces:
		if String(surface.get("name", "")) == name:
			return surface
	return surfaces[index] if index < surfaces.size() else {}


## A surface's material: the standard one, or that of what it names: a `sheen` layer (M10-T06), a `band_tint` per ship (M10-T53), a
## sharp `edge_band` on its creases (M10-T68), a colored `highlight`, a living `shadow_skin` or the station's shader. A drive's
## light has its own, whatever the hull round it wears. `starlit`: a hull's outside, whose plain paint is `HullPaintMaterial`.
static func paint_material(dir: String, surface: Dictionary, starlit: bool = false) -> Material:
	if DriveLight.wants(surface):
		return DriveLight.make(surface, func(material: ShaderMaterial) -> void:
			_apply_surface_maps(material, dir, surface, MAP_KEYS)
			_watch_detail(material, dir, surface, MAP_KEYS))
	for kind: GDScript in [STATION_HULL, HULL_SHEEN, BandTintMaterial, HullEdgeBandMaterial, TintedHighlightMaterial, ShadowSkinMaterial]:
		if kind.wants(surface):
			return kind.make(dir, surface)
	if starlit:
		return HullPaintMaterial.make(dir, surface, func(material: ShaderMaterial) -> void:
			_apply_surface_maps(material, dir, surface, MAP_KEYS)
			_watch_detail(material, dir, surface, MAP_KEYS))
	return textured_material(dir, surface)


## A PBR material for one surface of a textured mesh: the albedo (sRGB), the normal map, occlusion, roughness and metal from the
## ORM map's channels, the emissive map at the surface's strength; glass as an alpha-blended, two-sided surface that lets the
## manifest's transmittance through. `coat`: the share of the hulls' sheen a dark or matt paint wears, and that sheen's roughness;
## `glint`: its `specular`, how strongly the paint mirrors a light.
static func textured_material(dir: String, surface: Dictionary) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = String(surface.get("name", ""))
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# The glow map follows the texture set too: a set written smaller (M10-T05, the capitals' low set) names its own.
	_apply_surface_maps(material, dir, surface, MAP_KEYS)
	_watch_detail(material, dir, surface, MAP_KEYS)
	if bool(surface.get("blend", false)):
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(1.0, 1.0, 1.0, 1.0 - float(surface.get("transmittance", 0.0)))
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	apply_world_detail(material, dir, surface)
	material.set_meta(&"coat", surface.get("coat", {}))
	material.metallic_specular = float((surface.get("glint", {}) as Dictionary).get("specular", 0.5))
	return material


## Lays a big hull's shared detail tile over its atlas (M7-T04, D72): the surface's `world_detail` names the tile's two maps and its
## size in metres. The tile repeats in the mesh's own space on all three axes (so it turns with a turning piece) and multiplies the
## paint, so plating a few metres across shows from 50 m without a bigger atlas. A surface without one, or with its maps missing,
## is left as it is.
static func apply_world_detail(material: StandardMaterial3D, dir: String, surface: Dictionary) -> void:
	var detail: Dictionary = surface.get("world_detail", {})
	var tile_m: float = float(detail.get("tile_m", 0.0))
	if detail.is_empty() or tile_m <= 0.0:
		return
	var albedo: Texture2D = map_at(dir.path_join(String(detail.get("albedo", ""))))
	var normal: Texture2D = map_at(dir.path_join(String(detail.get("normal", ""))))
	if albedo == null or normal == null:
		push_warning("MeshAssets: the detail tile of %s is missing or not imported" % dir)
		return
	material.detail_enabled = true
	material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	material.detail_albedo = albedo
	material.detail_normal = normal
	material.uv2_triplanar = true
	material.uv2_world_triplanar = false
	material.uv2_triplanar_sharpness = 4.0
	material.uv2_scale = Vector3.ONE / tile_m


## The file of one of a surface's maps in the texture set `settings.texture_detail` picks: a set the surface's `detail` names
## (`low`, M5-T40), else the surface's own map: the full set, and the only set of a hull written with one. A set names the maps
## it replaces: the paint's three, and the glow map too when the set is written smaller.
static func map_file(surface: Dictionary, key: String) -> String:
	var sets: Dictionary = surface.get("detail", {})
	var chosen: Dictionary = sets.get(String(Settings.get_value(&"texture_detail")), {})
	return String(chosen.get(key, surface.get(key, "")))


# Remembers a material whose surface names a second texture set, so `settings.texture_detail` can swap its maps.
static func _watch_detail(material: Material, dir: String, surface: Dictionary, keys: Array[String]) -> void:
	if (surface.get("detail", {}) as Dictionary).is_empty():
		return
	_detailed.append({"material": material, "dir": dir, "surface": surface, "keys": keys})
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)


# Gives a material the maps (`keys`) of the texture set in use: any hull's paint, livery or glass material.
static func _apply_surface_maps(material: Material, dir: String, surface: Dictionary, keys: Array[String]) -> void:
	var maps: Dictionary = {}
	for key: String in keys:
		var file: String = map_file(surface, key)
		var texture: Texture2D = map_at(dir.path_join(file)) if not file.is_empty() else null
		if texture == null and not file.is_empty():
			push_warning("MeshAssets: %s is missing or not imported" % dir.path_join(file))
		maps[key] = texture
	if material is ShaderMaterial:
		for key: String in keys:
			(material as ShaderMaterial).set_shader_parameter(StringName(key + "_map"), maps[key])
		return
	var standard := material as StandardMaterial3D
	standard.albedo_texture = maps["albedo"]
	standard.normal_enabled = maps["normal"] != null
	standard.normal_texture = maps["normal"]
	var orm: Texture2D = maps["orm"]
	if orm != null:
		standard.ao_enabled = true
		standard.ao_texture = orm
		standard.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		standard.roughness_texture = orm
		standard.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		standard.metallic_texture = orm
		standard.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		standard.roughness = 1.0
		standard.metallic = 1.0
	if maps.has("emissive"):
		var strength: float = float(surface.get("emissive_strength", 1.0))
		standard.emission_enabled = maps["emissive"] != null and strength > 0.0
		standard.emission_texture = maps["emissive"] if standard.emission_enabled else null
		standard.emission = Color.BLACK
		standard.emission_energy_multiplier = strength


## The livery section of an asset's textured mesh (M4-T30b), empty when it takes no livery; read once per asset.
static func livery_section(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> Dictionary:
	var key: String = asset_root.path_join(asset_id)
	if not _livery_sections.has(key):
		_livery_sections[key] = (read_manifest(asset_id, asset_root).get("mesh", {}) as Dictionary).get("livery", {})
	return _livery_sections[key]


## The far level of detail (`mesh.lods[0]`) of an asset's textured mesh, empty when the hull has none; read once per asset.
static func far_lod_of(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> Dictionary:
	var key: String = asset_root.path_join(asset_id)
	if not _far_lods.has(key):
		_far_lods[key] = FarMeshRange.lod_of(read_manifest(asset_id, asset_root).get("mesh", {}))
	return _far_lods[key]


## The band liveries of an asset's textured mesh (M10-T97: the Panama's accent, Q130): its first band-tinted surface's
## `band_tint`, empty for a hull whose bands are not repainted per ship; read once per asset.
static func band_tint_of(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> Dictionary:
	var key: String = asset_root.path_join(asset_id)
	if not _band_tints.has(key):
		var tint: Dictionary = {}
		for surface: Dictionary in (read_manifest(asset_id, asset_root).get("mesh", {}) as Dictionary).get("surfaces", []):
			if BandTintMaterial.wants(surface):
				tint = surface["band_tint"]
				break
		_band_tints[key] = tint
	return _band_tints[key]


## The hull surface of a mesh that takes wing liveries: the four maps and the livery table (`hull_livery.gdshader`); each ship's
## colours, pattern and number are instance uniforms, so one material serves every wing.
static func livery_material(dir: String, surface: Dictionary, section: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = LIVERY_SHADER
	material.resource_name = String(surface.get("name", ""))
	# The glow map follows the texture set as the paint does: a fighter's low set written smaller names its own (M10-T50).
	_apply_surface_maps(material, dir, surface, MAP_KEYS)
	_watch_detail(material, dir, surface, MAP_KEYS)
	material.set_shader_parameter(&"emission_energy", float(surface.get("emissive_strength", 1.0)))
	var paint: Array = section.get("hull_paint", [0.35, 0.35, 0.35])
	material.set_shader_parameter(&"hull_paint", Vector3(float(paint[0]), float(paint[1]), float(paint[2])))
	if section.has("stripe_paint"):  # the hull's own stripes take the wing's color
		var stripe: Array = section["stripe_paint"]
		material.set_shader_parameter(&"recolors_stripe", true)
		material.set_shader_parameter(&"stripe_paint", Vector3(float(stripe[0]), float(stripe[1]), float(stripe[2])))
	var digits: Dictionary = section.get("digits", {})
	if digits.has("file"):  # a far mesh takes the wing's color and no number
		material.set_shader_parameter(&"digit_map", map_at(dir.path_join(String(digits["file"]))))
	var cell: Array = digits.get("cell_px", [96, 128])
	var per_unit: float = float(digits.get("px_per_unit", 16.0))
	material.set_shader_parameter(&"digit_layout", Vector4(float(cell[0]) / per_unit, float(cell[1]) / per_unit,
			float(digits.get("advance", 5.4)), float(digits.get("range_units", 1.5))))
	var glyph: Array = digits.get("glyph", [4.0, 6.0])
	material.set_shader_parameter(&"glyph_size", Vector2(float(glyph[0]), float(glyph[1])))
	_set_livery_tables(material, section)
	return material


# The pattern table and the number fields as the shader's uniform arrays, in the section's order (the indices `Livery` uses).
static func _set_livery_tables(material: ShaderMaterial, section: Dictionary) -> void:
	var axis := PackedVector4Array()
	var range_ := PackedVector4Array()
	var facing := PackedVector4Array()
	var spans := PackedVector2Array()
	var patterns: Dictionary = section.get("patterns", {})
	for name: String in patterns:
		var stripes: Array = patterns[name]
		spans.append(Vector2(axis.size(), stripes.size()))
		for stripe: Dictionary in stripes:
			var a: Array = stripe.get("axis", [1, 0, 0])
			var f: Array = stripe.get("facing", [0, 1, 0])
			axis.append(Vector4(float(a[0]), float(a[1]), float(a[2]), 1.0 if bool(stripe.get("mirror", true)) else 0.0))
			range_.append(Vector4(float(stripe.get("lo", 0.0)), float(stripe.get("hi", 0.0)), float(stripe.get("slot", 1)),
					float(_zone_bits(stripe.get("zones", [])))))
			facing.append(Vector4(float(f[0]), float(f[1]), float(f[2]), float(stripe.get("min_facing", -2.0))))
	if axis.size() > MAX_STRIPES or spans.size() > MAX_PATTERNS:
		push_warning("MeshAssets: the livery table has %d stripes in %d patterns, over the shader's %d and %d" % [axis.size(), spans.size(), MAX_STRIPES, MAX_PATTERNS])
	axis.resize(MAX_STRIPES)
	range_.resize(MAX_STRIPES)
	facing.resize(MAX_STRIPES)
	spans.resize(MAX_PATTERNS)
	material.set_shader_parameter(&"stripe_axis", axis)
	material.set_shader_parameter(&"stripe_range", range_)
	material.set_shader_parameter(&"stripe_facing", facing)
	material.set_shader_parameter(&"pattern_span", spans)
	var centre := PackedVector4Array()
	var right := PackedVector4Array()
	var up := PackedVector4Array()
	var face := PackedVector4Array()
	var fields: Dictionary = section.get("number_fields", {})
	for name: String in fields:
		var field: Dictionary = fields[name]
		var c: Array = field.get("centre", [0, 0, 0])
		var r: Array = field.get("right", [1, 0, 0])
		var u: Array = field.get("up", [0, 0, -1])
		var f: Array = field.get("facing", [0, 1, 0])
		centre.append(Vector4(float(c[0]), float(c[1]), float(c[2]), float(field.get("height_m", 0.5))))
		right.append(Vector4(float(r[0]), float(r[1]), float(r[2]), float(field.get("weight", 1.0))))
		up.append(Vector4(float(u[0]), float(u[1]), float(u[2]), float(_zone_bits(field.get("zones", [])))))
		face.append(Vector4(float(f[0]), float(f[1]), float(f[2]), 0.0))
	for array: PackedVector4Array in [centre, right, up, face]:
		array.resize(MAX_FIELDS)
	material.set_shader_parameter(&"field_centre", centre)
	material.set_shader_parameter(&"field_right", right)
	material.set_shader_parameter(&"field_up", up)
	material.set_shader_parameter(&"field_facing", face)
	_set_marker_tables(material, section)


# The marker sets' marks as the shader's uniform arrays; a set's index is its place in the section's `markers` (plus one: 0 is none).
static func _set_marker_tables(material: ShaderMaterial, section: Dictionary) -> void:
	var centre := PackedVector4Array()
	var right := PackedVector4Array()
	var up := PackedVector4Array()
	var face := PackedVector4Array()
	var shape := PackedVector4Array()
	var spans := PackedVector2Array([Vector2.ZERO])
	var markers: Dictionary = section.get("markers", {})
	for name: String in markers:
		var marks: Array = (markers[name] as Dictionary).get("marks", [])
		spans.append(Vector2(centre.size(), marks.size()))
		for mark: Dictionary in marks:
			var c: Array = mark.get("centre", [0, 0, 0])
			var r: Array = mark.get("right", [1, 0, 0])
			var u: Array = mark.get("up", [0, 0, -1])
			var f: Array = mark.get("facing", [0, 1, 0])
			var h: Array = mark.get("half", [0.1, 0.1])
			centre.append(Vector4(float(c[0]), float(c[1]), float(c[2]), float(_zone_bits(mark.get("zones", [])))))
			right.append(Vector4(float(r[0]), float(r[1]), float(r[2]), 0.0))
			up.append(Vector4(float(u[0]), float(u[1]), float(u[2]), 0.0))
			face.append(Vector4(float(f[0]), float(f[1]), float(f[2]), 0.0))
			shape.append(Vector4(float(mark.get("shape", 0)), float(h[0]), float(h[1]), 1.0 if bool(mark.get("mirror", true)) else 0.0))
	if centre.size() > MAX_MARKS or spans.size() > MAX_MARKERS:
		push_warning("MeshAssets: the marker table has %d marks in %d sets, over the shader's %d and %d" % [centre.size(), spans.size() - 1, MAX_MARKS, MAX_MARKERS - 1])
	for array: PackedVector4Array in [centre, right, up, face, shape]:
		array.resize(MAX_MARKS)
	spans.resize(MAX_MARKERS)
	material.set_shader_parameter(&"mark_centre", centre)
	material.set_shader_parameter(&"mark_right", right)
	material.set_shader_parameter(&"mark_up", up)
	material.set_shader_parameter(&"mark_facing", face)
	material.set_shader_parameter(&"mark_shape", shape)
	material.set_shader_parameter(&"marker_span", spans)


static func _zone_bits(zones: Array) -> int:
	var bits: int = 0
	for zone: Variant in zones:
		bits |= 1 << int(zone)
	return bits


## The glass of a textured hull that takes liveries (Q36): dark and see-through, its dark red cabin glow at
## `settings.cabin_glow_level` (the manifest's strength at the default) and fading out by `settings.cabin_glow_view_m`.
static func glass_material(dir: String, surface: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = HULL_GLASS_SHADER
	material.resource_name = String(surface.get("name", ""))
	_apply_surface_maps(material, dir, surface, GLASS_KEYS)
	_watch_detail(material, dir, surface, GLASS_KEYS)
	material.set_shader_parameter(&"glass_alpha", 1.0 - float(surface.get("transmittance", 0.0)))
	_glass.append(material)
	_glass_strength.append(float(surface.get("emissive_strength", 0.0)))
	_apply_cabin_glow(_glass.size() - 1)
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	return material


static func _apply_cabin_glow(index: int) -> void:
	var level: float = float(Settings.get_value(&"cabin_glow_level"))
	# At `settings.cabin_glow_level`'s default the glass glows at the strength the manifest gives.
	var default_level: float = float(SettingsSchema.ENTRIES[&"cabin_glow_level"]["default"])
	_glass[index].set_shader_parameter(&"glow_energy", _glass_strength[index] * level / maxf(default_level, 1e-6))
	_glass[index].set_shader_parameter(&"glow_view_m", float(Settings.get_value(&"cabin_glow_view_m")))


# Registers a hull paint material for `settings.hull_sheen` and gives it the current sheen, and tells it how long the ship is whose files
# are in `dir`: seen as a whole, a ship's plates are calmer (`hull_edge_on.gdshaderinc`).
static func _with_sheen(material: Material, sheen: bool, dir: String) -> Material:
	if not sheen:
		return material
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(&"hull_size_m", _hull_size_m(dir))
	_sheen.append(material)
	_apply_sheen(material)
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	return material


# The longest side of the asset whose files are in `dir`, m; 0 when its manifest does not say. The same for all its pieces.
static func _hull_size_m(dir: String) -> float:
	if not _sizes.has(dir):
		_sizes[dir] = ChaseCameraMath.outline(read_manifest(dir.get_file(), dir.get_base_dir())).get_longest_axis_size()
	return _sizes[dir]


static func _apply_sheen(material: Material) -> void:
	var amount: float = float(Settings.get_value(&"hull_sheen"))
	var coat: Dictionary = material.get_meta(&"coat", {})
	if material is StandardMaterial3D:
		var standard := material as StandardMaterial3D
		standard.clearcoat_enabled = amount > 0.0
		standard.clearcoat = amount * float(coat.get("share", 1.0))
		standard.clearcoat_roughness = float(coat.get("roughness", SHEEN_ROUGHNESS))
	elif material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(&"sheen", amount * float(coat.get("share", 1.0)))
		(material as ShaderMaterial).set_shader_parameter(&"sheen_roughness", float(coat.get("roughness", SHEEN_ROUGHNESS)))


static func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"cabin_glow_level" or key == &"cabin_glow_view_m":
		for i: int in _glass.size():
			_apply_cabin_glow(i)
	elif key == &"hull_sheen":
		for material: Material in _sheen:
			_apply_sheen(material)
	elif key == &"texture_detail":
		for entry: Dictionary in _detailed:
			var keys: Array[String] = []
			keys.assign(entry["keys"])
			_apply_surface_maps(entry["material"] as Material, String(entry["dir"]), entry["surface"] as Dictionary, keys)


## The texture at `path`; null when it is missing or not imported.
static func map_at(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## The first mesh of an imported glb scene; null when the file is missing or not imported.
static func imported_mesh(path: String) -> Mesh:
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var root: Node = scene.instantiate()
	var found: Mesh = _first_mesh(root)
	root.free()
	return found


static func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for child: Node in node.get_children():
		var mesh: Mesh = _first_mesh(child)
		if mesh != null:
			return mesh
	return null
