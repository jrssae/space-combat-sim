class_name CapitalBayLamps
extends Node
## The red lamps of a capital's open bays (M10-T72, Q68): a bay with no door (the Omega's, the Nova's) is lit by its own `bay`
## light alone, as Babylon 5's docking bay is, since the sun's light leaves its hall out. Each is a `LightEmitter` on the ship that
## lights only the interior layer, so it never shows through the hull's walls; it competes for the rig's slots like any emitter.
## A bay with a door lights its hall as the door opens (`BayDoorNode`), unless its lamp is `steady`: that one is lit here, door or
## no door. The lamps dim with the ship's glow when it is disabled, and those of a hall with no door go out with its outside lights.

var emitters: Array[LightEmitter] = []
var _lit: Array[float] = []  # each lamp's energy fully lit
var _behind_door: Array[bool] = []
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
		var c: Array = light.get("colour", [1.0, 0.0, 0.0]) as Array
		var at: Array = light.get("position", [0.0, 0.0, 0.0]) as Array
		var emitter := LightEmitter.new(str(light.get("name", "")), LightEmitter.PRIORITY_CABIN, Color(float(c[0]), float(c[1]), float(c[2])),
				BayDoors.lamp_energy(light), float(light.get("range_m", 50.0)), BayDoors.lamp_attenuation(light))
		emitter.anchor = ship
		emitter.offset = Vector3(float(at[0]), float(at[1]), float(at[2]))
		emitter.interior_only = true
		emitter.specular = BayDoors.lamp_specular(light)
		made.emitters.append(emitter)
		made._lit.append(emitter.energy)
		made._behind_door.append(doored.has(bay))
	if made.emitters.is_empty():
		made.free()
		return null
	return made


## The lamps at `level` of their strength (1 lit, 0 dark); those of the halls with no door only while `open_lit`.
func set_level(level: float, open_lit: bool = true) -> void:
	for i: int in emitters.size():
		emitters[i].energy = _lit[i] * clampf(level, 0.0, 1.0) if open_lit or _behind_door[i] else 0.0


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
