class_name Factions
extends RefCounted
## Faction ids and the one relation query every combat system uses (architecture §15.1 D25, §15.15, §16 D30): hit
## detection (no friendly fire unless `settings.friendly_fire`), hostile-first target cycling, AI target choice and the
## HUD colours. No scene tree. The rule is data: `data/factions.json`, parsed by `FactionTable`, held here as the
## active table and loaded on the first query. Callers keep asking `relation` / `is_hostile` and do not change.
##
## With the file at its defaults the rule is M2's, checked in this order:
## 1. Same faction id -> FRIENDLY. (This includes `neutral` with itself and two identical unknown ids.)
## 2. Either side `neutral` or not a known faction -> NEUTRAL.
## 3. `earth_alliance` against `raiders` -> HOSTILE (symmetric).
## A pair the file does not list is the file's `default` (neutral); an id the file does not list is NEUTRAL to everything
## but itself. A broken file warns once and the built-in M2 rule (`FactionTable.builtin`) stays active.
##
## Tests that swap the table (`use_table`, console `relation`) call `reset()` afterwards: the table is process-wide state.

const EARTH_ALLIANCE: StringName = &"earth_alliance"
const RAIDERS: StringName = &"raiders"
const NEUTRAL: StringName = &"neutral"
## What a navigation mark (a buoy, a jumpgate, a station's bay) reads as: no faction the file lists, so nobody's enemy, whatever hunts.
const NAVIGATION: StringName = &"navigation"

enum Relation { FRIENDLY, NEUTRAL, HOSTILE }

## The faction data file (architecture §16 D30).
const TABLE_PATH: String = "res://data/factions.json"

## The colours of the contact categories (Q4: hostile red, friendly blue). A contact is drawn in its category's colour, read from
## `TargetCategories.COLORS` alone; these are its values, not a choice by relation.
const HOSTILE_COLOR: Color = Color(1.0, 0.35, 0.25)
const FRIENDLY_COLOR: Color = Color(0.45, 0.7, 1.0)
## A civilian hull that is not hostile (M7-T56): the role, not the faction, says what it is, so an Earth Alliance freighter is
## not drawn as an ally. Also a neutral of no people, and a neutral station.
const CIVILIAN_COLOR: Color = Color(1.0, 0.72, 0.3)
## A neutral people's warships and fighters, one color for every people: apart from the civilians' and from friend and foe.
const MILITARY_COLOR: Color = Color(0.82, 0.52, 1.0)
## A contact too far to identify (M5-T25): no faction colour until it is within `TargetCategories.IDENT_RANGE_M` or broadcasts.
const UNIDENTIFIED_COLOR: Color = Color(0.73, 0.73, 0.73)
## The HUD's own line work (boresight, gauges, radar sphere): green, independent of any faction.
const HUD_LINE_COLOR: Color = Color(0.55, 1.0, 0.6)

## The active table; null until the first query (or after `reset`), then loaded from `TABLE_PATH`.
static var _table: FactionTable = null
## True while a scenario's overrides sit on the table.
static var _overridden: bool = false
## The instance id of the scene that applied them, 0 for none: only that scene's exit takes them off.
static var _override_owner: int = 0


## How a ship of faction `a` regards a ship of faction `b`. Symmetric.
static func relation(a: StringName, b: StringName) -> Relation:
	return table().relation(a, b)


## True when ships of `a` and `b` may shoot each other.
static func is_hostile(a: StringName, b: StringName) -> bool:
	return relation(a, b) == Relation.HOSTILE


## True when the active table lists the faction (`earth_alliance`, `raiders` and `neutral` in the shipped file); any
## other id is "unknown" and `relation` treats it as neutral.
static func is_known(faction: StringName) -> bool:
	return table().has(faction)


## The people a side comes from (`FactionTable.people`): the faction itself but for the player's own side once somebody has
## turned on him. Data kept per people (names, callsigns, doctrine, deaths) is read by it.
static func people(faction: StringName) -> StringName:
	return table().people(faction)


## The active table, loading `TABLE_PATH` on first use. A file that does not validate warns and leaves the built-in M2 rule.
static func table() -> FactionTable:
	if _table == null:
		var error: String = load_table(TABLE_PATH)
		if not error.is_empty():
			push_warning("Factions: %s; using the built-in rule" % error)
			_table = FactionTable.builtin()
	return _table


## Replaces the active table (tests, scenarios). null is `reset`.
static func use_table(new_table: FactionTable) -> void:
	_table = new_table


## Forgets the active table, and with it every session change made through the console: the next query reloads the file.
static func reset() -> void:
	_table = null
	_overridden = false
	_override_owner = 0


## Loads and validates the file at `path`. On success it becomes the active table and "" comes back; on failure the
## active table is left as it was and the path-qualified error comes back.
static func load_table(path: String = TABLE_PATH) -> String:
	var result: Dictionary = FactionTable.load_file(path)
	if not result["ok"]:
		return String(result["error"])
	_table = result["table"]
	return ""


## Applies a scenario's relation overrides (`FactionTable.overrides_from`) on top of the file for as long as the scenario
## runs. The next call starts from the file again, so one scenario's overrides never reach the next; an empty list on a
## table nothing was overridden on changes nothing (a session's console `relation` edits stay). `owner_id` names the scene
## that runs the scenario, for `end_overrides`.
static func apply_overrides(pairs: Array[Dictionary], owner_id: int = 0) -> void:
	if _overridden:
		load_table(TABLE_PATH)
	_overridden = not pairs.is_empty()
	_override_owner = owner_id if _overridden else 0
	for pair: Dictionary in pairs:
		table().set_relation(pair["a"], pair["b"], pair["relation"])
		if bool(pair.get("open", false)):
			table().fly_own_colors(pair["a"])
			table().fly_own_colors(pair["b"])


## The scenario `owner_id` ran has ended: its overrides come off, back to the file. Overrides a later scenario applied
## stay, so a scene freed after the next one started never takes that one's away.
static func end_overrides(owner_id: int) -> void:
	if _overridden and owner_id != 0 and owner_id == _override_owner:
		apply_overrides([] as Array[Dictionary])
