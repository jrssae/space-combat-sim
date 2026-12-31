class_name MissionProgress
extends RefCounted
## What the Campaign pages say of a mission's objectives (Q710), from its entry in `MissionCatalog.entries`, the objectives done in the
## runs that won it (`Career.won`), and the checkpoints reached in it. Pure. It goes by the ids of the objectives, so a text may change,
## and one added later is open until it is done.

const DOT: String = " \u00b7 "


## How many of the mission's objectives were done in a won run, and how many it has.
static func count(mission: Dictionary, done: PackedStringArray) -> Vector2i:
	var objectives: Array = mission.get("objectives", [])
	return Vector2i(objectives.filter(func(o: Dictionary) -> bool: return done.has(str(o["id"]))).size(), objectives.size())


## The mission's row in the list: its title, and for one that was won the count.
static func row_text(mission: Dictionary, won: Dictionary) -> String:
	var title: String = mission["title"]
	if not won.has(String(mission["id"])):
		return title
	var part: Vector2i = count(mission, won[String(mission["id"])])
	return title if part.y == 0 else "%s%s%d of %d objective%s" % [title, DOT, part.x, part.y, "" if part.y == 1 else "s"]


static func all_done(mission: Dictionary, won: Dictionary) -> bool:
	var part: Vector2i = count(mission, won.get(String(mission["id"]), PackedStringArray()))
	return part.x == part.y


## The objectives for the mission's own page, `{text, done}` in the mission's order. Before the first win (the debrief names them all) one
## the player has not met in any checkpoint is left out, so the page tells nothing of what is to come.
static func objectives(mission: Dictionary, won: Dictionary, reached: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var id := String(mission["id"])
	var done: PackedStringArray = won.get(id, PackedStringArray())
	for objective: Dictionary in mission.get("objectives", []):
		if won.has(id) or bool(objective.get("active", false)) or _met(str(objective["id"]), reached):
			var text: String = plain(str(objective.get("text", objective["id"])))
			out.append({"text": text if bool(objective.get("primary", true)) else text + " (optional)", "done": done.has(str(objective["id"]))})
	return out


## `text` with the mission's placeholders, which only a run fills in, as plain words: "the {civilian}" is "the civilian".
static func plain(text: String) -> String:
	return RegEx.create_from_string("\\{(\\w+)\\}").sub(text, "$1", true)


static func _met(id: String, reached: Array) -> bool:
	return reached.any(func(entry: Dictionary) -> bool:
		var world: Dictionary = (entry["checkpoint"] as Dictionary).get("world", {})
		return StringName(str((world.get("objectives", {}) as Dictionary).get(id, ObjectiveBook.HIDDEN))) != ObjectiveBook.HIDDEN)
