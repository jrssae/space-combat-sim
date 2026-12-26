class_name TornMetalMaterial
extends RefCounted
## The burnt bare metal inside a capital's break-up chunk and on its torn edges: the `torn` surface the generator closes a chunk with
## (`tools/procgen/core/chunk_walls.py`), drawn with `hull_torn.gdshader`. It has no maps, so every chunk of every hull shares the one
## material.

const SURFACE: String = "torn"
const SHADER: Shader = preload("res://assets/shaders/hull_torn.gdshader")

static var _shared: ShaderMaterial = null


## Whether a mesh's surface of this name is torn metal.
static func wants(surface_name: String) -> bool:
	return surface_name.begins_with(SURFACE)


static func shared() -> ShaderMaterial:
	if _shared == null:
		_shared = ShaderMaterial.new()
		_shared.shader = SHADER
		_shared.resource_name = SURFACE
	return _shared
