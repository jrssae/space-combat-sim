class_name BlastTable
extends RefCounted
## The blasts' sizes (M10-T09, D12.6, Q18, Q53), read from `blasts` in `data/capitals/capitals.json` through `CapitalData`:
## what each source blows with (a missile, a mine, a fighter's or a civilian's death) and, for a capital, what each explosive
## section kind blows with by its blast class (cruiser, capital, dreadnought, the ancients). A death is sized by the hull's
## class and what it carries: a capital's by the section that blew, a pooled hull's by its role and its cargo. Pure apart from
## the read; specs are cached and shared, so a caller copies one before changing it. How large each blast is, drawn and hurting, is
## one number, its fireball: the row's, or taken from the hull that dies (`hull_death`, `sized_for`).

## A capital whose death names no section blows with this one (its reactor: what every capital carries).
const DEFAULT_KIND: String = "reactor"
## A capital class the table does not know, and a pooled hull with no row, fall back on these.
const DEFAULT_CLASS: StringName = &"capital"
const DEFAULT_SOURCE: StringName = &"fighter_death"
const SMALL_CRAFT: String = "small_craft"
const SMALL_CRAFT_SOURCE: StringName = &"small_craft_death"
const KINDS: Array[String] = ["magazine", "fuel", "reactor"]
## What a section with no explosive kind blows with as it comes apart in a break-up (M10-T11, D12.8).
const STRUCTURE: String = "structure"

static var _cache: Dictionary = {}  # row name -> BlastSpec


## The blast `name` names: a source (`missile`, `fighter_death`, ...) or a class's section (`capital_reactor`,
## `cruiser_magazine`, ...); null for a name the table does not hold.
static func spec(name: StringName) -> BlastSpec:
	if _cache.has(name):
		return _cache[name]
	var made: BlastSpec = _source_row(name)
	if made == null:
		var text: String = String(name)
		var cut: int = text.rfind("_")
		if cut > 0:
			made = section(StringName(text.left(cut)), text.substr(cut + 1))
	if made != null:
		_cache[name] = made
	return made


## What section `kind` (`reactor`, `magazine`, `fuel`) of a hull of blast class `blast_class` blows with; null when the
## table has no such row.
static func section(blast_class: StringName, kind: String) -> BlastSpec:
	var name := StringName("%s_%s" % [blast_class, kind])
	if _cache.has(name):
		return _cache[name]
	var row: Variant = (_blasts().get("sections", {}) as Dictionary).get(String(blast_class))
	var pair: Variant = (row as Dictionary).get(kind) if row is Dictionary else null
	if not (pair is Array) or (pair as Array).size() < 2:
		return null
	var made: BlastSpec = _finish(BlastSpec.make(name, float(pair[0]), float(pair[1]), float((row as Dictionary).get("impulse", 0.0)),
			fireball_rule("reach", 1.0)))
	_cache[name] = made
	return made


## Every name `spec` takes, sources first.
static func names() -> PackedStringArray:
	var out := PackedStringArray()
	for key: String in (_blasts().get("sources", {}) as Dictionary):
		out.append(key)
	for cls: String in (_blasts().get("sections", {}) as Dictionary):
		for kind: String in KINDS + [STRUCTURE]:
			if (_blasts()["sections"][cls] as Dictionary).has(kind):
				out.append("%s_%s" % [cls, kind])
	return out


## The blast class of a capital: its side's own row (the ancients), else the loadouts' class for its catalogue `type_id`,
## else its catalogue `capital_class` (or the row that class takes), else `DEFAULT_CLASS`.
static func capital_class(type_id: StringName, p_capital_class: StringName, faction: StringName) -> StringName:
	var sections: Dictionary = _blasts().get("sections", {})
	var by_faction: Variant = (_blasts().get("factions", {}) as Dictionary).get(String(Factions.people(faction)))
	if by_faction != null and sections.has(str(by_faction)):
		return StringName(str(by_faction))
	var from_loadouts: String = CapitalData.hull_class(String(type_id))
	if sections.has(from_loadouts):
		return StringName(from_loadouts)
	if sections.has(String(p_capital_class)):
		return p_capital_class
	var mapped: Variant = (_blasts().get("classes", {}) as Dictionary).get(String(p_capital_class))
	return StringName(str(mapped)) if mapped != null and sections.has(str(mapped)) else DEFAULT_CLASS


## A capital's death: the blast of the section kind that blew (`DEFAULT_KIND` for none, or a kind its class has no row for),
## scaled to the hull by `hull_scale`.
static func capital_death(type_id: StringName, p_capital_class: StringName, faction: StringName, kind: String) -> BlastSpec:
	var cls: StringName = capital_class(type_id, p_capital_class, faction)
	var use_kind: String = kind if KINDS.has(kind) else DEFAULT_KIND
	var row: BlastSpec = section(cls, use_kind)
	if row == null:
		use_kind = DEFAULT_KIND
		row = section(cls, use_kind)
	var hull: String = _scaling_hull(type_id, faction)
	var k: float = hull_scale(hull, cls)
	if row == null or is_equal_approx(k, 1.0):
		return row
	var key := StringName("death:%s:%s:%s" % [hull, cls, use_kind])
	if _cache.has(key):
		return _cache[key]
	var radius_k: float = pow(k, float((_blasts().get("scaling", {}) as Dictionary).get("radius_exp", 0.5)))
	var made: BlastSpec = row.scaled(k, radius_k, radius_k)
	_cache[key] = made
	return made


## What a capital's section of `kind` blows with as it comes apart (M10-T11, D12.8): its explosive kind's row, or the class's
## `structure` row for any other kind, scaled to the hull as `capital_death` is; null when the class has no such row.
static func capital_section(type_id: StringName, p_capital_class: StringName, faction: StringName, kind: String) -> BlastSpec:
	if KINDS.has(kind):
		return capital_death(type_id, p_capital_class, faction, kind)
	var cls: StringName = capital_class(type_id, p_capital_class, faction)
	var row: BlastSpec = section(cls, STRUCTURE)
	var hull: String = _scaling_hull(type_id, faction)
	var k: float = hull_scale(hull, cls)
	if row == null or is_equal_approx(k, 1.0):
		return row
	var key := StringName("death:%s:%s:%s" % [hull, cls, STRUCTURE])
	if _cache.has(key):
		return _cache[key]
	var radius_k: float = pow(k, float((_blasts().get("scaling", {}) as Dictionary).get("radius_exp", 0.5)))
	var made: BlastSpec = row.scaled(k, radius_k, radius_k)
	_cache[key] = made
	return made


## How much bigger (or smaller) hull `hull`'s death is than its class row: `(hull points / the class's reference hull)^size_exp`
## times `damage_scale^power_exp`, the ladder's power (Q54). 1 for a hull the loadouts do not list, a class with no reference,
## and a side that has a row of its own (the ancients). The rows are the reference hulls' own blasts. A ship made of several that come
## apart counts the hull of the one with the reactor (`blast_hull`), so its death does not take the others with it.
static func hull_scale(hull: String, blast_class: StringName) -> float:
	if hull == "":
		return 1.0
	var scaling: Dictionary = _blasts().get("scaling", {})
	var ref: float = float((scaling.get("reference_hull", {}) as Dictionary).get(String(blast_class), 0.0))
	var entry: Dictionary = CapitalData.hull_entry(hull)
	var points: float = float(entry.get("blast_hull", entry.get("hull", 0.0)))
	if not (ref > 0.0) or not (points > 0.0):
		return 1.0
	var k: float = pow(points / ref, float(scaling.get("size_exp", 2.0))) * pow(float(entry.get("damage_scale", 1.0)), float(scaling.get("power_exp", 0.5)))
	return clampf(k, float(scaling.get("min_scale", 0.05)), float(scaling.get("max_scale", 6.0)))


# The loadouts' hull a capital's blast scales by: its own type; "" for a side with a row
# of its own.
static func _scaling_hull(type_id: StringName, faction: StringName) -> String:
	if (_blasts().get("factions", {}) as Dictionary).has(String(faction)):
		return ""
	return String(type_id)


## `row`, a capital's blast from section `kind`, with its fireball: a reactor's by the hull's longest side, any other section's by its own
## box (never under the row's; with `per_box`, a death's own number, by that alone), none larger than the station's. `hull_size` and `section_size` are full extents, m; its strength is full as far as the section's skin.
static func sized_for(row: BlastSpec, kind: String, hull_size: Vector3, section_size: Vector3, per_box: float = 0.0) -> BlastSpec:
	if row == null:
		return null
	var fireball: float = maxf(row.fireball_m if per_box <= 0.0 else 0.0, section_fireball_m(section_size, per_box))
	if kind != STRUCTURE and (kind == DEFAULT_KIND or not KINDS.has(kind)):
		fireball = hull_fireball_m(hull_size)
	return row.sized(minf(fireball, station_death().fireball_m), (section_size.x + section_size.y + section_size.z) / 6.0)


## The fireball of a section that only comes apart, by its box of `section_size`, m; `per_box` stands in for the table's number.
static func section_fireball_m(section_size: Vector3, per_box: float = 0.0) -> float:
	return minf((per_box if per_box > 0.0 else fireball_rule("per_box", 0.0)) * 0.5 * section_size.length(), station_death().fireball_m)


## The last fireball of a hull of `hull_size` (full extents), m: half its longest side, and never larger than the station's.
static func hull_fireball_m(hull_size: Vector3) -> float:
	return minf(fireball_rule("per_hull", 0.5) * hull_size[hull_size.max_axis_index()], station_death().fireball_m)


## The station's death, by its own rule: the largest blast there is.
static func station_death() -> BlastSpec:
	var rule: Array = CapitalData.station_rules(Station.DAMAGE_ID).get("blast", ["dreadnought", DEFAULT_KIND]) as Array
	return section(StringName(str(rule[0])), str(rule[1]))


## The number `key` of the table's `fireball` rules.
static func fireball_rule(key: String, fallback: float) -> float:
	return float((_blasts().get("fireball", {}) as Dictionary).get(key, fallback))


## A pooled hull's death, by its asset id: the table's own row for the hull, else a small craft's, else its catalogue role's,
## else `DEFAULT_SOURCE`; stronger by its cargo when it carries one the table names. A row sized by the hull (`by_hull`) has the
## fireball of its longest side. With the hull's bounding radius its strength is full as far as its skin.
static func hull_death(asset_id: String, hull_radius_m: float = 0.0) -> BlastSpec:
	var row: BlastSpec = _hull_row(asset_id)
	if hull_radius_m <= 0.0:
		return row
	return row.sized(row.fireball_m, hull_radius_m)


static func _hull_row(asset_id: String) -> BlastSpec:
	var key := StringName("death:%s" % asset_id)
	if _cache.has(key):
		return _cache[key]
	var b: Dictionary = _blasts()
	var source: Variant = (b.get("hulls", {}) as Dictionary).get(asset_id)
	if source == null and CapitalData.hull_class(asset_id) == SMALL_CRAFT:
		source = SMALL_CRAFT_SOURCE
	if source == null:
		var role: String = str(ShipCatalog.data().by_asset("role").get(asset_id, ""))
		source = (b.get("by_role", {}) as Dictionary).get(role)
	var made: BlastSpec = spec(StringName(str(source))) if source != null else null
	if made == null:
		made = spec(DEFAULT_SOURCE)
	if made == null:
		made = BlastSpec.make(DEFAULT_SOURCE, 0.0, 0.0, 0.0)
	var box: AABB = ChaseCameraMath.outline(MeshAssets.read_manifest(asset_id)) if _by_hull(made.source) else AABB()
	if box.size != Vector3.ZERO:
		made = made.sized(hull_fireball_m(box.size), 0.0)
	var cargo: Variant = (b.get("cargo", {}) as Dictionary).get(asset_id)
	var scale: Variant = (b.get("cargo_scale", {}) as Dictionary).get(str(cargo)) if cargo != null else null
	if scale is Dictionary:
		var s: Dictionary = scale
		made = made.scaled(float(s.get("d0", 1.0)), 1.0, float(s.get("impulse", 1.0)))
		made.source = StringName("%s+%s" % [made.source, cargo])
	_cache[key] = made
	return made


## Reads the table again on the next call (tests).
static func reload() -> void:
	_cache.clear()
	CapitalData.reload()


static func _blasts() -> Dictionary:
	return CapitalData.table("blasts")


static func _source_row(name: StringName) -> BlastSpec:
	var row: Variant = (_blasts().get("sources", {}) as Dictionary).get(String(name))
	if not (row is Dictionary):
		return null
	var r: Dictionary = row
	var made: BlastSpec = BlastSpec.make(name, float(r.get("d0", 0.0)), float(r.get("fireball_m", 0.0)), float(r.get("impulse", 0.0)),
			float(r.get("reach", fireball_rule("reach", 1.0))))
	made.least_px = float(r.get("least_px", 0.0))
	made.ragged = bool(r.get("ragged", false))
	return _finish(made)


# Whether source row `name`'s fireball is the dying hull's own size.
static func _by_hull(name: StringName) -> bool:
	return bool(((_blasts().get("sources", {}) as Dictionary).get(String(name), {}) as Dictionary).get("by_hull", false))


# The table's flash energy and push cap on a new spec.
static func _finish(made: BlastSpec) -> BlastSpec:
	var b: Dictionary = _blasts()
	made.flash_j_per_d0 = float(b.get("flash_j_per_d0", BlastSpec.FLASH_J_PER_D0))
	made.push_cap_mps = float(b.get("push_cap_mps", BlastSpec.PUSH_CAP_MPS))
	return made
