class_name CapitalShadows
extends RefCounted
## Whether capital ships cast the key star's shadow: on themselves, on each other and on what flies near them (`settings.capital_shadows`,
## on the Video page). A caster casts and stands on `LightRig.SHADOW_CASTER_LAYER`; nothing changes on the light.
##
## - `near` (the default): capitals in the scene, as they are drawn: the hull or its sections, the rotating pieces, the gun pairs, and the far mesh
##   once it is what is drawn.
## - `all`: those, and the capitals in the low-attention tier (the batches of `FarHulls` that draw a hull).
## - `far_mesh`: the cheap form: far meshes alone, near and far. Near, a hidden copy casts, and its simple shape does not match the hull
##   drawn there; the gun pairs cast none.
## - `craft`: `all`, and the hulls of the small craft in the scene.
##
## Never bays and halls (the star does not light them), doors, marks, windows' and engines' glow, or lights.
##
## A capital dresses itself when it enters the tree, a small craft when it is built; `apply` dresses all of them again when the
## setting changes. The tier's batches are made as they are first drawn, so they are dressed as they join `FarHulls`, by the mesh
## they draw: one that a capital's hull casts with.

const SETTING: StringName = &"capital_shadows"
const OFF: StringName = &"off"
const NEAR: StringName = &"near"
const ALL: StringName = &"all"
const FAR_MESH: StringName = &"far_mesh"
const CRAFT: StringName = &"craft"

# The capitals' hull meshes by id, and whether each is a far level.
static var _hull_meshes: Dictionary[int, bool] = {}
static var _followed: Array[FarHulls] = []


static func mode() -> StringName:
	return StringName(Settings.get_value(SETTING))


## Dresses everything in `tree` for the setting as it is now.
static func apply(tree: SceneTree) -> void:
	for ship: CapitalShip in tree.get_nodes_in_group(CapitalShip.GROUP):
		dress(ship)
	for node: Node in tree.root.find_children("*", "RigidBody3D", true, false):
		if node is Ship:
			dress_craft(node as Ship)
	_followed = _followed.filter(func(hulls: Variant) -> bool: return is_instance_valid(hulls))
	for hulls: FarHulls in _followed:
		_dress_batches(hulls)


## Dresses capital `ship` and has the tier's batches of its hull dressed.
static func dress(ship: CapitalShip) -> void:
	var now: StringName = mode()
	var how := RenderPiece.HullShadows.DRAWN
	if now == OFF:
		how = RenderPiece.HullShadows.NONE
	elif now == FAR_MESH:
		how = RenderPiece.HullShadows.FAR_MESH
	for piece: RenderPiece in pieces_of(ship):
		piece.set_hull_shadows(how)
		if now != OFF:
			var far: Array = piece.far_nodes.map(func(node: MeshInstance3D) -> Mesh: return node.mesh)
			for mesh: Mesh in piece.hull_meshes():
				_hull_meshes[mesh.get_instance_id()] = mesh in far
	for part: MeshInstance3D in gun_parts_of(ship):
		LightRig.set_caster(part, how == RenderPiece.HullShadows.DRAWN)
	var world: WorldFrame = WorldFrame.of(ship)
	if now != OFF and world != null:
		_follow(world)


## Dresses a small craft's hull and far mesh.
static func dress_craft(ship: Ship) -> void:
	for path: String in ["Hull", HullFarMesh.NODE_NAME]:
		var node := ship.get_node_or_null(path) as MeshInstance3D
		if node != null:
			LightRig.set_caster(node, mode() == CRAFT)


## The pieces `ship`'s hull is drawn with: the hull and what turns on it.
static func pieces_of(ship: CapitalShip) -> Array[RenderPiece]:
	var out: Array[RenderPiece] = []
	if ship.hull_piece != null:
		out.append(ship.hull_piece)
	for rotor: CapitalRotor in ship.rotors:
		if rotor.visual_pivot == null:
			continue
		for child: Node in rotor.visual_pivot.get_children():
			if child is RenderPiece:
				out.append(child as RenderPiece)
	return out


## The meshes of `ship`'s turning gun pairs.
static func gun_parts_of(ship: CapitalShip) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for pair: CapitalGunPair in ship.gun_pairs:
		for part: Node in pair.visual_pivot.find_children("*", "MeshInstance3D", true, false):
			out.append(part as MeshInstance3D)
	return out


## One line on what casts now: the setting, the capitals in the scene that cast and the tier's batches that do.
static func describe(tree: SceneTree) -> String:
	var casting: int = 0
	for ship: CapitalShip in tree.get_nodes_in_group(CapitalShip.GROUP):
		casting += 1 if ship.is_visible_in_tree() and ship.hull_piece != null \
				and ship.hull_piece.hull_shadows != RenderPiece.HullShadows.NONE else 0
	var batches: int = 0
	for hulls: Variant in _followed:
		if is_instance_valid(hulls):
			for batch: Node in (hulls as FarHulls).get_children():
				batches += 1 if (batch as MultiMeshInstance3D).visible and _casts(batch as MultiMeshInstance3D) else 0
	return "%s: %d capitals in the scene, %d batches of far ones" % [mode(), casting, batches]


# Dresses the tier's batches of `world`, those there and those to come. `FarHulls` is made on first use, which can be after the
# world's first capital came in.
static func _follow(world: WorldFrame) -> void:
	var hulls: FarHulls = FarHulls.of(world)
	if hulls == null:
		if not world.child_entered_tree.is_connected(_on_world_child):
			world.child_entered_tree.connect(_on_world_child)
	elif not _followed.has(hulls):
		_followed.append(hulls)
		hulls.child_entered_tree.connect(_dress_batch)
		_dress_batches(hulls)


static func _on_world_child(node: Node) -> void:
	if node is FarHulls and not _followed.has(node):
		_followed.append(node as FarHulls)
		node.child_entered_tree.connect(_dress_batch)


static func _dress_batches(hulls: FarHulls) -> void:
	for node: Node in hulls.get_children():
		_dress_batch(node)


# A far mesh coming in over the full hull draws in several part faded batches; the full hull under them casts for both.
static func _dress_batch(node: Node) -> void:
	var batch := node as MultiMeshInstance3D
	if batch == null or batch.multimesh == null or batch.multimesh.mesh == null:
		return
	var id: int = batch.multimesh.mesh.get_instance_id()
	var now: StringName = mode()
	var hull: bool = _hull_meshes.has(id) and batch.transparency == 0.0
	LightRig.set_caster(batch, hull and (now == ALL or now == CRAFT or (now == FAR_MESH and _hull_meshes[id])))


static func _casts(node: GeometryInstance3D) -> bool:
	return node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and (node.layers & LightRig.SHADOW_CASTER_LAYER) != 0
