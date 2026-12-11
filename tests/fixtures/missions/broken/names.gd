extends MissionScript
## For the lint's actors check: spawn names in the forms it reads (a local variable, a loop over literals) pass, and a name
## built by a function, which it cannot read, leaves the objective on it to the dry run with a note.

const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"}}


func steps() -> Array[StringName]:
	return [&"go"]


func step_go(m: MissionApi) -> void:
	await m.say(&"control_brief")
	var lead := "ESCORT"
	m.spawn({"type": "raider_fighter", "anchor": "origin", "name": lead})
	for wing: String in ["LOOP A", "LOOP B"]:
		var spawn: Dictionary = RAIDER.duplicate(true)
		spawn["name"] = wing
		m.spawn(spawn)
	m.spawn({"type": "raider_fighter", "anchor": "origin", "name": _built()})


func _built() -> String:
	return "BUILT"
