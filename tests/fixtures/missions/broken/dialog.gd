extends MissionScript
## Broken on purpose for the lint's dialog check: it says lines its dialog file lacks.


func steps() -> Array[StringName]:
	return [&"go"]


func step_go(m: MissionApi) -> void:
	await m.say(&"control_brief")
	await m.say(&"no_such_line")
	await m.say(&"control_done" if m.time_s() > 1.0 else &"also_missing")
