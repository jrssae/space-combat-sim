class_name BalanceFights
extends RefCounted
## The balance fights as data (`fights.json`): reads and checks the rows, and judges the results of a row's seeds against its bar.
## `BalanceFightRunner` flies them, `scripts/balance_fights.sh` starts it. Pure, static.

const PATH: String = "res://tests/balance/fights.json"
const KEYS: Array[StringName] = [&"id", &"title", &"a", &"b", &"fleets", &"scenario", &"start", &"seeds", &"limit_s", &"speed", &"bar", &"proposed", &"waits", &"joined"]
const SIDE_KEYS: Array[StringName] = [&"faction", &"capitals", &"wings", &"press", &"wings_decide", &"station", &"guns_off", &"pods_open"]
const START_KEYS: Array[StringName] = [&"gap_m", &"facing", &"station", &"range_m", &"engage_share"]
const BAR_KEYS: Array[StringName] = [&"wins_a", &"wins_b", &"most"]
const STATION_SIDES: Array[StringName] = [&"ahead", &"abeam", &"astern", &"over"]
## What a seed's result is measured by (`BalanceFightRunner`); -1 stands for "never happened".
const MEASURES: Array[StringName] = [&"time_s", &"winner_hull", &"hull_a", &"hull_b", &"off_a_s", &"off_b_s", &"half_a_s", &"half_b_s",
		&"small_lost_a", &"small_lost_b", &"civilians_lost_a", &"civilians_lost_b", &"away_a", &"away_b"]
const SEEDS: Array[int] = [1, 2, 3, 4, 5]
const LIMIT_S: float = 900.0
const SPEED: int = 8
## How far off a bystander waits, m: out of sight, and near enough for real bodies.
const OUT_OF_THE_WAY_M: float = 40000.0
## By seed: how far apart the sides start, m, and each one's bow off the line to the other, degrees to the right (a, b).
const STARTS: Array[Vector3] = [Vector3(3000, 90, 90), Vector3(3000, 0, 0), Vector3(4500, 60, -120), Vector3(6000, -30, 90), Vector3(8000, 0, 45),
		Vector3(4000, 180, 30), Vector3(5000, -90, 0), Vector3(7000, 120, -60), Vector3(3500, 30, 180), Vector3(5500, 45, -45)]


## Every row of the file, checked: `Array[Dictionary]`, or what is wrong with it.
static func read(path: String = PATH) -> Variant:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not (data as Dictionary).get("fights") is Array:
		return "%s: no fights" % path
	var out: Array[Dictionary] = []
	var ids: Dictionary = {}
	for raw: Variant in data["fights"]:
		var why: String = problem(raw)
		if why.is_empty() and ids.has(raw["id"]):
			why = "%s: twice" % raw["id"]
		if not why.is_empty():
			return why
		ids[raw["id"]] = true
		out.append(raw as Dictionary)
	return out


## What is wrong with one row, or "".
static func problem(raw: Variant) -> String:
	if not raw is Dictionary or String((raw as Dictionary).get("id", "")).is_empty():
		return "a fight needs an id"
	var row: Dictionary = raw
	var id: String = row["id"]
	var why: String = KeyCheck.problem(row, KEYS, id)
	why = KeyCheck.problem(row.get("start", {}), START_KEYS, id + ".start") if why.is_empty() else why
	why = KeyCheck.problem(row.get("bar", {}), BAR_KEYS, id + ".bar") if why.is_empty() else why
	why = KeyCheck.problem((row.get("bar", {}) as Dictionary).get("most", {}), MEASURES, id + ".bar.most") if why.is_empty() else why
	if not why.is_empty():
		return why
	if row.has("waits"):
		return ""  # its ship is not in the game yet
	if row.has("fleets"):
		for fleet: Variant in row["fleets"]:
			if not FleetData.exists(StringName(str(fleet))):
				return "%s: no fleet '%s'" % [id, fleet]
		return ""
	for key: String in ["a", "b"]:
		why = _side_problem(row.get(key, {}), "%s.%s" % [id, key], row.has("scenario"))
		if not why.is_empty():
			return why
	if row["a"]["faction"] == row["b"]["faction"]:
		return "%s: both sides fly for %s" % [id, row["a"]["faction"]]
	return ""


static func _side_problem(side: Dictionary, where: String, by_scenario: bool) -> String:
	var why: String = KeyCheck.problem(side, SIDE_KEYS, where)
	if not why.is_empty():
		return why
	if not Factions.is_known(StringName(str(side.get("faction", "")))):
		return "%s: no faction '%s'" % [where, side.get("faction", "")]
	for line: Dictionary in side.get("capitals", []) + side.get("wings", []):
		var type := StringName(str(line.get("type", "")))
		if not (ShipCatalog.data().finalized_ids().has(type) or ShipCatalog.stays_put(type)) or int(line.get("count", 0)) < 1:
			return "%s: no such finished ships: %s" % [where, line]
	if not by_scenario and not side.has("station") and not side.has("capitals") and not side.has("wings"):
		return "%s: no ships" % where
	return ""


static func seeds_of(row: Dictionary) -> Array[int]:
	var out: Array[int] = []
	out.assign(row.get("seeds", SEEDS))
	return out


## The result rows of one fight against its bar: `{met, checks}`, each check a line of text; a fight without a bar has none and meets it.
static func judge(bar: Dictionary, results: Array[Dictionary]) -> Dictionary:
	var checks := PackedStringArray()
	var met: bool = not results.is_empty()
	for side: String in ["a", "b"]:
		if not bar.has("wins_" + side):
			continue
		var wins: int = results.filter(func(r: Dictionary) -> bool: return r["winner"] == side).size()
		var ok: bool = _within(float(wins) / maxf(results.size(), 1.0), bar["wins_" + side])
		checks.append("%s wins %d of %d%s" % [side, wins, results.size(), "" if ok else " (miss)"])
		met = met and ok
	var most: Dictionary = bar.get("most", {})
	for key: String in most:
		var kept: int = results.filter(func(r: Dictionary) -> bool: return _within(float(r[key]), most[key])).size()
		var ok: bool = 2 * kept > results.size()
		checks.append("%s in %s: %d of %d%s" % [key, most[key], kept, results.size(), "" if ok else " (miss)"])
		met = met and ok
	return {"met": met, "checks": checks}


static func _within(value: float, span: Array) -> bool:
	return value >= float(span[0]) - 1e-6 and value <= float(span[1]) + 1e-6


## Makes the player a bystander nobody can hurt. In a fight with a scenario of its own, where it is on a side, it goes `OUT_OF_THE_WAY_M`
## off, or the pilots would shoot at it.
static func set_aside(main: Main, has_scenario: bool) -> void:
	main.combatant.damageable.invulnerable = true
	if has_scenario:
		main.ship.reset_to(Transform3D(Basis.IDENTITY, main.ship.global_position + Vector3.UP * OUT_OF_THE_WAY_M))
