class_name ShotVoices
extends RefCounted
## The `AudioDirector`'s pool of 3D voices for shots, hits and events. A new sound takes an idle voice, else the one that started longest
## ago. `ShotTails` fades a ship's last shot when it fires again; a voice that is kept (`keep`) is not taken while its sound plays.

var tails: ShotTails = null

var _voices: Array[AudioStreamPlayer3D] = []
var _started: PackedInt64Array = []  # per voice: the number of the sound it plays, counting up
var _level_db: PackedFloat32Array = []  # per voice: its level before a fade
var _kept: PackedByteArray = []  # per voice: no other sound may take it while it plays
var _serial: int = 0


## Adds `count` voices to `parent`.
func _init(parent: Node, count: int, bus: StringName, range_m: float) -> void:
	tails = ShotTails.new(count)
	_started.resize(count)
	_level_db.resize(count)
	_kept.resize(count)
	for i: int in count:
		var voice := AudioStreamPlayer3D.new()
		voice.name = "Voice%d" % i
		voice.bus = bus
		voice.unit_size = SoundMix.UNIT_SIZE_M[&"shot"]
		voice.max_distance = range_m
		voice.add_to_group(WorldFrame.SHIFTABLE_GROUP)
		parent.add_child(voice)
		_voices.append(voice)


## Plays `stream` at `at`; `owner`'s last sound, if any, fades out (0: nobody's).
func play(stream: AudioStream, at: Vector3, level_db: float, unit_size_m: float, pitch: float, owner: int) -> AudioStreamPlayer3D:
	var index: int = _free()
	var voice: AudioStreamPlayer3D = _voices[index]
	_serial += 1
	_started[index] = _serial
	_kept[index] = 0
	voice.stream = stream
	voice.unit_size = unit_size_m
	voice.global_position = at
	voice.reset_physics_interpolation()  # no blend from its last sound or a rebase
	_level_db[index] = level_db
	voice.volume_db = level_db
	voice.max_db = SoundMix.most_db(level_db)
	voice.pitch_scale = pitch
	voice.play()
	tails.claim(index, owner)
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


## Lowers the fading voices and stops those whose fade ended.
func update(delta: float) -> void:
	if tails.fading_count() == 0:
		return
	for index: int in tails.step(delta):
		_voices[index].stop()
	for index: int in _voices.size():
		if tails.is_fading(index):
			_voices[index].volume_db = _level_db[index] + tails.gain_db(index)


## Voices playing now.
func active() -> int:
	var n: int = 0
	for voice: AudioStreamPlayer3D in _voices:
		n += 1 if voice.playing else 0
	return n


## Stops every voice and drops its stream, so none keeps a stream alive past the scene at quit.
func stop_all() -> void:
	for voice: AudioStreamPlayer3D in _voices:
		voice.stop()
		voice.stream = null


# The first idle voice, else the one started longest ago that is not kept.
func _free() -> int:
	var oldest: int = -1
	for i: int in _voices.size():
		if not _voices[i].playing:
			return i
		if _kept[i] == 0 and (oldest < 0 or _started[i] < _started[oldest]):
			oldest = i
	return maxi(oldest, 0)
