class_name CargoHull
extends RefCounted
## What of a Saturn's cargo is on its hull now, and everything that follows from it: its weight (`CargoWeights`), its shapes in Jolt,
## the hit volumes that bolts, beams, blasts, rams and turrets use with the bounds others keep clear of, and its parts as drawn in a
## wireframe or shed in a break-up. The hull as built has every box; `Ship.boxes_off` names those that are not there. A Bokmai's pods
## are `CargoPods`', which does the same for them.

## A box's hit volume has its middle this near the box's own, m (the next volume, its rail or its brace, is over 10 m off).
const SAME_PLACE_M: float = 1.0


## Puts the boxes named in `on` on `ship`'s hull and takes the others off it.
static func set_aboard(ship: Ship, on: PackedStringArray) -> void:
	var hardpoints: Hardpoints = ship.get_hardpoints()
	if hardpoints == null or ship.spec == null or not hardpoints.cargo_pods.is_empty():
		return
	var off := PackedStringArray()
	for entry: Dictionary in _boxes(hardpoints):
		if not on.has(String(entry["name"])):
			off.append(String(entry["name"]))
	if off == ship.boxes_off:
		return
	ship.boxes_off = off
	CargoWeights.weigh(ship, on)
	var gone: PackedInt32Array = _volumes_of(hardpoints, off)
	ship.take_off_volumes(gone)
	var damageable: Damageable = Damageable.of(ship)
	if damageable != null and damageable.hull != null:
		var left: Array[Dictionary] = []
		for i: int in hardpoints.collision.size():
			if not gone.has(i):
				left.append(hardpoints.collision[i])
		damageable.set_volumes(left)
	if ship.is_inside_tree():
		ContactScan.touch(ship)  # the core reads the hull's new bounding radius at its next sync


## The break-up chunks still on `ship`: all but its boxes that are off.
static func chunks_aboard(ship: Ship, chunks: Array[Dictionary]) -> Array[Dictionary]:
	if ship.boxes_off.is_empty():
		return chunks
	return chunks.filter(func(entry: Dictionary) -> bool: return not ship.boxes_off.has(String(entry.get("name", ""))))


## `ship`'s hull as drawn parts (`{mesh, transform}`, ship frame) without the boxes that are off; empty while it is whole.
static func parts(ship: Ship) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if ship.boxes_off.is_empty():
		return out
	for entry: Dictionary in chunks_aboard(ship, ship.get_hardpoints().chunks):
		var mesh: Mesh = MeshAssets.chunk_mesh(Ship.asset_dir(ship.spec), String(entry.get("mesh", ""))) if entry.has("mesh") else null
		if mesh != null:
			out.append({"mesh": mesh, "transform": Transform3D(Basis.IDENTITY, entry["offset"] as Vector3)})
	return out


# The chunks that are cargo.
static func _boxes(hardpoints: Hardpoints) -> Array[Dictionary]:
	return hardpoints.chunks.filter(func(entry: Dictionary) -> bool:
		return entry.has("mesh") and FreighterCargo.is_cargo(String(entry.get("name", ""))))


# Which of the hull's collision entries are the boxes named in `names`: the ones in their place.
static func _volumes_of(hardpoints: Hardpoints, names: PackedStringArray) -> PackedInt32Array:
	var out := PackedInt32Array()
	for entry: Dictionary in _boxes(hardpoints):
		if not names.has(String(entry["name"])):
			continue
		var at: Vector3 = entry["offset"]
		for i: int in hardpoints.collision.size():
			if (hardpoints.collision[i]["transform"] as Transform3D).origin.distance_to(at) <= SAME_PLACE_M:
				out.append(i)
	return out
