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
const RIBS: Shader = preload("res://assets/shaders/death_ribs.gdshader")
const NOW: StringName = &"now"
const STRIDE: int = 20
const NEVER: float = -1000.0
## Everything it throws stays inside this box, m.
const REACH_M: float = 60000.0
const SHELL_MPS: float = 640.0
const RIB_STEP_M: float = 210.0

var age_s: float = NEVER

var _plan: StationDeathPlan = null
var _breakup: StationBreakup = null
var _rng := RandomNumberGenerator.new()
var _to_do: Array[Callable] = []
var _rows: Dictionary[StringName, PackedFloat32Array] = {&"fire": PackedFloat32Array(), &"glow": PackedFloat32Array(), &"scrap": PackedFloat32Array()}
var _materials: Array[ShaderMaterial] = []
var _nodes: Array[GeometryInstance3D] = []
var _noise: ImageTexture3D = null
var _shell: MeshInstance3D = null
var _shell_material: ShaderMaterial = null
var _scrap_material: ShaderMaterial = null
var _lamps: Array[LightEmitter] = []


## Lists the work for `plan` round the sections of `breakup`, which must be ready.
func prepare(plan: StationDeathPlan, breakup: StationBreakup) -> void:
	name = "Fire"
	_plan = plan
	_breakup = breakup
	_rng.seed = hash(["station_death", String(plan.id)])
	_to_do.append(_make_noise)
	_to_do.append(_lay_bay)
	for s: StationBreakup.Section in breakup.sections:
		_to_do.append(_lay_section_fire.bind(s))
		_to_do.append(_lay_section_scraps.bind(s))
	_to_do.append(_lay_last_fire)
	for k: int in 8:
		_to_do.append(_lay_last_scraps.bind(330))
	_to_do.append(_make_batch.bind(&"glow", GLOW))
	_to_do.append(_make_batch.bind(&"fire", FIRE))
	_to_do.append(_make_batch.bind(&"scrap", SCRAP))
	_to_do.append(_make_ribs)
	_to_do.append(_make_shell)


func step() -> bool:
	if not _to_do.is_empty():
		(_to_do.pop_front() as Callable).call()
	return not _to_do.is_empty()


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
		var size: float = 900.0 + SHELL_MPS * since
		_shell.transform = Transform3D(Basis.from_scale(Vector3(size, size, size + 2600.0)), Vector3(0.0, 0.0, -2500.0))
		_shell_material.set_shader_parameter(&"strength", 0.34 * smoothstep(0.0, 2.0, since) * (1.0 - smoothstep(3.0, _plan.over_s - _plan.last_s, since)))
	_light()


## Its lights leave the rig.
func _exit_tree() -> void:
	var rig: LightRig = LightRig.of(self)
	for lamp: LightEmitter in _lamps:
		if rig != null:
			rig.remove_emitter(lamp)
	_lamps.clear()


# --- laying it out -----------------------------------------------------------------------------------------------


# One instance: `size_m`, `life_s`, and two numbers its shader reads (`c`, `d`).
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


# The first small blasts and the fireball out of the docking bay.
func _lay_bay() -> void:
	for f: Array in _plan.flashes:
		var at := Vector3(float(f[1]), float(f[2]), float(f[3]))
		var size: float = float(f[4])
		for k: int in 4:
			_add(&"fire", at + _way() * size * 0.5, _way() * size * 0.5, float(f[0]) + 0.05 * k, size * _rng.randf_range(0.6, 1.1), _rng.randf_range(0.7, 1.4),
					_rng.randf(), 0.9)
		_add(&"glow", at, Vector3.ZERO, float(f[0]), size * 4.5, 0.8, 0.9, 0.5)
		for k: int in 46:
			_add(&"scrap", at, (_way() + Vector3(0.0, 0.0, -0.7)) * size * _rng.randf_range(0.6, 4.5), float(f[0]), _rng.randf_range(1.2, 5.0),
					_rng.randf_range(1.2, 3.4), _rng.randf(), 1.2)
	var first: float = _plan.front_s(StationDeathPlan.FACE_Z)
	var bay := Vector3(0.0, 0.0, StationDeathPlan.BAY_Z)
	for k: int in 26:
		var way: Vector3 = (_way() * 0.8 + Vector3.FORWARD).normalized()
		_add(&"fire", bay + _way() * 60.0, way * _rng.randf_range(15.0, 120.0), first + _rng.randf_range(0.0, 1.2), _rng.randf_range(70.0, 190.0),
				_rng.randf_range(1.6, 2.8), _rng.randf(), 1.0)
	_add(&"glow", bay, Vector3(0.0, 0.0, -60.0), first, 900.0, 3.0, 0.6, 0.7)
	for k: int in 620:
		var way: Vector3 = (_way() * 1.1 + Vector3.FORWARD * _rng.randf()).normalized()
		_add(&"scrap", bay + _way() * 120.0, way * _rng.randf_range(60.0, 520.0), first + _rng.randf_range(0.0, 1.2),
				_rng.randf_range(5.0, 34.0) if k % 4 == 0 else _rng.randf_range(2.5, 9.0), _rng.randf_range(4.0, 9.0), _rng.randf(), _rng.randf_range(0.7, 1.3))


func _lay_section_fire(s: StationBreakup.Section) -> void:
	var box: AABB = s.node.mesh.get_aabb()
	var girth: float = clampf(minf(box.size.x, box.size.y), 300.0, 2400.0)
	for k: int in 15:
		var place: Array = _place_on(s, _rng.randf_range(0.75, 1.0))
		var early: float = pow(_rng.randf(), 1.6)
		_add(&"fire", place[0], (place[1] as Vector3) * _rng.randf_range(30.0, 150.0), s.opens_s + early * 2.6, girth * _rng.randf_range(0.13, 0.34),
				_rng.randf_range(2.0, 4.0), _rng.randf(), _rng.randf_range(0.3, 1.0))
	var middle: Vector3 = _place_on(s, 0.0)[0]
	for k: int in 3:
		_add(&"fire", middle + _way() * girth * 0.12, _way() * 40.0, s.opens_s + 0.35 + 0.5 * k, girth * _rng.randf_range(0.4, 0.56), _rng.randf_range(3.0, 4.4),
				_rng.randf(), 1.0)
	_add(&"glow", middle, Vector3.ZERO, s.opens_s, girth * 1.9, 4.5, 0.36, 0.5)


func _lay_section_scraps(s: StationBreakup.Section) -> void:
	for k: int in 640:
		var place: Array = _place_on(s)
		var way: Vector3 = ((place[1] as Vector3) + 0.7 * _way()).normalized()
		var big: bool = k % 7 == 0
		_add(&"scrap", place[0], way * _rng.randf_range(30.0, 160.0 if big else 420.0), s.opens_s + _rng.randf_range(-0.7, 2.2),
				_rng.randf_range(45.0, 130.0) if big else _rng.randf_range(9.0, 38.0), _rng.randf_range(5.0, 11.0), _rng.randf(), _rng.randf_range(0.6, 1.25))


# The last blast: the whole length of the hull in one fireball that dies down toward its middle.
func _lay_last_fire() -> void:
	for k: int in 64:
		var z: float = _rng.randf_range(-9200.0, 9000.0)
		var out: Vector3 = _way()
		var middling: float = 1.0 - absf(z + 3000.0) / 12000.0
		_add(&"fire", Vector3(0.0, 0.0, z) + out * 420.0, out * _rng.randf_range(40.0, 260.0), _plan.last_s + _rng.randf_range(-0.7, 0.5),
				_rng.randf_range(1000.0, 1750.0) * (0.7 + 0.5 * middling), _rng.randf_range(2.8, 4.6) + 2.0 * middling, _rng.randf(), 1.0)
	for k: int in 26:
		_add(&"fire", Vector3(0.0, 0.0, _rng.randf_range(-7000.0, 1500.0)) + _way() * 500.0, _way() * _rng.randf_range(20.0, 120.0),
				_plan.last_s + _rng.randf_range(0.2, 2.2), _rng.randf_range(900.0, 1700.0), _rng.randf_range(5.0, 7.5), _rng.randf(), 0.8)
	for z: float in [-6800.0, -3000.0, 1000.0]:
		_add(&"glow", Vector3(0.0, 0.0, z), Vector3.ZERO, _plan.last_s - 0.6, 4200.0, 8.0, 1.5, 1.0)
	_add(&"glow", Vector3(0.0, 0.0, -2800.0), Vector3.ZERO, _plan.last_s - 1.2, 8500.0, 9.0, 0.9, 0.6)
	_add(&"glow", Vector3(0.0, 0.0, -2800.0), Vector3.ZERO, _plan.last_s - 3.5, 19000.0, 12.0, 0.22, 0.2)


func _lay_last_scraps(count: int) -> void:
	for k: int in count:
		var way: Vector3 = _way()
		var big: bool = k % 8 == 0
		var speed: float = _rng.randf_range(90.0, 420.0) if big else SHELL_MPS * (0.35 + 0.75 * sqrt(_rng.randf()))
		_add(&"scrap", Vector3(way.x * 1500.0, way.y * 1500.0, -2800.0 + way.z * 5200.0), way * speed, _plan.last_s + _rng.randf_range(-0.2, 0.6),
				_rng.randf_range(50.0, 170.0) if big else _rng.randf_range(12.0, 42.0), _rng.randf_range(6.5, 10.0), _rng.randf(), _rng.randf_range(0.8, 1.5))


# --- its nodes ---------------------------------------------------------------------------------------------------


func _make_noise() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 2
	noise.frequency = 0.075
	noise.seed = 11
	var slices: Array[Image] = noise.get_seamless_image_3d(48, 48, 48)
	_noise = ImageTexture3D.new()
	_noise.create(slices[0].get_format(), 48, 48, 48, false, slices)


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
	many.mesh = _sheet() if kind == &"scrap" else quad
	many.instance_count = _rows[kind].size() / STRIDE
	many.buffer = _rows[kind]
	_rows[kind] = PackedFloat32Array()
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	var material: ShaderMaterial = _material(shader)
	if kind == &"scrap":
		_scrap_material = material
	_place(node, String(kind).capitalize(), material, {&"scrap": 1, &"fire": 2, &"glow": 3}[kind])


# A small sheet of plating bent along its length.
static func _sheet() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k: int in 4:
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			var u: float = (k + corner.x) / 4.0
			var bend: float = (u - 0.5) * 2.4
			tool.set_uv(Vector2(u, corner.y))
			tool.set_normal(Vector3(-sin(bend), cos(bend), 0.0))
			tool.add_vertex(Vector3(sin(bend) * 0.8, cos(bend) * 0.8 - 0.6, corner.y - 0.5))
	return tool.commit()


# Hoops and beams under the plating of every section that goes round the hull's axis.
func _make_ribs() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_custom_format(0, SurfaceTool.CUSTOM_RG_FLOAT)
	for s: StationBreakup.Section in _breakup.sections:
		var box: AABB = s.node.mesh.get_aabb()
		if absf(box.size.x / box.size.y - 1.0) > 0.05 or absf(box.get_center().y) > 0.05 * box.size.y:
			continue
		var radius: float = box.size.x * 0.43
		var z: float = s.origin.z + (_breakup.station.drum_origin.z if s.on_drum else 0.0) + box.position.z
		tool.set_custom(0, Color(s.opens_s, _plan.burn_s + 1.2, 0.0, 0.0))
		var hoops: int = maxi(int(box.size.z / RIB_STEP_M), 2)
		for h: int in hoops:
			_hoop(tool, radius, z + (h + 0.5) * box.size.z / hoops, 20)
		for b: int in 14:
			var out := Vector3(cos(TAU * b / 14.0), sin(TAU * b / 14.0), 0.0)
			var side: Vector3 = out.cross(Vector3.BACK) * 9.0
			_strip(tool, out * radius + Vector3(0.0, 0.0, z), out * radius + Vector3(0.0, 0.0, z + box.size.z), side)
	var node := MeshInstance3D.new()
	node.mesh = tool.commit()
	_place(node, "Ribs", _material(RIBS), 0)


static func _hoop(tool: SurfaceTool, radius: float, z: float, corners: int) -> void:
	for k: int in corners:
		var a: float = TAU * k / corners
		var b: float = TAU * (k + 1) / corners
		_strip(tool, Vector3(cos(a) * radius, sin(a) * radius, z), Vector3(cos(b) * radius, sin(b) * radius, z), Vector3(0.0, 0.0, 11.0))


static func _strip(tool: SurfaceTool, from: Vector3, to: Vector3, side: Vector3) -> void:
	for at: Vector3 in [from - side, to - side, to + side, from - side, to + side, from + side]:
		tool.add_vertex(at)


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


# The fire's light on the hull: one lamp in the bay at first, then two that walk with the fire, and one for the last blast.
func _light() -> void:
	var rig: LightRig = LightRig.of(self)
	if rig == null:
		return
	while _lamps.size() < 3:
		var lamp := LightEmitter.new("station_death", LightEmitter.PRIORITY_EXPLOSION * 1000.0, Color(1.0, 0.76, 0.58), 0.0, 5200.0, 0.0)
		_lamps.append(lamp)
		rig.add_emitter(lamp)
	var pose: Transform3D = global_transform
	var z: float = _plan.front_z(age_s)
	var on: float = smoothstep(_plan.front_s(StationDeathPlan.FACE_Z), _plan.front_s(StationDeathPlan.FACE_Z) + 0.4, age_s) * (1.0 - smoothstep(_plan.last_s, _plan.last_s + 4.0, age_s))
	var flicker: float = 0.8 + 0.2 * sin(age_s * 23.0) * sin(age_s * 13.7)
	_lamps[0].position = pose * Vector3(1500.0, 900.0, z - 500.0)
	_lamps[1].position = pose * Vector3(-1500.0, -700.0, z - 900.0)
	_lamps[2].position = pose * Vector3(0.0, 0.0, StationDeathPlan.FACE_Z - 450.0)
	_lamps[0].energy = 1.5 * on * flicker
	_lamps[1].energy = 1.2 * on * flicker
	var flash: float = 0.0
	for f: Array in _plan.flashes:
		var since: float = age_s - float(f[0])
		flash = maxf(flash, smoothstep(0.0, 0.04, since) * exp(-5.0 * since) if since > 0.0 else 0.0)
	_lamps[2].omni_range = 1700.0
	_lamps[2].energy = maxf(flash, on * (1.0 - smoothstep(5.0, 8.0, age_s))) * 2.2
