class_name StationCargoDoors
extends Node
## The cargo bay's doors in play (the reference Babylon 5's): two toothed leaves across the bay's room that slide sideways into its
## walls. The cargo pods' traffic waits at them (`CargoDoorGate`: blocks and pods cross only while they stand open, go into the
## back wall or come out of it only while they are shut); this node steps the doors each tick and slides the leaves each frame.
## Timing from `data/station/cargo_doors.json`. Console: command `cargodoors`, provider `cargo_doors`.

const NODE_NAME: StringName = &"StationCargoDoors"
const PROVIDER: StringName = &"cargo_doors"
const ACTIONS: Array[StringName] = [&"status", &"open", &"shut", &"auto"]

var gate: CargoDoorGate = null
var leaves: AirlockLeaves = null
## How far each leaf slides to open, metres (the manifest's).
var open_m: float = 150.0


## The doors of `station`'s cargo bay, or null when its hardpoints have none.
static func make(station: Station) -> StationCargoDoors:
	var bay: Dictionary = station.hardpoints.cargo_bay if station.hardpoints != null else {}
	var gate: CargoDoorGate = CargoDoorGate.for_bay(bay)
	if gate == null:
		return null
	var made := StationCargoDoors.new()
	made.name = String(NODE_NAME)
	made.gate = gate
	made.open_m = float(bay.get("cargo_bay_doors_open_m", made.open_m))
	made.leaves = AirlockLeaves.find(station.frame_piece, bay.get("cargo_bay_doors_across", Vector3.RIGHT) as Vector3,
			AirlockLeaves.CARGO_KINDS)
	made.leaves.tint = Vector3.ONE  # the side walls' paint at the walls' own brightness
	return made


func _ready() -> void:
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	gate.step(delta)


func _process(_delta: float) -> void:
	if leaves != null:
		leaves.set_offset(smoothstep(0.0, 1.0, gate.doors.fraction) * open_m)


## What waits at the doors now, as words.
func claims_text() -> String:
	var flags: int = gate.claims()
	var out := PackedStringArray()
	if flags & CargoDoorGate.PASS:
		out.append("to cross")
	if flags & CargoDoorGate.DOORWAY:
		out.append("in the doorway")
	if flags & CargoDoorGate.WALL:
		out.append("at the wall")
	return ", ".join(out) if not out.is_empty() else "nothing"


# --- console ----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	registry.register_provider(PROVIDER, ConsoleVars.new({
		&"state": {"get": gate.state_name, "doc": "The cargo bay's doors: open, shut, opening or closing"},
		&"open": {"get": func() -> float: return gate.doors.fraction, "doc": "How far open they stand, 0 to 1"},
		&"waiting": {"get": claims_text, "doc": "What the cargo pods' traffic has waiting at them: to cross, in the doorway, at the wall"},
		&"mode": {"get": func() -> String: return String(AirlockDoors.Mode.find_key(gate.doors.mode)).to_lower(),
				"doc": "auto (the cargo pods' traffic opens and shuts them), or held open or shut from the console"},
		&"leaves": {"get": func() -> int: return leaves.count() if leaves != null else 0, "doc": "Door leaves found on the frame"},
		&"travel": {"get": func() -> float: return open_m, "doc": "How far each leaf slides to open, m"},
	}), self)
	registry.register_command(ConsoleCommand.new(&"cargodoors",
			"The cargo bay's doors: status, open (hold them open), shut (hold them shut), auto (the cargo pods' traffic works them)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status")] as Array[ConsoleArg]), _cmd_cargodoors, self)


func _cmd_cargodoors(args: Dictionary) -> ConsoleResult:
	match StringName(args[&"action"]):
		&"open":
			gate.doors.mode = AirlockDoors.Mode.OPEN
		&"shut":
			gate.doors.mode = AirlockDoors.Mode.SHUT
		&"auto":
			gate.doors.mode = AirlockDoors.Mode.AUTO
	return ConsoleResult.line("cargo doors %s (%.0f%% open), mode %s, waiting: %s" % [gate.state_name(), 100.0 * gate.doors.fraction,
			String(AirlockDoors.Mode.find_key(gate.doors.mode)).to_lower(), claims_text()])
