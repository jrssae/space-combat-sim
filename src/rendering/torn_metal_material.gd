class_name TornMetalMaterial
extends RefCounted
## The burnt bare metal inside a capital's break-up chunk and on its torn edges: the `torn` surface the generator closes a chunk with
## (`tools/procgen/core/chunk_walls.py`), drawn with `hull_torn.gdshader`. It has no maps, so every chunk of every hull shares the one
## material, but for a hull whose metal has a color of its own (`breakup.torn_tints` in `data/capitals/capitals.json`): that has one.

const SURFACE: String = "torn"
const SHADER: Shader = preload("res://assets/shaders/hull_torn.gdshader")
## A tint is the color of the burnt wall. The soot in it is this much as bright, and the bare metal of the torn lip.
const SOOT: float = 0.3
const LIP: float = 1.9
## How metallic tinted walls and lips are. Only metal colors its shine: with any less, soot this dark shows the sun's color, not the tint.
const TINTED_METAL: float = 1.0

static var _shared: ShaderMaterial = null
static var _tinted: Dictionary[String, ShaderMaterial] = {}


## Whether a mesh's surface of this name is torn metal.
static func wants(surface_name: String) -> bool:
	return surface_name.begins_with(SURFACE)


static func shared() -> ShaderMaterial:
	if _shared == null:
		_shared = _made()
	return _shared


## The torn metal of hull `asset_id`: its own if the table has a tint for it, else the shared gray.
static func of(asset_id: String) -> ShaderMaterial:
	if not _tinted.has(asset_id):
		var tint: Variant = (CapitalData.table("breakup").get("torn_tints", {}) as Dictionary).get(asset_id)
		_tinted[asset_id] = shared() if tint == null else tinted(Color(float(tint[0]), float(tint[1]), float(tint[2])))
	return _tinted[asset_id]


## Torn metal whose burnt wall is `tint`.
static func tinted(tint: Color) -> ShaderMaterial:
	var out: ShaderMaterial = _made()
	out.set_shader_parameter(&"burnt", tint)
	out.set_shader_parameter(&"soot", _times(tint, SOOT))
	out.set_shader_parameter(&"lip", _times(tint, LIP))
	out.set_shader_parameter(&"wall_metal", TINTED_METAL)
	out.set_shader_parameter(&"lip_metal", TINTED_METAL)
	return out


static func _made() -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = SHADER
	out.resource_name = SURFACE
	return out


static func _times(tint: Color, by: float) -> Color:
	return Color(tint.r * by, tint.g * by, tint.b * by).clamp()
