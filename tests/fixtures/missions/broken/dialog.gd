extends MissionScript
## Broken on purpose for the lint's dialog check: it says lines its dialog file lacks. It also ends with a reason held in a
## constant, and adds objectives whose failure never ends it (`home` is declared `primary: false`, `scouted` added as one).

const LOST_REASON: String = "freighter lost"


func steps() -> Array[StringName]:
	return [&"go"]


func ahead_lines() -> Array[StringName]:
	return [&"ahead_missing"]


func step_go(m: MissionApi) -> void:
	await m.say(&"control_brief")
	await m.say(&"no_such_line")
	await m.brief(&"no_such_brief", [])
	await m.say(&"control_done" if m.time_s() > 1.0 else &"also_missing")
	m.objective_add(&"home")
	m.objective_add(&"scouted", "Scout the field", false)
	m.objective_add(&"hold_on", "Hold on")
	m.end(false, LOST_REASON)
