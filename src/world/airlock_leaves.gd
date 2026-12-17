class_name AirlockLeaves
extends RefCounted
## The main docking bay's two inner door leaves (M7-T25's props, one instance each in the bay's section), slid apart to open: the
## upper one along the bay's up, the lower one down it, by the manifest's `main_docking_bay_doors_open_m`. Found from the drum's
## built props. Leaves built of the hull's own surface (`PieceSections.prop_hull`, the reference model's) are drawn with their
## section's hull material, floods and all, once the station's lights have made it (`dress`). The reference model's cargo bay doors
## are the same leaves on the frame, sliding sideways (`CARGO_KINDS`, `StationCargoDoors`).

const KINDS: Array[String] = ["airlock_leaf_upper", "airlock_leaf_lower"]
## The cargo bay doors' leaves: the starboard one slides along `slide`, the port one against it.
const CARGO_KINDS: Array[String] = ["cargo_door_leaf_starboard", "cargo_door_leaf_port"]
const PIECE_OFFSET: StringName = &"piece_offset"
const ALBEDO_TINT: StringName = &"albedo_tint"
## The tint a hull-surfaced leaf's paint is drawn with: the back wall's panelling the leaves wear is pale, and under the tunnel's
## mouth floods (red with some orange) it read pale pink; the show's doors are as dark a red as the walls.
const HULL_TINT := Vector3(0.42, 0.1, 0.09)

# Each leaf: {mm: MultiMesh, node: MultiMeshInstance3D, base: Transform3D, sign: float, hull: bool, now: Transform3D}, in its
# section's frame.
var _leaves: Array[Dictionary] = []
var _offset: float = -1.0
## The way the upper leaf slides open, in its section's frame (the bay's up).
var slide: Vector3 = Vector3.UP
## The tint hull-surfaced leaves are drawn with (`HULL_TINT` for the docking bay's; the cargo bay's wear their walls' paint as is).
var tint: Vector3 = HULL_TINT


## The leaves among `piece`'s props (the drum's `RenderPiece`), sliding along `up`: the docking bay's, or the `kinds` named (the
## first slides along `up`, the second against it).
static func find(piece: RenderPiece, up: Vector3 = Vector3.UP, kinds: Array[String] = KINDS) -> AirlockLeaves:
	var made := AirlockLeaves.new()
	made.slide = up.normalized() if up.length() > 0.0 else Vector3.UP
	if piece == null:
		return made
	var nodes: Dictionary = {}
	for node: MultiMeshInstance3D in piece.prop_nodes():
		nodes[String(node.name)] = node
	for k: int in kinds.size():
		var node := nodes.get("Props_%s" % kinds[k].to_pascal_case()) as MultiMeshInstance3D
		if node == null or node.multimesh.instance_count < 1:
			continue
		var hull: bool = piece.sections != null and piece.sections.prop_hull.has(kinds[k])
		made._leaves.append({"mm": node.multimesh, "node": node, "base": _placed(piece, kinds[k], node), "sign": 1.0 if k == 0 else -1.0,
				"hull": hull})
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


## A leaf's node (0 upper, 1 lower), or null.
func node_of(which: int) -> MultiMeshInstance3D:
	return _leaves[which]["node"] if which < _leaves.size() else null


## Whether the leaves are drawn with their section's hull material.
func on_hull() -> bool:
	for leaf: Dictionary in _leaves:
		if not bool(leaf["hull"]):
			return false
	return not _leaves.is_empty()


## Gives each hull-surfaced leaf its section's material: the tunnel's inner faces' (their copy with the floods, once the station's
## lights made one), else the section's own.
func dress() -> void:
	for leaf: Dictionary in _leaves:
		if not bool(leaf["hull"]):
			continue
		var node: MultiMeshInstance3D = leaf["node"]
		var section := node.get_parent() as MeshInstance3D
		if section == null:
			continue
		var inside := section.get_node_or_null(^"Interior") as MeshInstance3D
		var from: MeshInstance3D = inside if inside != null and inside.mesh != null else section
		if from.mesh == null or from.mesh.get_surface_count() < 1:
			continue
		var material: Material = from.get_surface_override_material(0)
		node.material_override = material if material != null else from.mesh.surface_get_material(0)
		node.set_instance_shader_parameter(ALBEDO_TINT, tint)
	_offset = -1.0
	set_offset(0.0)


## Slides each leaf `metres` from shut (0) away from the seam.
func set_offset(metres: float) -> void:
	if metres == _offset:
		return
	_offset = metres
	for leaf: Dictionary in _leaves:
		var base: Transform3D = leaf["base"]
		var moved: Vector3 = slide * float(leaf["sign"]) * metres
		leaf["now"] = Transform3D(base.basis, base.origin + moved)
		MultiMeshUpload.set_instance_transform(leaf["mm"] as MultiMesh, 0, leaf["now"])
		if bool(leaf["hull"]):
			# The hull shader lights a vertex where the mesh puts it, plus this offset: the section's place and the slide.
			var node: MultiMeshInstance3D = leaf["node"]
			var section := node.get_parent() as Node3D
			node.set_instance_shader_parameter(PIECE_OFFSET, (section.position if section != null else Vector3.ZERO) + moved)


## A leaf's place now (0 upper, 1 lower), in its section's frame: for tests. The one last set, as a headless run's renderer keeps
## no instance transforms to read back.
func leaf_origin(which: int) -> Vector3:
	if which >= _leaves.size():
		return Vector3.ZERO
	return (_leaves[which].get("now", _leaves[which]["base"]) as Transform3D).origin
