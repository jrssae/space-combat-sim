class_name ShotTails
extends RefCounted
## One voice per owner, a fighter's guns or one weapon of a capital (`CapitalWeaponSounds.gun_owner`): a shot rings for its full length, but
## when the same owner fires again the previous shot's tail fades out in `FADE_S`, so rapid fire stays crisp. Pure
## bookkeeping over the `AudioDirector`'s voice slots; the director applies the gains and stops a voice whose fade ended.

## How long a cut-off tail takes to fade out, s (an eighth of a second between shots at 8 a second).
const FADE_S: float = 0.04
const SILENT_DB: float = -60.0

var _owner: PackedInt64Array  # per voice: the ship whose shot it plays, 0 for any other sound
var _left: PackedFloat32Array  # per voice: fade time left, 0 when not fading
var _length: PackedFloat32Array  # per voice: how long its fade takes in all


func _init(voices: int) -> void:
	_owner.resize(voices)
	_left.resize(voices)
	_length.resize(voices)


## A voice starts a new sound for `owner` (0: no ship). Returns the voice now fading as that ship's old tail, or -1.
func claim(voice: int, owner: int) -> int:
	_left[voice] = 0.0
	_owner[voice] = owner
	if owner == 0:
		return -1
	for i: int in _owner.size():
		if i != voice and _owner[i] == owner:
			_fade(i, FADE_S)
			return i
	return -1


## `owner`'s sound stops before its end (a beam that went off early): its voice fades out over `fade_s`. Returns the voice, or -1 when it
## has none.
func release(owner: int, fade_s: float) -> int:
	for i: int in _owner.size():
		if owner != 0 and _owner[i] == owner:
			_fade(i, fade_s)
			return i
	return -1


func is_fading(voice: int) -> bool:
	return _left[voice] > 0.0


## The fading voice's gain against its own level, dB (0 when not fading).
func gain_db(voice: int) -> float:
	if _left[voice] <= 0.0:
		return 0.0
	return maxf(linear_to_db(_left[voice] / _length[voice]), SILENT_DB)


## Advances the fades. Returns the voices whose fade ended this step (to stop).
func step(delta: float) -> PackedInt32Array:
	var ended := PackedInt32Array()
	for i: int in _left.size():
		if _left[i] > 0.0:
			_left[i] = maxf(_left[i] - delta, 0.0)
			if _left[i] == 0.0:
				ended.append(i)
	return ended


func _fade(voice: int, fade_s: float) -> void:
	_owner[voice] = 0
	_left[voice] = fade_s
	_length[voice] = fade_s


## `voice`'s sound fades out: another takes its place.
func fade(voice: int) -> void:
	_fade(voice, FADE_S)


## Voices fading now (tests, console).
func fading_count() -> int:
	var n: int = 0
	for left: float in _left:
		n += 1 if left > 0.0 else 0
	return n
