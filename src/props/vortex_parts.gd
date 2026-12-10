class_name VortexParts
extends RefCounted
## What every jump vortex shares: the funnel's and the flash's materials (one per look), the meshes, the colour reader and the
## arrival sound, each made once per process. Static only; `JumpVortex` holds the per-vortex state.

const DIRECTION_NAMES: Array[StringName] = [&"arrival", &"departure"]
const FUNNEL_SHADER: Shader = preload("res://src/props/jump_vortex.gdshader")
## Its second pass, over a gate's hull alone: solid walls there, so the arms never show through the vortex.
const OVER_GATE_SHADER: Shader = preload("res://src/props/jump_vortex_over_gate.gdshader")
const GLOW_SHADER: Shader = preload("res://src/props/jump_glow.gdshader")
const SEGMENTS: int = 96
const RINGS: int = 40
## The coarse funnel a point a few pixels across draws (`VortexLod.coarse_mesh`).
const COARSE_SEGMENTS: int = 24
const COARSE_RINGS: int = 10
## The funnel's overall brightness by direction (data): the blue arrival as bright as the maintainer's GIF.
static var BRIGHTNESS: Dictionary = {&"arrival": VortexLook.brightness("arrival", 0.8),
		&"departure": VortexLook.brightness("departure", 1.2)}
## An arrival's sound (the generated `jump_in`); silent without it.
const SOUND_PATH: String = "res://assets/generated/sfx_world/jump_in.wav"

static var _funnel_mesh: ArrayMesh = null
static var _coarse_mesh: ArrayMesh = null
static var _quad: QuadMesh = null
static var _material_cache: Dictionary = {}  # colours and direction -> the funnel's material
static var _flash_cache: Dictionary = {}  # flash colour -> the flash's material
static var _stream: AudioStreamWAV = null
static var _stream_checked: bool = false


## The funnel's shared material for `colours` (as `DEFAULT_COLOURS`) going `p_direction`: made once, then every vortex of those
## colours draws with it.
static func funnel_material(colours: Dictionary, p_direction: int) -> ShaderMaterial:
	var way: StringName = DIRECTION_NAMES[p_direction]
	var pair: Array = colours[way]
	var key: String = "%s %s %s" % [way, pair[0], pair[1]]
	var cached: ShaderMaterial = _material_cache.get(key)
	if cached != null:
		return cached
	var material := _funnel_pass(FUNNEL_SHADER, pair, way, p_direction)
	material.next_pass = _funnel_pass(OVER_GATE_SHADER, pair, way, p_direction)
	_material_cache[key] = material
	return material


# One pass of the funnel's material, its look set from the colours and the look data.
static func _funnel_pass(shader: Shader, pair: Array, way: StringName, p_direction: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter(&"colour", pair[0])
	material.set_shader_parameter(&"highlight", pair[1])
	material.set_shader_parameter(&"flow", VortexSwirl.radial(p_direction))
	material.set_shader_parameter(&"turn", VortexSwirl.turn_in_mesh(p_direction))
	material.set_shader_parameter(&"brightness", BRIGHTNESS[way])
	var look: Dictionary = VortexLook.section("look")
	for name: String in look:
		if look[name] is float:
			material.set_shader_parameter(StringName(name), float(look[name]))
	return material


## The centre flash's shared material for `colour`.
static func flash_material(colour: Color, rays: float = 0.0, spread: float = 1.0, bloom: float = 0.0,
		bloom_from: float = 0.55, halo: float = 0.25, ring: float = 0.0) -> ShaderMaterial:
	var key: String = "%s %s %s %s %s %s %s" % [colour, rays, spread, bloom, bloom_from, halo, ring]
	var cached: ShaderMaterial = _flash_cache.get(key)
	if cached != null:
		return cached
	var material := ShaderMaterial.new()
	material.shader = GLOW_SHADER
	material.set_shader_parameter(&"tint", Vector3(colour.r, colour.g, colour.b) * 3.0)
	material.set_shader_parameter(&"rays", rays)
	material.set_shader_parameter(&"halo", halo)
	material.set_shader_parameter(&"ring", ring)
	material.set_shader_parameter(&"spread", spread)
	material.set_shader_parameter(&"bloom", bloom)
	material.set_shader_parameter(&"bloom_from", bloom_from)
	material.set_shader_parameter(&"lift", 0.0)
	_flash_cache[key] = material
	return material


## Places the vortex at `xform` (its parent's frame: the origin the mouth's centre, -Z the way ships come out), sizes it by


## A unit funnel grid shared by every vortex: UV.x round it, UV.y from the rim (0) to the centre (1), closed at the centre. The
## shader shapes it (and unfolds it); the vertices here only give it the right bounds. Its triangles run from the base out to the
## rim, so the translucent walls are drawn over the base and hide its dark circle from an oblique view.
static func funnel_mesh() -> ArrayMesh:
	if _funnel_mesh == null:
		_funnel_mesh = _grid(SEGMENTS, RINGS)
	return _funnel_mesh


## The same funnel with fewer vertices, for a point a few pixels across.
static func coarse_funnel_mesh() -> ArrayMesh:
	if _coarse_mesh == null:
		_coarse_mesh = _grid(COARSE_SEGMENTS, COARSE_RINGS)
	return _coarse_mesh


static func flash_mesh() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(2.0, 2.0)
	return _quad


# The funnel's unit grid with `segments` round it and `rings` from the rim to the centre.
static func _grid(segments: int, rings: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for ring: int in rings + 1:
		var v: float = float(ring) / float(rings)
		var r: float = 1.0 - v
		for seg: int in segments + 1:
			var u: float = float(seg) / float(segments)
			vertices.append(Vector3(cos(u * TAU) * r, sin(u * TAU) * r, v))
			uvs.append(Vector2(u, v))
	var row: int = segments + 1
	for ring: int in range(rings - 1, -1, -1):
		for seg: int in segments:
			var a: int = ring * row + seg
			indices.append_array([a, a + row, a + 1, a + 1, a + row, a + row + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func colour(raw: Variant, fallback: Color) -> Color:
	if raw is Array and (raw as Array).size() >= 3:
		var a: Array = raw
		return Color(float(a[0]), float(a[1]), float(a[2]))
	return fallback


# The generated sound, loaded once for every vortex; without it (assets not built) arrivals are silent.
static func jump_sound() -> AudioStreamWAV:
	if not _stream_checked:
		_stream_checked = true
		if ResourceLoader.exists(SOUND_PATH):
			_stream = load(SOUND_PATH) as AudioStreamWAV
		else:
			push_warning("JumpVortex: %s is missing or not imported (run scripts/gen_assets.sh, then import); arrivals are silent" % SOUND_PATH)
	return _stream
