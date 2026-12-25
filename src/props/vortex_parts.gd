class_name VortexParts
extends RefCounted
## What every jump vortex shares: the funnel's and the flash's materials (one per look), the meshes, the colour reader and the
## arrival sound, each made once per process. Static only; `JumpVortex` holds the per-vortex state.

const DIRECTION_NAMES: Array[StringName] = [&"arrival", &"departure"]
const FUNNEL_SHADER: Shader = preload("res://src/props/jump_vortex.gdshader")
## Its second pass, over a gate's hull alone: solid walls there, so the arms never show through the vortex.
const OVER_GATE_SHADER: Shader = preload("res://src/props/jump_vortex_over_gate.gdshader")
## The passes of a funnel that was shot down: its far side, then its near one, each beside and over a gate's hull.
const TORN_SHADERS: Array[Shader] = [preload("res://src/props/jump_vortex_torn_far.gdshader"),
		preload("res://src/props/jump_vortex_torn_far_over_gate.gdshader"), preload("res://src/props/jump_vortex_torn_near.gdshader"),
		preload("res://src/props/jump_vortex_torn_near_over_gate.gdshader")]
const GLOW_SHADER: Shader = preload("res://src/props/jump_glow.gdshader")
const BURST_SHADER: Shader = preload("res://src/props/jump_burst.gdshader")
const SEGMENTS: int = 96
## How wide the funnel's well is (`well` in `jump_vortex.gdshaderinc`).
const WELL: float = 0.55
const RINGS: int = 40
## The coarse funnel a point a few pixels across draws (`VortexLod.coarse_mesh`).
const COARSE_SEGMENTS: int = 24
const COARSE_RINGS: int = 10
## The funnel's overall brightness by direction (data): the blue arrival as bright as the reference GIF.
static var BRIGHTNESS: Dictionary = {&"arrival": VortexLook.brightness("arrival", 0.8),
		&"departure": VortexLook.brightness("departure", 1.2)}
## An arrival's sound (the generated `jump_in`); silent without it.
const SOUND_PATH: String = "res://assets/generated/sfx_world/jump_in.wav"

static var _funnel_mesh: ArrayMesh = null
static var _coarse_mesh: ArrayMesh = null
static var _quad: QuadMesh = null
static var _material_cache: Dictionary = {}  # colours and direction -> the funnel's material
static var _torn_cache: Dictionary = {}  # the funnel's material -> the same one torn
static var _flash_cache: Dictionary = {}  # flash colour -> the flash's material
static var _burst: ShaderMaterial = null  # the opening starburst's, shared by every jump point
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


## The material of a funnel torn by a hit, in the colours of `whole`, one of `funnel_material`'s.
static func torn_material(whole: ShaderMaterial) -> ShaderMaterial:
	if not _torn_cache.has(whole):
		var next: ShaderMaterial = null
		for n: int in range(TORN_SHADERS.size() - 1, -1, -1):
			var material := ShaderMaterial.new()
			material.shader = TORN_SHADERS[n]
			for uniform: Dictionary in whole.shader.get_shader_uniform_list():
				var value: Variant = whole.get_shader_parameter(uniform["name"])
				if value != null:
					material.set_shader_parameter(uniform["name"], value)
			material.next_pass = next
			next = material
		_torn_cache[whole] = next
	return _torn_cache[whole]


# One pass of the funnel's material, its look set from the colours and the look data.
static func _funnel_pass(shader: Shader, pair: Array, way: StringName, p_direction: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter(&"colour", pair[0])
	material.set_shader_parameter(&"highlight", pair[1])
	material.set_shader_parameter(&"flow", VortexSwirl.radial(p_direction))
	material.set_shader_parameter(&"turn", VortexSwirl.turn_in_mesh(p_direction))
	material.set_shader_parameter(&"brightness", BRIGHTNESS[way])
	# The opening starburst's rays, which become its walls.
	_set_burst(material, ["ray_tint"], ["ray_count", "thin_count", "ray_width", "thin_level", "ray_gain", "wall_gain"])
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


## The opening starburst's material (Q149), one for every jump point: soft blue-violet wedges in a faint haze round a white
## centre with a pink fringe, from the `burst` section of the look data.
static func burst_material() -> ShaderMaterial:
	if _burst != null:
		return _burst
	_burst = ShaderMaterial.new()
	_burst.shader = BURST_SHADER
	_set_burst(_burst, ["ray_tint", "haze_tint", "core_tint"],
			["ray_count", "thin_count", "ray_width", "thin_level", "ray_gain", "haze", "core_size", "core_white", "core_gain"])
	_burst.render_priority = 2  # over the funnel
	return _burst


# Sets `material`'s colours and numbers named in `colours` and `numbers` from the look data's `burst` section.
static func _set_burst(material: ShaderMaterial, colours: Array, numbers: Array) -> void:
	for key: String in colours:
		var c: Color = VortexLook.colour(VortexLook.section("burst").get(key), Color.WHITE)
		material.set_shader_parameter(StringName(key), Vector3(c.r, c.g, c.b))
	for key: String in numbers:
		var value: Variant = VortexLook.section("burst").get(key)
		if value is float or value is int:
			material.set_shader_parameter(StringName(key), float(value))


## The funnel's depth behind the mouth (0 at the rim, 1 at the centre) at radius `r`, a share of the mouth's, as its shader
## shapes it: where an unfolding funnel's rim is.
static func profile_z(r: float) -> float:
	var e: float = exp(-1.0 / (WELL * WELL))
	return (exp(-r * r / (WELL * WELL)) - e) / (1.0 - e)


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
