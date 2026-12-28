class_name MassDriverLook
extends Node3D
## What a ship's mass driver shows (`MassDriver`): the sixteen lamps on its drums, each at a level of its own, their light on the hull, the
## rock in the cradle or on its way in along the rails, and the flash of a shot. A child of the ship. The rock is one of the game's asteroids,
## made dark; which one follows from the ship's name and the shot.

const LAMP_CORE: Color = Color(0.45, 0.72, 1.0)  # linear; over its own glow it burns to #DCEFFF
const LAMP_GLOW: Color = Color(0.09, 0.33, 1.0)
const LAMP_M: float = 4.4
const LAMP_GLOW_M: float = 19.0
const LAMP_GLOW_SHARE: float = 0.1
const DRUM_LIGHT_M: float = 160.0
const DRUM_ENERGY: float = 90.0
const DRUM_LIGHT_OFF_M: float = 22.0
## The flash: its light, and the balls of light it is drawn with, how wide each is and its color: white-hot, a green one, a blue haze.
const FLASH_COLOR: Color = Color(0.352, 0.578, 1.0)  # #A0C8FF
const FLASH_BALLS: Array[Array] = [[150.0, Vector3(1.9, 2.7, 3.0)], [250.0, Vector3(0.12, 0.62, 0.34)], [460.0, Vector3(0.16, 0.3, 0.7)]]
const FLASH_ENERGY: float = 900.0
const FLASH_LIGHT_M: float = 700.0
const FLASH_SHADER: Shader = preload("res://src/combat/explosion_flash.gdshader")
## The rock's mean paint, linear: dark, a little warm. And the shapes it may have: the bulky, rough ones.
const ROCK_COLOR: Color = Color(0.026, 0.021, 0.018)
const ROCK_KINDS: Array[String] = ["fragment", "boulder", "cratered", "rubble", "pitted"]
## A rock comes in from this far ahead of the rails, and grows out of nothing over the first of its way.
const COMES_FROM_M: float = 900.0
const GROWS_OVER: float = 0.12

static var _rock_materials: Dictionary = {}

var driver: MassDriver = null
## The rock's shape, one of `AsteroidBelt.shapes`, and how it lies in the cradle.
var rock_mesh: Mesh = null
var rock_material: Material = null
var rock_lies: Basis = Basis.IDENTITY

var _lamps: MultiMeshInstance3D = null
var _rock: MeshInstance3D = null
var _flash: Node3D = null
var _flashes: Array[MultiMesh] = []
var _lights: Array[LightEmitter] = []
var _flash_light: LightEmitter = null
var _rig: LightRig = null
var _shown := PackedFloat64Array()


static func make(p_driver: MassDriver, seed_value: int) -> MassDriverLook:
	var made := MassDriverLook.new()
	made.name = "MassDriver"
	made.driver = p_driver
	made._add_lamps()
	made._add_flash()
	made._rock = MeshInstance3D.new()
	made._rock.name = "CradleRock"
	made.add_child(made._rock)
	made.pick_rock(seed_value)
	for drum: Vector3 in p_driver.drums:
		var out := Vector3(signf(drum.x) * DRUM_LIGHT_OFF_M, 0.0, 0.0)
		made._lights.append(made._light("mass driver lamps", LightEmitter.PRIORITY_MUZZLE_FLASH, LAMP_GLOW.lerp(LAMP_CORE, 0.3), DRUM_LIGHT_M, drum + out))
	made._flash_light = made._light("mass driver", LightEmitter.PRIORITY_EXPLOSION, FLASH_COLOR, FLASH_LIGHT_M, p_driver.cradle)
	return made


func _light(label: String, priority: float, color: Color, range_m: float, at: Vector3) -> LightEmitter:
	var light := LightEmitter.new(label, priority, color, 0.0, range_m)
	light.anchor = driver.ship
	light.offset = at
	return light


func _enter_tree() -> void:
	_rig = LightRig.of(self)
	if _rig != null:
		for light: LightEmitter in _lights + [_flash_light]:
			_rig.add_emitter(light)


func _exit_tree() -> void:
	if _rig != null and is_instance_valid(_rig):
		for light: LightEmitter in _lights + [_flash_light]:
			_rig.remove_emitter(light)
	_rig = null


## Takes the rock number `seed_value` says: one of the asteroids, turned its own way, stretched to fill the cradle.
func pick_rock(seed_value: int) -> void:
	var shapes: Array = AsteroidBelt.shapes().filter(func(shape: Dictionary) -> bool: return ROCK_KINDS.has(str(shape.get("kind", ""))))
	if shapes.is_empty():
		return
	var entry: Dictionary = shapes[posmod(hash([seed_value, "cradle"]), shapes.size())]["mesh"]
	rock_mesh = MeshAssets.load_textured(AsteroidBelt.ASSET_DIR, entry, false)
	if rock_mesh == null:
		return
	if not _rock_materials.has(rock_mesh):
		var dark := rock_mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		if dark != null:
			var own: Array = entry.get("mean_albedo", [ROCK_COLOR.r, ROCK_COLOR.g, ROCK_COLOR.b])
			dark.albedo_color = Color(ROCK_COLOR.r / float(own[0]), ROCK_COLOR.g / float(own[1]), ROCK_COLOR.b / float(own[2])).linear_to_srgb()
		_rock_materials[rock_mesh] = dark
	rock_material = _rock_materials[rock_mesh]
	var half: Vector3 = 0.5 * rock_mesh.get_aabb().size
	var way: float = float(posmod(hash([seed_value, "turn"]), 4)) * 0.5 * PI  # a quarter turn keeps it square in the cradle
	var turned := Basis(Vector3.FORWARD, way)
	var spans: Vector3 = (turned * half).abs()
	rock_lies = Basis.from_scale(driver.rock_half / spans) * turned
	_rock.mesh = rock_mesh
	_rock.material_override = rock_material


## Where the rock on the ship is now, in its frame; its size with it. Empty (zero scale) with none.
func rock_pose(now: float) -> Transform3D:
	var way: float = driver.rock_way(now)
	if way < 0.0:
		return Transform3D(Basis.from_scale(Vector3.ZERO), driver.cradle)
	var left: float = pow(1.0 - way, 2.0)
	var from: Vector3 = driver.rails_fore + Vector3.FORWARD * COMES_FROM_M
	var size: float = smoothstep(0.0, GROWS_OVER, way) if way < 1.0 else 1.0
	return Transform3D(Basis.from_scale(Vector3.ONE * maxf(size, 0.001)) * rock_lies, driver.cradle.lerp(from, left))


func _process(_delta: float) -> void:
	show_at(SimClock.now() + (Engine.get_physics_interpolation_fraction() - 1.0) * SimClock.tick_s())


## Draws everything as it is at sim time `now`.
func show_at(now: float) -> void:
	var sum: float = 0.0
	var changed: bool = false
	for place: int in MassDriverRules.LAMPS:
		var level: float = driver.lamp_level(place, now)
		sum += level
		if _shown[place] != level:
			_shown[place] = level
			changed = true
	if changed:
		_write_lamps()
	for light: LightEmitter in _lights:
		light.energy = DRUM_ENERGY * sum / MassDriverRules.LAMPS
	var flash: float = driver.flash(now)
	_flash.visible = flash > 0.0
	_flash_light.energy = FLASH_ENERGY * flash
	if flash > 0.0:
		_flash.position = driver.cradle + Vector3.FORWARD * 0.35 * MassDriverRules.way_at(minf(now - driver.fired_at, 0.3))
		for each: MultiMesh in _flashes:
			each.set_instance_custom_data(0, Color(flash, 0.0, 0.0, 0.0))
	_rock.visible = not driver.is_off and driver.rock_way(now) >= 0.0 and rock_mesh != null
	if _rock.visible:
		_rock.transform = rock_pose(now)


# The lamps as points that stay steady far away (the tip lights' quad): a white core each, and a blue glow round it.
func _add_lamps() -> void:
	var count: int = driver.lamps.size()
	var points := MultiMesh.new()
	points.transform_format = MultiMesh.TRANSFORM_3D
	points.use_custom_data = true
	points.mesh = CapitalTipLights.shared_quad()
	points.instance_count = 2 * count
	for i: int in 2 * count:
		MultiMeshUpload.set_instance_transform(points, i, Transform3D(Basis.IDENTITY, driver.lamps[i % count] + driver.lamps_out[i % count] * (0.0 if i < count else 1.5)))
	_lamps = MultiMeshInstance3D.new()
	_lamps.name = "Lamps"
	_lamps.multimesh = points
	_lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lamps.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_lamps.extra_cull_margin = LAMP_GLOW_M
	add_child(_lamps)
	_shown.resize(MassDriverRules.LAMPS)
	_write_lamps()


func _write_lamps() -> void:
	var count: int = driver.lamps.size()
	for i: int in count:
		var level: float = _shown[driver.places[i]]
		_lamps.multimesh.set_instance_custom_data(i, Color(LAMP_CORE.r * level, LAMP_CORE.g * level, LAMP_CORE.b * level, LAMP_M))
		var haze: float = level * LAMP_GLOW_SHARE
		_lamps.multimesh.set_instance_custom_data(count + i, Color(LAMP_GLOW.r * haze, LAMP_GLOW.g * haze, LAMP_GLOW.b * haze, LAMP_GLOW_M))


func _add_flash() -> void:
	_flash = Node3D.new()
	_flash.name = "Flash"
	_flash.visible = false
	add_child(_flash)
	for ball: Array in FLASH_BALLS:
		var size_m: float = ball[0]
		var material := ShaderMaterial.new()
		material.shader = FLASH_SHADER
		material.set_shader_parameter(&"tint", ball[1])
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0, 2.0)
		quad.material = material
		var one := MultiMesh.new()  # the shader reads its strength from an instance's own data
		one.transform_format = MultiMesh.TRANSFORM_3D
		one.use_custom_data = true
		one.mesh = quad
		one.instance_count = 1
		MultiMeshUpload.set_instance_transform(one, 0, Transform3D(Basis.from_scale(Vector3.ONE * size_m), Vector3.ZERO))
		var node := MultiMeshInstance3D.new()
		node.multimesh = one
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = size_m
		_flash.add_child(node)
		_flashes.append(one)
