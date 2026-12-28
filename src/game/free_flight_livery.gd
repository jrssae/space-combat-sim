class_name FreeFlightLivery
extends RefCounted
## The livery the player picks for each free-flight ship: every hull whose manifest's livery table names more than one has a choice,
## read from the manifests, so a new hull joins on its own. On a hull painted by wing (the Starfury, the Thunderbolt) the livery is
## the wing the player leads, or none (`UNAFFILIATED`: the plain paint, and the player flies alone); on one painted by home (the
## crew shuttle) it is paint only. Each hull remembers its own, all in the `free_flight_liveries` setting as `hull=livery` pairs.
## The player's own ship always wears number 1 where its paint has a number. Pure.

const SETTING: StringName = &"free_flight_liveries"
## The choice of a fighter in no wing: the table's plain paint, no wing's colors, and no wingmen.
const UNAFFILIATED: String = "unaffiliated"
## The choice that names no home, on a hull whose table gives its pilot no wing: the table's plain livery, with the number the
## table gives it. A fighter that kept it from before is unaffiliated.
const STANDARD: String = "standard"
## What the ship list calls the homes; any other is its key made readable.
const HOME_NAMES: Dictionary = {STANDARD: "Standard", "babylon5": "Babylon 5", "ea_asimov": "Asimov", "ea_hyperion": "Hyperion"}


## The liveries `type` can wear, in the manifest's order; none for a hull with fewer than two.
static func choices(type: StringName) -> PackedStringArray:
	var section: Dictionary = _section(type)
	var out := PackedStringArray()
	var by_wing: bool = _by_wing(type, section)
	if not by_wing and section.has("player") and String((section["player"] as Dictionary).get("wing", "")).is_empty():
		out.append(STANDARD)
	for key: String in section.get("liveries", {}):
		out.append(key)
	if by_wing and not out.is_empty():
		out.append(UNAFFILIATED)
	return out if out.size() > 1 else PackedStringArray()


## The livery `type` wears until the player picks one: its table's word for its pilot, else the player's usual wing; "" for a hull
## with no choice.
static func default_of(type: StringName) -> String:
	var all: PackedStringArray = choices(type)
	if all.is_empty():
		return ""
	var own: Dictionary = _section(type).get("player", {})
	var key: String = String(own.get("wing", Livery.PLAYER_WING))
	return key if all.has(key) else all[0]


## `key` when `type` can wear it, else its default.
static func resolve(type: StringName, key: String) -> String:
	var all: PackedStringArray = choices(type)
	if key == STANDARD and all.has(UNAFFILIATED):
		return UNAFFILIATED
	return key if all.has(key) else default_of(type)


## The livery kept for `type`, resolved.
static func chosen(type: StringName) -> String:
	return resolve(type, String(_kept().get(String(type), "")))


## Keeps `key` for `type`; the other hulls keep theirs. Ignored when `type` cannot wear it.
static func store(type: StringName, key: String) -> void:
	if not choices(type).has(key):
		return
	var kept: Dictionary = _kept()
	kept[String(type)] = key
	var pairs := PackedStringArray()
	for hull: String in kept:
		pairs.append("%s=%s" % [hull, kept[hull]])
	Settings.change(SETTING, ",".join(pairs))


## The livery `by` steps after `key` on `type`, round at the ends; "" for a hull with no choice.
static func step(type: StringName, key: String, by: int) -> String:
	var all: PackedStringArray = choices(type)
	return all[posmod(all.find(resolve(type, key)) + by, all.size())] if not all.is_empty() else ""


## The name the ship list shows for `key`: `Beta wing`, `Babylon 5`.
static func display_name(type: StringName, key: String) -> String:
	if key.is_empty():
		return ""
	if key != STANDARD and key != UNAFFILIATED and not HomeLivery.by_home(_section(type)):
		return "%s wing" % key.capitalize()
	return String(HOME_NAMES.get(key, key.capitalize()))


## The wing the player leads in `type` as painted now (`BETA`), "" for a hull whose livery is no wing, and for one in no wing.
static func wing_name(type: StringName) -> String:
	if not _by_wing(type, _section(type)) or unaffiliated(type):
		return ""
	return chosen(type).to_upper()


## Whether `type` is painted for no wing, so its pilot flies alone.
static func unaffiliated(type: StringName) -> bool:
	return chosen(type) == UNAFFILIATED


## The paint of the player's `type` in livery `key`; null for a hull with no choice.
static func paint(type: StringName, key: String) -> Livery:
	if key.is_empty():
		return null
	if key == STANDARD or key == UNAFFILIATED:
		var own: Dictionary = _section(type).get("player", {})
		return Livery.for_wing("", int(own.get("number", Livery.PLAYER_NUMBER)), _section(type))
	return Livery.for_wing(key, Livery.PLAYER_NUMBER, _section(type))


static func _by_wing(type: StringName, section: Dictionary) -> bool:
	return ShipCatalog.is_wing_hull(type) and not HomeLivery.by_home(section)


static func _section(type: StringName) -> Dictionary:
	var spec: ShipSpec = ShipCatalog.hull_spec(type) if FreeFlightShips.has(type) else null
	return MeshAssets.livery_section(spec.asset_id) if spec != null else {}


# The setting as hull -> livery.
static func _kept() -> Dictionary:
	var out: Dictionary = {}
	for pair: String in String(Settings.get_value(SETTING)).split(",", false):
		var parts: PackedStringArray = pair.split("=")
		if parts.size() == 2:
			out[parts[0]] = parts[1]
	return out
