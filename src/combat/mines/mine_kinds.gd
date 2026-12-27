class_name MineKinds
extends RefCounted
## The three mine kinds' numbers (M10-T15, Q20, Q53; `data/capitals/mines.json`) as the native mine rows (`ScsMineRows`) take
## them, and what each kind's blast is (`BlastTable`'s row of the same name). Pure apart from the read; cached.

const PATH: String = "res://data/capitals/mines.json"
## The kinds in the core's order (`mine_kernels::PROX`, `ENERGY`, `GUIDED`).
const NAMES: Array[StringName] = [&"mine_prox", &"mine_energy", &"mine_guided"]
const PROX: int = 0
const ENERGY: int = 1
const GUIDED: int = 2
## Mirrors of `mine_kernels.rs` (`test_native_constants` compares them): a trigger check runs one tick in this many; a laid mine
## ignores its own ship's touch this long, s; a hull this small is touched as a sphere, m.
const CHECK_TICKS: int = 3
const OWN_GRACE_S: float = 6.0
const FIGHTER_RADIUS_MAX_M: float = 50.0
const ASSET_DIR: String = "res://assets/generated/space_mines"
## Drawn this big, in these colors, when the generated mesh is missing.
const FALLBACK_RADIUS_M: float = 3.0
const COLORS: Array[Color] = [Color(0.7, 0.15, 0.1), Color(0.9, 0.55, 0.15), Color(0.25, 0.6, 0.8)]
static var _data: Dictionary = {}


## The index of the kind named `name` (`mine_prox`, ...), or -1.
static func index_of(name: StringName) -> int:
	return NAMES.find(name)


## Whether `name` is a mine kind.
static func is_kind(name: StringName) -> bool:
	return NAMES.has(name)


## Kind `kind`'s row of `mines.json`.
static func row(kind: int) -> Dictionary:
	return ((_read().get("kinds", {}) as Dictionary).get(String(NAMES[kind]), {}) as Dictionary)


## The number `key` of kind `kind`'s row (0 when it has none).
static func number(kind: int, key: String) -> float:
	return float(row(kind).get(key, 0.0))


## The blast kind `kind` goes off with, or null (its `BlastTable` row).
static func blast(kind: int) -> BlastSpec:
	return BlastTable.spec(NAMES[kind])


## What kind `kind` takes in `ScsMineRows.set_spec`: trigger, body, arm, dormant, speed, home range, fuse, capitals only, turn
## rate, blast radius, toughness, radar range, how far the hull that laid it must have been before it arms.
static func numbers(kind: int) -> PackedFloat64Array:
	var r: Dictionary = row(kind)
	var spec: BlastSpec = blast(kind)
	return PackedFloat64Array([float(r.get("trigger_m", 0.0)), float(r.get("body_m", 3.0)), float(r.get("arm_s", 0.0)),
			float(r.get("dormant_s", 0.0)), float(r.get("speed_mps", 0.0)), float(r.get("home_m", 0.0)), float(r.get("fuse_s", 0.0)),
			1.0 if bool(r.get("capitals_only", false)) else 0.0, float(r.get("turn_rad_s", 0.0)),
			spec.radius_m if spec != null else 0.0, float(r.get("toughness", 1)), float(r.get("radar_m", 1000.0)),
			clear_m(kind)])


## How far the hull that laid a mine of kind `kind` must have been before it arms, m: clear of its blast, with room to spare.
static func clear_m(kind: int) -> float:
	var spec: BlastSpec = blast(kind)
	return float(_read().get("clear_blasts", 0.0)) * spec.radius_m if spec != null else 0.0


## What a mount laying kind `kind` takes in `ScsMineRows.add_layer` (nearest and farthest target, cycle, count, cap, cone, drop
## speed, clearance, how long before a warship passes), or an empty array for a kind that is not laid in battle.
static func laying(kind: int) -> PackedFloat64Array:
	var r: Variant = (_read().get("laying", {}) as Dictionary).get(String(NAMES[kind]))
	if not (r is Dictionary):
		return PackedFloat64Array()
	var d: Dictionary = r
	return PackedFloat64Array([float(d.get("range_min_m", 0.0)), float(d.get("range_m", 0.0)), float(d.get("cycle_s", 20.0)),
			float(d.get("count", 1)), float(d.get("max_in_play", 1)), float(d.get("cone_deg", 60.0)), float(d.get("drop_mps", 0.0)),
			float(d.get("clearance_m", 20.0)), float(d.get("path_s", 0.0))])


## What a mine of kind `kind` looks like: the generated mesh, or a colored ball without it.
static func mesh(kind: int) -> Mesh:
	var path: String = ASSET_DIR.path_join("manifest.json")
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if manifest is Dictionary:
		var entry: Variant = ((manifest as Dictionary).get("mines", {}) as Dictionary).get(String(NAMES[kind]))
		if entry is Dictionary:
			var made: Mesh = MeshAssets.load_textured(ASSET_DIR, entry, false)
			if made != null:
				return made
	var sphere := SphereMesh.new()
	sphere.radius = FALLBACK_RADIUS_M
	sphere.height = 2.0 * FALLBACK_RADIUS_M
	sphere.radial_segments = 8
	sphere.rings = 4
	var material := StandardMaterial3D.new()
	material.albedo_color = COLORS[kind]
	sphere.material = material
	return sphere


## Re-reads the file (tests).
static func reload() -> void:
	_data = {}


static func _read() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {"kinds": {}, "laying": {}}
	return _data
