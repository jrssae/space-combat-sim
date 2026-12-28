class_name ShipCatalogData
extends RefCounted
## The ship catalogue file (`data/ships/catalogue.json`, M10-T61), parsed and checked: one entry per hull type, so adding a hull
## is one entry here and one `ShipSpec` `.tres`. Pure; `ShipCatalog` holds the game's copy.
##
## Each entry of `ships[]`:
## - `id`: the type scenarios, recordings and saved careers name. Never rename one.
## - `spec`: the `ShipSpec` resource; `asset`: its generated asset (the spec's `asset_id`, kept here so lookups by asset need no load).
## - `faction`: whose side the type flies for by default; `role`: `fighter`, `civilian`, `capital` (with its `capital_class`),
##   `station` (the same, for a hull of the capital framework that stays where it is, `Mooring`) or `platform` (for one that holds its place,
##   `CapitalPost`): no fleet, encounter or list of ships to fly has either.
## - `ai_profile`: the `AiProfile` that flies it by default ("" for the player's own type).
## - `pooled`: `ShipPool` builds it by type (default true); false for a hull that comes another way (a capital, built by
##   `CapitalShip.create`).
## - `name`: what the target preview calls the asset (the first entry of an asset that has one).
## - `look_sheet`: `pool` parks a pooled ship of this type for the asset's look sheet, `hull` the bare hull (`LookScene`).
## - `docking`: where it docks at the station: `tunnel` (the main docking bay) or `cargo_bay` (`DockingPlan`). A `traffic_only`
##   hull docks only in a scenario that pools it (`docking_pool`).
## - `callsign`: the name an encounter or station civilian of this type calls in under when no list in `data/ships/names.json`
##   names its type (M10-T109).
## - `random_pool`: false keeps a civilian out of the hulls random traffic, encounters and `random_civilian` spawns draw from
##   (default true); a mission names such a hull itself (the shuttles, M10-T57).
## - `traffic_only`: true keeps a civilian of the random pool to the traffic and encounters of a scenario whose encounter
##   pools list it (`traffic_pool`), and out of the missions' `random_civilian` draw (the Centauri shuttle and the Flyer,
##   M10 Q97), so the scenarios made before it keep their seeded hulls. Default false.
## - `finalized`: the hull's look is approved, so it belongs in the ship line-up (`ship_showcase`, M10-T64); a test fails
##   until the scenario parks every finalized hull. Default false.
## - `also_civilian`: a military hull that doubles as a civilian transport (the Brakiri capitals, M10 Q110). The line-up parks
##   it once, at the seam between its faction's civilians and military. Default false.
## - `wing`: the hull flies in a Starfury wing (M10 Q120: only the Starfuries and the Thunderbolt do). The player leads a wing
##   only in such a hull, and a wing that holds one takes no other kind. Default false.
## - `civilian`: a capital-scale hull (role `capital`, so it keeps its sections, far mesh and helm) that is a civilian in play: the
##   HUD shows it as one, the comms menu offers no capital orders, it carries no fighter wings (M10 Q122: the Asimov). Default false.
## - `undercover`: a warship dressed as a civilian (EAS Jack-in-the-Box): its role is `civilian`, so it is built, flown and taken for one, but
##   the lists put it among its people's military ships and it carries their prefix. Default false.
## - `sounds`: what each part of the hull plays (M10-T123): its engine, guns, turrets, interceptors, launches, bay doors, death
##   and break-up, by sound name or `none`. Its slots and checks are in `HullSounds`; every hull's test is there too.
## Entry order matters: every list built from the file keeps it, and seeded picks index into those lists.

const ROLES: Array[String] = ["fighter", "civilian", "capital", "station", "platform"]
const DOCKING: Array[String] = ["", "tunnel", "cargo_bay"]
const LOOK_SHEETS: Array[String] = ["", "pool", "hull"]
const REQUIRED: Array[String] = ["id", "spec", "asset", "faction", "role"]
const OPTIONAL: Array[String] = ["ai_profile", "capital_class", "pooled", "name", "look_sheet", "docking", "callsign", "random_pool", "traffic_only", "finalized", "also_civilian", "wing", "civilian", "undercover", "sounds"]

## Why the file was refused ("" when it is good); a refused file has no entries.
var error: String = ""

var _entries: Array[Dictionary] = []
var _by_id: Dictionary[StringName, Dictionary] = {}
# Lists already built, so callers share one read-only copy each.
var _lists: Dictionary = {}


static func load_file(path: String) -> ShipCatalogData:
	if not FileAccess.file_exists(path):
		var missing := ShipCatalogData.new()
		missing.error = "%s: no such file" % path
		return missing
	return parse(FileAccess.get_file_as_string(path), path)


## The catalogue in `text`; `source` names it in errors.
static func parse(text: String, source: String) -> ShipCatalogData:
	var out := ShipCatalogData.new()
	var read: Dictionary = JsonFile.parse(text, source)
	if not read["error"].is_empty():
		out.error = read["error"]
		return out
	var parsed: Variant = read["data"]
	if not (parsed is Dictionary):
		out.error = "%s: not a JSON object" % source
		return out
	var ships: Variant = (parsed as Dictionary).get("ships")
	if not (ships is Array):
		out.error = "%s: ships must be an array" % source
		return out
	for i: int in (ships as Array).size():
		var why: String = out._add((ships as Array)[i])
		if not why.is_empty():
			out.error = "%s: ships[%d]: %s" % [source, i, why]
			out._entries.clear()
			out._by_id.clear()
			return out
	return out


func has(id: StringName) -> bool:
	return _by_id.has(id)


## Whether `id` is listed and `ShipPool` builds it by name.
func is_pooled(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("pooled", true))


## Every type, in file order.
func ids() -> Array[StringName]:
	return _list("ids", func(_e: Dictionary) -> bool: return true)


## The types `ShipPool` builds by name, in file order.
func pooled_ids() -> Array[StringName]:
	return _list("pooled", func(e: Dictionary) -> bool: return bool(e.get("pooled", true)))


## The civilian hulls random picks draw from, in file order: every civilian but those marked `random_pool: false` or
## `traffic_only`.
func civilian_pool() -> Array[StringName]:
	return _list("civilian_pool", func(e: Dictionary) -> bool:
		return e["role"] == "civilian" and bool(e.get("random_pool", true)) and not bool(e.get("traffic_only", false)))


## The civilian hulls a scenario's traffic and encounters draw from, in file order: `civilian_pool` and each `traffic_only`
## hull that `pooled` (type -> count, the scenario's encounter pools) lists.
func traffic_pool(pooled: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in _entries:
		if e["role"] != "civilian" or not bool(e.get("random_pool", true)):
			continue
		if not bool(e.get("traffic_only", false)) or int(pooled.get(StringName(e["id"]), 0)) > 0:
			out.append(StringName(e["id"]))
	return out


## The hulls that dock at `value` (`docking`), in file order: a `traffic_only` hull only when `pooled` (type -> count) lists it,
## so the scenarios made before it keep their seeded docking hulls (M10 Q99).
func docking_pool(value: String, pooled: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in _entries:
		if str(e.get("docking", "")) != value:
			continue
		if not bool(e.get("traffic_only", false)) or int(pooled.get(StringName(e["id"]), 0)) > 0:
			out.append(StringName(e["id"]))
	return out


## Whether `id` joins random traffic only (`traffic_only`).
func is_traffic_only(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("traffic_only", false))


## Whether random picks may draw `id` (true for anything not marked otherwise).
func in_random_pool(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("random_pool", true))


## The types whose `key` is `value`, in file order.
func ids_where(key: String, value: String) -> Array[StringName]:
	return _list("%s=%s" % [key, value], func(e: Dictionary) -> bool: return str(e.get(key, "")) == value)


## The hulls whose look is approved (`finalized`), in file order: the ship line-up must hold each of them.
func finalized_ids() -> Array[StringName]:
	return _list("finalized", func(e: Dictionary) -> bool: return bool(e.get("finalized", false)))


## Whether `id` is a military hull that also serves as a civilian transport (`also_civilian`).
func is_also_civilian(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("also_civilian", false))


## Whether `id` is a capital-scale hull that plays as a civilian (`civilian`, Q122).
func is_civilian_capital(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("civilian", false))


## Whether `id` is a warship dressed as a civilian (`undercover`).
func is_undercover(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("undercover", false))


## Whether the lists of ships show `id` among its people's civilians.
func shows_as_civilian(id: StringName) -> bool:
	return is_civilian_capital(id) or role(id) == &"civilian" and not is_undercover(id)


## Whether `id` flies in a Starfury wing (`wing`, Q120).
func in_wing(id: StringName) -> bool:
	return _by_id.has(id) and bool(_by_id[id].get("wing", false))


## A text field of `id`'s entry, "" when absent or for an unknown id.
func text(id: StringName, key: String) -> String:
	return str(_by_id[id].get(key, "")) if _by_id.has(id) else ""


func spec_path(id: StringName) -> String:
	return text(id, "spec")


## The type whose `spec` is `path`, &"" for none (a ship knows its spec, not its type).
func id_for_spec(path: String) -> StringName:
	for e: Dictionary in _entries:
		if e["spec"] == path:
			return StringName(e["id"])
	return &""


## `id`'s `sounds` block (`HullSounds`), empty when it has none. Shared and read-only.
func sounds(id: StringName) -> Dictionary:
	if not _by_id.has(id):
		return {}
	var block: Variant = _by_id[id].get("sounds", {})
	if block is Dictionary:
		(block as Dictionary).make_read_only()
		return block
	return {}


func faction(id: StringName) -> StringName:
	return StringName(text(id, "faction"))


func role(id: StringName) -> StringName:
	return StringName(text(id, "role"))


## Asset id -> `key`'s value, from the first entry of each asset that has one. With `value`, only entries whose `key` is
## `value`, mapped to their type instead (which type stands for the asset). Shared and read-only.
func by_asset(key: String, value: String = "") -> Dictionary:
	var cache_key: String = "asset:%s=%s" % [key, value]
	if _lists.has(cache_key):
		return _lists[cache_key]
	var out: Dictionary = {}
	for e: Dictionary in _entries:
		var asset: String = e["asset"]
		var v: String = str(e.get(key, ""))
		if out.has(asset) or v.is_empty() or (not value.is_empty() and v != value):
			continue
		out[asset] = v if value.is_empty() else StringName(e["id"])
	out.make_read_only()
	_lists[cache_key] = out
	return out


func _add(raw: Variant) -> String:
	if not (raw is Dictionary):
		return "not an object"
	var e: Dictionary = raw
	for key: String in REQUIRED:
		if not (e.get(key) is String) or (e[key] as String).is_empty():
			return "%s must be a non-empty string" % key
	for key: Variant in e:
		if not REQUIRED.has(key) and not OPTIONAL.has(key):
			return "unknown key %s" % key
	var id := StringName(e["id"])
	if _by_id.has(id):
		return "%s is listed twice" % id
	if not ROLES.has(e["role"]):
		return "role must be one of %s" % [ROLES]
	if e["role"] in ["capital", "station", "platform"] and str(e.get("capital_class", "")).is_empty():
		return "a %s needs its capital_class" % e["role"]
	if e.has("civilian") and not (e["civilian"] is bool):
		return "civilian must be true or false"
	if not DOCKING.has(str(e.get("docking", ""))):
		return "docking must be one of %s" % [DOCKING]
	if not LOOK_SHEETS.has(str(e.get("look_sheet", ""))):
		return "look_sheet must be one of %s" % [LOOK_SHEETS]
	if e.has("pooled") and not (e["pooled"] is bool):
		return "pooled must be true or false"
	if e.has("random_pool") and not (e["random_pool"] is bool):
		return "random_pool must be true or false"
	if e.has("traffic_only") and not (e["traffic_only"] is bool):
		return "traffic_only must be true or false"
	if e.has("finalized") and not (e["finalized"] is bool):
		return "finalized must be true or false"
	if e.has("also_civilian") and not (e["also_civilian"] is bool):
		return "also_civilian must be true or false"
	if e.has("undercover") and not (e["undercover"] is bool):
		return "undercover must be true or false"
	if e.has("wing") and not (e["wing"] is bool):
		return "wing must be true or false"
	if e.has("sounds") and not (e["sounds"] is Dictionary):
		return "sounds must be an object"
	_entries.append(e)
	_by_id[id] = e
	return ""


func _list(key: String, keep: Callable) -> Array[StringName]:
	if not _lists.has(key):
		var out: Array[StringName] = []
		for e: Dictionary in _entries:
			if keep.call(e):
				out.append(StringName(e["id"]))
		out.make_read_only()
		_lists[key] = out
	return _lists[key]
