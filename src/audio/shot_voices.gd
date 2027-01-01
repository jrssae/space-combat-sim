class_name ShotVoices
extends RefCounted
## The `AudioDirector`'s pool of 3D voices for shots, hits and events. At most `count` sound at once, and `SPARES` more fade out: a voice
## that has to go does so in `ShotTails.FADE_S`, never with a click. When all are taken a new sound gets the place of the least important
## one, if it matters more (`rank`, lower first: the player's own, then what the player fights, then the nearest); of two alike the newer
## plays. `ShotTails` fades a ship's last shot when it fires again; a voice that is kept (`keep`) is not taken while its sound plays.
##
## Each frame every voice gets its level by the way to it (`SoundReach`), and those of a crowd (`SoundCrowd`) by how many they are.

## Voices only for what is fading out.
const SPARES: int = 8
## The rank of the player's own sounds, and what a sound of the player's target or attacker is worth, m nearer.
const OWN_RANK: float = -1.0e6
const FOE_NEARER_M: float = 10000.0

## The crowds a sound may belong to: none (the player's own, a blast), the small guns and hits, or the capitals' weapons. Each counts its own,
## so a squadron does not make a cruiser's guns small.
enum Crowd { NONE, SMALL, BIG }

var tails: ShotTails = null
## One a `Crowd`; the first stays at 0.
var crowds: Array[SoundCrowd] = [SoundCrowd.new(), SoundCrowd.new(), SoundCrowd.new()]
## How far the way to a sound is (`SoundEar`).
var ear: SoundEar = null

var _count: int = 0
var _voices: Array[AudioStreamPlayer3D] = []
var _started: PackedInt64Array = []  # per voice: the number of the sound it plays, counting up
var _level_db: PackedFloat32Array = []  # per voice: its level near by, before a fade
var _near_m: PackedFloat32Array = []  # per voice: within this it swells
var _rank: PackedFloat64Array = []  # per voice: how much its sound matters, lower first
var _crowd: PackedByteArray = []  # per voice: its `Crowd`
var _way_m: PackedFloat32Array = []  # per voice: how far its sound is, this frame
var _kept: PackedByteArray = []  # per voice: no other sound may take it while it plays
var _serial: int = 0


## Adds the voices for `count` sounds at once to `parent`.
func _init(parent: Node, count: int, bus: StringName, p_ear: SoundEar) -> void:
	ear = p_ear
	_count = count
	var all: int = count + SPARES
	tails = ShotTails.new(all)
	_started.resize(all)
	_level_db.resize(all)
	_near_m.resize(all)
	_rank.resize(all)
	_way_m.resize(all)
	_crowd.resize(all)
	_kept.resize(all)
	for i: int in all:
		var voice: AudioStreamPlayer3D = SoundReach.voice(parent, "Voice%d" % i, bus)
		voice.add_to_group(WorldFrame.SHIFTABLE_GROUP)
		_voices.append(voice)


## Plays `stream` at `at` on `bus`; `owner`'s last sound, if any, fades out (0: nobody's). Null when all voices play what matters more.
func play(stream: AudioStream, at: Vector3, level_db: float, near_m: float, pitch: float, owner: int, rank: float = 0.0,
		bus: StringName = AudioBuses.SFX, crowd: Crowd = Crowd.NONE) -> AudioStreamPlayer3D:
	if owner != 0:
		tails.release(owner, ShotTails.FADE_S)  # its place is free
	if not _make_room(rank):
		return null
	var index: int = _free()
	var voice: AudioStreamPlayer3D = _voices[index]
	_serial += 1
	_started[index] = _serial
	_kept[index] = 0
	_rank[index] = rank
	_crowd[index] = crowd
	_level_db[index] = level_db
	_near_m[index] = near_m
	voice.stream = stream
	voice.bus = bus
	voice.global_position = at
	voice.reset_physics_interpolation()  # no blend from its last sound or a rebase
	tails.claim(index, owner)
	_way_m[index] = ear.distance_to(at)
	_set_level(index, at)
	voice.pitch_scale = pitch
	voice.play()
	return voice


## No other sound takes `voice` for as long as it plays the one it has now.
func keep(voice: AudioStreamPlayer3D) -> void:
	_kept[_voices.find(voice)] = 1


## Whether `voice` still plays the sound it was kept for.
func is_kept(voice: AudioStreamPlayer3D) -> bool:
	return _kept[_voices.find(voice)] == 1


## Fades out what `owner` is playing now over `fade_s` (a beam that went off before its sound's end).
func fade_out(owner: int, fade_s: float) -> void:
	var index: int = tails.release(owner, fade_s)
	if index >= 0:
		_kept[index] = 0


## Each frame: stops the voices whose fade ended and sets the others' levels.
func update(delta: float) -> void:
	for index: int in tails.step(delta):
		_voices[index].stop()
	var playing: Array[int] = []
	var places: PackedVector3Array = []
	for index: int in _voices.size():
		if not _voices[index].playing:
			continue
		var at: Vector3 = _voices[index].global_position
		_way_m[index] = ear.distance_to(at)
		playing.append(index)
		places.append(at)
		if _crowd[index] != Crowd.NONE and not tails.is_fading(index):
			crowds[_crowd[index]].hear(SoundReach.gain(_way_m[index]))
	for kind: Crowd in [Crowd.SMALL, Crowd.BIG]:
		crowds[kind].step(delta)
	for i: int in playing.size():
		_set_level(playing[i], places[i])


## Voices playing now, those fading out not counted.
func active() -> int:
	var n: int = 0
	for i: int in _voices.size():
		n += 1 if _voices[i].playing and not tails.is_fading(i) else 0
	return n


## All its voices (tests).
func all() -> Array[AudioStreamPlayer3D]:
	return _voices


## Stops every voice and drops its stream, so none keeps a stream alive past the scene at quit.
func stop_all() -> void:
	for voice: AudioStreamPlayer3D in _voices:
		voice.stop()
		voice.stream = null


func _set_level(index: int, at: Vector3) -> void:
	SoundReach.set_level(_voices[index], _level_db[index] + tails.gain_db(index) + crowds[_crowd[index]].level_db,
			_way_m[index], ear.camera_distance_to(at), _near_m[index])


# Whether a sound of `rank` may play: with every place taken the least important one, the oldest of those alike, fades out for it.
func _make_room(rank: float) -> bool:
	var sounding: int = 0
	var least: int = -1
	for i: int in _voices.size():
		if not _voices[i].playing or tails.is_fading(i):
			continue
		sounding += 1
		if _kept[i] == 0 and (least < 0 or _rank[i] > _rank[least] or (_rank[i] == _rank[least] and _started[i] < _started[least])):
			least = i
	if sounding < _count:
		return true
	if least < 0 or _rank[least] < rank:
		return false
	tails.fade(least)
	return true


# An idle voice, else the one that has faded the most.
func _free() -> int:
	var softest: int = -1
	for i: int in _voices.size():
		if not _voices[i].playing:
			return i
		if tails.is_fading(i) and (softest < 0 or tails.gain_db(i) < tails.gain_db(softest)):
			softest = i
	return maxi(softest, 0)
