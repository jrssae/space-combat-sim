extends MissionScript
## Broken on purpose for the lint's cinematics check: it plays a shot the scenario lacks.


func steps() -> Array[StringName]:
	return [&"go"]


func step_go(m: MissionApi) -> void:
	await m.cinematic(&"intro")
	await m.cinematic(&"no_such_shot")
