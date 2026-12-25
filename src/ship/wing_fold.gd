class_name WingFold
extends RefCounted
## How an atmospheric shuttle folds its wings for a bay (M10-T17, Q73, Q93: the Kestrel's fold up 90 degrees at their root
## joints, the Centauri shuttle's 110, Q99): the fold's numbers (`data/ships/wing_folds.json`) and the pose of each wing at a
## share of the fold. Pure; `WingFoldNode` draws it from the hull's break-up chunks, the wings already being their own meshes.
##
## A wing turns about its root joint (its chunk's `joint`) round the hull's length (+Z), its tip going up: the starboard wing
## (+X) by +angle, the port wing by -angle. A craft whose moving pieces are others (the Vorlon fighter's petals) names each of them in
## its fold's `parts`, with the axis it turns round and by how much; `fight_s` keeps them closed that long after a shot or a hit.

const DATA_PATH: String = "res://data/ships/wing_folds.json"
## The chunks that are wings.
const WINGS: PackedStringArray = ["wing_l", "wing_r"]

static var _data: Dictionary = {}
static var _loaded: bool = false


## The fold of craft `asset` (`{fold_deg, fold_s, station_bay, fight_s, parts}`), empty when it does not fold.
static func of_asset(asset: String) -> Dictionary:
	if not _loaded:
		_loaded = true
		var text: String = FileAccess.get_file_as_string(DATA_PATH)
		var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
		_data = parsed if parsed is Dictionary else {}
	var found: Variant = _data.get(asset)
	return (found as Dictionary).duplicate() if found is Dictionary else {}


## Whether craft `asset` flies into the station's docking bay with its wings folded (`station_bay`): it does not fit it spread.
static func folds_for_station(asset: String) -> bool:
	return bool(of_asset(asset).get("station_bay", false))


## Whether a hull's `chunks` (`hardpoints.json`) have both wings as their own pieces, with joints.
static func has_wings(chunks: Array) -> bool:
	var found: int = 0
	for raw: Variant in chunks:
		if raw is Dictionary and WINGS.has(str((raw as Dictionary).get("name", ""))) and (raw as Dictionary).has("joint"):
			found += 1
	return found == WINGS.size()


## Whether chunk `chunk_name` moves in `fold`: one of its `parts`, or a wing for a fold that names none.
static func moves(chunk_name: String, fold: Dictionary) -> bool:
	return (fold["parts"] as Dictionary).has(chunk_name) if fold.has("parts") else WINGS.has(chunk_name)


## Whether a hull's `chunks` have every piece `fold` moves, with joints.
static func has_parts(chunks: Array, fold: Dictionary) -> bool:
	if not fold.has("parts"):
		return has_wings(chunks)
	var found: Array = chunks.filter(func(raw: Variant) -> bool:
		return raw is Dictionary and moves(str((raw as Dictionary).get("name", "")), fold) and (raw as Dictionary).has("joint"))
	return found.size() == (fold["parts"] as Dictionary).size()


## How a moving chunk of `fold` and everything on it is turned about its joint with the fold `amount` done.
static func part_turn(chunk: Dictionary, amount: float, fold: Dictionary) -> Transform3D:
	if not fold.has("parts"):
		return wing_turn(chunk, amount, float(fold.get("fold_deg", 0.0)))
	var part: Dictionary = (fold["parts"] as Dictionary)[str(chunk.get("name", ""))]
	var joint: Vector3 = _vec(chunk.get("joint"))
	var turn := Basis(_vec(part.get("axis")).normalized(), deg_to_rad(float(part.get("deg", 0.0))) * clampf(amount, 0.0, 1.0))
	return Transform3D(turn, joint - turn * joint)


## A hull's `collision` with the volumes of its moving `chunks` (named after them) turned as `fold` has them at `amount`.
static func turned_volumes(collision: Array[Dictionary], chunks: Array, fold: Dictionary, amount: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in collision:
		var turned: Dictionary = entry.duplicate()
		for raw: Variant in chunks:
			var chunk_name: String = str((raw as Dictionary).get("name", "")) if raw is Dictionary else ""
			if moves(chunk_name, fold) and str(entry["name"]).begins_with(chunk_name):
				turned["transform"] = part_turn(raw, amount, fold) * (entry["transform"] as Transform3D)
		out.append(turned)
	return out


## `mesh` (a hull's far mesh, one piece) with its moving parts turned as `fold` has them folded: each vertex goes with the chunk whose
## hit volume it lies nearest to.
static func folded_mesh(mesh: Mesh, collision: Array[Dictionary], chunks: Array, fold: Dictionary) -> ArrayMesh:
	var turns: Array[Transform3D] = []
	for entry: Dictionary in collision:
		var turn := Transform3D.IDENTITY
		for raw: Variant in chunks:
			if raw is Dictionary and moves(str((raw as Dictionary).get("name", "")), fold) \
					and str(entry["name"]).begins_with(str((raw as Dictionary)["name"])):
				turn = part_turn(raw, 1.0, fold)
		turns.append(turn)
	var out := ArrayMesh.new()
	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
		for i: int in at.size():
			var turn: Transform3D = turns[_nearest_volume(at[i], collision)]
			at[i] = turn * at[i]
			normals[i] = turn.basis * normals[i]
			if not tangents.is_empty():
				var t: Vector3 = turn.basis * Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
				tangents[4 * i] = t.x
				tangents[4 * i + 1] = t.y
				tangents[4 * i + 2] = t.z
		arrays[Mesh.ARRAY_VERTEX] = at
		arrays[Mesh.ARRAY_NORMAL] = normals
		if not tangents.is_empty():
			arrays[Mesh.ARRAY_TANGENT] = tangents
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, mesh.surface_get_material(s))
	return out


# The box or capsule of `collision` that `at` lies in or nearest to.
static func _nearest_volume(at: Vector3, collision: Array[Dictionary]) -> int:
	var best: int = 0
	var least: float = INF
	for k: int in collision.size():
		var shape: Shape3D = collision[k]["shape"]
		var local: Vector3 = ((collision[k]["transform"] as Transform3D).affine_inverse() * at).abs()
		var half: Vector3 = (shape as BoxShape3D).size * 0.5 if shape is BoxShape3D else Vector3.ZERO
		if shape is CapsuleShape3D:
			var r: float = (shape as CapsuleShape3D).radius
			half = Vector3(r, 0.5 * (shape as CapsuleShape3D).height, r)
		var away: float = (local - half).max(Vector3.ZERO).length_squared()
		if away < least:
			least = away
			best = k
	return best


## Where chunk `chunk` is drawn in the hull's frame with the fold `amount` done (0 spread, 1 folded) of `fold_deg`: its own
## place, a wing turned up about its joint.
static func chunk_transform(chunk: Dictionary, amount: float, fold_deg: float) -> Transform3D:
	var at := Transform3D(Basis.IDENTITY, _vec(chunk.get("offset")))
	var chunk_name: String = str(chunk.get("name", ""))
	if not WINGS.has(chunk_name):
		return at
	return wing_turn(chunk, amount, fold_deg) * at


## The same for a chunk of a craft that folds by `fold`.
static func piece_transform(chunk: Dictionary, amount: float, fold: Dictionary) -> Transform3D:
	var at := Transform3D(Basis.IDENTITY, _vec(chunk.get("offset")))
	return part_turn(chunk, amount, fold) * at if moves(str(chunk.get("name", "")), fold) else at


## How a wing chunk and everything on it (its hit volumes) is turned about its joint with the fold `amount` done.
static func wing_turn(chunk: Dictionary, amount: float, fold_deg: float) -> Transform3D:
	var joint: Vector3 = _vec(chunk.get("joint"))
	var side: float = 1.0 if joint.x >= 0.0 else -1.0
	var turn := Basis(Vector3.BACK, side * deg_to_rad(fold_deg) * clampf(amount, 0.0, 1.0))
	return Transform3D(turn, joint - turn * joint)


## `amount` moved toward `target` by `delta` seconds of a fold that takes `fold_s`, eased at both ends by the caller's draw.
static func advance(amount: float, target: float, delta: float, fold_s: float) -> float:
	return move_toward(amount, target, delta / maxf(fold_s, 0.01))


## The fold's share drawn for `amount` of its time: easing in and out.
static func eased(amount: float) -> float:
	var t: float = clampf(amount, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _vec(v: Variant) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() == 3 else Vector3.ZERO
