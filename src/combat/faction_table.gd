class_name FactionTable
extends RefCounted
## The faction relation table parsed from `data/factions.json` (architecture §16 D30). Pure: no scene tree. `Factions`
## holds the active table and answers every combat system's `relation` query through it.
##
## File shape:
##
##     {"factions":  [{"id": "earth_alliance", "name": "Earth Alliance", "style": "earthforce", "fighters": [...],
##                     "weapons": [...], "mine": "ea_mine", "battle_mine": "", "marking": "", "bell_paint": [], "transponder": "", "hunts": false}, ...],
##      "relations": [{"a": "earth_alliance", "b": "raiders", "relation": "hostile"}, ...],
##      "default":   "neutral"}
##
## The profile keys after `name` are optional and are what hulls read instead of code (M10-T02, D12.3): `style` (the
## procgen paint family), `fighters` (hull ids), `weapons` (weapon ids of `data/capitals/loadouts.json`), `mine` (the
## minefield mine's weapon id) and `battle_mine` (a hull's in-battle mine), `marking` (the livery row its ships wear, "" for
## the hull's own paint), `bell_paint` (the sRGB paint on its big ships' engine bells, `BellPaint`), `transponder` (the faction
## id its ships broadcast until they fire, "" for their own, M10-T02), `hunts` (its ships attack every craft near them that is not on
## their side, civilians too). An absent key is "", [] or false.
##
## Rule, checked in this order (M2's rule with the data behind it):
## 1. Same faction id -> FRIENDLY, always (this includes two identical unknown ids).
## 2. Either id is not listed under `factions` -> NEUTRAL.
## 3. The pair is listed under `relations` -> that relation. Pairs are symmetric: `a`/`b` order does not matter.
## 4. Either one `hunts` -> HOSTILE.
## 5. Otherwise -> `default`.
##
## `from_dict` validates everything and returns path-qualified errors (`relations[0].relation must be one of ...`);
## a broken file never produces a table, so a caller that keeps its current table is unchanged by a bad load.
## `set_relation` changes one pair in memory (the console's `relation` command); nothing here writes a file.

const RELATION_NAMES: Array[StringName] = [&"friendly", &"neutral", &"hostile"]
## Faction ids are lower_snake so they type cleanly in the console and in scenario files.
const ID_PATTERN: String = "^[a-z0-9_]{1,32}$"

# id (StringName) -> display name (String), in file order.
var _names: Dictionary = {}
# id -> {other id -> relation (int)}, symmetric: both directions are stored so a lookup allocates nothing.
var _matrix: Dictionary = {}
# id -> {"style": String, "fighters": Array[StringName], "weapons": Array[StringName], "mine", "battle_mine", "marking": String,
# "bell_paint": Color (alpha 0: none), "transponder": String, "hunts": bool}.
var _profiles: Dictionary = {}
# The listed pairs in the order they were set: {"a": StringName, "b": StringName, "relation": int}.
var _pairs: Array[Dictionary] = []
var _default: int = Factions.Relation.NEUTRAL
## Grows whenever a faction or a relation is added or changed, so a copy of the table (the native weapon rows', M4-T20)
## knows to build itself again.
var revision: int = 0
# A side that stands apart from its own people (`stand_apart`): its id, the faction it comes from, and the factions it fights or
# is an ally of beyond that faction's relations. "" for none.
var _apart: StringName = &""
var _apart_from: StringName = &""
var _apart_foes: Dictionary = {}
var _apart_friends: Dictionary = {}


## The M2 rule as a table: `earth_alliance`, `raiders` and `neutral`, the one hostile pair, default neutral. What
## `Factions` falls back to when the data file is broken; `data/factions.json` holds the same values.
static func builtin() -> FactionTable:
	var table := FactionTable.new()
	table._add_faction(Factions.EARTH_ALLIANCE, "Earth Alliance")
	table._add_faction(Factions.RAIDERS, "Raiders")
	table._add_faction(Factions.NEUTRAL, "Neutral")
	table._store_pair(Factions.EARTH_ALLIANCE, Factions.RAIDERS, Factions.Relation.HOSTILE)
	return table


## Reads and validates the file at `path` (`res://` or `user://`). Same result as `from_dict`, with `path` in the error.
static func load_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("%s: cannot open (%s)" % [path, error_string(FileAccess.get_open_error())])
	return parse(file.get_as_text(), path)


## Validates faction JSON text; `source` names it in error messages.
static func parse(text: String, source: String = "factions") -> Dictionary:
	var read: Dictionary = JsonFile.parse(text, source)
	if not read["error"].is_empty():
		return _failure(read["error"])
	var result: Dictionary = from_dict(read["data"])
	if not result["ok"]:
		result["error"] = "%s: %s" % [source, result["error"]]
	return result


## Validates already parsed data. Returns `{"ok": bool, "error": String, "table": FactionTable}`; `error` is "" when ok and
## names the JSON path of the first problem otherwise, and `table` is null on failure.
static func from_dict(data: Variant) -> Dictionary:
	if not (data is Dictionary):
		return _failure("the root must be an object")
	var root: Dictionary = data
	var table := FactionTable.new()

	var factions: Variant = root.get("factions")
	if not (factions is Array) or (factions as Array).is_empty():
		return _failure("factions must be a non-empty array")
	var id_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)
	var listed_at: Dictionary = {}  # id (String) -> "factions[i]"
	var index: int = 0
	for raw: Variant in factions as Array:
		var path: String = "factions[%d]" % index
		index += 1
		if not (raw is Dictionary):
			return _failure("%s must be an object" % path)
		var entry: Dictionary = raw
		var id: Variant = entry.get("id")
		if not (id is String) or id_pattern.search(id as String) == null:
			return _failure("%s.id must match %s, got %s" % [path, ID_PATTERN, JSON.stringify(id)])
		var display: Variant = entry.get("name")
		if not (display is String) or (display as String).strip_edges().is_empty():
			return _failure("%s.name must be a non-empty string, got %s" % [path, JSON.stringify(display)])
		if listed_at.has(id):
			return _failure("%s.id %s repeats %s.id" % [path, JSON.stringify(id), listed_at[id]])
		listed_at[id] = path
		var profile: Variant = _profile(entry, path)
		if profile is String:
			return _failure(profile as String)
		table._add_faction(StringName(id as String), display as String)
		table._profiles[StringName(id as String)] = profile

	for tid: StringName in table._profiles.keys():
		var broadcast: String = String(table._profiles[tid]["transponder"])
		if not broadcast.is_empty() and (broadcast == String(tid) or not listed_at.has(broadcast)):
			return _failure("%s.transponder must name another listed faction, got %s" % [listed_at[String(tid)], JSON.stringify(broadcast)])

	var default_name: Variant = root.get("default")
	var default_relation: int = relation_from_name(default_name)
	if default_relation < 0:
		return _failure("default must be one of %s, got %s" % [_choices(), JSON.stringify(default_name)])
	table._default = default_relation

	var relations: Variant = root.get("relations")
	if not (relations is Array):
		return _failure("relations must be an array")
	var set_at: Dictionary = {}  # sorted pair key -> "relations[i]"
	index = 0
	for raw: Variant in relations as Array:
		var path: String = "relations[%d]" % index
		index += 1
		if not (raw is Dictionary):
			return _failure("%s must be an object" % path)
		var entry: Dictionary = raw
		for side: String in ["a", "b"]:
			var id: Variant = entry.get(side)
			if not (id is String) or not listed_at.has(id):
				return _failure("%s.%s must be one of the listed faction ids (%s), got %s" % [path, side,
						", ".join(PackedStringArray(table.ids())), JSON.stringify(id)])
		var a := StringName(entry["a"] as String)
		var b := StringName(entry["b"] as String)
		if a == b:
			return _failure("%s pairs %s with itself (a faction is always friendly to itself)" % [path,
					JSON.stringify(entry["a"])])
		var rel: int = relation_from_name(entry.get("relation"))
		if rel < 0:
			return _failure("%s.relation must be one of %s, got %s" % [path, _choices(),
					JSON.stringify(entry.get("relation"))])
		var key: String = _pair_key(a, b)
		if set_at.has(key):
			return _failure("%s repeats the pair %s/%s already set by %s (pairs are symmetric)" % [path, a, b,
					set_at[key]])
		set_at[key] = path
		table._store_pair(a, b, rel)
	return {"ok": true, "error": "", "table": table}


## The `Factions.Relation` value for "friendly" / "neutral" / "hostile" (case-insensitive), or -1 for anything else.
static func relation_from_name(text: Variant) -> int:
	if not (text is String or text is StringName):
		return -1
	return RELATION_NAMES.find(StringName(String(text).to_lower()))


## "friendly" / "neutral" / "hostile".
static func relation_name(rel: int) -> StringName:
	return RELATION_NAMES[rel] if rel >= 0 and rel < RELATION_NAMES.size() else &"neutral"


## How a ship of faction `a` regards a ship of faction `b`. Symmetric.
func relation(a: StringName, b: StringName) -> Factions.Relation:
	if a == b:
		return Factions.Relation.FRIENDLY
	if not _apart.is_empty() and (a == _apart or b == _apart):
		var other: StringName = b if a == _apart else a
		if _apart_foes.has(other):
			return Factions.Relation.HOSTILE
		return Factions.Relation.FRIENDLY if _apart_friends.has(other) else relation(_apart_from, other)
	if not _names.has(a) or not _names.has(b):
		return Factions.Relation.NEUTRAL
	var row: Dictionary = _matrix[a]
	return int(row.get(b, Factions.Relation.HOSTILE if hunts(a) or hunts(b) else _default)) as Factions.Relation


## True when `id` is listed under `factions`.
func has(id: StringName) -> bool:
	return _names.has(id) or (id == _apart and not _apart.is_empty())


## Every listed faction id, in file order.
func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _names.keys():
		out.append(id)
	return out


## The listed name of a faction; an unlisted id is its own name.
func display_name(id: StringName) -> String:
	return _names.get(people(id), String(id))


## The people a side comes from: `id` itself but for a side that stands apart. What names, paint and doctrine are read by.
func people(id: StringName) -> StringName:
	return _apart_from if id == _apart and not _apart.is_empty() else id


## Makes `side` a faction of its own that comes from `from`: friendly to it, and with its relations and profile, until
## `turn_on` sets others against it. One side at a time; `ids` leaves it out. "" or why not.
func stand_apart(side: StringName, from: StringName) -> String:
	if side.is_empty() or _names.has(side):
		return "'%s' cannot stand apart" % side
	if not _names.has(from):
		return "unknown faction '%s'" % from
	revision += 1
	_apart = side
	_apart_from = from
	_apart_foes = {}
	_apart_friends = {}
	return ""


## Sets listed faction `other` against the side that stands apart, or (`on` false) back to its people's relation. "" or why not.
func turn_on(other: StringName, on: bool = true) -> String:
	if _apart.is_empty():
		return "no side stands apart"
	if not _names.has(other):
		return "unknown faction '%s'" % other
	if on != _apart_foes.has(other):
		revision += 1
		if on:
			_apart_foes[other] = true
		else:
			_apart_foes.erase(other)
	return ""


## Makes listed faction `other` an ally of the side that stands apart, unless it has turned on it, or (`on` false) puts it back to
## its people's relation. "" or why not.
func befriend(other: StringName, on: bool = true) -> String:
	if _apart.is_empty():
		return "no side stands apart"
	if not _names.has(other):
		return "unknown faction '%s'" % other
	if on != _apart_friends.has(other):
		revision += 1
		if on:
			_apart_friends[other] = true
		else:
			_apart_friends.erase(other)
	return ""


## No side stands apart any more.
func stand_together() -> void:
	if not _apart.is_empty():
		revision += 1
		_apart = &""
		_apart_from = &""
		_apart_foes = {}
		_apart_friends = {}


## The side that stands apart, "" for none, and the factions set against it.
func side_apart() -> StringName:
	return _apart


func foes_apart() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(_apart_foes.keys())
	return out


## Checks a scenario's `relations[]` (`{a, b, relation}`, the same shape as the file's, and `open`: both sides broadcast who they
## are) against this table's factions. Returns the list as {"a", "b", "relation", "open"} with StringName ids and the
## `Factions.Relation` value, or the path-qualified error.
func overrides_from(raw: Variant, where: String = "relations") -> Variant:
	if not (raw is Array):
		return "%s must be an array" % where
	var out: Array[Dictionary] = []
	var index: int = 0
	for item: Variant in raw as Array:
		var path: String = "%s[%d]" % [where, index]
		index += 1
		if not (item is Dictionary):
			return "%s must be an object" % path
		var entry: Dictionary = item
		for side: String in ["a", "b"]:
			var id: Variant = entry.get(side)
			if not (id is String) or not has(StringName(id as String)):
				return "%s.%s must be one of the listed faction ids (%s), got %s" % [path, side,
						", ".join(PackedStringArray(ids())), JSON.stringify(id)]
		if entry["a"] == entry["b"]:
			return "%s pairs %s with itself" % [path, JSON.stringify(entry["a"])]
		var rel: int = relation_from_name(entry.get("relation"))
		if rel < 0:
			return "%s.relation must be one of %s, got %s" % [path, _choices(), JSON.stringify(entry.get("relation"))]
		if not entry.get("open", false) is bool:
			return "%s.open must be true or false, got %s" % [path, JSON.stringify(entry["open"])]
		out.append({"a": StringName(entry["a"] as String), "b": StringName(entry["b"] as String), "relation": rel,
				"open": bool(entry.get("open", false))})
	return out


## The paint family of a faction's hulls ("" for none or an unlisted id).
func style(id: StringName) -> String:
	return String(_profile_of(id)["style"])


## The fighter hull ids a faction flies.
func fighters(id: StringName) -> Array[StringName]:
	return _profile_of(id)["fighters"]


## The weapon ids a faction's hulls carry (`data/capitals/loadouts.json`).
func weapons(id: StringName) -> Array[StringName]:
	return _profile_of(id)["weapons"]


## The weapon id of the faction's minefield mine, "" for none.
func mine(id: StringName) -> String:
	return String(_profile_of(id)["mine"])


## The weapon id of the mine a faction's hull lays mid-battle, "" for none.
func battle_mine(id: StringName) -> String:
	return String(_profile_of(id)["battle_mine"])


## The livery row a faction's ships wear over their hull's own paint ("" for none), as `Livery.for_faction` reads it.
func marking(id: StringName) -> String:
	return String(_profile_of(id)["marking"])


## The paint on the engine bells of a faction's big ships (the renegades' red); alpha 0 for the hull's own.
func bell_paint(id: StringName) -> Color:
	return _profile_of(id)["bell_paint"] as Color


## The faction id this faction's ships broadcast on their transponders until they commit a hostile act (the renegades pass for
## Earth Alliance, M10-T02); `&""` when they broadcast their own.
func transponder(id: StringName) -> StringName:
	return StringName(_profile_of(id)["transponder"])


## Whether the ships of faction `id` attack every craft near them that is not on their side, civilians too (the Shadows).
func hunts(id: StringName) -> bool:
	return _profiles.has(id) and bool(_profiles[id]["hunts"])


## Whether the warships of faction `id` pick civilians without guns as targets by themselves: raiders, and a people that hunts.
func preys_on_civilians(id: StringName) -> bool:
	return id == Factions.RAIDERS or hunts(id)


## Ships of faction `id` made from now on broadcast who they are: no transponder of another's.
func fly_own_colors(id: StringName) -> void:
	if has(id):
		_profiles[id]["transponder"] = ""


## The relation of a known pair that `relations` does not list, when neither hunts.
func default_relation() -> Factions.Relation:
	return _default as Factions.Relation


## The listed pairs, each {"a": StringName, "b": StringName, "relation": Factions.Relation}, in the order they were set.
func listed_pairs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pair: Dictionary in _pairs:
		out.append(pair.duplicate())
	return out


## Sets (or changes) the relation of two listed factions for as long as this table lives. Returns "" or why not.
func set_relation(a: StringName, b: StringName, rel: Factions.Relation) -> String:
	if not _names.has(a):
		return "unknown faction '%s'" % a
	if not _names.has(b):
		return "unknown faction '%s'" % b
	if a == b:
		return "a faction is always friendly to itself"
	_store_pair(a, b, rel)
	return ""


func _profile_of(id: StringName) -> Dictionary:
	if id == _apart and not _apart.is_empty():
		return _profile_of(_apart_from)
	if _profiles.has(id):
		return _profiles[id]
	var none: Array[StringName] = []
	return {"style": "", "fighters": none, "weapons": none, "mine": "", "battle_mine": "", "marking": "", "bell_paint": Color(0.0, 0.0, 0.0, 0.0), "transponder": "", "hunts": false}


# The optional profile keys of one `factions[]` entry, or the path-qualified error.
static func _profile(entry: Dictionary, path: String) -> Variant:
	var out: Dictionary = {}
	for key: String in ["style", "mine", "battle_mine", "marking", "transponder"]:
		var text: Variant = entry.get(key, "")
		if not (text is String) or ((text as String) != "" and id_regex().search(text as String) == null):
			return "%s.%s must be \"\" or match %s, got %s" % [path, key, ID_PATTERN, JSON.stringify(text)]
		out[key] = text
	if not entry.get("hunts", false) is bool:
		return "%s.hunts must be true or false, got %s" % [path, JSON.stringify(entry["hunts"])]
	out["hunts"] = bool(entry.get("hunts", false))
	var paint: Variant = entry.get("bell_paint", [])
	if not (paint is Array) or ((paint as Array).size() != 0 and (paint as Array).size() != 3):
		return "%s.bell_paint must be [] or [r, g, b], got %s" % [path, JSON.stringify(paint)]
	out["bell_paint"] = Color(0.0, 0.0, 0.0, 0.0)
	if (paint as Array).size() == 3:
		for channel: Variant in paint as Array:
			if not (channel is float or channel is int) or float(channel) < 0.0 or float(channel) > 1.0:
				return "%s.bell_paint must hold three numbers from 0 to 1, got %s" % [path, JSON.stringify(paint)]
		out["bell_paint"] = Color(float(paint[0]), float(paint[1]), float(paint[2]), 1.0)
	for key: String in ["fighters", "weapons"]:
		var list: Variant = entry.get(key, [])
		var ids: Array[StringName] = []
		if not (list is Array):
			return "%s.%s must be an array of ids" % [path, key]
		for item: Variant in list as Array:
			if not (item is String) or id_regex().search(item as String) == null:
				return "%s.%s must hold ids matching %s, got %s" % [path, key, ID_PATTERN, JSON.stringify(item)]
			ids.append(StringName(item as String))
		out[key] = ids
	return out


static func id_regex() -> RegEx:
	return RegEx.create_from_string(ID_PATTERN)


func _add_faction(id: StringName, display: String) -> void:
	revision += 1
	_names[id] = display
	_matrix[id] = {}


func _store_pair(a: StringName, b: StringName, rel: int) -> void:
	revision += 1
	(_matrix[a] as Dictionary)[b] = rel
	(_matrix[b] as Dictionary)[a] = rel
	for pair: Dictionary in _pairs:
		if (pair["a"] == a and pair["b"] == b) or (pair["a"] == b and pair["b"] == a):
			pair["relation"] = rel
			return
	_pairs.append({"a": a, "b": b, "relation": rel})


static func _pair_key(a: StringName, b: StringName) -> String:
	return "%s|%s" % [a, b] if String(a) < String(b) else "%s|%s" % [b, a]


static func _choices() -> String:
	return "|".join(PackedStringArray(RELATION_NAMES))


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "table": null}
