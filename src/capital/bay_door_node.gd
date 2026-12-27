class_name BayDoorNode
extends Node3D
## One bay's door (M10-T22, Q58), shut by default, and its hall's lamp. What it looks like is its kind's: a shutter that rolls up
## (`ShutterDoorNode`), the hull's own skin that gives way (`SkinDoorNode`) or, for a door with `plates`, plates that
## slide away under the hull (`PlateDoorNode`); whoever opens a door need not know which it is. The door moves on the physics tick, as the ships that wait for it fly, so it is where the sim thinks it is at
## any sim speed and frame rate; a frame only draws it.

## It starts to roll open (`opening`) or shut, `at` its middle (World-local): once a move, never for a door set in place
## (`snap`, `hold`), one told what it does already or one with no power.
signal moving(opening: bool, at: Vector3)
## It stands elsewhere than it did (`amount`).
signal moved

## Past this the shutter is not drawn: the bay's mouth is under a pixel from that far, so its red cannot show either.
const DRAW_RANGE_M: float = 20000.0

## The bay this door closes.
var bay: String = ""
## 0 shut, 1 open: where the door is on the sim's clock (the hangar and the docking wait for 1).
var amount: float = 0.0:
	set(value):
		if value != amount:
			amount = value
			moved.emit()
## Its bay is shot off and the door with it: nothing is drawn or in the way, and nobody waits for it (`set_gone`).
var gone: bool = false
var _door: Dictionary = {}
var _dir: String = ""
var _roll_s: float = BayDoors.ROLL_SECONDS
var _lit: float = BayDoors.LIGHT_ENERGY  # the lamp's energy with the door open
var _target: float = 0.0
var _was: float = 0.0  # where the last tick started: a frame draws between it and `amount`
## The hall's red lamp, lit as the door opens (null when the bay has no light).
var emitter: LightEmitter = null
## The glow in the hall's corners, shown as far as the door is open (null when the bay has none). Whoever builds the door puts
## it on the hull: this node is hidden once the door is open.
var glow: BayGlowNode = null
## The ship's power for the lamp, 0 to 1: a hulk's lamps go out with its other lights and its doors stay where they are (Q72).
var power: float = 1.0
var _rig: LightRig = null


## A shut door built from one `doors` entry of `hardpoints.json`, with its bay's `light` entry (empty for none). `hall_lit`: the
## hall behind it is lit with the door shut too, so its inner face is drawn in the hall's light, in the slats' colour. `dir`: the
## hull's folder, which holds the meshes of a door's plates.
static func create(door: Dictionary, light: Dictionary = {}, hall_lit: bool = false, corner_glow: Dictionary = {}, dir: String = "") -> BayDoorNode:
	var node: BayDoorNode = _of_kind(door)
	node.bay = BayDoors.bay_of(str(door.get("name", "")))
	node.name = "Door%s" % node.bay.to_pascal_case().validate_node_name()
	node._door = door
	node._dir = dir
	node._roll_s = BayDoors.roll_seconds(door)
	node.transform = BayDoors.frame(door)
	node._build(door, hall_lit)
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


static func _of_kind(door: Dictionary) -> BayDoorNode:
	if door.has("plates"):
		return PlateDoorNode.new()
	return SkinDoorNode.new() if BayDoors.is_skin(door) else ShutterDoorNode.new()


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


## Whether nothing keeps its hangar at work: shut, or gone.
func is_at_rest() -> bool:
	return gone or amount <= 0.0


## Whether a craft is in its way, so that it must not shut.
func is_blocked() -> bool:
	return false


## Takes the door away with its bay, or puts it back, shut.
func set_gone(p_gone: bool) -> void:
	if p_gone == gone:
		return
	gone = false
	snap(p_gone)
	gone = p_gone


## Rolls toward open (true) or shut (false); a door with no power stays put.
func set_open(open: bool) -> void:
	if power <= 0.0 or gone:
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
	if gone:
		return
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


## Holds the door part-way (0 shut, 1 open), for a look sheet.
func hold(at: float) -> void:
	if gone:
		return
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


# Draws the door `at` that far open (where it is, unless a frame draws it between ticks), and its hall's light with it.
func _draw(at: float = -1.0) -> void:
	if at < 0.0:
		at = amount
	_show_at(at)
	if emitter != null:
		emitter.energy = BayDoors.light_energy(at, _lit) * power
	if glow != null:
		glow.set_level(at * power)


# Makes what the door is drawn with, once, shut or not. `hall_lit`: as for `create`.
func _build(_p_door: Dictionary, _hall_lit: bool) -> void:
	push_error("BayDoorNode._build: a kind of door must override it to make what it draws")


# Puts what the door is drawn with where it stands `at` that far open.
func _show_at(_at: float) -> void:
	push_error("BayDoorNode._show_at: a kind of door must override it to draw itself")
