class_name CapitalData
extends RefCounted
## The capital ships' tuning (M8-T08, D83), read once from `data/capitals/capitals.json`: how long each class's jump drive
## needs after a jump before it can open another point, each faction's carrier doctrine (when its fighters go home and
## when the carrier flees; `CarrierTactics.DEFAULTS` lists the keys), how far a big ship is heard, and how its
## sections and mounts take damage (M10-T08, D12.5), the blasts' table (M10-T09, D12.6, `BlastTable`) and how a disabled hull
## winds down and which ships never leave one (M10-T10, D12.7). Pure apart from the reads.

const PATH: String = "res://data/capitals/capitals.json"
## The weapons' kinds (M10-T03), for a mount's hit points.
const LOADOUTS_PATH: String = "res://data/capitals/loadouts.json"
## The section rules a file without `section_damage` falls back on (D12.5's numbers).
const SECTION_DEFAULTS: Dictionary = {"subsystem_hull_share": 0.5, "hulk_below": 0.1, "reactor_shutdown_at": 0.1,
		"power_stage_at": 0.5, "power_stage_level": 0.5, "mount_reach_m": 10.0, "engine_hit_points": 1500.0,
		"bay_hit_points": 1500.0}
## The hulk rules a file without `hulks` falls back on (D12.7, Q19): when control goes and when the drive is cold after the ship
## is disabled, and how long its lights take to die, s.
const HULK_DEFAULTS: Dictionary = {"control_loss_s": 2.0, "cold_s": 6.0, "lights_fade_s": 3.0}
## A mount neither table names has this many hit points (a medium mount's).
const DEFAULT_MOUNT_HP: float = 800.0
## A class the file does not name recharges this long, s.
const DEFAULT_RECHARGE_S: float = 60.0
## A file without `jump_hold_s` lets a ship hold its own point this long, s.
const DEFAULT_JUMP_HOLD_S: float = 25.0

static var _data: Dictionary = {}
static var _loaded: bool = false
static var _weapons: Dictionary = {}
## The specs of shots a hull has its own look for, by "weapon@hull".
static var _own_specs: Dictionary[String, WeaponSpec] = {}
static var _hulls: Dictionary = {}
static var _weapons_loaded: bool = false


## How long `cls`'s drive needs after a jump, s.
static func jump_recharge_s(cls: StringName) -> float:
	var table: Variant = _read().get("jump_recharge_s")
	var value: Variant = (table as Dictionary).get(String(cls)) if table is Dictionary else null
	return maxf(float(value), 0.0) if value is float or value is int else DEFAULT_RECHARGE_S


## How long hull `type_id` of class `cls` holds its own jump point once it is open, s (`JumpRun`).
static func jump_hold_s(type_id: StringName, cls: StringName) -> float:
	var held: Dictionary = table("jump_hold_s")
	return maxf(float(held.get(String(type_id), held.get(String(cls), held.get("default", DEFAULT_JUMP_HOLD_S)))), 1.0)


## How far a big ship is heard, m: the file's `broadcast_range_m` for a `civilian` hull or a warship (`capital`). A people that is
## no friend of a warship's hears it no farther than its sensors see (`Stealth.reach_to`).
static func broadcast_range_m(civilian: bool) -> float:
	var table: Variant = _read().get("broadcast_range_m")
	if not (table is Dictionary):
		return 0.0
	var value: Variant = (table as Dictionary).get("civilian" if civilian else "capital")
	return maxf(float(value), 0.0) if value is float or value is int else 0.0


## The carrier doctrine of `faction`: the options its raids start from (empty: `CarrierTactics.DEFAULTS` alone).
static func doctrine(faction: StringName) -> Dictionary:
	var table: Variant = _read().get("carrier_doctrine")
	var found: Variant = (table as Dictionary).get(String(faction)) if table is Dictionary else null
	return (found as Dictionary).duplicate() if found is Dictionary else {}


## Hulk rule `key` (`HULK_DEFAULTS` lists them): the file's `hulks` value, else the default.
static func hulk_rule(key: String) -> float:
	var table: Variant = _read().get("hulks")
	var value: Variant = (table as Dictionary).get(key) if table is Dictionary else null
	return float(value) if value is float or value is int else float(HULK_DEFAULTS.get(key, 0.0))


## Whether a ship of `faction` and hull `type_id` never becomes a hulk: disabled, it explodes instead (the ancients' ships; the
## file's `hulks.never_hulk` lists factions and hulls).
static func never_hulk(faction: StringName, type_id: StringName) -> bool:
	var table: Variant = _read().get("hulks")
	var rule: Variant = (table as Dictionary).get("never_hulk") if table is Dictionary else null
	if not (rule is Dictionary):
		return false
	var factions: Variant = (rule as Dictionary).get("factions")
	var hulls: Variant = (rule as Dictionary).get("hulls")
	return (factions is Array and (factions as Array).has(String(faction))) or (hulls is Array and (hulls as Array).has(String(type_id)))


## Whether hull `type_id` (of the catalogue) leaves wreckage when it blows up. A hull built by one of the sides of
## `breakup.no_pieces`, whoever flies it, is blown to nothing.
static func leaves_pieces(type_id: StringName) -> bool:
	return not (table("breakup").get("no_pieces", []) as Array).has(String(ShipCatalog.data().faction(type_id)))


## Whether hull `type_id` dies as in a cutscene, with the full spray of bits and scraps (`breakup.cutscene`).
static func cutscene_death(type_id: StringName) -> bool:
	return (table("breakup").get("cutscene", []) as Array).has(String(type_id))


## How hull `type_id` heals (`healing`): `{rate, quiet_s, limit_share}`, the rate a share of its full hull a second;
## `limit_share` how far above its lowest it heals, a share too. Empty for a hull that does not.
static func healing_rule(type_id: StringName) -> Dictionary:
	var rule: Dictionary = table("healing")
	var rate: Variant = (rule.get("hulls", {}) as Dictionary).get(String(type_id))
	if not (rate is float or rate is int) or float(rate) <= 0.0:
		return {}
	return {"rate": float(rate), "quiet_s": float(rule.get("quiet_s", 10.0)), "limit_share": float(rule.get("limit_share", 0.3))}


## How long a ship of `faction` is in shock after it loses a section (`shock`), s; 0 for a side that shrugs it off.
static func shock_s(faction: StringName) -> float:
	var rule: Dictionary = table("shock")
	return maxf(float(rule.get("hold_s", 0.0)), 0.0) if (rule.get("factions", []) as Array).has(String(faction)) else 0.0


## Whether hull `type_id` goes through a jumpgate tail first (`jump_facing.reverse`); every other hull goes nose first.
static func jump_reverse(type_id: StringName) -> bool:
	var table: Variant = _read().get("jump_facing")
	var reverse: Variant = (table as Dictionary).get("reverse") if table is Dictionary else null
	return reverse is Array and (reverse as Array).has(String(type_id))


## Station `id`'s damage rules (M10-T65, `station_damage`): `section_kinds` (section name -> `bridge` or `reactor`),
## `section_toughness` (kind -> times the points) and `blast` ([class row, section kind]); empty when the file names none.
static func station_rules(id: String) -> Dictionary:
	var table: Variant = _read().get("station_damage")
	var rules: Variant = (table as Dictionary).get(id) if table is Dictionary else null
	return rules if rules is Dictionary else {}


## Section rule `key` (`SECTION_DEFAULTS` lists them): the file's `section_damage` value, else the default.
static func section_rule(key: String) -> float:
	var table: Variant = _read().get("section_damage")
	var value: Variant = (table as Dictionary).get(key) if table is Dictionary else null
	return float(value) if value is float or value is int else float(SECTION_DEFAULTS.get(key, 0.0))


## How many times its hull share a section of each kind holds (`section_damage.section_toughness`); a kind it does not list holds one.
static func section_toughness() -> Dictionary:
	var table: Variant = _read().get("section_damage")
	var by_kind: Variant = (table as Dictionary).get("section_toughness") if table is Dictionary else null
	return by_kind if by_kind is Dictionary else {}


## A mount's own hit points: by its weapon when the table names it, else by its weapon's kind when `weapon` names one in the
## loadouts, else by the hardpoint's `mount_kind`.
static func mount_hit_points(weapon: String, mount_kind: String) -> float:
	var table: Variant = _read().get("mount_hit_points")
	if not (table is Dictionary):
		return DEFAULT_MOUNT_HP
	var own: Variant = (table as Dictionary).get("by_weapon")
	if own is Dictionary and (own as Dictionary).has(weapon):
		return float((own as Dictionary)[weapon])
	var by_weapon: Variant = (table as Dictionary).get("by_weapon_kind")
	var kind: String = weapon_kind(weapon)
	if by_weapon is Dictionary and (by_weapon as Dictionary).has(kind):
		return float((by_weapon as Dictionary)[kind])
	var by_mount: Variant = (table as Dictionary).get("by_mount_kind")
	if by_mount is Dictionary and (by_mount as Dictionary).has(mount_kind):
		return float((by_mount as Dictionary)[mount_kind])
	return DEFAULT_MOUNT_HP


## The kind of weapon `id` in the loadouts (`bolt_heavy`, `beam_sustained`, ...), "" when it names none.
static func weapon_kind(id: String) -> String:
	_read_loadouts()
	var entry: Variant = _weapons.get(id)
	return str((entry as Dictionary).get("kind", "")) if entry is Dictionary else ""


## Weapon `id`'s row in the loadouts (`kind`, `damage`, `arc_deg`, ...), empty when they do not list it (M10-T12). Shared and
## read-only to the caller.
static func weapon_entry(id: String) -> Dictionary:
	_read_loadouts()
	var entry: Variant = _weapons.get(id)
	return entry if entry is Dictionary else {}


## Takes the mounts out of a built hull's `hardpoints` whose weapon the loadouts do not have: an asset built before its hull
## lost a weapon shows none there and nothing of it can be hit, picked or fired.
static func drop_lost_weapons(hardpoints: Dictionary) -> void:
	var mounts: Variant = hardpoints.get("weapons")
	if not (mounts is Array):
		return
	hardpoints["weapons"] = (mounts as Array).filter(func(mount: Variant) -> bool:
		var weapon: Variant = (mount as Dictionary).get("weapon") if mount is Dictionary else null
		return not (weapon is String) or (weapon as String).is_empty() or not weapon_entry(weapon).is_empty())


## How far a pilot of hull `id` tells what a contact is that keeps its transponder off, m (`sensors`): a capital farther than a fighter.
static func ident_range_m(id: String) -> float:
	var rule: Dictionary = table("sensors")
	var by_class: Dictionary = rule.get("by_class", {})
	return float((rule.get("hulls", {}) as Dictionary).get(id, by_class.get(hull_class(id), rule.get("default", TargetCategories.IDENT_RANGE_M))))


## The same for a hostile warship, which is bigger.
static func big_ident_range_m(id: String) -> float:
	return ident_range_m(id) * float(table("sensors").get("big_share", 1.5))


## What the pilots read for a weapon whose mounts are the muzzles of one gun (the Xill's rim), "" for one that is a gun a mount.
static func one_weapon(id: String) -> String:
	return str(weapon_entry(id).get("one_weapon", ""))


## The class the loadouts give hull `id` (`fighter`, `small_craft`, `cruiser`, `capital`, `dreadnought`), "" when they do not
## list it (M10-T09: what a death's blast is sized by).
static func hull_class(id: String) -> String:
	_read_loadouts()
	var entry: Variant = _hulls.get(id)
	return str((entry as Dictionary).get("class", "")) if entry is Dictionary else ""


## A hull's loadout row (`hull`, `damage_scale`, `weapon_damage`, ...), empty when the loadouts do not list `id`
## (M10-T09: what a death's blast scales by). Shared and read-only to the caller.
static func hull_entry(id: String) -> Dictionary:
	_read_loadouts()
	var entry: Variant = _hulls.get(id)
	return entry if entry is Dictionary else {}


## How many times its weapon row's damage a bolt (or a mine) does from hull `hull_id`'s mounts of weapon `weapon`: the hull row's
## own `weapon_damage` over the row's `damage`, 1 when the hull names none (the Vorchan II hits 1.8 times as hard).
static func weapon_damage_ratio(hull_id: String, weapon: String) -> float:
	var own: Variant = (hull_entry(hull_id).get("weapon_damage", {}) as Dictionary).get(weapon)
	var usual: float = float(weapon_entry(weapon).get("damage", 0.0))
	return float(own) / usual if own != null and usual > 0.0 else 1.0


## Whether hull `hull_id`'s loadout names weapon `weapon` in its list `key`: how its mounts of that weapon pick their
## targets beyond their role (`spread_targets`, `capitals_only`), fire by themselves (`held_beams`), wait for a pilot's
## trigger though they turn (`on_trigger`), answer it by turning (`swinging_beams`), or fire one after the other
## (`in_sequence`).
static func hull_lists(hull_id: String, key: String, weapon: String) -> bool:
	var names: Variant = hull_entry(hull_id).get(key, [])
	return names is Array and (names as Array).has(weapon)


## How far off its mount's line hull `hull_id`'s fixed weapon `weapon` aims itself, any way round, degrees (its loadout's `aim_cones`);
## 0: it is locked ahead, or its hardpoint says how far it turns.
static func aim_cone_deg(hull_id: String, weapon: String) -> float:
	return float((hull_entry(hull_id).get("aim_cones", {}) as Dictionary).get(weapon, 0.0))


## Weapon `weapon`'s spec as hull `hull_id` fires it: the weapon's own, or one that differs from it in its look alone where the hull's
## loadout gives it one (`shot_looks`). Null for a weapon without a spec.
static func spec_on(hull_id: String, weapon: String) -> WeaponSpec:
	var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
	var look: Dictionary = (hull_entry(hull_id).get("shot_looks", {}) as Dictionary).get(weapon, {})
	if spec == null or look.is_empty():
		return spec
	var key: String = "%s@%s" % [weapon, hull_id]
	if not _own_specs.has(key):
		var own := spec.duplicate() as WeaponSpec
		own.bolt_material = load("res://assets/materials/%s.tres" % look["material"]) as Material
		own.bolt_color = _look_color(look)
		own.bolt_light_m = float(look.get("light_m", 0.0))
		own.bolt_light_energy = float(look.get("light_energy", 0.0))
		_own_specs[key] = own
	return _own_specs[key]


## The colors hulls give their own shots, each once (`WeaponSpec.known_bolt_colors` has the weapons').
static func own_shot_colors() -> Array[Color]:
	_read_loadouts()
	var out: Array[Color] = []
	for hull: Variant in _hulls:
		for look: Dictionary in ((_hulls[hull] as Dictionary).get("shot_looks", {}) as Dictionary).values():
			if not out.has(_look_color(look)):
				out.append(_look_color(look))
	return out


static func _look_color(look: Dictionary) -> Color:
	var rgb: Array = look["color"]
	return Color(rgb[0], rgb[1], rgb[2])


## Whether hull `hull_id` may go through a jumpgate, its size aside (its loadout's `uses_gates`, true when it says nothing).
static func uses_gates(hull_id: StringName) -> bool:
	return bool(hull_entry(String(hull_id)).get("uses_gates", true))


## How near a craft has to be to hull `hull_id` flying for `faction` for its captain to attack it though it fights nobody, civilians too, m
## (its loadout's `hunts_m`); 0 for a people that does not hunt (`FactionTable.hunts`).
static func hunts_m(hull_id: StringName, faction: StringName) -> float:
	return float(hull_entry(String(hull_id)).get("hunts_m", 0.0)) if Factions.table().hunts(faction) else 0.0


## Whether hull `hull_id` comes and goes by fading (its loadout's `jump` is `shimmer`): no jump point, no gate (`PhaseTransit`).
static func fades(hull_id: StringName) -> bool:
	return str(hull_entry(String(hull_id)).get("jump", "")) == "shimmer"


## The file's table under `key` (M10-T09: `blasts`), empty when it has none. Shared and read-only to the caller.
static func table(key: String) -> Dictionary:
	var found: Variant = _read().get(key)
	return found if found is Dictionary else {}


## Reads the files again on the next call (tests).
static func reload() -> void:
	_loaded = false
	_weapons_loaded = false


static func _read_loadouts() -> void:
	if _weapons_loaded:
		return
	_weapons_loaded = true
	_weapons = {}
	_hulls = {}
	_own_specs = {}
	var parsed: Variant = JsonFile.read_if_any(LOADOUTS_PATH)
	if parsed is Dictionary and (parsed as Dictionary).get("weapons") is Dictionary:
		_weapons = (parsed as Dictionary)["weapons"]
	if parsed is Dictionary and (parsed as Dictionary).get("hulls") is Dictionary:
		_hulls = (parsed as Dictionary)["hulls"]


static func _read() -> Dictionary:
	if not _loaded:
		_loaded = true
		_data = {}
		var parsed: Variant = JsonFile.read_if_any(PATH)
		if parsed is Dictionary:
			_data = parsed
		else:
			push_warning("CapitalData: cannot read %s; defaults are used" % PATH)
	return _data
