class_name BayDoorNode
extends MultiMeshInstance3D
## One bay's roll-up door (M10-T22, Q58): its shutter's slats over the mouth, shut by default and wound up into the hull's roll
## housing when told to open. A thin adapter; the rules are in `BayDoors`. The door rolls on the physics tick, as the ships
## that wait for it fly, so it is where the sim thinks it is at any sim speed and frame rate; a frame only draws it.

## Past this the shutter is not drawn: the bay's mouth is under a pixel from that far, so its red cannot show either.
const DRAW_RANGE_M: float = 20000.0

## The bay this door closes.
var bay: String = ""
## 0 shut, 1 open: where the door is on the sim's clock (the hangar and the docking wait for 1).
var amount: float = 0.0
var _door: Dictionary = {}
var _target: float = 0.0
var _was: float = 0.0  # where the last tick started: a frame draws between it and `amount`
var _backing: MeshInstance3D = null
## The hall's red lamp, lit as the door opens (null when the bay has no light).
var emitter: LightEmitter = null
## The ship's power for the lamp, 0 to 1: a hulk's lamps go out with its other lights and its doors stay where they are (Q72).
var power: float = 1.0
var _rig: LightRig = null

static var _material: StandardMaterial3D = null
static var _dark: StandardMaterial3D = null


## A shut door built from one `doors` entry of `hardpoints.json`, with its bay's `light` entry (empty for none).
static func create(door: Dictionary, light: Dictionary = {}) -> BayDoorNode:
	var node := BayDoorNode.new()
	node.bay = BayDoors.bay_of(str(door.get("name", "")))
	node.name = "Door%s" % node.bay.to_pascal_case().validate_node_name()
	node._door = door
	var size: Array = door.get("size_m", [1.0, 1.0, 0.2]) as Array
	var slat := BoxMesh.new()
	slat.size = Vector3(float(size[0]), 1.0, float(size[2]))
	slat.material = _shared_material()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = slat
	mm.instance_count = maxi(int(door.get("slats", 1)), 1)
	node.multimesh = mm
	node.transform = BayDoors.frame(door)
	node.visibility_range_end = DRAW_RANGE_M
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node._add_backing(size)
	if not light.is_empty():
		var c: Array = light.get("colour", [1.0, 0.0, 0.0]) as Array
		node.emitter = LightEmitter.new(str(light.get("name", "")), LightEmitter.PRIORITY_CABIN, Color(float(c[0]), float(c[1]), float(c[2])),
				0.0, float(light.get("range_m", 50.0)), BayDoors.LIGHT_ATTENUATION)
		node.emitter.anchor = node
		node.emitter.offset = BayDoors.light_offset(door, light)
		node.emitter.interior_only = true  # the hall's lamp, not the hull's (M10-T72)
	node._draw()
	node.set_process(false)
	node.set_physics_process(false)
	return node


func _enter_tree() -> void:
	_rig = LightRig.of(self) if emitter != null else null
	if _rig != null:
		_rig.add_emitter(emitter)


func _exit_tree() -> void:
	if _rig != null and is_instance_valid(_rig):
		_rig.remove_emitter(emitter)
	_rig = null


func is_open() -> bool:
	return _target > 0.5


## Rolls toward open (true) or shut (false); a door with no power stays put.
func set_open(open: bool) -> void:
	if power <= 0.0:
		return
	_target = 1.0 if open else 0.0
	_was = amount
	_settle()


## Jumps to open or shut at once (a test, or a freshly spawned hull).
func snap(open: bool) -> void:
	_target = 1.0 if open else 0.0
	amount = _target
	_was = amount
	_draw()
	set_process(false)
	set_physics_process(false)


## The ship's power for the lamp (1 lit, 0 dark), as its glow dims.
func set_power(level: float) -> void:
	power = clampf(level, 0.0, 1.0)
	if emitter != null:
		emitter.energy = BayDoors.light_energy(amount) * power * power


## Holds the shutter part-way (0 shut, 1 open), for a look sheet.
func hold(at: float) -> void:
	amount = clampf(at, 0.0, 1.0)
	_target = amount
	_was = amount
	_draw()
	set_process(false)
	set_physics_process(false)


## Whether the door is still rolling toward where it was told to be.
func is_rolling() -> bool:
	return is_physics_processing()


func _physics_process(delta: float) -> void:
	_was = amount
	amount = BayDoors.advance(amount, _target, delta)
	_settle()


# Draws the door between the last two ticks, as the ships beside it are drawn; stops once it has drawn a door that no
# longer rolls.
func _process(_delta: float) -> void:
	if is_physics_processing():
		_draw(lerpf(_was, amount, Engine.get_physics_interpolation_fraction()))
	else:
		_draw()
		set_process(false)


# Stops rolling once it is there, exactly there: a hangar waits for a door that is fully open (at a fixed 60 ticks a second
# the roll ended a rounding short of open, and nothing launched). A frame draws what moved.
func _settle() -> void:
	var there: bool = is_equal_approx(amount, _target)
	if there:
		amount = _target
	set_physics_process(not there)
	set_process(true)


# A shut door shows no light: a dark plate behind the slats blocks the lit hall seen through their grooves.
func _add_backing(size: Array) -> void:
	var plate := BoxMesh.new()
	plate.size = Vector3(float(size[0]), 1.0, 0.05)
	plate.material = _dark_material()
	_backing = MeshInstance3D.new()
	_backing.name = "Backing"
	_backing.mesh = plate
	_backing.visibility_range_end = DRAW_RANGE_M
	_backing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_backing)


# Lays out the slats still out of the housing, and the dark plate behind them, for a door `at` that far open (where it is,
# unless a frame draws it between ticks).
func _draw(at: float = -1.0) -> void:
	if at < 0.0:
		at = amount
	var shown: Array[Vector2] = BayDoors.slats(_door, at)
	for i: int in shown.size():
		MultiMeshUpload.set_instance_transform(multimesh, i, Transform3D(Basis.from_scale(Vector3(1.0, shown[i].y, 1.0)), Vector3(0.0, shown[i].x, 0.0)))
	multimesh.visible_instance_count = shown.size()
	if emitter != null:
		emitter.energy = BayDoors.light_energy(at) * power
	visible = not shown.is_empty()
	var back: Vector2 = BayDoors.backing(_door, at)
	var depth: float = float((_door.get("size_m", [1.0, 1.0, 0.2]) as Array)[2])
	_backing.transform = Transform3D(Basis.from_scale(Vector3(1.0, maxf(back.y, 1e-3), 1.0)), Vector3(0.0, back.x, -0.5 * depth - 0.03))


static func _dark_material() -> StandardMaterial3D:
	if _dark == null:
		_dark = StandardMaterial3D.new()
		_dark.albedo_color = Color(0.03, 0.03, 0.035)
		_dark.roughness = 1.0
	return _dark


static func _shared_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.albedo_color = Color(0.52, 0.53, 0.55)
		_material.roughness = 0.5
		_material.metallic = 0.45
	return _material
