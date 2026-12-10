extends MissionScript
## A sound mission script the lint's broken fixtures share; each fixture breaks one thing in its own scenario, script or dialog.

const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"}}
const NAMES: Array[String] = ["RAIDER 1", "RAIDER 2"]


func steps() -> Array[StringName]:
	return [&"go", &"fight"]


func step_go(m: MissionApi) -> void:
	await m.say(&"control_brief")
	m.objective_add(&"reach")
	await m.until_objective(&"reach")


func step_fight(m: MissionApi) -> void:
	m.objective_add(&"raiders")
	for i: int in NAMES.size():
		var spawn: Dictionary = RAIDER.duplicate(true)
		spawn["name"] = NAMES[i]
		spawn["offset"] = [-200.0 * i, 0.0, -4000.0]
		m.spawn(spawn)
	await m.until(TriggerSpec.destroyed(NAMES))
