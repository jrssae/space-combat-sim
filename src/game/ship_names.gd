class_name ShipNames
extends RefCounted
## The names a hull class's ships are given (M10-T21), read from `data/ships/names.json`: a list per catalogue type (the Omegas'
## Greek names) and a prefix per faction (`EAS`, never on a civilian hull), so a scenario, mission or console spawn names a capital the same way every
## run; a ship that comes in during play takes any free one (`free_name`). A type with no list of its own may draw from a pool (M10-T109): Earth's civilians, Earth's military and one per other faction,
## each ship taking a free name by a seeded hash. A type in neither has no names here; its caller keeps its own label.

const FILE: String = "res://data/ships/names.json"

## How many times a full pool goes round, numbered, before it gives up.
const MAX_ROUNDS: int = 9
## The highest number `free_number` gives while a lower one is free.
const MOST_NUMBER: int = 99

static var _cache: Dictionary = {}


## The file's lists, read on first use: `{"prefixes": {faction: prefix}, "names": {type: [name, ...]}, "hull_numbers": {...},
## "pools": {pool: {"types", "factions", "roles", "except_roles": PackedStringArray, "prefix": bool, "names": PackedStringArray}}}`.
static func data() -> Dictionary:
	if _cache.is_empty():
		_cache = parse(FileAccess.get_file_as_string(FILE))
	return _cache


## The lists in `text`, with anything malformed dropped (a broken file names nothing rather than failing a spawn).
static func parse(text: String) -> Dictionary:
	var read: Variant = JsonFile.parse(text, FILE)["data"]
	var raw: Dictionary = read if read is Dictionary else {}
	var prefixes: Dictionary = {}
	if raw.get("prefixes") is Dictionary:
		for faction: Variant in raw["prefixes"]:
			prefixes[StringName(str(faction))] = str(raw["prefixes"][faction])
	var names: Dictionary = {}
	if raw.get("names") is Dictionary:
		for type: Variant in raw["names"]:
			var list: PackedStringArray = []
			if raw["names"][type] is Array:
				for n: Variant in raw["names"][type]:
					if n is String and not (n as String).is_empty():
						list.append(n)
			if not list.is_empty():
				names[StringName(str(type))] = list
	var numbers: Dictionary = {}
	if raw.get("hull_numbers") is Dictionary:
		for n: Variant in raw["hull_numbers"]:
			var number: String = _hull_number(raw["hull_numbers"][n])
			if not number.is_empty():
				numbers[str(n)] = number
	return {"prefixes": prefixes, "names": names, "hull_numbers": numbers, "pools": _parse_pools(raw.get("pools"), names)}


## The names a ship of `type` may carry, in order (empty when the type has none).
static func names_for(type: StringName) -> PackedStringArray:
	return (data()["names"] as Dictionary).get(type, PackedStringArray())


## The pool that names ships of `type` (of `faction` and `role`), or `&""`: none when the type has a class list. A pool that lists
## the type wins; otherwise the first, in file order, whose factions and roles take it.
static func pool_for(type: StringName, faction: StringName, role: String, lists: Dictionary = {}) -> StringName:
	var source: Dictionary = lists if not lists.is_empty() else data()
	if (source["names"] as Dictionary).has(type):
		return &""
	var pools: Dictionary = source.get("pools", {})
	for pool: StringName in pools:
		if (pools[pool]["types"] as PackedStringArray).has(String(type)):
			return pool
	for pool: StringName in pools:
		var rule: Dictionary = pools[pool]
		var roles: PackedStringArray = rule["roles"]
		if (rule["factions"] as PackedStringArray).has(String(faction)) and (roles.is_empty() or roles.has(role)) \
				and not (rule["except_roles"] as PackedStringArray).has(role):
			return pool
	return &""


## The pool for a catalogue type, by its catalogue faction and role.
static func pool_of(type: StringName) -> StringName:
	return pool_for(type, ShipCatalog.data().faction(type), ShipCatalog.entry_text(type, "role"))


## The names of `pool`, in file order (empty for an unknown pool).
static func pool_names(pool: StringName, lists: Dictionary = {}) -> PackedStringArray:
	var source: Dictionary = lists if not lists.is_empty() else data()
	var pools: Dictionary = source.get("pools", {})
	return pools[pool]["names"] if pools.has(pool) else PackedStringArray()


## Whether ships of `type` are civilian: they carry no faction's prefix, whoever they fly for (a liner is no `EAS`).
static func is_civilian(type: StringName) -> bool:
	var catalogue: ShipCatalogData = ShipCatalog.data()
	return catalogue.role(type) == &"civilian" or catalogue.is_civilian_capital(type)


## A free name for a new ship of catalogue `type` flying for `faction`, from its class list or else its pool (`pick_free`); "" when
## it has neither.
static func free_name(type: StringName, faction: StringName, seed_value: int, taken: Dictionary) -> String:
	var side: StringName = faction if not is_civilian(type) else &""
	var listed: PackedStringArray = names_for(type)
	return pick_free(pool_of(type), side, seed_value, taken) if listed.is_empty() else _free_of(listed, _prefix(data(), side), seed_value, taken)


## A name from `pool` that `taken` (bare names, as `names_in_play` gives) does not hold, for a ship flying for `faction`: the
## pool's `seed_value`th name or the next free after it, so a ship's name follows from its own seed and not from the order ships
## came in. When every name is taken a number is added ("Lyra 2"). "" for an unknown pool.
static func pick_free(pool: StringName, faction: StringName, seed_value: int, taken: Dictionary, lists: Dictionary = {}) -> String:
	var source: Dictionary = lists if not lists.is_empty() else data()
	var names: PackedStringArray = pool_names(pool, source)
	if names.is_empty():
		return ""
	return _free_of(names, _prefix(source, faction) if bool(source["pools"][pool]["prefix"]) else "", seed_value, taken)


# What stands before the name of a warship of `faction`, "" for most.
static func _prefix(source: Dictionary, faction: StringName) -> String:
	return str((source["prefixes"] as Dictionary).get(Factions.people(faction), ""))


# The `seed_value`th of `names` or the next that `taken` does not hold, behind `prefix`.
static func _free_of(names: PackedStringArray, prefix: String, seed_value: int, taken: Dictionary) -> String:
	var count: int = names.size()
	var start: int = posmod(seed_value, count)
	for round_number: int in range(1, MAX_ROUNDS + 1):
		for step: int in count:
			var chosen: String = names[(start + step) % count]
			if round_number > 1:
				chosen = "%s %d" % [chosen, round_number]
			if not taken.has(chosen):
				return chosen if prefix.is_empty() else "%s %s" % [prefix, chosen]
	return ""


## `kind` with a number for a ship of a people that gives no names (the Vorlons, the Shadows): the `seed_value`th from 1 to
## `MOST_NUMBER`, or the next that `taken` does not hold.
static func free_number(kind: String, seed_value: int, taken: Dictionary) -> String:
	for step: int in MOST_NUMBER:
		var chosen: String = "%s %d" % [kind, posmod(seed_value + step, MOST_NUMBER) + 1]
		if not taken.has(chosen):
			return chosen
	return "%s %d" % [kind, MOST_NUMBER + taken.size()]


## `display_name` without its faction's prefix ("EAS Sovereign" is Sovereign), for telling whether a name is in use.
static func bare_name(display_name: String, lists: Dictionary = {}) -> String:
	var source: Dictionary = lists if not lists.is_empty() else data()
	for faction: StringName in source["prefixes"]:
		var prefix: String = str(source["prefixes"][faction]) + " "
		if display_name.begins_with(prefix):
			return display_name.substr(prefix.length())
	return display_name


## The bare names of every ship and target in play (`tree`'s targetables), as `free_name` takes them.
static func names_in_play(tree: SceneTree) -> Dictionary:
	var taken: Dictionary = {}
	if tree == null:
		return taken
	for node: Node in tree.get_nodes_in_group(Targetable.GROUP):
		var shown: String = (node as Targetable).display_name if node is Targetable else ""
		if not shown.is_empty():
			taken[bare_name(shown)] = true
	return taken


## The `index`th name for a ship of `type` flying for `faction`: its faction's prefix (none on a civilian) and the list's name, with
## a number once the list has gone round ("EAS Agamemnon", then "EAS Agamemnon 2"); "" when the type has no names.
static func pick(type: StringName, faction: StringName, index: int, lists: Dictionary = {}) -> String:
	var source: Dictionary = lists if not lists.is_empty() else data()
	var names: PackedStringArray = (source["names"] as Dictionary).get(type, PackedStringArray())
	if names.is_empty():
		return ""
	var i: int = maxi(index, 0)
	var chosen: String = names[i % names.size()]
	@warning_ignore("integer_division")
	var round_number: int = i / names.size() + 1
	if round_number > 1:
		chosen = "%s %d" % [chosen, round_number]
	var prefix: String = _prefix(source, faction) if not is_civilian(type) else ""
	return chosen if prefix.is_empty() else "%s %s" % [prefix, chosen]


## The number painted on the hull of the ship called `display_name` ("EAS Hyperion 2" wears Hyperion's number), or "" when its name
## has none. A repeated name (the "2") keeps its number.
static func hull_number_of(display_name: String, lists: Dictionary = {}) -> String:
	var source: Dictionary = lists if not lists.is_empty() else data()
	var numbers: Dictionary = source.get("hull_numbers", {})
	var name: String = HullMarks.name_of(display_name)
	if numbers.has(name):
		return numbers[name]
	var words: PackedStringArray = name.split(" ", false)
	if words.size() > 1 and words[words.size() - 1].is_valid_int():
		return numbers.get(" ".join(words.slice(0, words.size() - 1)), "")
	return ""


# A hull number as painted: two characters, digits or capital letters (`01` to `ZZ`), from text or a plain number; "" for anything else.
static func _hull_number(raw: Variant) -> String:
	var text: String = str(int(raw)).pad_zeros(2) if raw is float or raw is int else str(raw).to_upper()
	if text.length() != 2:
		return ""
	for c: String in text:
		if not (c >= "0" and c <= "9" or c >= "A" and c <= "Z"):
			return ""
	return text


# The pools in `raw`, each with its names kept in order, once each, and without any a class list in `class_lists` already gives.
static func _parse_pools(raw: Variant, class_lists: Dictionary) -> Dictionary:
	var pools: Dictionary = {}
	if not raw is Dictionary:
		return pools
	var classed: Dictionary = {}
	for type: StringName in class_lists:
		for n: String in class_lists[type]:
			classed[n] = true
	for id: Variant in raw:
		var rule: Variant = raw[id]
		if not rule is Dictionary:
			continue
		var names: PackedStringArray = []
		for n: Variant in _strings(rule.get("names")):
			if not classed.has(n) and not names.has(n):
				names.append(n)
		if names.is_empty():
			continue
		pools[StringName(str(id))] = {"types": _strings(rule.get("types")), "factions": _strings(rule.get("factions")),
				"roles": _strings(rule.get("roles")), "except_roles": _strings(rule.get("except_roles")),
				"prefix": bool(rule.get("prefix", false)), "names": names}
	return pools


# The non-empty strings in `raw`, an Array from the file (empty for anything else).
static func _strings(raw: Variant) -> PackedStringArray:
	var out: PackedStringArray = []
	if raw is Array:
		for item: Variant in raw:
			if item is String and not (item as String).is_empty():
				out.append(item)
	return out
