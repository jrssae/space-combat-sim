class_name BayLights
extends Node
## The station bays' red lamps (M7-T25, M7-T32): the show's metallic grey walls read red-lit. A `LightEmitter` at each of the
## manifest's `main_docking_bay_red_*` lights (down the docking bay's mouth, on its axis, so the drum's turn does not move them) and
## `cargo_bay_red_*` lights (in the cargo bay's compartment) enters the `LightRig`'s competition for its slots like any emitter: the
## bays lie some 340 m apart, so only the near bay's two win slots, and at range they lose them and the walls keep only their faint
## baked red. T18 lights the station's other lights from the same list. Console: provider `bay_lights`.
##
## A craft in the docking bay is out of the sun's light, and those two reach little of the bay, so it has lamps of its own
## (`craft_lamps`): pairs down the bay, high on one side and low on the other, that light craft alone (`LightEmitter.craft_only`)
## and so leave the walls and the hull as they are. A pair takes slots only while a craft is near it. The first pair's reach is
## short, so a ship's red fades as it flies out through the mouth.

const PROVIDER: StringName = &"bay_lights"
## The light hardpoints lit here, by name.
const PREFIXES: Array[String] = ["main_docking_bay_red_", "cargo_bay_red_"]
const ENERGY: float = 3.5
const RANGE_M: float = 55.0
const ATTENUATION: float = 1.2
## The craft lamps: how far in from the mouth the first pair hangs and how far apart the pairs are, their reach (the first pair's
## is short, so its light is nearly gone at the mouth), where in the bay's half cross-section they hang, and their light. No
## attenuation: nearly even over most of the reach, then smoothly out at its end.
const CRAFT_FIRST_M: float = 35.0
const CRAFT_FIRST_REACH_M: float = 50.0
const CRAFT_STEP_M: float = 100.0
const CRAFT_REACH_M: float = 90.0
const CRAFT_ACROSS_SHARE: float = 0.35
const CRAFT_UP_SHARE: float = 0.55
const CRAFT_ENERGY: float = 7.0
const CRAFT_SPECULAR: float = 0.25
const CRAFT_COLOR := Color(1.0, 0.28, 0.2)
## The most the first pair's reach runs out past the mouth (it lights only craft, so no hull or wall out there).
const MOUTH_SPILL_M: float = 15.0
## A long hull is lit from a pair its middle is this far out of reach of.
const CRAFT_SLACK_M: float = 60.0

var emitters: Array[LightEmitter] = []
var craft_lamps: Array[LightEmitter] = []
## Off when the station has lost its power.
var powered: bool = true
var _rig: LightRig = null
var _station: Station = null
var _mouth: Vector3 = Vector3.ZERO  # in the station's frame
var _inward: Vector3 = Vector3.BACK
var _depths: PackedFloat32Array = []  # each craft lamp's, m in from the mouth


## The lamps of `station`'s bays, or null when its hardpoints list none.
static func make(station: Station) -> BayLights:
	var made := BayLights.new()
	made.name = "BayLights"
	for light: Dictionary in station.hardpoints.lights if station.hardpoints != null else []:
		var name: String = str(light.get("name", ""))
		if not PREFIXES.any(func(prefix: String) -> bool: return name.begins_with(prefix)):
			continue
		var emitter := LightEmitter.new(name, LightEmitter.PRIORITY_CABIN, light.get("colour", Color.RED) as Color, ENERGY, RANGE_M,
				ATTENUATION)
		emitter.anchor = station
		var at: Vector3 = light["position"]
		emitter.offset = at + (station.drum_origin if str(light.get("body", "")) == StationHardpoints.DRUM else Vector3.ZERO)
		made.emitters.append(emitter)
	if made.emitters.is_empty():
		made.free()
		return null
	made._station = station
	made._make_craft_lamps(station)
	return made


# The pairs of lamps for the craft, on the drum so they turn with the bay. None for a station without a docking bay.
func _make_craft_lamps(station: Station) -> void:
	var bay: Dictionary = station.hardpoints.main_docking_bay
	if not bay.has("main_docking_bay_mouth") or not bay.has("main_docking_bay_airlock") or station.drum_pivot == null:
		return
	var mouth: Vector3 = bay["main_docking_bay_mouth"]
	var deep: Vector3 = (bay["main_docking_bay_airlock"] as Vector3) - mouth
	_inward = deep.normalized()
	_mouth = mouth + station.drum_origin
	var up: Vector3 = (bay.get("up", Vector3.UP) as Vector3).normalized()
	var half: Vector2 = bay.get("main_docking_bay_clear_half_m", Vector2(40.0, 20.0))
	var corner: Vector3 = _inward.cross(up).normalized() * half.x * CRAFT_ACROSS_SHARE + up * half.y * CRAFT_UP_SHARE
	var depths: PackedFloat32Array = []
	var depth: float = CRAFT_FIRST_M
	while depth < deep.length() - 0.5 * CRAFT_STEP_M:
		depths.append(depth)
		depth += CRAFT_STEP_M
	depths.append(deep.length())  # the far end, where a ship lies before it is taken in or flies out
	for i: int in depths.size():
		for side: float in [1.0, -1.0]:
			var lamp := LightEmitter.new("main_docking_bay_craft_%d" % (craft_lamps.size() + 1), LightEmitter.PRIORITY_CABIN,
					CRAFT_COLOR, 0.0, CRAFT_FIRST_REACH_M if i == 0 else CRAFT_REACH_M, 0.0)
			lamp.craft_only = true
			lamp.specular = CRAFT_SPECULAR
			lamp.anchor = station.drum_pivot
			lamp.offset = mouth + _inward * depths[i] + corner * side
			craft_lamps.append(lamp)
			_depths.append(depths[i])


# A craft lamp is lit while a craft in the bay is near its depth.
func _process(_delta: float) -> void:
	if craft_lamps.is_empty():
		return
	var zones := _station.get_node_or_null(^"InteriorZones") as InteriorZones
	var craft: PackedFloat32Array = []
	if powered and zones != null:
		for ship: Ship in zones.docking_craft():
			craft.append((_station.to_local(ship.global_position) - _mouth).dot(_inward))
	for i: int in craft_lamps.size():
		var near: bool = false
		for at: float in craft:
			near = near or absf(at - _depths[i]) < craft_lamps[i].omni_range + CRAFT_SLACK_M
		craft_lamps[i].energy = CRAFT_ENERGY if near else 0.0


func _ready() -> void:
	_rig = LightRig.of(self)
	if _rig != null:
		for emitter: LightEmitter in emitters + craft_lamps:
			_rig.add_emitter(emitter)
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"lamps": {"get": func() -> int: return emitters.size(), "doc": "The bays' red lamps (the docking bay's mouth, the cargo bay)"},
		&"lit": {"get": _lit, "doc": "Of them, holding one of the light rig's slots now"},
		&"craft_lamps_lit": {"get": _craft_lit, "doc": "The docking bay's lamps for craft that are on now (a craft is near)"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _rig != null and is_instance_valid(_rig):
		for emitter: LightEmitter in emitters + craft_lamps:
			_rig.remove_emitter(emitter)
	_rig = null


func _lit() -> int:
	if _rig == null or not is_instance_valid(_rig):
		return 0
	var n: int = 0
	for emitter: LightEmitter in _rig.picked():
		n += 1 if emitter != null and emitters.has(emitter) else 0
	return n


func _craft_lit() -> int:
	return craft_lamps.filter(func(lamp: LightEmitter) -> bool: return lamp.energy > 0.0).size()
