class_name FleetData
extends RefCounted
## Fleets as data: `data/fleets/<id>.json` holds one side's warships, their places and the wings that fly with them. This reads
## and checks a file; `FleetSpawner` puts it in space. Pure, static. Errors come back as text, as `ScenarioLoader`'s do.
##
## A file: `id` (the file's name), `name`, `text` (one line for the menu, written from inside the setting), `faction`,
## `capitals` (`type`, `offset`, `fighters`: how many of its loadout's fighters it carries, all by default) and `wings` (`type`,
## `count`, `offset`: small ships already flying) and `minefields` (`FleetMines`). Offsets are metres in the fleet's own frame: x right, y up, -z ahead.
##
## Only finished hulls of the ship catalog may serve, so a new hull joins by data alone.

const DIR: String = "res://data/fleets/"
const KEYS: Array[StringName] = [&"id", &"name", &"text", &"faction", &"capitals", &"wings", &"minefields"]
const CAPITAL_KEYS: Array[StringName] = [&"type", &"offset", &"fighters", &"out_at_once"]
const WING_KEYS: Array[StringName] = [&"type", &"count", &"offset"]
## The ways a fleet comes in (`FleetSpawner`): standing in its places, out of one jump point, or through the scene's gate.
const PLACED: StringName = &"placed"
const JUMP: StringName = &"jump"
const GATE: StringName = &"gate"
const ARRIVALS: Array[StringName] = [PLACED, JUMP, GATE]
## The most a side brings: capital ships, and small craft, those aboard counted.
const MAX_CAPITALS: int = 8
const MAX_CRAFT: int = 48
## `fighters` left out: all its loadout has.
const ALL_FIGHTERS: int = -1
## The least room between two hulls' boxes at the start, m.
const HULL_GAP_M: float = 100.0
## The least room between two ships of a wing, m; hulls longer than that keep their own length more.
const WING_GAP_M: float = 60.0
const WING_ROW: int = 4

static var _fleets: Dictionary[StringName, Dictionary] = {}
static var _sizes: Dictionary[StringName, Vector3] = {}
static var _cradles: Dictionary[StringName, int] = {}


## Every fleet file's id, in name order.
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for file: String in DirAccess.get_files_at(DIR):
		if file.ends_with(".json"):
			out.append(StringName(file.get_basename()))
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


static func exists(id: StringName) -> bool:
	return ids().has(id)


## The checked fleet `id`: `{id, name, text, faction, capitals, wings, minefields}`, or an error string. A file is read
## once; every caller gets a copy of its own.
static func load_fleet(id: StringName) -> Variant:
	if _fleets.has(id):
		return _fleets[id].duplicate(true)
	var path: String = "%s%s.json" % [DIR, id]
	if not exists(id):
		return "no fleet '%s' (%s)" % [id, ", ".join(PackedStringArray(ids()))]
	var file: Dictionary = JsonFile.load_checked(path)
	if not file["error"].is_empty():
		return file["error"]
	var made: Variant = from_data(file["data"], path)
	if made is Dictionary and (made as Dictionary)["id"] != id:
		return "%s: id must be the file's name, got '%s'" % [path, made["id"]]
	if made is Dictionary:
		_fleets[id] = made
		return _fleets[id].duplicate(true)
	return made


## A fleet's checked contents from parsed JSON, or an error string naming `source`.
static func from_data(data: Variant, source: String = "fleet") -> Variant:
	if not data is Dictionary:
		return "%s: a fleet must be an object" % source
	var root: Dictionary = data
	var stray: String = KeyCheck.problem(root, KEYS, source)
	if not stray.is_empty():
		return stray
	for key: String in ["id", "name", "text", "faction"]:
		if not root.get(key) is String or (root[key] as String).strip_edges().is_empty():
			return "%s: %s must be a non-empty string" % [source, key]
	var faction := StringName(root["faction"] as String)
	if not Factions.is_known(faction) or faction == Factions.NEUTRAL:
		return "%s: faction '%s' is not a side of data/factions.json" % [source, faction]
	var capitals: Variant = _capitals(root.get("capitals", []), source)
	if capitals is String:
		return capitals
	var wings: Variant = _wings(root.get("wings", []), source)
	if wings is String:
		return wings
	var minefields: Variant = FleetMines.read(root.get("minefields", []), faction, capitals, source)
	if minefields is String:
		return minefields
	var out: Dictionary = {"id": StringName(root["id"] as String), "name": (root["name"] as String).strip_edges(),
			"text": (root["text"] as String).strip_edges(), "faction": faction, "capitals": capitals, "wings": wings,
			"minefields": minefields}
	if (capitals as Array).is_empty() and (wings as Array).is_empty():
		return "%s: a fleet needs a ship" % source
	if craft_count(out) > MAX_CRAFT:
		return "%s: %d small craft, at most %d" % [source, craft_count(out), MAX_CRAFT]
	var close: String = overlap(out)
	return "%s: %s" % [source, close] if not close.is_empty() else out


## Every small craft the fleet brings, those aboard its carriers counted.
static func craft_count(fleet: Dictionary) -> int:
	var n: int = 0
	for entry: Dictionary in fleet["capitals"]:
		n += int(entry["fighters"]) if int(entry["fighters"]) != ALL_FIGHTERS else carried(entry["type"])
	for wing: Dictionary in fleet["wings"]:
		n += int(wing["count"])
	return n


## How many fighters a capital of `type` comes with: one a cradle for a hull that carries them outside, else its loadout's.
static func carried(type: StringName) -> int:
	var fighters: int = 0
	var launches: Dictionary = CapitalData.hull_entry(String(type)).get("launches", {}) as Dictionary
	for craft: Variant in launches:
		if ShipCatalog.entry_text(StringName(str(craft)), "role") == "fighter":
			fighters += int(launches[craft])
	return maxi(cradles(type), fighters) if fighters > 0 else 0


## How many fighters a capital of `type` holds on cradles outside its hull (0 for one that keeps them in bays).
static func cradles(type: StringName) -> int:
	if not _cradles.has(type):
		var spec: ShipSpec = _spec(type)
		if spec == null or size_of(type) == Vector3.ZERO:
			return 0
		var raw: Variant = Hardpoints.load_file(spec.hardpoints_path()).raw.get("cradles", [])
		_cradles[type] = (raw as Array).size() if raw is Array else 0
	return _cradles[type]


## The size of `type`'s hull by its asset, m: span, height, length. Zero when it is not generated.
static func size_of(type: StringName) -> Vector3:
	if not _sizes.has(type):
		var dims: Dictionary = MeshAssets.read_manifest(ShipCatalog.entry_text(type, "asset")).get("dimensions_m", {})
		var size := Vector3(float(dims.get("span", 0.0)), float(dims.get("height", 0.0)), float(dims.get("length", 0.0)))
		if size == Vector3.ZERO:
			return size
		_sizes[type] = size
	return _sizes[type]


## Which of `types` opens the fleet's jump point: the longest hull that can, by its index, or -1.
static func opener(types: Array[StringName]) -> int:
	var all: PackedInt32Array = openers(types)
	return all[0] if not all.is_empty() else -1


## Those of `types` that open jump points, by index, the longest first.
static func openers(types: Array[StringName]) -> PackedInt32Array:
	var out: Array[int] = []
	for i: int in types.size():
		var spec: ShipSpec = _spec(types[i])
		if spec != null and spec.can_open_jump_point and size_of(types[i]) != Vector3.ZERO:
			out.append(i)
	out.sort_custom(func(a: int, b: int) -> bool:
		return size_of(types[a]).z > size_of(types[b]).z if size_of(types[a]).z != size_of(types[b]).z else a < b)
	return PackedInt32Array(out)


## The places of a wing's ships round its offset, in the fleet's frame: rows of `WING_ROW` abreast, room round each hull.
static func wing_places(wing: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var count: int = wing["count"]
	var size: Vector3 = size_of(wing["type"])
	var gap: float = maxf(WING_GAP_M, 2.0 * maxf(size.x, size.z))
	for k: int in count:
		var in_row: int = mini(count - (k / WING_ROW) * WING_ROW, WING_ROW)
		out.append((wing["offset"] as Vector3) + Vector3((float(k % WING_ROW) - 0.5 * float(in_row - 1)) * gap, 0.0,
				float(k / WING_ROW) * gap))
	return out


## Every hull's box in the fleet's frame: the capitals in order, then the wings' ships.
static func boxes(fleet: Dictionary) -> Array[AABB]:
	var out: Array[AABB] = []
	for entry: Dictionary in fleet["capitals"]:
		var size: Vector3 = size_of(entry["type"])
		out.append(AABB((entry["offset"] as Vector3) - 0.5 * size, size))
	for wing: Dictionary in fleet["wings"]:
		var size: Vector3 = size_of(wing["type"])
		for place: Vector3 in wing_places(wing):
			out.append(AABB(place - 0.5 * size, size))
	return out


## Which two ships of `fleet` stand too close to each other, or "".
static func overlap(fleet: Dictionary) -> String:
	var all: Array[AABB] = boxes(fleet)
	var big: int = (fleet["capitals"] as Array).size()
	for i: int in all.size():
		for j: int in range(i + 1, all.size()):
			if all[i].grow(HULL_GAP_M if i < big else 0.0).intersects(all[j]):
				return "ships %d and %d overlap or stand under %d m apart" % [i + 1, j + 1, HULL_GAP_M]
	return ""


## What the fleet is made of, for the menu: its hulls by name, each kind once with its count.
static func roster(fleet: Dictionary) -> String:
	var counts: Dictionary[StringName, int] = {}
	for entry: Dictionary in fleet["capitals"]:
		counts[entry["type"]] = counts.get(entry["type"], 0) + 1
	var craft: Dictionary[StringName, int] = {}
	for wing: Dictionary in fleet["wings"]:
		craft[wing["type"]] = craft.get(wing["type"], 0) + int(wing["count"])
	for entry: Dictionary in fleet["capitals"]:
		var n: int = int(entry["fighters"]) if int(entry["fighters"]) != ALL_FIGHTERS else carried(entry["type"])
		if n > 0:
			var type: StringName = fighter_of(entry["type"])
			craft[type] = craft.get(type, 0) + n
	var parts: PackedStringArray = []
	for list: Dictionary[StringName, int] in [counts, craft]:
		for type: StringName in list:
			parts.append("%d %s" % [list[type], hull_name(type)])
	return ", ".join(parts)


## The fighter a capital of `type` carries, or empty.
static func fighter_of(type: StringName) -> StringName:
	for craft: Variant in CapitalData.hull_entry(String(type)).get("launches", {}) as Dictionary:
		if ShipCatalog.entry_text(StringName(str(craft)), "role") == "fighter":
			return StringName(str(craft))
	return &""


## The name a menu gives a hull: the ship list's, a wing's Starfury as the player's.
static func hull_name(type: StringName) -> String:
	if type == ShipPool.ALLY_TYPE:
		return FreeFlightShips.display_name(FreeFlightShips.DEFAULT)
	return FreeFlightShips.display_name(type) if FreeFlightShips.has(type) else ShipCatalog.entry_text(type, "name")


# The hull's numbers, a capital's too (`ShipCatalog.spec_for` knows the small ones only).
static func _spec(type: StringName) -> ShipSpec:
	return load(ShipCatalog.data().spec_path(type)) as ShipSpec if ShipCatalog.data().has(type) else null


static func _capitals(raw: Variant, source: String) -> Variant:
	if not raw is Array:
		return "%s: capitals must be an array" % source
	if (raw as Array).size() > MAX_CAPITALS:
		return "%s: %d capitals, at most %d" % [source, (raw as Array).size(), MAX_CAPITALS]
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: capitals[%d]" % [source, i]
		var entry: Variant = _entry((raw as Array)[i], CAPITAL_KEYS, [&"capital"], where)
		if entry is String:
			return entry
		var fighters: Variant = ((raw as Array)[i] as Dictionary).get("fighters", ALL_FIGHTERS)
		if not _is_whole(fighters) or int(fighters) < ALL_FIGHTERS:
			return "%s.fighters must be a whole number, 0 or more" % where
		var most: int = carried(entry["type"])
		if int(fighters) > most:
			return "%s: a %s carries %d fighters, not %d" % [where, entry["type"], most, int(fighters)]
		if cradles(entry["type"]) > 0 and int(fighters) > 0 and int(fighters) < most:
			return "%s: the cradles of a %s are all full or all empty (%d or 0)" % [where, entry["type"], most]
		entry["fighters"] = int(fighters)
		var wrong: String = out_problem((raw as Array)[i], entry["type"], where)
		if not wrong.is_empty():
			return wrong
		var line: Dictionary = (raw as Array)[i]
		if line.has("out_at_once"):
			entry["out_at_once"] = int(line["out_at_once"])
		out.append(entry)
	return out


## What is wrong with the `out_at_once` of a capital's `line` (how many of the warships on its racks may be out at once), "" when nothing is or
## it has none.
static func out_problem(line: Dictionary, type: StringName, where: String) -> String:
	if not line.has("out_at_once"):
		return ""
	var most: int = WarshipRacks.carried(type)
	if most == 0:
		return "%s: a %s carries no warships, so it has no out_at_once" % [where, type]
	var given: Variant = line["out_at_once"]
	return "" if _is_whole(given) and int(given) >= 1 and int(given) <= most else "%s.out_at_once must be a whole number from 1 to %d" % [where, most]


static func _wings(raw: Variant, source: String) -> Variant:
	if not raw is Array:
		return "%s: wings must be an array" % source
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: wings[%d]" % [source, i]
		var entry: Variant = _entry((raw as Array)[i], WING_KEYS, [&"fighter", &"civilian"], where)
		if entry is String:
			return entry
		var count: Variant = ((raw as Array)[i] as Dictionary).get("count", 1)
		if not _is_whole(count) or int(count) < 1:
			return "%s.count must be a whole number, 1 or more" % where
		entry["count"] = int(count)
		out.append(entry)
	return out


# A ship line's `{type, offset}`, its hull finished and of one of `roles`; or an error string.
static func _entry(raw: Variant, keys: Array[StringName], roles: Array[StringName], where: String) -> Variant:
	if not raw is Dictionary:
		return "%s must be an object" % where
	var stray: String = KeyCheck.problem(raw as Dictionary, keys, where)
	if not stray.is_empty():
		return stray
	var type := StringName(str((raw as Dictionary).get("type", "")))
	if not ShipCatalog.data().has(type) or not roles.has(ShipCatalog.data().role(type)):
		return "%s.type must be a %s of the ship catalog, got '%s'" % [where, " or ".join(PackedStringArray(roles)), type]
	if not ShipCatalog.data().finalized_ids().has(type):
		return "%s: the %s is not finished yet" % [where, type]
	var offset: Variant = ScenarioValues.vector3((raw as Dictionary).get("offset", [0.0, 0.0, 0.0]))
	if offset == null:
		return "%s.offset must be [x, y, z] (numbers)" % where
	return {"type": type, "offset": offset as Vector3}


static func _is_whole(value: Variant) -> bool:
	return ScenarioValues.is_number(value) and float(value) == floorf(float(value))
