class_name HullMaps
extends RefCounted
## The maps of the hull materials that draw with a shader of their own (the sheen's, the edge band's, the station's, and so on): each
## map in the texture set in use, bound to the uniform `<key>_map`, and swapped when `settings.texture_detail` changes. `owner` is the
## material's class, named in the warnings.

## The materials to swap, by class, each with where its maps are. A `WeakRef`: a material goes with the hull that wears it.
static var _kept: Dictionary[StringName, Array] = {}


## Has `apply(material, dir, surface)` bind the material's maps, now and whenever the texture set changes.
static func keep(owner: StringName, material: ShaderMaterial, dir: String, surface: Dictionary, apply: Callable) -> void:
	apply.call(material, dir, surface)
	_add(owner, material, {"dir": dir, "surface": surface, "apply": apply})


## Has `copy`, made from the kept `material`, follow the texture set as that does. False when `material` is not one of `owner`'s.
static func keep_copy(owner: StringName, copy: ShaderMaterial, material: ShaderMaterial) -> bool:
	for entry: Dictionary in _kept.get(owner, []):
		if (entry["material"] as WeakRef).get_ref() == material:
			_add(owner, copy, entry)
			return true
	return false


## How many of `owner`'s materials follow the texture set now (a readout for the tests).
static func kept_count(owner: StringName) -> int:
	_drop_lost(owner)
	return (_kept.get(owner, []) as Array).size()


## Binds the maps `keys` of `surface`, each from the file of the texture set in use.
static func apply(owner: StringName, material: ShaderMaterial, dir: String, surface: Dictionary, keys: Array[String]) -> void:
	for key: String in keys:
		bind(owner, material, dir, key, MeshAssets.map_file(surface, key))


## Binds one map: `file` in `dir`, or none for "".
static func bind(owner: StringName, material: ShaderMaterial, dir: String, key: String, file: String) -> void:
	var texture: Texture2D = MeshAssets.map_at(dir.path_join(file)) if not file.is_empty() else null
	if texture == null and not file.is_empty():
		push_warning("%s: %s is missing or not imported" % [owner, dir.path_join(file)])
	material.set_shader_parameter(StringName(key + "_map"), texture)


## Lays the hull's shared detail tile (the surface's `world_detail`) over the atlas. False for a surface without one.
static func apply_tile(owner: StringName, material: ShaderMaterial, dir: String, surface: Dictionary) -> bool:
	var detail: Dictionary = surface.get("world_detail", {})
	var tile_m: float = float(detail.get("tile_m", 0.0))
	if tile_m <= 0.0:
		return false
	var albedo: Texture2D = MeshAssets.map_at(dir.path_join(String(detail.get("albedo", ""))))
	var normal: Texture2D = MeshAssets.map_at(dir.path_join(String(detail.get("normal", ""))))
	if albedo == null or normal == null:
		push_warning("%s: the detail tile of %s is missing or not imported" % [owner, dir])
		return false
	material.set_shader_parameter(&"detail_albedo_map", albedo)
	material.set_shader_parameter(&"detail_normal_map", normal)
	material.set_shader_parameter(&"detail_tile_m", tile_m)
	return true


static func _add(owner: StringName, material: ShaderMaterial, entry: Dictionary) -> void:
	_drop_lost(owner)
	_kept.get_or_add(owner, []).append(entry.merged({"material": weakref(material)}, true))
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)


# Forgets the materials nothing draws with any more.
static func _drop_lost(owner: StringName) -> void:
	_kept[owner] = (_kept.get(owner, []) as Array).filter(func(entry: Dictionary) -> bool:
		return (entry["material"] as WeakRef).get_ref() != null)


static func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key != &"texture_detail":
		return
	for owner: StringName in _kept.keys():
		_drop_lost(owner)
		for entry: Dictionary in _kept[owner]:
			(entry["apply"] as Callable).call((entry["material"] as WeakRef).get_ref(), entry["dir"], entry["surface"])
