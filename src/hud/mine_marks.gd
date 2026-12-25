class_name MineMarks
extends RefCounted
## Minefields on the HUD. The pilot knows where their own side's fields lie: each gets a mark at its middle, as a far capital does. A
## hostile field gets none; the HUD warns once the radar shows a mine of it.

## Own fields farther off than this get no mark, m.
const SEEN_M: float = 20000.0
const LABEL: String = "MINES"
const WARNING: String = "MINEFIELD %s"


## The fields of `faction` and its friends near `from`, each `{position}`, World frame.
static func gather(from: Vector3, faction: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for field: MineField in MineField.fields:
		if not is_instance_valid(field) or not field.placed or not field.is_inside_tree() or field.count() == 0:
			continue
		var at: Vector3 = field.middle()
		var side: StringName = field.faction_of(0)
		if (side == faction or Factions.relation(faction, side) == Factions.Relation.FRIENDLY) and from.distance_to(at) <= SEEN_M \
				and field.alive_count() > 0:
			out.append({"position": at})
	return out


## Adds the marks of `input.minefields` to the far capitals' (`HudFrame.capital_marks`), drawn alike.
static func compute(input: HudInput, f: HudFrame) -> void:
	for field: Dictionary in input.minefields:
		var at: Vector3 = field["position"]
		var mark := {"label": LABEL, "range_m": input.own_position.distance_to(at), "color": Factions.FRIENDLY_COLOR,
				"on_screen": true, "pos": Vector2.ZERO, "angle": 0.0}
		var shown: Dictionary = HudLayout.project(input, at)
		if bool(shown["in_front"]) and HudLayout.on_screen(input, shown["pos"]):
			mark["pos"] = shown["pos"]
		else:
			var edge: Dictionary = HudLayout.edge_arrow(input, f, at)
			mark["on_screen"] = false
			mark["pos"] = edge["pos"]
			mark["angle"] = edge["angle"]
		f.capital_marks.append(mark)


## The warning for a pilot of `faction` at `from` with hostile mines among the radar's `contacts`, or "".
static func warning(contacts: RadarContacts, faction: StringName, from: Vector3) -> String:
	if contacts == null:
		return ""
	var nearest_m: float = INF
	for k: int in range(contacts.ids.size() - 1, -1, -1):
		if contacts.ids[k] > MineField.RADAR_ID_BASE:
			break  # the mines come last
		if Factions.is_hostile(faction, contacts.faction_names[contacts.faction_ix[k]]):
			nearest_m = minf(nearest_m, from.distance_to(contacts.positions[k]))
	return WARNING % HudReadouts.range_text(nearest_m) if nearest_m < INF else ""
