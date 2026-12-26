class_name CargoWeights
extends RefCounted
## What one cargo box, tank or pod weighs on each hull that sheds them (`data/ships/cargo_weights.json`, the ship generator's own
## part masses), and a Saturn's mass by the boxes on it. A Saturn's `ShipSpec` is the ship fully loaded, so a box off is taken from
## it; a Bokmai's is the bare hull, and `CargoPods` adds its pods.

const DATA_PATH: String = "res://data/ships/cargo_weights.json"

static var _data: Dictionary = {}


## One box of the hull `asset_id`, kg; 0 for a hull that sheds none.
static func box_kg(asset_id: StringName) -> float:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		_data = parsed if parsed is Dictionary else {}
	return float(_data.get(String(asset_id), 0.0))


## Flies Saturn `ship` (for `CargoHull`) by its mass and inertia with only the boxes named in `on` aboard. The boxes off are point masses about the
## hull's center of mass, as the generator counts them; what a tank hull turns by itself is not in that count, so each axis keeps at
## least the share of its inertia that the ship keeps of its mass.
static func weigh(ship: Ship, on: PackedStringArray) -> void:
	var hardpoints: Hardpoints = ship.get_hardpoints()
	if hardpoints == null or ship.spec == null or not hardpoints.cargo_pods.is_empty():
		return
	var spec: ShipSpec = ship.spec
	var each: float = box_kg(spec.asset_id)
	var mass: float = spec.mass
	var inertia: Vector3 = spec.inertia
	for entry: Dictionary in hardpoints.chunks:
		var box: String = String(entry.get("name", ""))
		if not entry.has("mesh") or not FreighterCargo.is_cargo(box) or on.has(box):
			continue
		var r: Vector3 = (entry.get("offset", Vector3.ZERO) as Vector3) - hardpoints.center_of_mass
		mass -= each
		inertia -= each * Vector3(r.y * r.y + r.z * r.z, r.x * r.x + r.z * r.z, r.x * r.x + r.y * r.y)
	ship.set_load(mass, inertia.max(spec.inertia * (mass / spec.mass)))
	if ship.is_inside_tree():
		TierDirector.load_changed(ship)
