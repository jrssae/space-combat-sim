class_name BattleMix
extends RefCounted
## The load a battle puts on the tick, per entity type (M4-T07, Q19 and Q21; the milestone's "What the battle is"). Pure: a
## profile is a Dictionary of parameters and `counts` turns it and a ship count into the numbers every layout, summary and
## per-entity counter uses. Two profiles: `typical`, most missions (under 10 capitals and about 50 fighters on two sides), and
## `grand`, the multi-side battle that is the headline (15 % capitals, four sides). The 1 000 stretch is `grand` at 1 000, or
## with `capital_share` 0.2 for its upper edge.
##
## The capitals are the game's own hulls: each side's fleet (`fleets`) names the ship it sends for each class, the capitals
## going to the sides in turn. The turrets (guns and launchers), beams and interceptors are what those hulls carry in
## `data/capitals/loadouts.json`.

const TYPICAL: StringName = &"typical"
const GRAND: StringName = &"grand"
const CLASS_NAMES: Array[String] = ["carrier", "destroyer", "cruiser"]
## Each side's hull per class, by side index (`BenchLayout.BATTLE_SIDES`).
const FLEETS: Array[Dictionary] = [
	{"carrier": &"ea_omega", "destroyer": &"ea_nova", "cruiser": &"ea_hyperion"},
	{"carrier": &"raider_strike_carrier", "destroyer": &"raider_strike_carrier", "cruiser": &"raider_strike_carrier"},
	{"carrier": &"centauri_primus", "destroyer": &"centauri_primus", "cruiser": &"centauri_vorchan"},
	{"carrier": &"brakiri_avioki", "destroyer": &"brakiri_avioki", "cruiser": &"brakiri_avioki"},
]

# Every number a parameter. Capitals are `round(capital_share * n)`; carriers `floor(carrier_share * capitals)`, destroyers
# `round(destroyer_share * capitals)`, cruisers the rest. The area grows with the square root of N past `area_ref_n`.
const _PROFILES: Dictionary = {
	TYPICAL: {
		"capital_share": 1.0 / 7.0,
		"carrier_share": 0.25,
		"destroyer_share": 0.375,
		"fleets": FLEETS,
		"mines_per_ship": 1.0,
		"mines_min": 100,
		"asteroids": 1000,
		"gravity_sources": 1,
		"sides": 2,
		"area_m": Vector3(20000.0, 10000.0, 20000.0),
		"area_ref_n": 58,
	},
	GRAND: {
		"capital_share": 0.15,
		"carrier_share": 0.2,
		"destroyer_share": 1.0 / 3.0,
		"fleets": FLEETS,
		"mines_per_ship": 1.0,
		"mines_min": 100,
		"asteroids": 1000,
		"gravity_sources": 1,
		"sides": 4,
		"area_m": Vector3(60000.0, 20000.0, 60000.0),
		"area_ref_n": 500,
	},
}


## A copy of the named profile to read or change; empty for an unknown name.
static func profile(profile_name: StringName) -> Dictionary:
	return (_PROFILES.get(profile_name, {}) as Dictionary).duplicate(true)


## What `profile` puts in a battle of `n` ships (fighters and capitals): every entity count, the sides and the area.
## Empty for an empty profile.
static func counts(p: Dictionary, n: int) -> Dictionary:
	if p.is_empty():
		return {}
	var ships: int = maxi(n, 0)
	var capitals: int = mini(roundi(float(p["capital_share"]) * ships), ships)
	var carriers: int = floori(float(p["carrier_share"]) * capitals + 1e-9)  # 0.2 * 15 must give 3, not 2.999...
	var destroyers: int = mini(roundi(float(p["destroyer_share"]) * capitals), capitals - carriers)
	var cruisers: int = capitals - carriers - destroyers
	var fighters: int = ships - capitals
	var area: Vector3 = p["area_m"]
	var grow: float = sqrt(float(maxi(ships, int(p["area_ref_n"]))) / float(p["area_ref_n"]))
	var any: bool = ships > 0
	var classes: Array[StringName] = class_order({"carriers": carriers, "destroyers": destroyers, "cruisers": cruisers})
	var hulls: Array[StringName] = []
	var fleets: Array = p["fleets"]
	for j: int in classes.size():
		hulls.append((fleets[j % int(p["sides"])] as Dictionary)[String(classes[j])])
	var out: Dictionary = {
		"ships": ships,
		"fighters": fighters,
		"capitals": capitals,
		"carriers": carriers,
		"destroyers": destroyers,
		"cruisers": cruisers,
		"mines": maxi(int(p["mines_min"]), roundi(float(p["mines_per_ship"]) * ships)) if any else 0,
		"asteroids": int(p["asteroids"]) if any else 0,
		"gravity_sources": int(p["gravity_sources"]) if any else 0,
		"sides": int(p["sides"]),
		"area_m": Vector3(area.x * grow, area.y, area.z * grow),
	}
	carry(out, hulls)
	return out


## Makes `hulls` the capitals of `mix` (a `counts` result), in placement order, and counts what they carry.
static func carry(mix: Dictionary, hulls: Array[StringName]) -> void:
	var by_hull: Dictionary = {}
	for hull: StringName in hulls:
		by_hull[String(hull)] = int(by_hull.get(String(hull), 0)) + 1
	var mounts: Dictionary = {"turrets": 0, "beams": 0, "interceptors": 0}
	for hull: String in by_hull:
		var carried: Dictionary = mounts_of(StringName(hull))
		for key: String in mounts:
			mounts[key] = int(mounts[key]) + int(carried[key]) * int(by_hull[hull])
	mix.merge({"hulls": hulls, "by_hull": by_hull}, true)
	mix.merge(mounts, true)


## What a capital of `hull` carries (its loadout): `{turrets (guns and launchers), beams, interceptors}`.
static func mounts_of(hull: StringName) -> Dictionary:
	var out: Dictionary = {"turrets": 0, "beams": 0, "interceptors": 0}
	var entry: Dictionary = CapitalData.hull_entry(String(hull))
	var weapons: Dictionary = entry.get("weapons", {})
	for weapon: String in weapons:
		var kind: String = CapitalData.weapon_kind(weapon)
		if kind.begins_with("mine"):
			continue
		var key: String = "beams" if kind.begins_with("beam") else "turrets"
		out[key] = int(out[key]) + int(weapons[weapon])
	var batteries: Dictionary = entry.get("interceptors", {})
	for weapon: String in batteries:
		out["interceptors"] = int(out["interceptors"]) + int(batteries[weapon])
	return out


## The capital classes of `c` (a `counts` result) in placement order: carriers, then destroyers, then cruisers.
static func class_order(c: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for class_name_text: String in CLASS_NAMES:
		for i: int in int(c.get(class_name_text + "s", 0)):
			out.append(StringName(class_name_text))
	return out


## One line for a run's log and summary page.
static func describe(c: Dictionary) -> String:
	if c.is_empty():
		return "no mix"
	var area: Vector3 = c["area_m"]
	var by_hull: Dictionary = c["by_hull"]
	var fleet := PackedStringArray()
	for hull: String in by_hull:
		fleet.append("%d %s" % [int(by_hull[hull]), hull])
	return "%d fighters, %d capitals (%s), %d turrets, %d interceptors, %d beams, %d mines, %d asteroids, %d sides, %.0f x %.0f x %.0f km" % [
			int(c["fighters"]), int(c["capitals"]), ", ".join(fleet), int(c["turrets"]), int(c["interceptors"]), int(c["beams"]),
			int(c["mines"]), int(c["asteroids"]), int(c["sides"]), area.x * 1e-3, area.z * 1e-3, area.y * 1e-3]
