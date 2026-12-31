extends RefCounted
## Who fires what, read from the game's own data, for the shot check (`scripts/shot_probe.sh`): every armed hull of the catalogue and the
## station's defense grid, each weapon they carry, and the largest and the smallest ship a player can fly. A new ship or weapon is in it
## as soon as the catalogue has it.

const STATION: String = "babylon5_station"


## The weapons of every armed hull, `{weapon id: [hull ids]}`, in the catalogue's order; one that looks different from one hull is there
## as `weapon@hull` too. What has no `WeaponSpec` (a planned weapon) is in `missing` instead.
static func carriers() -> Dictionary:
	var out: Dictionary = {}
	for hull: StringName in ShipCatalog.data().ids():
		for weapon: String in weapons_of(hull):
			var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
			if spec != null:
				_add(out, weapon if CapitalData.spec_on(String(hull), weapon) == spec else "%s@%s" % [weapon, hull], String(hull))
	for weapon: String in StationGrid.TURRETS.values():
		_add(out, weapon, STATION)
	return out


## The spec behind a name of `carriers`.
static func spec_of(weapon: String) -> WeaponSpec:
	return CapitalData.spec_on(weapon.get_slice("@", 1), weapon.get_slice("@", 0)) if weapon.contains("@") else WeaponSpec.of_weapon(StringName(weapon))


## The weapons hulls name that have no spec yet, `{weapon id: [hull ids]}`.
static func missing() -> Dictionary:
	var out: Dictionary = {}
	for hull: StringName in ShipCatalog.data().ids():
		for weapon: String in weapons_of(hull):
			if WeaponSpec.of_weapon(StringName(weapon)) == null:
				_add(out, weapon, String(hull))
	return out


## Every weapon of `hull`: its guns, beams, missiles and interceptors, and its turrets, each with the gun it wears.
static func weapons_of(hull: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	var parts: Dictionary = HullSounds.parts_of(hull)
	for weapon: Variant in (parts["guns"] as Dictionary).keys() + (parts["interceptors"] as Array):
		if not String(weapon).is_empty() and not out.has(String(weapon)):
			out.append(String(weapon))
	if not bool(parts["turrets"]):
		return out
	var spec: ShipSpec = ShipCatalog.spec_for(hull)
	var plain: String = spec.turret_weapon.resource_path.get_file().get_basename() if spec.turret_weapon != null else "turret_light"
	for entry: Dictionary in hardpoints(hull).get("turrets", []):
		var worn: String = String(entry.get("rig", ""))
		var weapon: String = plain if worn.is_empty() else worn
		if not out.has(weapon):
			out.append(weapon)
	return out


static func hardpoints(hull: StringName) -> Dictionary:
	return JsonFile.object_if_any(ShipSpec.ASSET_ROOT.path_join(ShipCatalog.entry_text(hull, "asset")).path_join("hardpoints.json"))


## The largest and the smallest ship the player may fly, by the longest side of the hull.
static func largest_flown() -> StringName:
	return _flown_by_size().back()


static func smallest_flown() -> StringName:
	return _flown_by_size().front()


## How long a hull's longest side is, m.
static func size_m(hull: StringName) -> float:
	var sides: Array = (ChasePlaces.places().get(ShipCatalog.entry_text(hull, "asset"), {}) as Dictionary).get("hull_m", [0.0])
	return float(sides.max())


## How far off a hull usually fires `weapon`, m: a fighter's gun from its pilot's range, a mount's from its reach.
static func range_m(weapon: WeaponSpec, hull: StringName) -> float:
	var spec: ShipSpec = ShipCatalog.spec_for(hull) if ShipCatalog.has_type(hull) else null
	if spec == null or spec.weapon != weapon:
		return weapon.turret_range_m
	var profile_id: String = ShipCatalog.entry_text(hull, "ai_profile")
	var path: String = "res://assets/ai/%s.tres" % profile_id
	var profile: AiProfile = load(path) as AiProfile if ResourceLoader.exists(path) else null
	var tactics: RaiderTactics = profile.tactics if profile != null and profile.tactics != null else RaiderTactics.new()
	return minf(tactics.fire_range_m, weapon.fire_reach_m())


static func _flown_by_size() -> Array[StringName]:
	var out: Array[StringName] = FreeFlightShips.types()
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return size_m(a) < size_m(b))
	return out


static func _add(to: Dictionary, weapon: String, hull: String) -> void:
	if not to.has(weapon):
		to[weapon] = []
	(to[weapon] as Array).append(hull)
