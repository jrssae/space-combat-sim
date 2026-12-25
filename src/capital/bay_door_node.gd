class_name BayDoorNode
extends MultiMeshInstance3D
## One bay's roll-up door (M10-T22, Q58): its shutter's slats over the mouth, shut by default and wound up into the hull's roll
## housing when told to open. A thin adapter; the rules are in `BayDoors`. The door rolls on the physics tick, as the ships
## that wait for it fly, so it is where the sim thinks it is at any sim speed and frame rate; a frame only draws it.

## It starts to roll open (`opening`) or shut, `at` its middle (World-local): once a move, never for a door set in place
## (`snap`, `hold`), one told what it does already or one with no power.
signal moving(opening: bool, at: Vector3)

## Past this the shutter is not drawn: the bay's mouth is under a pixel from that far, so its red cannot show either.
const DRAW_RANGE_M: float = 20000.0

## The bay this door closes.
var bay: String = ""
## 0 shut, 1 open: where the door is on the sim's clock (the hangar and the docking wait for 1).
var amount: float = 0.0
var _door: Dictionary = {}
var _roll_s: float = BayDoors.ROLL_SECONDS
var _lit: float = BayDoors.LIGHT_ENERGY  # the lamp's energy with the door open
var _target: float = 0.0
var _was: float = 0.0  # where the last tick started: a frame draws between it and `amount`
var _backing: MeshInstance3D = null
## The hall's red lamp, lit as the door opens (null when the bay has no light).
var emitter: LightEmitter = null
## The glow in the hall's corners, shown as far as the door is open (null when the bay has none). Whoever builds the door puts
## it on the hull: this node is hidden once the door is open.
var glow: BayGlowNode = null
## The ship's power for the lamp, 0 to 1: a hulk's lamps go out with its other lights and its doors stay where they are (Q72).
var power: float = 1.0
var _rig: LightRig = null

static var _materials: Dictionary = {}  # the slats' material by colour
static var _dark: StandardMaterial3D = null


## A shut door built from one `doors` entry of `hardpoints.json`, with its bay's `light` entry (empty for none). `hall_lit`: the
## hall behind it is lit with the door shut too, so its inner face is drawn in the hall's light, in the slats' colour.
static func create(door: Dictionary, light: Dictionary = {}, hall_lit: bool = false, corner_glow: Dictionary = {}) -> BayDoorNode:
	var node := BayDoorNode.new()
	node.bay = BayDoors.bay_of(str(door.get("name", "")))
	node.name = "Door%s" % node.bay.to_pascal_case().validate_node_name()
	node._door = door
	node._roll_s = BayDoors.roll_seconds(door)
	var size: Array = door.get("size_m", [1.0, 1.0, 0.2]) as Array
	var slat := BoxMesh.new()
	slat.size = Vector3(float(size[0]), 1.0, float(size[2]))
	slat.material = _shared_material(BayDoors.colour_of(door))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = slat
	mm.instance_count = maxi(int(door.get("slats", 1)), 1)
	node.multimesh = mm
	node.transform = BayDoors.frame(door)
	node.visibility_range_end = DRAW_RANGE_M
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node._add_backing(size, slat.material as StandardMaterial3D if hall_lit else null)
	if not light.is_empty():
		var c: Array = light.get("colour", [1.0, 0.0, 0.0]) as Array
		node.emitter = LightEmitter.new(str(light.get("name", "")), LightEmitter.PRIORITY_CABIN, Color(float(c[0]), float(c[1]), float(c[2])),
				0.0, float(light.get("range_m", 50.0)), BayDoors.lamp_attenuation(light))
		node._lit = BayDoors.lamp_energy(light)
		node.emitter.anchor = node
		node.emitter.offset = BayDoors.light_offset(door, light)
		node.emitter.interior_only = true  # the hall's lamp, not the hull's (M10-T72)
		node.emitter.specular = BayDoors.lamp_specular(light)
	node.glow = BayGlowNode.create(corner_glow) if not corner_glow.is_empty() else null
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
	var target: float = 1.0 if open else 0.0
	var starts: bool = target != _target
	_target = target
	_was = amount
	_settle()
	if starts and is_rolling() and is_inside_tree():
		moving.emit(open, global_position)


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
		emitter.energy = BayDoors.light_energy(amount, _lit) * power * power
	if glow != null:
		glow.set_level(amount * power)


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
	amount = BayDoors.advance(amount, _target, delta, _roll_s)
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


# A shut door shows no light: a dark plate behind the slats blocks the lit hall seen through their grooves. With `inner` it is
# the door's inner face instead, in the hall's light alone: lit by the hall's lamp from inside, dark in the grooves outside.
func _add_backing(size: Array, inner: StandardMaterial3D = null) -> void:
	var plate := BoxMesh.new()
	plate.size = Vector3(float(size[0]), 1.0, 0.05)
	plate.material = inner if inner != null else _dark_material()
	_backing = MeshInstance3D.new()
	_backing.name = "Backing"
	_backing.mesh = plate
	_backing.visibility_range_end = DRAW_RANGE_M
	_backing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if inner != null:
		_backing.layers = LightRig.INTERIOR_LAYER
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
		emitter.energy = BayDoors.light_energy(at, _lit) * power
	visible = not shown.is_empty()
	if glow != null:
		glow.set_level(at * power)
	var back: Vector2 = BayDoors.backing(_door, at)
	var depth: float = float((_door.get("size_m", [1.0, 1.0, 0.2]) as Array)[2])
	_backing.transform = Transform3D(Basis.from_scale(Vector3(1.0, maxf(back.y, 1e-3), 1.0)), Vector3(0.0, back.x, -0.5 * depth - 0.03))


static func _dark_material() -> StandardMaterial3D:
	if _dark == null:
		_dark = StandardMaterial3D.new()
		_dark.albedo_color = Color(0.03, 0.03, 0.035)
		_dark.roughness = 1.0
	return _dark


# One material per slat colour, shared by every door of that colour.
static func _shared_material(colour: Color) -> StandardMaterial3D:
	if not _materials.has(colour):
		var made := StandardMaterial3D.new()
		made.albedo_color = colour
		made.roughness = 0.5
		made.metallic = 0.45
		_materials[colour] = made
	return _materials[colour]
