extends MissionScript
## Broken on purpose for the lint's words check: every word below is misspelled.

const RAIDER: Dictionary = {"type": "raider_fightr", "anchor": "origin",
		"behaviour": {"type": "a1", "profile": "raidr", "orders": "atack"}}
const WING: Dictionary = {"formation": "wedgie"}


func steps() -> Array[StringName]:
	return [&"go"]


func step_go(m: MissionApi) -> void:
	m.spawn(RAIDER)
	await m.until(TriggerSpec.fact(&"gate_jump", 1.0))
	await m.player_did(&"fier")
