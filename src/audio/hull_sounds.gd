class_name HullSounds
extends RefCounted
## Which sound each part of a hull plays (M10-T123): the `sounds` block of its entry in `data/ships/catalogue.json`, read by
## `AudioDirector`. A value is a sound's name (a file in `sfx_combat` or `sfx_picks`) or `none` for silence. Levels and pitch stay per sound
## (`SoundMix`, `GunSounds`, the grid's tables), so two hulls that name one sound play it alike. The jump is no hull's slot:
## the vortex sounds the same for every hull (`VortexSound`).
##
## Slots:
## - `engine`: `{"main": ..., "rcs": ...}`, the pods' voice and the jets' (the jets are heard on the player's ship only).
## - `guns`: weapon id -> sound, one row per loadout weapon and the ship's fixed gun (`ShipSpec.weapon`, when it has muzzles).
## - `turrets`: a hull whose hardpoints list turrets; `interceptors`: weapon id -> sound, a capital's batteries.
## - `launch`, `bay_doors`, `breakup` (capitals; `CapitalSounds` plays them) and `death` (every hull).
## - `mass_driver`: `{"charge", "shot", "load"}`, for a capital with one alone (`MassDrivers`): the lamps' run, the rock leaving, the next coming in.
## - `main_gun_charge`: a capital with a gun that takes all its power alone: that gun charging (`CapitalWeaponSounds`).
## A capital's `guns` are its beams, missiles, torpedoes and mines too (`CapitalWeaponSounds`), and its `engine.main` its drive
## (`CapitalDrives`). Its jets (`engine.rcs`) have no event that plays them yet: they stay `none`, and `problems` says so.
## A hull with no block (a loadout hull not built yet) plays the library's sound for each part, as every hull did before the
## blocks. Pure but for `hull_of`, `parts_of` and `named_sounds`.

const NONE: String = "none"
const SHIP_SLOTS: Array[String] = ["engine", "guns", "turrets", "death"]
const CAPITAL_SLOTS: Array[String] = ["engine", "guns", "interceptors", "launch", "bay_doors", "death", "breakup"]
const ENGINE_PARTS: Array[String] = ["main", "rcs"]
const DRIVER_SLOT: String = "mass_driver"
const MAIN_GUN_SLOT: String = "main_gun_charge"
const DRIVER_PARTS: Array[String] = ["charge", "shot", "load"]
## The parts of a capital's engine no event plays yet: `none` until they get their hook.
const CAPITAL_UNWIRED: Array[String] = ["rcs"]
## The weapon kinds that are heard on a capital: its bolts (`CapitalGuns.shot_fired`), its beams (`BeamEvents`), what its launchers
## fire (`CapitalGuns.missile_launched`) and the mines it lays (`MineLayers.dropped`).
const WIRED_GUN_KINDS: Array[String] = ["bolt_light", "bolt_medium", "bolt_fixed", "bolt_heavy", "beam_pulsed", "beam_sustained",
		"missile", "torpedo", "mine_energy"]


## The catalogue type of `combatant`'s hull, &"" when its spec is none of the catalogue's.
static func hull_of(combatant: Combatant) -> StringName:
	if combatant == null or combatant.ship == null or combatant.ship.spec == null:
		return &""
	return ShipCatalog.data().id_for_spec(combatant.ship.spec.resource_path)


## The sound `hull`'s `slot` (`turrets`, `death`, `breakup`, ...) plays, &"" for none; `fallback` for a hull with no block.
static func sound(hull: StringName, slot: String, fallback: StringName) -> StringName:
	var block: Dictionary = _block(hull)
	if block.is_empty():
		return fallback
	return _name(block.get(slot, NONE))


## The engine voice of `part` (`main` or `rcs`), &"" for none; `fallback` for a hull with no block.
static func engine(hull: StringName, part: String, fallback: StringName) -> StringName:
	var block: Dictionary = _block(hull)
	if block.is_empty():
		return fallback
	var engines: Variant = block.get("engine", {})
	return _name((engines as Dictionary).get(part, NONE)) if engines is Dictionary else &""


## The sound of `part` (`DRIVER_PARTS`) of `hull`'s mass driver, &"" for none.
static func driver(hull: StringName, part: String) -> StringName:
	return _keyed(hull, DRIVER_SLOT, part, &"")


## The shot weapon `weapon` plays on `hull`, &"" for none; the library's (`GunSounds`) for a hull with no block.
static func gun(hull: StringName, weapon: String) -> StringName:
	return _keyed(hull, "guns", weapon, GunSounds.of_weapon(weapon))


## The pulse of `hull`'s interceptor battery `weapon`, &"" for none; `fallback` for a hull with no block.
static func interceptor(hull: StringName, weapon: String, fallback: StringName) -> StringName:
	return _keyed(hull, "interceptors", weapon, fallback)


## Every sound name the catalogue's blocks give (`AudioDirector` loads them beside its own list).
static func named_sounds() -> Array[StringName]:
	var out: Array[StringName] = []
	var catalog: ShipCatalogData = ShipCatalog.data()
	for id: StringName in catalog.ids():
		for value: Variant in _values(catalog.sounds(id)):
			var sound_name: StringName = _name(value)
			if sound_name != &"" and not out.has(sound_name):
				out.append(sound_name)
	return out


## What `hull` has that makes a sound: `{"role", "guns": {weapon id: wired}, "turrets": bool, "interceptors": [ids]}`. The
## guns are its loadout's weapons and, for a ship with muzzles, its fixed gun; `wired` is whether an event plays its shot (a fighter's
## missiles have `MissileRack.launched`).
static func parts_of(hull: StringName) -> Dictionary:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var role: String = "capital" if ShipCatalog.is_capital(hull) else String(catalog.role(hull))
	var loadout: Dictionary = CapitalData.hull_entry(String(hull))
	var guns: Dictionary = {}
	for weapon: String in (loadout.get("weapons", {}) as Dictionary):
		guns[weapon] = role == "capital" and WIRED_GUN_KINDS.has(CapitalData.weapon_kind(weapon))
	var turrets: bool = false
	if role != "capital":
		var spec: ShipSpec = ShipCatalog.spec_for(hull)
		var points: Dictionary = _hardpoints(catalog.text(hull, "asset"))
		if spec != null and spec.missile_weapon != null:
			guns[spec.missile_weapon.resource_path.get_file().get_basename()] = true
		if not (points.get("muzzles", []) as Array).is_empty():
			var fixed: String = spec.weapon.resource_path.get_file().get_basename() if spec != null and spec.weapon != null else ""
			guns[fixed] = true  # "" when the spec names no gun: `problems` flags it
		turrets = not (points.get("turrets", []) as Array).is_empty()
	var interceptors: Array[String] = []
	for weapon: String in (loadout.get("interceptors", {}) as Dictionary):
		interceptors.append(weapon)
	var throws: bool = role == "capital" and not MassDriver.block_of(_hardpoints(catalog.text(hull, "asset"))).is_empty()
	var main_gun: bool = role == "capital" and guns.keys().any(func(weapon: String) -> bool:
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
		return spec != null and spec.takes_all_power())
	return {"role": role, MAIN_GUN_SLOT: main_gun, "guns": guns, "turrets": turrets, "interceptors": interceptors, DRIVER_SLOT: throws}


## What is wrong with `block` for a hull with `parts` (`parts_of`), each a line; `known` the sound names that exist.
static func problems(block: Dictionary, parts: Dictionary, known: Array[StringName]) -> PackedStringArray:
	var out: PackedStringArray = []
	if block.is_empty():
		return PackedStringArray(["no sounds block"])
	var capital: bool = parts.get("role", "") == "capital"
	var slots: Array[String] = (CAPITAL_SLOTS if capital else SHIP_SLOTS).duplicate()
	if bool(parts.get(DRIVER_SLOT, false)):
		slots.append(DRIVER_SLOT)
	if bool(parts.get(MAIN_GUN_SLOT, false)):
		slots.append(MAIN_GUN_SLOT)
	for key: Variant in block:
		if key == "jump":
			out.append("jump is no hull's slot: the vortex sounds the same for every hull")
		elif not slots.has(key):
			out.append("unknown slot %s" % key)
	var required: Array[String] = slots.duplicate()
	if not capital and not bool(parts.get("turrets", false)):
		required.erase("turrets")
		if block.has("turrets"):
			out.append("turrets: the hull has none")
	for slot: String in required:
		if not block.has(slot):
			out.append("no sound for %s" % slot)
	var engines: Variant = block.get("engine", {})
	if block.has("engine"):
		if not (engines is Dictionary) or (engines as Dictionary).keys().size() != ENGINE_PARTS.size():
			out.append("engine must name main and rcs")
		else:
			for part: String in ENGINE_PARTS:
				_check(out, "engine.%s" % part, (engines as Dictionary).get(part), known, capital and CAPITAL_UNWIRED.has(part))
	var guns: Dictionary = parts.get("guns", {})
	_check_keyed(out, "guns", block.get("guns", {}), guns.keys(), known)
	var gun_rows: Dictionary = block.get("guns") if block.get("guns") is Dictionary else {}
	for weapon: Variant in guns:
		if not bool(guns[weapon]) and _name(gun_rows.get(weapon, NONE)) != &"":
			out.append("guns.%s: no event plays this weapon yet; wire its hook before naming a sound" % weapon)
	if capital:
		_check_keyed(out, "interceptors", block.get("interceptors", {}), parts.get("interceptors", []), known)
	if slots.has(DRIVER_SLOT):
		_check_keyed(out, DRIVER_SLOT, block.get(DRIVER_SLOT, {}), DRIVER_PARTS, known)
	for slot: String in ["turrets", "launch", "bay_doors", "death", "breakup", MAIN_GUN_SLOT]:
		if block.has(slot) and slots.has(slot):
			_check(out, slot, block[slot], known, false)
	return out


static func _block(hull: StringName) -> Dictionary:
	return ShipCatalog.data().sounds(hull) if hull != &"" else {}


static func _keyed(hull: StringName, slot: String, key: String, fallback: StringName) -> StringName:
	var block: Dictionary = _block(hull)
	if block.is_empty():
		return fallback
	var rows: Variant = block.get(slot, {})
	return _name((rows as Dictionary).get(key, NONE)) if rows is Dictionary else &""


static func _name(value: Variant) -> StringName:
	return &"" if not (value is String) or value == NONE or (value as String).is_empty() else StringName(value)


# Every leaf value of a block.
static func _values(block: Dictionary) -> Array:
	var out: Array = []
	for value: Variant in block.values():
		if value is Dictionary:
			out.append_array((value as Dictionary).values())
		else:
			out.append(value)
	return out


static func _check(out: PackedStringArray, label: String, value: Variant, known: Array[StringName], unwired: bool) -> void:
	if not (value is String) or (value as String).is_empty():
		out.append("%s must be a sound name or none" % label)
	elif value != NONE and unwired:
		out.append("%s: no event plays it yet; wire its hook before naming a sound" % label)
	elif value != NONE and not known.has(StringName(value)):
		out.append("%s names a missing sound %s" % [label, value])


static func _check_keyed(out: PackedStringArray, slot: String, rows: Variant, keys: Array, known: Array[StringName]) -> void:
	if not (rows is Dictionary):
		out.append("%s must be an object" % slot)
		return
	for key: Variant in keys:
		if String(key).is_empty():
			out.append("%s: the hull's fixed gun names no weapon" % slot)
		elif not (rows as Dictionary).has(key):
			out.append("no sound for %s.%s" % [slot, key])
	for key: Variant in rows:
		if not keys.has(key):
			out.append("%s.%s: the hull has no such weapon" % [slot, key])
		else:
			_check(out, "%s.%s" % [slot, key], rows[key], known, false)


static func _hardpoints(asset: String) -> Dictionary:
	return JsonFile.object_if_any(ShipSpec.ASSET_ROOT.path_join(asset).path_join("hardpoints.json"))
