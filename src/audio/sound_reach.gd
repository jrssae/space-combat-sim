class_name SoundReach
extends RefCounted
## How far every sound in the world carries, one rule for all of them: up to `FULL_M` a source is as loud as beside the player's ship,
## from there it falls evenly to the ear, and from `SILENT_M` on it is not played at all and takes no voice. What is farther is counted
## from the source's hull or mouth, and from the player's camera or ship, whichever is nearer (`SoundEar`).
##
## Every 3D voice of the game is made by `voice` and placed by `set_level`, so a new source cannot have a range of its own. Godot's own
## falloff is left for the last few meters alone, where a sound swells as its source passes the camera (`SoundMix.UNIT_SIZE_M`).

## Up to here a sound plays at the level it has close by, m.
const FULL_M: float = 4000.0
## From here on nothing is heard, m.
const SILENT_M: float = 8000.0
## Loudness is about the 0.6th power of the amplitude, so with this power of the way left it falls by the same step every meter.
const EVEN_POWER: float = 1.0 / 0.6
const SILENT_DB: float = -80.0


## What is left of a sound's amplitude `distance_m` away, 1 to 0.
static func gain(distance_m: float) -> float:
	if distance_m <= FULL_M:
		return 1.0
	return pow(clampf((SILENT_M - distance_m) / (SILENT_M - FULL_M), 0.0, 1.0), EVEN_POWER)


## The same in dB, never under `SILENT_DB`.
static func gain_db(distance_m: float) -> float:
	return 0.0 if distance_m <= FULL_M else to_db(gain(distance_m))


static func is_heard(distance_m: float) -> bool:
	return distance_m < SILENT_M


static func to_db(amplitude: float) -> float:
	return maxf(linear_to_db(amplitude), SILENT_DB) if amplitude > 0.0 else SILENT_DB


## A 3D voice under `parent` with no range of its own.
static func voice(parent: Node, label: String, bus: StringName) -> AudioStreamPlayer3D:
	var made := AudioStreamPlayer3D.new()
	made.name = label
	made.bus = bus
	made.max_distance = 0.0
	parent.add_child(made)
	return made


## Sets how loud `node` is heard: `level_db` near by, less what the way (`distance_m`) takes. `camera_m` is how far the camera is from it:
## within `near_m` the sound swells a little (`SoundMix.most_db`), beyond it Godot's own falloff is taken back.
static func set_level(node: AudioStreamPlayer3D, level_db: float, distance_m: float, camera_m: float, near_m: float) -> void:
	node.unit_size = maxf(near_m, camera_m)
	node.volume_db = level_db + gain_db(distance_m)
	node.max_db = SoundMix.most_db(node.volume_db)
