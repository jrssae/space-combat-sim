class_name WingFoldNode
extends Node3D
## Folds a shuttle's wings on screen (M10-T17, Q73, Q93; the rules are `WingFold`): while the wings are not spread the hull is
## drawn as its break-up chunks, the wings turned about their joints, and the one-piece hull is hidden. A child of the `Ship`,
## made on first use (`attach`) and kept with the pooled ship. The wings' hit volumes turn with them (M10-T53: a folded
## Kestrel rests beside another craft in the Asimov's bay); the hit sweep's own copy of the volumes does not. The fold and the
## hit volumes move on the physics tick, as the bay that waits for folded wings does, so they keep to the sim's clock at any
## sim speed and frame rate; a frame only draws the chunks.
##
## A craft whose fold has a `fight_s` (the Vorlon fighter's petals) also folds in a fight (`join_fight`): from its first shot or the first
## hit it takes until `fight_s` after the last. Two reasons to be folded, then: a bay's (`set_folded`, `snap`) and the fight's. It stays
## so for long, so the hit sweep's volumes follow at the end of such a fold, and far off its far mesh is drawn, folded too.

const NODE_NAME: StringName = &"WingFold"

# The folded far mesh of each far mesh.
static var _folded_far: Dictionary[Mesh, ArrayMesh] = {}

## 0 spread, 1 folded: the share of the fold's time done.
var amount: float = 0.0
var fold_deg: float = 90.0
var fold_s: float = 4.0
var _target: float = 0.0
var _ship: Ship = null
var _fold: Dictionary = {}
var _chunks: Array[Dictionary] = []  # {entry, node}
var _collision_share: float = 0.0  # the fold the hit volumes stand at
var _was: float = 0.0  # the fold at the start of the last tick: a frame draws between it and `amount`
# Folded for a bay; and, for a craft that folds in a fight, how long its fight still lasts, its hull and the share its sweep's volumes are at.
var _for_bay: bool = false
var _fight_left_s: float = 0.0
var _hull: Damageable = null
var _swept_share: float = 0.0
var _far_mesh: Mesh = null


## The fold node of `ship`, made the first time; null when its craft does not fold or its wings are not their own chunks.
static func attach(ship: Ship) -> WingFoldNode:
	if ship == null or ship.spec == null:
		return null
	var found := ship.get_node_or_null(NodePath(NODE_NAME)) as WingFoldNode
	if found != null:
		return found
	var fold: Dictionary = WingFold.of_asset(ship.spec.asset_id)
	if fold.is_empty():
		return null
	var dir: String = Ship.asset_dir(ship.spec)
	var chunks: Array = Hardpoints.load_file(dir.path_join("hardpoints.json")).raw.get("chunks", []) as Array
	if not WingFold.has_parts(chunks, fold):
		return null
	var node := WingFoldNode.new()
	node.name = NODE_NAME
	node.fold_deg = float(fold.get("fold_deg", 90.0))
	node.fold_s = float(fold.get("fold_s", 4.0))
	node._fold = fold
	node._ship = ship
	var plumes: ThrusterVisuals = ThrusterVisuals.of(ship)
	for raw: Variant in chunks:
		var entry: Dictionary = raw
		var mesh: Mesh = MeshAssets.chunk_mesh(dir, str(entry.get("mesh", "")))
		if mesh == null:
			continue
		var part := MeshInstance3D.new()
		part.name = str(entry.get("name", "chunk")).to_pascal_case()
		part.mesh = mesh
		part.visible = false
		node.add_child(part)
		HullSheenMaterial.set_piece(part, WingFold.piece_transform(entry, 0.0, fold).origin)
		node._chunks.append({"entry": entry, "node": part})
		if plumes != null and plumes.drive_light != null:
			plumes.drive_light.join(part, WingFold.piece_transform(entry, 0.0, fold).origin)
	ship.add_child(node)
	node.set_variant(HullSheenMaterial.variant_of_asset(ship.spec.asset_id, ship.display_name()))
	RunningLights.dress_hull(ship)
	node._draw()
	node.set_process(false)
	node.set_physics_process(false)
	return node


## The fold node `ship` already has, else null.
static func of(ship: Node) -> WingFoldNode:
	return ship.get_node_or_null(NodePath(NODE_NAME)) as WingFoldNode if ship != null else null


## Has a craft whose fold has a `fight_s` fold in a fight: `cannon`'s shots and the hits `hull` takes; nothing for any other craft.
static func join_fight(ship: Ship, cannon: PulseCannon, hull: Damageable) -> void:
	if ship.spec == null or not WingFold.of_asset(ship.spec.asset_id).has("fight_s"):
		return
	var node: WingFoldNode = attach(ship)
	if node == null or node._hull == hull:
		return
	node._hull = hull
	cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: node.fight())
	hull.hit_taken.connect(func(_info: HitInfo) -> void: node.fight())
	hull.hits_landed.connect(func(_summary: HitSummary) -> void: node.fight())


## The chunks wear their ship's own coloring (`HullSheenMaterial.set_variant`).
func set_variant(variant: float) -> void:
	for c: Dictionary in _chunks:
		HullSheenMaterial.set_variant(c["node"] as MeshInstance3D, variant)


## The craft is in a fight, for the next `fight_s`.
func fight() -> void:
	if not _ship.can_process():
		return
	_fight_left_s = float(_fold.get("fight_s", 0.0))
	_aim()


## Starts folding (true) or spreading the wings; a craft in a fight spreads them after it.
func set_folded(folded: bool) -> void:
	_for_bay = folded
	_aim()


## Folds or spreads them at once (a craft brought out of a bay already folded).
func snap(folded: bool) -> void:
	_for_bay = folded
	_fight_left_s = 0.0
	_target = 1.0 if folded else 0.0
	amount = _target
	_was = amount
	_draw()
	_sweep_as_folded()
	set_physics_process(false)
	set_process(amount > 0.0)


## Whether the wings are still on their way up or down.
func is_moving() -> bool:
	return amount != _target


func is_folded() -> bool:
	return amount >= 1.0


func is_spread() -> bool:
	return amount <= 0.0


# Out of play (its pool's parking, a berth) its fight is over; folded for a bay it stays so.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED and _fight_left_s > 0.0:
		snap(_for_bay)


# Folds or spreads them, as the bay and the fight have it now.
func _aim() -> void:
	_target = 1.0 if _for_bay or _fight_left_s > 0.0 else 0.0
	_was = amount
	set_physics_process(amount != _target or _fight_left_s > 0.0)
	set_process(amount != _target or amount > 0.0)


# The fold and the wings' hit volumes, one tick on; a frame draws them.
func _physics_process(delta: float) -> void:
	if _fight_left_s > 0.0:
		_fight_left_s -= delta
		if _fight_left_s <= 0.0:
			_aim()
	_was = amount
	if amount != _target:
		amount = WingFold.advance(amount, _target, delta, fold_s)
		_turn_collision()
		if amount == _target:
			_draw_parts(amount)  # there: drawn so at once, the one-piece hull back the tick the wings are spread
			_sweep_as_folded()
	if amount == _target:
		set_physics_process(_fight_left_s > 0.0)
	set_process(amount > 0.0 or _was > 0.0)


func _process(_delta: float) -> void:
	var moving: bool = is_physics_processing() and _was != amount
	_draw_parts(lerpf(_was, amount, Engine.get_physics_interpolation_fraction()) if moving else amount)
	if not moving and amount <= 0.0:
		set_process(false)  # folded, it keeps drawing: a far dot's switch shows the one-piece hull again


func _draw() -> void:
	_draw_parts(amount)
	_turn_collision()


# Spread: the one-piece hull, as from inside the cockpit, whose view of the hull has nothing that folds. Otherwise the chunks, the wings
# part way up (`at`, the fold as drawn).
func _draw_parts(at: float) -> void:
	var whole: bool = at <= 0.0 or (_fold.has("parts") and _ship != null and _ship.is_cockpit_interior_visible())
	var far: bool = _ship != null and _ship.is_far_dot()
	if _ship != null and _ship.hull != null:
		_ship.hull.visible = whole and not far
	var share: float = WingFold.eased(at)
	for c: Dictionary in _chunks:
		var part: MeshInstance3D = c["node"]
		part.visible = not whole and not far
		part.transform = WingFold.piece_transform(c["entry"], share, _fold)
	if _fold.has("parts"):
		_draw_far(not whole and not far, share)


# Past its swap the chunks give way to the hull's far mesh, as the hull does: spread or folded, whichever is nearer.
func _draw_far(in_chunks: bool, share: float) -> void:
	var node := _ship.get_node_or_null(NodePath(HullFarMesh.NODE_NAME)) as HullFarMesh if _ship != null else null
	if node == null:
		return
	if _far_mesh == null:
		_far_mesh = node.mesh
		_give_way(node)
	var wanted: Mesh = _folded(_far_mesh) if in_chunks and share >= 0.5 else _far_mesh
	if node.mesh != wanted:
		_give_way(null)  # the renderer takes no other mesh for a node that hidden ones still give way to
		node.mesh = wanted
		_give_way(node)
	if in_chunks:
		node.visible = FarMeshRange.mode != FarMeshRange.Mode.FULL


# Has the hull and its chunks stop drawing where `far` is drawn (null: where nothing is).
func _give_way(far: HullFarMesh) -> void:
	var drawn: Array[MeshInstance3D] = [_ship.hull]
	for c: Dictionary in _chunks:
		drawn.append(c["node"])
	for part: MeshInstance3D in drawn:
		part.visibility_parent = part.get_path_to(far) if far != null else NodePath()


func _folded(mesh: Mesh) -> Mesh:
	if not _folded_far.has(mesh):
		var hardpoints: Hardpoints = _ship.get_hardpoints()
		_folded_far[mesh] = WingFold.folded_mesh(mesh, hardpoints.collision, hardpoints.raw.get("chunks", []) as Array, _fold)
	return _folded_far[mesh]


# The wings' hit volumes turned to the fold, when it moved.
func _turn_collision() -> void:
	var share: float = WingFold.eased(amount)
	if _ship != null and not is_equal_approx(share, _collision_share):
		for c: Dictionary in _chunks:
			var chunk_name: String = str((c["entry"] as Dictionary).get("name", ""))
			if WingFold.moves(chunk_name, _fold):
				_ship.turn_collision(chunk_name, WingFold.part_turn(c["entry"], share, _fold))
	_collision_share = share


# The hit sweep's volumes at the end of a fold, for a craft that fights folded.
func _sweep_as_folded() -> void:
	if _hull == null or is_equal_approx(amount, _swept_share):
		return
	_swept_share = amount
	var hardpoints: Hardpoints = _ship.get_hardpoints()
	_hull.set_volumes(hardpoints.collision if amount <= 0.0 \
			else WingFold.turned_volumes(hardpoints.collision, hardpoints.raw.get("chunks", []) as Array, _fold, amount))
