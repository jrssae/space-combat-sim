class_name AiProfileDoc
extends RefCounted
## `docs/catalogue/ai-profiles.md`: the pilot profiles of `AiProfile.PATHS` as a table a mission author reads instead of the
## resources. `scripts/gen_catalogue_docs.sh` writes it; `test_catalogue_docs.gd` fails while the committed page is stale.
## `render` is pure; `rows` reads the resources and the ship catalogue.

const OUT_PATH: String = "res://docs/catalogue/ai-profiles.md"
const COLUMNS: Array[String] = ["id", "flown_by", "weights", "retreat", "cruise", "aim", "skill", "aggr", "flags", "fire_range",
		"circle"]
const HEADERS: Array[String] = ["id", "flown by (catalogue types)", "behaviour weights", "retreat", "cruise m/s", "aim error deg",
		"skill", "aggression", "flags", "fire range m", "circles at m"]


## One row per profile in `AiProfile.PATHS` order, every value already text.
static func rows(data: ShipCatalogData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: StringName in AiProfile.PATHS:
		var p: AiProfile = AiProfile.load_named(id)
		if p == null:
			continue
		var users: PackedStringArray = []
		for type_id: StringName in data.ids():
			if data.text(type_id, "ai_profile") == String(id):
				users.append("`%s`" % type_id)
		var weights: PackedStringArray = []
		var names: PackedStringArray = []
		for key: StringName in p.weights:
			names.append(String(key))
		names.sort()
		for key: String in names:
			weights.append("%s %s" % [key, _num(p.weights[StringName(key)])])
		var retreat: String = "hull < %s" % _num(p.retreat_below)
		if p.retreat_within_m > 0.0:
			retreat += " or hostile < %s m" % _num(p.retreat_within_m)
		var flags: PackedStringArray = []
		if not p.fires:
			flags.append("never fires")
		if not p.slashing:
			flags.append("no slashing pass")
		if p.idle_hold:
			flags.append("idle holds")
		if p.fight_odds > 0:
			flags.append("fights back vs <= %d" % p.fight_odds)
		out.append({"id": String(id), "flown_by": ", ".join(users) if not users.is_empty() else "scenarios only",
				"weights": ", ".join(weights), "retreat": retreat, "cruise": _num(p.cruise_mps), "aim": _num(p.aim_error_deg),
				"skill": _num(p.skill), "aggr": _num(p.aggression), "flags": ", ".join(flags),
				"fire_range": _num(p.tactics.fire_range_m) if p.tactics != null else "-",
				"circle": "%s to %s" % [_num(p.tactics.circle_near_m), _num(p.tactics.circle_far_m)] if p.tactics != null else "-"})
	return out


## The page for `rows`.
static func render(p_rows: Array[Dictionary]) -> String:
	var lines: PackedStringArray = [
		"# AI profiles",
		"",
		"Generated from `AiProfile.PATHS`, the resources in `assets/ai/` and the ship catalogue by `AiProfileDoc`. Do not edit by",
		"hand: run `scripts/gen_catalogue_docs.sh`. `tests/unit/test_catalogue_docs.gd` fails while this page is stale.",
		"",
		"A scenario or script names a profile in `behaviour: {\"type\": \"ai\", \"profile\": \"<id>\"}`; a type with no profile of its own",
		"flies the one its catalogue entry names. Weights are 0..1 (an unnamed behaviour weighs 1). Skill and aggression are the",
		"defaults a spawn may override (`AiTemperament`). The fire range and the circle are the attack's gun-run numbers (`RaiderTactics`).",
		"How the numbers are used is in `AiPilot`; a new profile is a `.tres` in `assets/ai/` plus a `PATHS` entry.",
		"",
	]
	var cols: Array[String] = COLUMNS
	lines.append("| %s |" % " | ".join(HEADERS))
	lines.append("|%s" % "---|".repeat(HEADERS.size()))
	for row: Dictionary in p_rows:
		var cells: PackedStringArray = []
		for key: String in cols:
			var cell: String = str(row.get(key, ""))
			cells.append("`%s`" % cell if key == "id" else (cell if not cell.is_empty() else "-"))
		lines.append("| %s |" % " | ".join(cells))
	return "\n".join(lines) + "\n"


static func _num(value: float) -> String:
	return String.num(value, 3)
