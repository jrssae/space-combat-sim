class_name CapitalBayLamps
extends Node
## The red lamps of a capital's open bays (M10-T72, Q68): a bay with no door (the Omega's, the Nova's) is lit by its own `bay`
## light alone, as Babylon 5's docking bay is, since the sun's light leaves its hall out. Each is a `LightEmitter` on the ship that
## lights only the interior layer, so it never shows through the hull's walls (but for a hold's); it competes for the rig's slots like any emitter.
## A bay with a door lights its hall as the door opens (`BayDoorNode`), unless its lamp is `steady`: that one is lit here, door or
## no door. A hold's work lights (lights of the role `hold`, for a ship that opens: `CapitalPoses`) burn only while it stands open
## (`set_hold_lit`). A bay may have more lamps, each naming it as its `bay` (the one over the Victory's fighters on the deck before the
## door): they are lit as an open bay's. The lamps dim with the ship's glow when it is disabled, and those of a hall with no door go out with its outside lights.

## The role of a light in a hold that opens.
const HOLD_ROLE: String = "hold"

var emitters: Array[LightEmitter] = []
var _lit: Array[float] = []  # each lamp's energy fully lit
var _behind_door: Array[bool] = []
var _in_hold: Array[bool] = []
var _hold_lit: bool = false
var _level: float = 1.0
var _open_lit: bool = true
var _rig: LightRig = null


## The lamps of the doorless bays in `hardpoints` (body frame) and the steady ones, on `ship`; null when there are none.
static func make(ship: Node3D, hardpoints: Dictionary) -> CapitalBayLamps:
	var doored: Dictionary = {}
	for door: Dictionary in BayDoors.doors_of(hardpoints):
		doored[BayDoors.bay_of(str(door.get("name", "")))] = true
	var made := CapitalBayLamps.new()
	made.name = "BayLamps"
	for raw: Variant in hardpoints.get("bays", []) if hardpoints.get("bays") is Array else []:
		var bay: String = str((raw as Dictionary).get("name", "")) if raw is Dictionary else ""
		var light: Dictionary = BayDoors.light_of(hardpoints, bay)
		if bay.is_empty() or light.is_empty() or (doored.has(bay) and not BayDoors.is_steady(light)):
			continue
		made._add(ship, light, doored.has(bay), false)
	for raw: Variant in hardpoints.get("lights", []) if hardpoints.get("lights") is Array else []:
		if raw is Dictionary and str((raw as Dictionary).get("role", "")) == HOLD_ROLE:
			made._add(ship, raw, false, true)
		elif raw is Dictionary and (raw as Dictionary).has("bay"):
			made._add(ship, raw, false, false)
	if made.emitters.is_empty():
		made.free()
		return null
	made._shine()
	return made


func _add(ship: Node3D, light: Dictionary, behind_door: bool, in_hold: bool) -> void:
	var c: Array = light.get("colour", [1.0, 0.0, 0.0]) as Array
	var at: Array = light.get("position", [0.0, 0.0, 0.0]) as Array
	var emitter := LightEmitter.new(str(light.get("name", "")), LightEmitter.PRIORITY_CABIN, Color(float(c[0]), float(c[1]), float(c[2])),
			BayDoors.lamp_energy(light), float(light.get("range_m", 50.0)), BayDoors.lamp_attenuation(light))
	emitter.anchor = ship
	emitter.offset = Vector3(float(at[0]), float(at[1]), float(at[2]))
	emitter.interior_only = not in_hold  # a hold that opens has the rock in it to light, which no hall has
	emitter.specular = BayDoors.lamp_specular(light)
	emitters.append(emitter)
	_lit.append(emitter.energy)
	_behind_door.append(behind_door)
	_in_hold.append(in_hold)


## The lamps at `level` of their strength (1 lit, 0 dark); those of the halls with no door only while `open_lit`.
func set_level(level: float, open_lit: bool = true) -> void:
	_level = clampf(level, 0.0, 1.0)
	_open_lit = open_lit
	_shine()


## Lights the hold's work lights, or puts them out.
func set_hold_lit(on: bool) -> void:
	_hold_lit = on
	_shine()


func _shine() -> void:
	for i: int in emitters.size():
		var burns: bool = _hold_lit and _open_lit if _in_hold[i] else _open_lit or _behind_door[i]
		emitters[i].energy = _lit[i] * _level if burns else 0.0


func _enter_tree() -> void:
	_rig = LightRig.of(self)
	if _rig != null:
		for emitter: LightEmitter in emitters:
			_rig.add_emitter(emitter)


func _exit_tree() -> void:
	if _rig != null and is_instance_valid(_rig):
		for emitter: LightEmitter in emitters:
			_rig.remove_emitter(emitter)
	_rig = null
