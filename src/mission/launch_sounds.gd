class_name LaunchSounds
extends RefCounted
## What a launch from the Cobra bays sounds like: the doors, the launch arm and the drop, each at its bay. Bays that act
## together are one sound. `LaunchDirector` hands it every event of a launch's `LaunchSequence`.

## The sound of each step of `LaunchSequence`, and how close together two of a kind are one sound, s.
const SOUND_OF: Dictionary[String, StringName] = {"door_opening": &"cobra_bay_doors_open", "drop": &"cobra_bay_fighter_launch",
		"release": &"cobra_bay_arm_retracts", "door_closing": &"cobra_bay_doors_close"}
const GAP_S: float = 0.3


## Plays `event` of `launch` at its bay on station `s`; `launch` keeps when each sound was last heard.
static func play(services: GameServices, launch: Dictionary, event: Dictionary, s: Station) -> void:
	var sound: StringName = SOUND_OF.get(event["kind"], &"")
	if sound == &"" or services == null or services.audio == null:
		return
	var seq: LaunchSequence = launch["seq"]
	var heard: Dictionary = launch.get_or_add("heard", {})
	if seq.time_s - float(heard.get(sound, -INF)) < GAP_S:
		return
	heard[sound] = seq.time_s
	for bay: Dictionary in seq.bays:
		if bay["name"] == event["bay"]:
			var at: Vector3 = s.global_transform * (s.drum_origin + Basis(Vector3.BACK, seq.drum_angle) * (bay["door"] as Vector3))
			services.audio.play_shot(sound, at, 0.0, 1.0, hash([seq.get_instance_id(), sound]))
			return
