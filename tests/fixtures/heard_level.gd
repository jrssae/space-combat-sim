class_name HeardLevel
extends RefCounted
## How loud a 3D voice is at the camera, dB, worked out as Godot does: its level and its falloff from its unit size, together no more than
## its `max_db`; silent beyond its `max_distance`.


static func of(voice: AudioStreamPlayer3D, camera_m: float) -> float:
	if voice.max_distance > 0.0 and camera_m >= voice.max_distance:
		return SoundReach.SILENT_DB
	var falloff_db: float = linear_to_db(voice.unit_size / maxf(camera_m, 0.01))
	var range_db: float = linear_to_db(1.0 - camera_m / voice.max_distance) if voice.max_distance > 0.0 else 0.0
	return minf(voice.volume_db + falloff_db, voice.max_db) + range_db
