extends MissionScript
## Broken on purpose for the lint's words check: every word below is misspelled, and the behaviour blocks come in each form a
## script writes them.

const RAIDER: Dictionary = {"type": "raider_fightr", "anchor": "origin",
		"behaviour": {"type": "a1", "profile": "raidr", "orders": "atack"}}
const WING: Dictionary = {"formation": "wedgie"}
const PATROL: Dictionary = {"type": "raider_fighter", "behaviour": {"profile": "raider", "type": "ak"}}
const GUARD: Dictionary = {"type": "raider_fighter", "behaviour": {
		"type": "al"}}
## A behaviour block kept apart: its known type is not taken for a ship type.
const IDLE: Dictionary = {"type": "idle"}
## A behaviour block kept apart and used as one: its type is read as a behaviour's.
const AI: Dictionary = {"type": "aii"}


func steps() -> Array[StringName]:
	return [&"go"]


func step_go(m: MissionApi) -> void:
	m.spawn(RAIDER)
	m.spawn({"type": "idle", "anchor": "origin", "behaviour": AI})
	var spawn: Dictionary = RAIDER.duplicate(true)
	spawn["behaviour"] = {"type": "aj"}
	await m.until(TriggerSpec.fact(&"gate_jump", 1.0))
	await m.player_did(&"fier")
