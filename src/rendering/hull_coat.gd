class_name HullCoat
extends RefCounted
## The clear coat of the hulls' paint (`settings.hull_sheen`), so painted metal catches the light: one share for every hull, live, times
## what the material's own `coat` says (its `share` and `roughness`).

## How sharp the sheen's highlight and reflection are.
const SHEEN_ROUGHNESS: float = 0.35

static var _worn: Array[Material] = []
## Each asset's longest side, m, by the directory of its files.
static var _sizes: Dictionary[String, float] = {}


## Registers a hull paint material and gives it the current sheen, and tells it how long the ship is whose files are in `dir`: seen as a
## whole, a ship's plates are calmer (`hull_edge_on.gdshaderinc`). Not `sheen`: the material as it is.
static func wear(material: Material, sheen: bool, dir: String) -> Material:
	if not sheen:
		return material
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(&"hull_size_m", _hull_size_m(dir))
	_worn.append(material)
	_apply(material)
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	return material


# The longest side of the asset whose files are in `dir`, m; 0 when its manifest does not say. The same for all its pieces.
static func _hull_size_m(dir: String) -> float:
	if not _sizes.has(dir):
		_sizes[dir] = ChaseCameraMath.outline(MeshAssets.read_manifest(dir.get_file(), dir.get_base_dir())).get_longest_axis_size()
	return _sizes[dir]


static func _apply(material: Material) -> void:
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
	if key == &"hull_sheen":
		for material: Material in _worn:
			_apply(material)
