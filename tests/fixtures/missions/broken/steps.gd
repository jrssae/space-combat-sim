extends MissionScript
## Broken on purpose for the lint's steps check: it lists a step it has no method for.


func steps() -> Array[StringName]:
	return [&"go", &"missing"]


func step_go(m: MissionApi) -> void:
	await m.say(&"control_brief")
