class_name AirlockLeaves
extends RefCounted
## The main docking bay's two inner door leaves (M7-T25's props, one instance each in the bay's section), slid apart to open: the
## upper one along its own up, the lower one down it, by the manifest's `main_docking_bay_doors_open_m`. Found from the drum's built
## props.

const KINDS: Array[String] = ["airlock_leaf_upper", "airlock_leaf_lower"]

# Each leaf: {mm: MultiMesh, base: Transform3D, sign: float}, in its section's frame.
var _leaves: Array[Dictionary] = []
var _offset: float = -1.0


## The leaves among `piece`'s props (the drum's `RenderPiece`).
static func find(piece: RenderPiece) -> AirlockLeaves:
	var made := AirlockLeaves.new()
	if piece == null:
		return made
	var nodes: Dictionary = {}
	for node: MultiMeshInstance3D in piece.prop_nodes():
		nodes[String(node.name)] = node
	for k: int in KINDS.size():
		var node := nodes.get("Props_%s" % KINDS[k].to_pascal_case()) as MultiMeshInstance3D
		if node == null or node.multimesh.instance_count < 1:
			continue
		made._leaves.append({"mm": node.multimesh, "base": _placed(piece, KINDS[k], node), "sign": 1.0 if k == 0 else -1.0})
	return made


# A leaf's shut place, from the manifest's placement: a headless run's renderer keeps no instance transforms to read back.
static func _placed(piece: RenderPiece, kind: String, node: MultiMeshInstance3D) -> Transform3D:
	if piece.sections != null:
		for group: Dictionary in piece.sections.prop_groups:
			if group["kind"] == kind and not (group["transforms"] as Array).is_empty():
				return (group["transforms"] as Array)[0]
	return node.multimesh.get_instance_transform(0)


## How many leaves were found (2 on a built station).
func count() -> int:
	return _leaves.size()


## Slides each leaf `metres` from shut (0) away from the seam.
func set_offset(metres: float) -> void:
	if metres == _offset:
		return
	_offset = metres
	for leaf: Dictionary in _leaves:
		var base: Transform3D = leaf["base"]
		var up: Vector3 = base.basis.y.normalized()  # the leaf's own up: the section's on today's station, the turned tunnel's on the model
		leaf["now"] = Transform3D(base.basis, base.origin + up * float(leaf["sign"]) * metres)
		MultiMeshUpload.set_instance_transform(leaf["mm"] as MultiMesh, 0, leaf["now"])


## A leaf's place now (0 upper, 1 lower), in its section's frame: for tests. The one last set, as a headless run's renderer keeps
## no instance transforms to read back.
func leaf_origin(which: int) -> Vector3:
	if which >= _leaves.size():
		return Vector3.ZERO
	return (_leaves[which].get("now", _leaves[which]["base"]) as Transform3D).origin
