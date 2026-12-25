class_name FleetMines
extends RefCounted
## A fleet's minefields (`minefields` in its file): laid by its side ahead of its places, for a fleet that stands there already
## (`placed`); one that has only just come in has laid none. Each entry is a `MineFieldPlan` one without `faction`, in the fleet's own
## frame. The fields never lie in the way of the fleet's own warships, straight ahead or astern of them.

## The room between a field's mines and the way of a warship of its own, m.
const CLEAR_M: float = 100.0
const MAX_MINES: int = 200


## The checked `minefields` of a fleet of `faction` whose `capitals` are read, or an error string.
static func read(raw: Variant, faction: StringName, capitals: Array[Dictionary], source: String) -> Variant:
	if not raw is Array:
		return "%s: minefields must be an array" % source
	var out: Array[Dictionary] = []
	var count: int = 0
	for i: int in (raw as Array).size():
		var where: String = "%s: minefields[%d]" % [source, i]
		if not (raw as Array)[i] is Dictionary:
			return "%s must be an object" % where
		var entry: Dictionary = ((raw as Array)[i] as Dictionary).duplicate(true)
		if entry.has("faction") or entry.has("at") or entry.has("anchor"):
			return "%s: the mines are the fleet's own, laid from its middle: no faction, at or anchor" % where
		if not _has_mine(faction):
			return "%s: the %s side has no mines" % [where, faction]
		entry["faction"] = String(faction)
		var wrong: String = MineFieldPlan.problem(entry)
		if not wrong.is_empty():
			return "%s: %s" % [where, wrong]
		var rows: Array[Dictionary] = MineFieldPlan.place(entry).rows
		count += rows.size()
		var way: String = _in_the_way(rows, capitals)
		if not way.is_empty():
			return "%s lies in the way of %s" % [where, way]
		out.append(entry)
	return "%s: %d mines, at most %d" % [source, count, MAX_MINES] if count > MAX_MINES else out


## Whether `fleet` lays mines when it comes in by `arrive` for `faction`.
static func has_any(fleet: Dictionary, faction: StringName, arrive: StringName) -> bool:
	return arrive == FleetData.PLACED and not (fleet["minefields"] as Array).is_empty() and _has_mine(faction)


## Lays `group`'s fields for the side it flies for.
static func lay(world: WorldFrame, group: FleetGroup) -> void:
	for entry: Dictionary in group.fleet["minefields"]:
		var own: Dictionary = entry.duplicate()
		own["faction"] = String(group.faction)
		var rows: Array[Dictionary] = MineFieldPlan.place(own).rows
		for row: Dictionary in rows:
			row["offset"] = group.basis * (row["offset"] as Vector3)
		var field: MineField = MineField.spawn_in(world, group.at, true)
		field.build(rows)
		group.minefields.append(field)


static func _has_mine(faction: StringName) -> bool:
	return not Factions.table().mine(faction).is_empty()


# The warship in whose way, ahead or astern, one of `rows` lies, or "".
static func _in_the_way(rows: Array[Dictionary], capitals: Array[Dictionary]) -> String:
	for i: int in capitals.size():
		var size: Vector3 = FleetData.size_of(capitals[i]["type"])
		var at: Vector3 = capitals[i]["offset"]
		var way := Rect2(at.x - 0.5 * size.x, at.y - 0.5 * size.y, size.x, size.y).grow(CLEAR_M)
		for row: Dictionary in rows:
			var mine: Vector3 = row["offset"]
			if way.has_point(Vector2(mine.x, mine.y)):
				return "warship %d" % (i + 1)
	return ""
