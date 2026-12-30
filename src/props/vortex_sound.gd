class_name VortexSound
extends RefCounted
## What a jump vortex sounds like: a gate's lamps coming on, the opening, the hum while it is held open, the close, and each ship that
## goes through. The voices are the vortex's own children, so they move with it. `muted` keeps a whole opening silent (a pool lets
## only a few of a wave of points sound).

const DIR: String = "res://assets/generated/sfx_picks"
const LIGHTS: StringName = &"jumpgate_lights"
const OPEN: StringName = &"jump_point_open"
const HELD: StringName = &"jump_point_held_open"
const CLOSE: StringName = &"jump_point_close"
## By the vortex's direction: a ship that comes out of hyperspace, and one that goes in.
const PASSAGE: Array[StringName] = [&"hyperspace_leave", &"hyperspace_enter"]
const NAMES: Array[StringName] = [LIGHTS, OPEN, HELD, CLOSE, &"hyperspace_leave", &"hyperspace_enter"]
const RANGE_M: float = 15000.0
## The hum swells and dies away this fast, s.
const HELD_FADE_S: float = 0.4
## Ships of one group passing this close together are one sound, s.
const PASSAGE_GAP_S: float = 0.5

static var _streams: Dictionary[StringName, AudioStreamWAV] = {}

## Sounds started so far, by name (tests, console).
var played: Dictionary[StringName, int] = {}

var _event: AudioStreamPlayer3D = null  # the lamps, then the opening
var _close: AudioStreamPlayer3D = null
var _held: AudioStreamPlayer3D = null
var _pass: AudioStreamPlayer3D = null
var _done: Dictionary[StringName, bool] = {}  # what this opening has already sounded
var _passed_at_s: float = -INF


func _init(vortex: Node3D) -> void:
	_event = _voice(vortex, "Sound")
	_close = _voice(vortex, "SoundClose")
	_held = _voice(vortex, "SoundHeld")
	_pass = _voice(vortex, "SoundPassage")


## A new opening begins.
func begin() -> void:
	_done.clear()
	_passed_at_s = -INF


## Follows the opening to `age_s` of `timing`; `at_gate`: the lead-in is a gate's lamps.
func follow(timing: VortexTiming, age_s: float, at_gate: bool) -> void:
	var phase: VortexTiming.Phase = timing.phase(age_s)
	if phase == VortexTiming.Phase.ACTIVATE:
		if at_gate:
			_once(_event, LIGHTS)
	elif phase < VortexTiming.Phase.CLOSING:
		_once(_event, OPEN)
	elif phase < VortexTiming.Phase.CLOSED:
		_once(_close, CLOSE)
	_hum(timing, phase, age_s)


## A ship goes through at `at` (World), `age_s` into an opening going `direction`.
func passage(at: Vector3, direction: int, age_s: float) -> void:
	if age_s - _passed_at_s < PASSAGE_GAP_S:
		return
	_passed_at_s = age_s
	if _pass.is_inside_tree():
		_pass.global_position = at
	_play(_pass, PASSAGE[direction])


## The opening is over: the hum stops, the close rings to its end.
func stop() -> void:
	_held.stop()


# The hum under the open vortex: it starts as the funnel stands open and is gone soon after the close begins.
func _hum(timing: VortexTiming, phase: VortexTiming.Phase, age_s: float) -> void:
	var level: float = 0.0
	if phase == VortexTiming.Phase.OPEN:
		level = clampf((age_s - timing.open_at_s) / HELD_FADE_S, 0.0, 1.0)
	elif phase == VortexTiming.Phase.CLOSING and _held.playing:
		level = clampf(1.0 - (age_s - timing.close_from_s) / HELD_FADE_S, 0.0, 1.0)
	if level <= 0.0:
		_held.stop()
		return
	if not _held.playing:
		_play(_held, HELD)
	_held.volume_db = SoundMix.level_db(HELD) + linear_to_db(level)


func _once(voice: AudioStreamPlayer3D, sound: StringName) -> void:
	if not _done.has(sound):
		_done[sound] = true
		_play(voice, sound)


func _play(voice: AudioStreamPlayer3D, sound: StringName) -> void:
	voice.stream = stream(sound)
	if voice.stream == null or not voice.is_inside_tree():
		return
	voice.volume_db = SoundMix.level_db(sound)
	voice.play()
	played[sound] = int(played.get(sound, 0)) + 1


## The file of `sound`, loaded once for every vortex; null (and a warning) when it is not built. The hum's loops.
static func stream(sound: StringName) -> AudioStreamWAV:
	if not _streams.has(sound):
		var path: String = DIR.path_join("%s.wav" % sound)
		var made: AudioStreamWAV = load(path) as AudioStreamWAV if ResourceLoader.exists(path) else null
		if made == null:
			push_warning("VortexSound: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
		elif sound == HELD:
			made = AudioDirector.looped(made, sound)
		_streams[sound] = made
	return _streams[sound]


static func _voice(vortex: Node3D, label: String) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = label
	voice.bus = AudioDirector.BUS
	voice.unit_size = SoundMix.UNIT_SIZE_M[&"jump_point"]
	voice.max_distance = RANGE_M
	vortex.add_child(voice)
	return voice
