class_name GunSection
extends RefCounted
## The one section that holds nearly all of a ship's main guns, if there is one: it takes several times its share of the hull before
## it fails (`section_damage.main_guns` in `capitals.json`), so that a ship is not disarmed long before it is beaten. Pure.
##
## A hull's main guns are its mounts of the weapon that does the most to a big ship, all of them together (roles `ac` and `dual`,
## with the hull's own `weapon_damage` and `damage_scale`). Guns against fighters, missiles against them and interceptors do not count.

const ROLES: Array[String] = ["ac", "dual"]
## A file without `main_guns` asks for this share of the main guns, and leaves the section as it is.
const DEFAULT_HELD: float = 0.9


## The name of that section by the hull's `hardpoints`, "" when its main guns are spread over the hull or it has none.
static func of(hardpoints: Dictionary) -> String:
	var hull_id: String = str(hardpoints.get("asset_id", ""))
	var mounts: Dictionary[String, PackedStringArray] = {}  # weapon -> the section of each of its mounts
	for raw: Variant in hardpoints.get("weapons", []):
		if raw is Dictionary:
			var weapon: String = str((raw as Dictionary).get("weapon", ""))
			if ROLES.has(str(CapitalData.weapon_entry(weapon).get("role", ""))):
				var at: PackedStringArray = mounts.get(weapon, PackedStringArray())
				at.append(str((raw as Dictionary).get("section", "")))
				mounts[weapon] = at
	var strongest := PackedStringArray()
	var most: float = 0.0
	for weapon: String in mounts:
		var power: float = _damage_per_s(hull_id, weapon) * mounts[weapon].size()
		if power > most:
			most = power
			strongest = mounts[weapon]
	for section: String in strongest:
		if strongest.count(section) >= held() * strongest.size():
			return section
	return ""


## How many times its share that section holds; one whose kind is tougher by itself (a bridge) keeps its kind's.
static func toughness() -> float:
	return maxf(float(_rule().get("toughness", 1.0)), 1.0)


## The least share of the main guns a section must hold.
static func held() -> float:
	return float(_rule().get("held", DEFAULT_HELD))


# What one mount of `weapon` on hull `hull_id` does to a big ship, hull points a second.
static func _damage_per_s(hull_id: String, weapon: String) -> float:
	var row: Dictionary = CapitalData.weapon_entry(weapon)
	var shots: float = float(row.get("burst", 1)) * float(row.get("barrels", 1))
	var cycle: float = float(row.get("damage", 0.0)) * CapitalData.weapon_damage_ratio(hull_id, weapon) * shots
	cycle += float(row.get("beam_dps", 0.0)) * float(row.get("beam_on_s", 0.0))
	if str(row["role"]) == "ac" and not row.has("blackout_s"):
		cycle *= float(CapitalData.hull_entry(hull_id).get("damage_scale", 1.0))
	return cycle / maxf(float(row.get("cycle_s", 1.0)), 0.01)


static func _rule() -> Dictionary:
	return CapitalData.table("section_damage").get("main_guns", {})
