class_name ThrustLog
extends Node
## The last seconds of the player's drive, frame by frame, kept in memory so a flash of the engines can be looked up after it was seen:
## the console's `thrustlog` writes them to a file. A child of `Main`; it runs after the plumes and the lights of the frame.
##
## A line holds the frame's number, the seconds since the log began, the frame's length, the ship, the thrust its flight step gives
## (`right`, `left`, `retro_right`, `retro_left`, after the trim), the `trim`, the level each engine shows, how many lights shine beside
## the star and their energy together, and the star's direction as the camera sees it (a glint of the hull comes with one direction).

## How many frames it keeps: 15 s at 60 a second.
const FRAMES: int = 900
const DEFAULT_PATH: String = "user://thrust_log.csv"
const COLUMNS: String = "frame,time_s,frame_ms,ship,right,left,retro_right,retro_left,trim,engines,lights,light_energy,sun_x,sun_y,sun_z"
## After everything that draws the drive.
const PRIORITY: int = 100

var services: GameServices = null

var _lines: Array[Array] = []  # a ring: `_next` is the oldest once it is full
var _next: int = 0
var _time: float = 0.0


func _init(p_services: GameServices = null) -> void:
	name = "ThrustLog"
	services = p_services
	process_priority = PRIORITY
	process_mode = Node.PROCESS_MODE_PAUSABLE  # a pause leaves what was seen before it in the log


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"thrustlog",
			"Save the last 15 seconds of the ship's thrust, frame by frame, to a file: type it right after an engine flashed",
			[ConsoleArg.string_optional(&"path")]), _cmd_save, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _process(delta: float) -> void:
	_time += delta
	if services.ship == null or services.combatant == null or not is_instance_valid(services.ship):
		return
	var out: FlightOutput = services.ship.get_flight_output()
	if out == null:
		return
	var line: Array = [Engine.get_process_frames(), _time, delta * 1000.0, services.player_type(), out.group_levels.duplicate(), out.trim,
			_shown(services.combatant.thrusters), _lights(), _sun()]
	if _lines.size() < FRAMES:
		_lines.append(line)
		return
	_lines[_next] = line
	_next = (_next + 1) % FRAMES


## How many frames are kept now.
func size() -> int:
	return _lines.size()


## The log as text: `COLUMNS`, then a line a frame, the oldest first.
func text() -> String:
	var out := PackedStringArray([COLUMNS])
	for i: int in _lines.size():
		var line: Array = _lines[(_next + i) % _lines.size()]
		var thrust: PackedFloat64Array = line[4]
		var engines := PackedStringArray()
		for level: float in line[6]:
			engines.append("%.2f" % level)
		var sun: Vector3 = line[8]
		out.append("%d,%.3f,%.1f,%s,%.3f,%.3f,%.3f,%.3f,%.3f,%s,%d,%.2f,%.3f,%.3f,%.3f" % [line[0], line[1], line[2], line[3], thrust[0],
				thrust[1], thrust[2], thrust[3], line[5], " ".join(engines), roundi((line[7] as Vector2).x), (line[7] as Vector2).y, sun.x, sun.y, sun.z])
	return "\n".join(out) + "\n"


func _cmd_save(args: Dictionary) -> ConsoleResult:
	var path: String = DEFAULT_PATH if args[&"path"] == null else String(args[&"path"])
	if _lines.is_empty():
		return ConsoleResult.failure("nothing flown yet")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ConsoleResult.failure("could not write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
	file.store_string(text())
	return ConsoleResult.line("saved %d frames, %.1f s, to %s" % [_lines.size(),
			float(_lines[_next - 1][1]) - float(_lines[_next % _lines.size()][1]), ProjectSettings.globalize_path(path)])


# The levels the ship's main engines show.
static func _shown(plumes: ThrusterVisuals) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i: int in plumes.glow_count() if plumes != null else 0:
		if plumes.nozzle_light(i) != null:
			out.append(plumes.glow_level(i))
	return out


# How many lights shine beside the star (x), and their energy together (y).
func _lights() -> Vector2:
	var out := Vector2.ZERO
	var rig: LightRig = services.space_environment.light_rig if services.space_environment != null else null
	for emitter: LightEmitter in rig.picked() if rig != null else []:
		if emitter != null:
			out += Vector2(1.0, emitter.energy)
	return out


# The star's direction in the camera's frame.
func _sun() -> Vector3:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or services.space_environment == null:
		return Vector3.ZERO
	return camera.global_basis.inverse() * services.space_environment.key_star.global_basis.z
