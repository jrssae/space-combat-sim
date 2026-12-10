extends MissionScript
## A sound mission script the lint's broken fixtures share; each fixture breaks one thing in its own scenario, script or dialog.

const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"}}


func steps() -> Array[StringName]:
	return [&"go", &"fight"]


func step_go(m: MissionApi) -> void:
	await m.say(&"control_brief")
	m.objective_add(&"reach")
	await m.until_objective(&"reach")


func step_fight(m: MissionApi) -> void:
	m.objective_add(&"raiders")
	m.note(&"GHOST", true)  # a string that names no ship: the actors check must not take it for one
	var memo: Dictionary = {"name": "GHOST", "seen": true}  # nor a "name" in a dictionary no spawn takes
	m.note(&"memo", memo)
	var names: PackedStringArray = MissionKit.names("RAIDER", 1, 2)
	for i: int in names.size():
		var spawn: Dictionary = RAIDER.duplicate(true)
		spawn["name"] = names[i]
		spawn["offset"] = [-200.0 * i, 0.0, -4000.0]
		m.spawn(spawn)
	await m.until(TriggerSpec.destroyed(names))
