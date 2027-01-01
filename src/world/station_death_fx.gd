class_name StationDeathFx
extends Node3D
## The fire, light, scraps, and dust of the station's death (`StationDeathPlan`): a handful of multimeshes whose instances hold a whole life
## each (place, velocity, birth, size) and shaders that draw them from one number, the time since the death. So nothing is worked out while
## it plays, whatever it shows. `prepare` lists the work of laying them out and `step` does it, a little every frame. A child of the
## station's look.

const FIRE: Shader = preload("res://assets/shaders/death_fire.gdshader")
const GLOW: Shader = preload("res://assets/shaders/death_glow.gdshader")
const SCRAP: Shader = preload("res://assets/shaders/death_scrap.gdshader")
const SHELL: Shader = preload("res://assets/shaders/death_shell.gdshader")
const RING: Shader = preload("res://assets/shaders/death_ring.gdshader")
const NOW: StringName = &"now"
const STRIDE: int = 20
## The scraps are laid out in short steps, and drawn in a few batches, so that no step of the making is long.
const SCRAP_STEPS: int = 14
const SCRAPS_A_STEP: int = 90
const SCRAP_BATCHES: int = 6
## The light the camera's shot brings along: plain white, so the hull keeps its own color and still shows from the side the sun does not reach.
const SHOT_LIGHT := Color.WHITE
const SHOT_LIGHT_OFFSET := Vector3(900.0, 1300.0, 0.0)
const SHOT_LIGHT_ENERGY: float = 1.4
const BAY_RED := Color(1.0, 0.08, 0.05)
const NEVER: float = -1000.0
## Everything it throws stays inside this box, m.
const REACH_M: float = 60000.0
const SHELL_MPS: float = 640.0
const SHELL_LIGHT: float = 0.055

## The step of the work it last did (a readout).
var doing: StringName = &""
var age_s: float = NEVER
## Whether the camera's shot is on, and where it looks from (World-local): it brings a light of its own.
var shot_lit: bool = false
var shot_eye := Vector3.ZERO

var _plan: StationDeathPlan = null
var _breakup: StationBreakup = null
var _rng := RandomNumberGenerator.new()
var _to_do: Array[Callable] = []
var _rows: Dictionary[StringName, PackedFloat32Array] = {&"fire": PackedFloat32Array(), &"glow": PackedFloat32Array()}
var _materials: Array[ShaderMaterial] = []
var _nodes: Array[GeometryInstance3D] = []
var _noise: NoiseTexture3D = null
var _shell: MeshInstance3D = null
var _shell_material: ShaderMaterial = null
var _ring: MeshInstance3D = null
var _ring_material: ShaderMaterial = null
var _scrap_material: ShaderMaterial = null
var _scrap_mesh: ArrayMesh = null
var _scraps_laid: int = 0
var _lamps: Array[LightEmitter] = []


## Lists the work for `plan` round the sections of `breakup`, which must be ready.
func prepare(plan: StationDeathPlan, breakup: StationBreakup) -> void:
	name = "Fire"
	_plan = plan
	_breakup = breakup
	_rng.seed = hash(["station_death", String(plan.id)])
	_to_do.append(_make_noise)
	for f: Array in plan.flashes:
		_to_do.append(_lay_flash.bind(f))
	_to_do.append(_lay_bay)
	for k: int in 16:
		_to_do.append(_lay_bay_scraps)
	for s: StationBreakup.Section in breakup.sections:
		_to_do.append(_lay_section_fire.bind(s))
		for k: int in SCRAP_STEPS:
			_to_do.append(_lay_section_scraps.bind(s, k))
	_to_do.append(_lay_last_fire)
	for k: int in 36:
		_to_do.append(_lay_last_scraps.bind(90))
	_to_do.append(_make_batch.bind(&"glow", GLOW))
	_to_do.append(_make_batch.bind(&"fire", FIRE))
	_to_do.append(_make_sheet)
	for k: int in SCRAP_BATCHES:
		_to_do.append(_make_batch.bind(StringName("scrap_%d" % k), SCRAP))
	_to_do.append(_make_shell)
	if not plan.ring.is_empty():
		_to_do.append(_make_ring)


func step() -> bool:
	if not _to_do.is_empty():
		var work: Callable = _to_do.pop_front()
		doing = work.get_method()
		work.call()
	return not _to_do.is_empty()


## How many steps of the work are left.
func left() -> int:
	return _to_do.size()


func is_ready() -> bool:
	return _to_do.is_empty()


## Shows its nodes (nothing of them is seen before the death) or takes them out of the picture.
func show_all(on: bool) -> void:
	for node: GeometryInstance3D in _nodes:
		node.visible = on


## Draws it `p_age_s` after the death; `to_sun` and `sun_light` are the star's, for the scraps that have gone cold.
func advance(p_age_s: float, to_sun: Vector3 = Vector3.UP, sun_light: Color = Color.WHITE) -> void:
	age_s = p_age_s
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter(NOW, age_s)
	_scrap_material.set_shader_parameter(&"to_sun", to_sun)
	_scrap_material.set_shader_parameter(&"sun_light", Vector3(sun_light.r, sun_light.g, sun_light.b))
	var since: float = age_s - _plan.last_s
	_shell.visible = since > 0.0
	if since > 0.0:
		_shell.transform = Transform3D(Basis.from_scale(Vector3.ONE * (900.0 + SHELL_MPS * since)), Vector3(0.0, 0.0, -2500.0))
		_shell_material.set_shader_parameter(&"strength", SHELL_LIGHT * smoothstep(1.2, 4.2, since) * (1.0 - smoothstep(5.5, _plan.over_s - _plan.last_s, since)))
	if _ring != null:
		var share: float = (age_s - float(_plan.ring[0])) / float(_plan.ring[3])
		_ring.visible = share > 0.0 and share < 1.0
		if _ring.visible:
			var reach: float = float(_plan.ring[2]) * (0.06 + 0.94 * (1.0 - pow(1.0 - share, 2.2)))
			_ring.transform = Transform3D(Basis.from_scale(Vector3.ONE * reach), Vector3(0.0, 0.0, float(_plan.ring[1])))
			_ring_material.set_shader_parameter(&"strength", pow(1.0 - share, 1.3))
	_light()


## Its lights leave the rig.
func _exit_tree() -> void:
	var rig: LightRig = LightRig.of(self)
	for lamp: LightEmitter in _lamps:
		if rig != null:
			rig.remove_emitter(lamp)
	_lamps.clear()


# --- laying it out -----------------------------------------------------------------------------------------------


# One scrap, in the batch whose turn it is; `heat`: how hot it starts.
func _add_scrap(at: Vector3, velocity: Vector3, birth_s: float, size_m: float, life_s: float, heat: float) -> void:
	var batch := StringName("scrap_%d" % (_scraps_laid % SCRAP_BATCHES))
	_scraps_laid += 1
	if not _rows.has(batch):
		_rows[batch] = PackedFloat32Array()
	_add(batch, at, velocity, birth_s, size_m, life_s, _rng.randf(), heat)


# One instance of `kind`: `size_m`, `life_s`, and two numbers its shader reads (`c`, `d`).
func _add(kind: StringName, at: Vector3, velocity: Vector3, birth_s: float, size_m: float, life_s: float, c: float, d: float) -> void:
	_rows[kind].append_array(PackedFloat32Array([1.0, 0.0, 0.0, at.x, 0.0, 1.0, 0.0, at.y, 0.0, 0.0, 1.0, at.z,
			size_m * 0.001, life_s, c, d, velocity.x, velocity.y, velocity.z, birth_s]))


func _way() -> Vector3:
	return Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()


# A place on section `s`'s outside, in the station's frame, and the way out of the hull there: `[at, out]`.
func _place_on(s: StationBreakup.Section, deep: float = 1.0) -> Array:
	var box: AABB = s.node.mesh.get_aabb()
	var origin: Vector3 = s.origin + (_breakup.station.drum_origin if s.on_drum else Vector3.ZERO)
	if absf(box.size.x / box.size.y - 1.0) < 0.05 and absf(box.get_center().y) < 0.05 * box.size.y:
		var angle: float = _rng.randf() * TAU
		var out := Vector3(cos(angle), sin(angle), 0.0)
		return [origin + out * box.size.x * 0.5 * deep + Vector3(0.0, 0.0, box.get_center().z + (_rng.randf() - 0.5) * box.size.z), out]
	var seed_at: Vector3 = s.seeds[_rng.randi() % s.seeds.size()] + (_breakup.station.drum_origin if s.on_drum else Vector3.ZERO)
	var at: Vector3 = seed_at + _way() * minf(box.size.x, box.size.y) * 0.25
	return [at, (at - origin - box.get_center() * 0.8 + _way() * 60.0).normalized()]


# One of the first small blasts.
func _lay_flash(f: Array) -> void:
	var at := Vector3(float(f[1]), float(f[2]), float(f[3]))
	var size: float = float(f[4])
	for k: int in 4:
		_add(&"fire", at + _way() * size * 0.5, _way() * size * 0.5, float(f[0]) + 0.05 * k, size * _rng.randf_range(0.6, 1.1), _rng.randf_range(0.7, 1.4),
				_rng.randf(), 0.9)
	_add(&"glow", at, Vector3.ZERO, float(f[0]), size * 4.5, 0.8, 0.9, 0.5)
	for k: int in 230:
		var big: bool = k % 5 == 0
		_add_scrap(at, (_way() + Vector3(0.0, 0.0, -0.7)) * size * _rng.randf_range(0.5, 1.8 if big else 4.5), float(f[0]),
				_rng.randf_range(9.0, 34.0) if big else _rng.randf_range(0.8, 4.0), _rng.randf_range(2.6, 5.0) if big else _rng.randf_range(0.8, 3.0),
				_rng.randf_range(0.8, 1.3))


# The fireball out of the docking bay.
func _lay_bay() -> void:
	var first: float = _plan.front_s(StationDeathPlan.FACE_Z)
	var bay := Vector3(0.0, 0.0, StationDeathPlan.BAY_Z)
	for k: int in 26:
		var way: Vector3 = (_way() * 0.8 + Vector3.FORWARD).normalized()
		_add(&"fire", bay + _way() * 60.0, way * _rng.randf_range(15.0, 120.0), first + _rng.randf_range(0.0, 1.2), _rng.randf_range(70.0, 190.0),
				_rng.randf_range(1.6, 2.8), _rng.randf(), 1.0)
	_add(&"glow", bay, Vector3(0.0, 0.0, -60.0), first, 900.0, 3.0, 0.6, 0.7)


func _lay_section_fire(s: StationBreakup.Section) -> void:
	var box: AABB = s.node.mesh.get_aabb()
	var girth: float = clampf(minf(box.size.x, box.size.y), 300.0, 2400.0)
	for k: int in 24:
		var place: Array = _place_on(s, _rng.randf_range(0.75, 1.0))
		var early: float = pow(_rng.randf(), 1.6)
		_add(&"fire", place[0], (place[1] as Vector3) * _rng.randf_range(30.0, 150.0), s.opens_s + early * 2.6, girth * lerpf(0.06, 0.34, pow(_rng.randf(), 1.5)),
				_rng.randf_range(2.0, 4.0), _rng.randf(), _rng.randf_range(0.3, 1.0))
	var middle: Vector3 = _place_on(s, 0.0)[0]
	for k: int in 3:
		_add(&"fire", middle + _way() * girth * 0.12, _way() * 40.0, s.opens_s + 0.35 + 0.5 * k, girth * _rng.randf_range(0.4, 0.56), _rng.randf_range(3.0, 4.4),
				_rng.randf(), 1.0)
	_add(&"glow", middle, Vector3.ZERO, s.opens_s, girth * 1.7, 4.5, 0.3, 0.5)


# What the fire in the bay throws out of the front.
func _lay_bay_scraps() -> void:
	var first: float = _plan.front_s(StationDeathPlan.FACE_Z)
	for k: int in 90:
		var big: bool = k % 8 == 0
		var way: Vector3 = (_way() * 1.1 + Vector3.FORWARD * _rng.randf()).normalized()
		_add_scrap(Vector3(0.0, 0.0, StationDeathPlan.BAY_Z) + _way() * 120.0, way * _rng.randf_range(50.0, 260.0 if big else 620.0),
				first + _rng.randf_range(-0.3, 1.6), _rng.randf_range(12.0, 30.0) if big else _rng.randf_range(2.0, 8.0), _rng.randf_range(3.5, 9.0),
				_rng.randf_range(0.7, 1.3))


# One step of what flies off section `s`: crumpled plates, and for every one of them a swarm of sparks that keeps close to the hull.
func _lay_section_scraps(s: StationBreakup.Section, step_at: int) -> void:
	for k: int in SCRAPS_A_STEP:
		var place: Array = _place_on(s)
		var way: Vector3 = ((place[1] as Vector3) + 0.7 * _way()).normalized()
		var big: bool = (k + step_at) % 12 == 0
		var speed: float = _rng.randf_range(25.0, 150.0) if big else 25.0 + 360.0 * pow(_rng.randf(), 2.0)
		_add_scrap(place[0], way * speed, s.opens_s + _rng.randf_range(-1.6, 2.2), _rng.randf_range(20.0, 52.0) if big else _rng.randf_range(4.0, 17.0),
				_rng.randf_range(4.0, 9.0), _rng.randf_range(0.55, 1.3))


# The last blast: the whole length of the hull in one fireball that dies down toward its middle.
func _lay_last_fire() -> void:
	for k: int in 64:
		var z: float = clampf(_rng.randfn(-2000.0, 4200.0), -9200.0, 9000.0)
		var out: Vector3 = _way()
		var middling: float = 1.0 - absf(z + 3000.0) / 12000.0
		_add(&"fire", Vector3(0.0, 0.0, z) + out * (300.0 + 900.0 * middling), out * _rng.randf_range(40.0, 260.0), _plan.last_s + _rng.randf_range(-0.7, 0.5),
				_rng.randf_range(1000.0, 1750.0) * (0.7 + 0.5 * middling), _rng.randf_range(2.8, 4.6) + 2.0 * middling, _rng.randf(), 1.0)
	for k: int in 26:
		_add(&"fire", Vector3(0.0, 0.0, _rng.randf_range(-7000.0, 1500.0)) + _way() * 500.0, _way() * _rng.randf_range(20.0, 120.0),
				_plan.last_s + _rng.randf_range(0.2, 2.2), _rng.randf_range(900.0, 1700.0), _rng.randf_range(5.0, 7.5), _rng.randf(), 0.8)
	_add(&"glow", Vector3(0.0, 0.0, -2800.0), Vector3.ZERO, _plan.last_s - 1.4, 9000.0, 9.5, 1.5, 0.7)
	_add(&"glow", Vector3(0.0, 0.0, -2800.0), Vector3.ZERO, _plan.last_s - 3.5, 14000.0, 12.0, 0.22, 0.2)


func _lay_last_scraps(count: int) -> void:
	for k: int in count:
		var way: Vector3 = _way()
		var big: bool = k % 15 == 0
		var speed: float = _rng.randf_range(90.0, 380.0) if big else SHELL_MPS * (0.25 + 0.8 * sqrt(_rng.randf()))
		_add_scrap(Vector3(way.x * 1500.0, way.y * 1500.0, -2800.0 + way.z * 5200.0), way * speed, _plan.last_s + _rng.randf_range(-0.2, 0.6),
				_rng.randf_range(60.0, 190.0) if big else _rng.randf_range(6.0, 24.0), _rng.randf_range(6.5, 10.0), _rng.randf_range(0.6, 1.3))


# --- its nodes ---------------------------------------------------------------------------------------------------


func _make_noise() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 2
	noise.frequency = 0.075
	noise.seed = 11
	_noise = NoiseTexture3D.new()
	_noise.width = 48
	_noise.height = 48
	_noise.depth = 48
	_noise.seamless = true
	_noise.noise = noise  # the engine makes it on a thread of its own


func _material(shader: Shader) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = shader
	made.set_shader_parameter(&"noise_map", _noise)
	made.set_shader_parameter(NOW, NEVER)
	_materials.append(made)
	return made


func _place(node: GeometryInstance3D, node_name: String, material: ShaderMaterial, order: int) -> void:
	node.name = node_name
	node.material_override = material
	material.render_priority = order
	node.custom_aabb = AABB(Vector3.ONE * -REACH_M, Vector3.ONE * 2.0 * REACH_M)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.visible = false
	add_child(node)
	_nodes.append(node)


func _make_batch(kind: StringName, shader: Shader) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.use_custom_data = true
	many.mesh = _scrap_mesh if shader == SCRAP else quad
	many.instance_count = _rows[kind].size() / STRIDE
	many.buffer = _rows[kind]
	_rows[kind] = PackedFloat32Array()
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	if shader == SCRAP and _scrap_material == null:
		_scrap_material = _material(shader)
	var material: ShaderMaterial = _scrap_material if shader == SCRAP else _material(shader)
	_place(node, String(kind).capitalize(), material, 1 if shader == SCRAP else 2 if shader == FIRE else 0)


# A small sheet of plating, crumpled: bent along its length and twisted.
func _make_sheet() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(0)
	for k: int in 4:
		for side: int in 2:
			for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var at := Vector2((k + corner.x) / 4.0, (side + corner.y) / 2.0)
				var bend: float = (at.x - 0.5) * 2.6 + 0.5 * sin(at.y * 5.0)
				var twist: float = (at.x - 0.5) * 1.5
				tool.set_uv(at)
				tool.add_vertex(Vector3(sin(bend) * 0.7, cos(bend) * 0.6 - 0.45 + 0.2 * sin(at.x * 9.0 + at.y * 4.0), 0.0) \
						+ Vector3(0.0, sin(twist), cos(twist)) * (at.y - 0.5))
	tool.generate_normals()
	_scrap_mesh = tool.commit()


func _make_shell() -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 64
	ball.rings = 32
	_shell = MeshInstance3D.new()
	_shell.mesh = ball
	_shell_material = _material(SHELL)
	_place(_shell, "Shell", _shell_material, 0)
	_nodes.erase(_shell)


func _make_ring() -> void:
	var flat := QuadMesh.new()
	flat.size = Vector2.ONE * 2.0
	_ring = MeshInstance3D.new()
	_ring.mesh = flat
	_ring_material = _material(RING)
	_place(_ring, "Ring", _ring_material, 2)
	_nodes.erase(_ring)


# The fire's light on the hull: two lamps that walk with the fire, one in the bay, and the camera shot's own.
func _light() -> void:
	var rig: LightRig = LightRig.of(self)
	if rig == null:
		return
	while _lamps.size() < 4:
		var lamp := LightEmitter.new("station_death", LightEmitter.PRIORITY_EXPLOSION * 1000.0, Color(1.0, 0.62, 0.46), 0.0, 5200.0, 0.0)
		_lamps.append(lamp)
		rig.add_emitter(lamp)
	var pose: Transform3D = global_transform
	var z: float = _plan.front_z(age_s)
	var on: float = smoothstep(_plan.starts_s(), _plan.starts_s() + 0.4, age_s) * (1.0 - smoothstep(_plan.last_s, _plan.last_s + 4.0, age_s))
	var flicker: float = 0.8 + 0.2 * sin(age_s * 23.0) * sin(age_s * 13.7)
	_lamps[0].position = pose * Vector3(1500.0, 900.0, z - 500.0)
	_lamps[1].position = pose * Vector3(-1500.0, -700.0, z - 900.0)
	_lamps[0].energy = 1.5 * on * flicker
	_lamps[1].energy = 1.2 * on * flicker
	var flash: float = 0.0
	for f: Array in _plan.flashes:
		var since: float = age_s - float(f[0])
		flash = maxf(flash, smoothstep(0.0, 0.04, since) * exp(-5.0 * since) if since > 0.0 else 0.0)
	# In the bay: the red of its alarm before the fire, the blasts, then the fire itself.
	_lamps[2].position = pose * Vector3(0.0, 0.0, StationDeathPlan.FACE_Z - 260.0)
	_lamps[2].color = BAY_RED.lerp(Color(1.0, 0.62, 0.46), on)
	_lamps[2].omni_range = lerpf(520.0, 1700.0, on)
	_lamps[2].energy = maxf(0.5 + 1.2 * flash, 2.2 * on * (1.0 - smoothstep(5.0, 8.0, age_s)))
	_lamps[3].position = shot_eye + pose.basis * SHOT_LIGHT_OFFSET
	_lamps[3].color = SHOT_LIGHT
	_lamps[3].omni_range = 22000.0
	_lamps[3].energy = SHOT_LIGHT_ENERGY if shot_lit else 0.0
