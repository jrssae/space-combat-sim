class_name VortexSound
extends RefCounted
## What a jump vortex sounds like: a gate's lamps coming on, the opening, the hum while it is held open, the close, and each ship that
## goes through. The voices are the vortex's own children, so they move with it. `muted` keeps a whole opening silent (a pool lets
## only a few of a wave of points sound).
##
## It is heard as far as anything else (`SoundReach`), from the mouth's rim, and the opening the player's own ship makes or flies through
## at full level wherever the camera is. A sound that began while nobody was near enough is taken up where it is by then.

const DIR: String = "res://assets/generated/sfx_picks"
const LIGHTS: StringName = &"jumpgate_lights"
const OPEN: StringName = &"jump_point_open"
const HELD: StringName = &"jump_point_held_open"
const CLOSE: StringName = &"jump_point_close"
## By the vortex's direction: a ship that comes out of hyperspace, and one that goes in.
const PASSAGE: Array[StringName] = [&"hyperspace_leave", &"hyperspace_enter"]
const NAMES: Array[StringName] = [LIGHTS, OPEN, HELD, CLOSE, &"hyperspace_leave", &"hyperspace_enter"]
## The hum swells and dies away this fast, s.
const HELD_FADE_S: float = 0.4
## Ships of one group passing this close together are one sound, s.
const PASSAGE_GAP_S: float = 0.5
## The passages that may sound at once: a wing that strings out is heard ship by ship, none cut off by the next.
const PASSAGE_VOICES: int = 3
## A sound with less than this left is over, not one to take up again, s.
const TAIL_S: float = 0.15

## One voice: the sound it was given, how much of it has gone by, and whether it was heard at all.
class Part:
	extends RefCounted
	var voice: AudioStreamPlayer3D = null
	var sound: StringName = &""
	var gone_s: float = 0.0
	var counted: bool = false


static var _streams: Dictionary[StringName, AudioStreamWAV] = {}

## Sounds started so far, by name (tests, console).
var played: Dictionary[StringName, int] = {}

var _event: AudioStreamPlayer3D = null  # the lamps, then the opening
var _close: AudioStreamPlayer3D = null
var _held: AudioStreamPlayer3D = null
var _passes: Array[AudioStreamPlayer3D] = []  # used in turn
var _done: Dictionary[StringName, bool] = {}  # what this opening has already begun
var _parts: Array[Part] = []  # the voices with what each plays
var _vortex: JumpVortex = null
var _held_level: float = 0.0
var _own: bool = false  # the player's ship opened it or has flown through it
var _passed_at_s: float = -INF
var _shut_at_s: float = INF  # the age it was cut short at


func _init(vortex: JumpVortex) -> void:
	_vortex = vortex
	_event = _voice(vortex, "Sound")
	_close = _voice(vortex, "SoundClose")
	_held = _voice(vortex, "SoundHeld")
	for i: int in PASSAGE_VOICES:
		_passes.append(_voice(vortex, "SoundPassage%d" % i))


## A new opening begins. The last one's close rings to its end.
func begin() -> void:
	_done.clear()
	_passed_at_s = -INF
	_shut_at_s = INF
	_own = false
	for part: Part in _parts:
		if part.voice == _close:
			continue
		part.sound = &""
		part.voice.stop()


## Follows the opening to `age_s` of `timing`, `delta` after the last time; `at_gate`: the lead-in is a gate's lamps.
func follow(timing: VortexTiming, age_s: float, at_gate: bool, delta: float) -> void:
	for part: Part in _parts:
		part.gone_s += delta
	var phase: VortexTiming.Phase = timing.phase(age_s)
	if phase == VortexTiming.Phase.ACTIVATE:
		if at_gate:
			_once(_event, LIGHTS)
	elif phase < VortexTiming.Phase.CLOSING:
		_once(_event, OPEN)
	elif phase < VortexTiming.Phase.CLOSED:
		_once(_close, CLOSE)
	_hum(timing, phase, age_s)
	for part: Part in _parts:
		_hear(part)


## A ship goes through at `at` (World), `age_s` into an opening going `direction`.
func passage(at: Vector3, direction: int, age_s: float) -> void:
	if age_s - _passed_at_s < PASSAGE_GAP_S:
		return
	_passed_at_s = age_s
	var voice: AudioStreamPlayer3D = _passes.pop_front()
	_passes.append(voice)
	if voice.is_inside_tree():
		voice.global_position = at
	_begin(voice, PASSAGE[direction])


## The picture leaves it at `age_s` while it still stands open (the player is through, and the view goes to black): it is heard closing.
func shut(age_s: float) -> void:
	_shut_at_s = age_s
	_once(_close, CLOSE)


## The opening is over: the hum stops, the close rings to its end.
func stop() -> void:
	_begin(_held, &"")


## How far the opening is from whoever hears it, m: from its mouth's rim, and 0 for the player's own.
func distance_m(audio: AudioDirector) -> float:
	if audio == null or not _vortex.is_inside_tree() or _is_own(audio):
		return 0.0
	return audio.ear.distance_to(_vortex.global_position, _vortex.fit.mouth_radius_m)


# The hum under the open vortex: it starts as the funnel stands open and is gone soon after the close begins.
func _hum(timing: VortexTiming, phase: VortexTiming.Phase, age_s: float) -> void:
	_held_level = 0.0
	var part: Part = _part_of(_held)
	if phase == VortexTiming.Phase.OPEN:
		_held_level = clampf((age_s - timing.open_at_s) / HELD_FADE_S, 0.0, 1.0)
		if _shut_at_s < INF:
			_held_level = minf(_held_level, clampf(1.0 - (age_s - _shut_at_s) / HELD_FADE_S, 0.0, 1.0))
	elif phase == VortexTiming.Phase.CLOSING and part.sound != &"":
		_held_level = clampf(1.0 - (age_s - timing.close_from_s) / HELD_FADE_S, 0.0, 1.0)
	if _held_level <= 0.0:
		stop()
	elif part.sound == &"":
		_begin(_held, HELD)


func _once(voice: AudioStreamPlayer3D, sound: StringName) -> void:
	if not _done.has(sound):
		_done[sound] = true
		_begin(voice, sound)


# `voice` plays `sound` from now on (&"": nothing).
func _begin(voice: AudioStreamPlayer3D, sound: StringName) -> void:
	var part: Part = _part_of(voice)
	voice.stop()
	part.sound = sound
	part.gone_s = 0.0
	part.counted = false
	voice.stream = stream(sound) if sound != &"" else null
	_hear(part)


# Sets how loud `part` is heard. Too far off it takes no voice; back in earshot it goes on where it is by now.
func _hear(part: Part) -> void:
	var voice: AudioStreamPlayer3D = part.voice
	if voice.stream == null or not voice.is_inside_tree():
		return
	var loops: bool = part.sound == HELD
	var length_s: float = voice.stream.get_length()
	if not loops and not voice.playing and part.gone_s >= length_s - TAIL_S:
		return
	var audio: AudioDirector = AudioDirector.of(voice)
	var way_m: float = distance_m(audio)
	if not SoundReach.is_heard(way_m):
		voice.stop()
		return
	var level_db: float = SoundMix.level_db(part.sound) + (SoundReach.to_db(_held_level) if loops else 0.0)
	SoundReach.set_level(voice, level_db, way_m, audio.ear.camera_distance_to(voice.global_position) if audio != null else 0.0,
			SoundMix.UNIT_SIZE_M[&"jump_point"])
	voice.bus = AudioDirector.BUS if audio != null and _is_own(audio) else AudioBuses.WORLD
	if not voice.playing:
		voice.play(fposmod(part.gone_s, length_s))
		if not part.counted:
			part.counted = true
			played[part.sound] = int(played.get(part.sound, 0)) + 1


# Whether the player's own ship opened it or flies through it; once she has, for the rest of the opening.
func _is_own(audio: AudioDirector) -> bool:
	_own = _own or audio.ranks.flies_through(_vortex)
	return _own


func _part_of(voice: AudioStreamPlayer3D) -> Part:
	for part: Part in _parts:
		if part.voice == voice:
			return part
	return null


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


func _voice(vortex: Node3D, label: String) -> AudioStreamPlayer3D:
	var part := Part.new()
	part.voice = SoundReach.voice(vortex, label, AudioBuses.WORLD)
	_parts.append(part)
	return part.voice
