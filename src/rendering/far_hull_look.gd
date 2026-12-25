class_name FarHullLook
extends RefCounted
## What a kind of ship in the low-attention tier is drawn with, for `FarHulls`: every mesh its body would show out there, as the
## batches of instances the native core fills each frame (`tier_set_look`, `native/src/tier_draw.rs`).
##
## A fighter or a stand-in is one mesh, a freighter its hull and the far mesh that takes over from it. A capital is its body's own picture, taken apart once and shared by every ship
## of its type: each piece's full meshes and the far mesh that takes over from them (`FarMeshRange.in_tier`), its rotating sections on
## their pivots, its gun pairs in the poses each ship holds them in, and the lights at its masts, or a hulk's dark hull and no lights.

## What ends nearer than this, m, is never seen in the tier and is left out.
const NEAREST_M: float = 5000.0

## Where its pieces' swaps are: the look's section (-1 for the hull), the far mesh's middle and its farthest reach from the ship's, m,
## and its manifest entry.
class Swap:
	var section: int = -1
	var middle: Vector3 = Vector3.ZERO
	var off_middle_m: float = 0.0
	var lod: Dictionary = {}

## The batch of its first mesh: the only one of a look that is one mesh, and a freighter's far mesh.
var first_batch: int = -1
## Its batches; of those a far mesh fades in through, the first.
var batches: PackedInt32Array = []
## The ship's gun pairs it draws, by their place among them; each has two poses of the ship's own (`CapitalGunPair.picture_poses`).
var guns: PackedInt32Array = []
## The swap of its hull, which hides the marks painted there; -1 for a hull with no far mesh.
var hull_swap: int = -1
## Whether its lights are out (a hulk's).
var dark: bool = false

var _sections := PackedInt32Array()  # the place among the ship's rotors of each section that turns
var _swaps: Array[Swap] = []
var _parts := PackedFloat64Array()


## The look of a ship drawn as `mesh` alone.
static func of_mesh(mesh: Mesh, hulls: FarHulls) -> FarHullLook:
	var look := FarHullLook.new()
	look.first_batch = hulls.batch_of(FarHullBatch.of_mesh(mesh))
	look._add(look.first_batch, mesh.get_aabb(), Transform3D.IDENTITY)
	return look


## The look of a ship drawn as `hull`, and past the swap `lod` says as `far`.
static func of_ship(hull: Mesh, far: Mesh, lod: Dictionary, hulls: FarHulls) -> FarHullLook:
	var look := FarHullLook.new()
	look.hull_swap = look._add_swap(far.get_aabb(), Transform3D.IDENTITY, -1, 0.0, lod)
	look.first_batch = hulls.batch_of(FarHullBatch.of_mesh(far), true)
	look._add(look.first_batch, far.get_aabb(), Transform3D.IDENTITY, -1, look.hull_swap, true)
	look.batches.append(look.first_batch + 1)
	look._add(hulls.batch_of(FarHullBatch.of_mesh(hull)), hull.get_aabb(), Transform3D.IDENTITY, -1, look.hull_swap)
	return look


## Capital `ship`'s look, lit or `p_dark`; null before its hull is generated.
static func of_capital(ship: CapitalShip, p_dark: bool, hulls: FarHulls) -> FarHullLook:
	var look := FarHullLook.new()
	look.dark = p_dark
	var apart: Array[Node] = [ship.tip_lights]
	if ship.hull_piece != null:
		apart.append(ship.hull_piece)
		look.hull_swap = look._add_piece(ship.hull_piece, -1, 0.0, hulls)
	for i: int in ship.rotors.size():
		apart.append(ship.rotors[i].visual_pivot)
		if ship.rotors[i].spin_rad_s != 0.0:
			var turning: CapitalRotor = ship.rotors[i]
			look._sections.append(i)
			for child: Node in turning.visual_pivot.get_children():
				look._add_piece(child as RenderPiece, look._sections.size() - 1, turning.pivot.length(), hulls)
	look._add_shown(ship, Transform3D.IDENTITY, -1, -1, hulls, apart)
	if look._parts.is_empty():
		return null
	for k: int in ship.gun_pairs.size():
		look._add_guns(ship.gun_pairs[k], k, hulls)
	if ship.tip_lights != null and not p_dark:
		look._add_lights(ship.tip_lights, hulls)
	return look


## Gives `core` the look as class `index`, its swaps as `mode` has them for ships that go into the tier at `edge_m`. They are those of a
## view of no zoom: the core scales what `in_tier` made of them with each view (`FarSwaps.scale`), so a swap brought in to the edge goes
## out again with a long lens.
func hand_to(core: Object, index: int, mode: FarMeshRange.Mode, edge_m: float) -> void:
	var swaps := PackedFloat64Array()
	for swap: Swap in _swaps:
		var fade: Vector2 = FarMeshRange.fade_m(FarMeshRange.in_tier(swap.lod, edge_m + swap.off_middle_m), mode)
		swaps.append_array([swap.section, swap.middle.x, swap.middle.y, swap.middle.z, fade.x, fade.y])
	core.tier_set_look(index, _sections, swaps, _parts)


# A piece of the hull: its far mesh, if it has one, and everything else on it but the marks, which are each ship's own. Its swap, or -1.
func _add_piece(piece: RenderPiece, section: int, off_m: float, hulls: FarHulls) -> int:
	if piece == null:
		return -1
	var swap_index: int = -1
	if piece.far_node != null:
		var box: AABB = piece.far_node.mesh.get_aabb()
		swap_index = _add_swap(box, piece.transform, section, off_m, piece.far_lod)
		var batch: int = hulls.batch_of(FarHullBatch.of_node(piece.far_node, piece.far_node.mesh, dark), true)
		_add(batch, box, piece.transform, section, swap_index, true)
		batches.append(batch + 1)
	_add_shown(piece, piece.transform, section, swap_index, hulls, [piece.far_node])
	return swap_index


# The swap `lod` says to a far mesh of `box` at `at`; its place among the look's.
func _add_swap(box: AABB, at: Transform3D, section: int, off_m: float, lod: Dictionary) -> int:
	var swap := Swap.new()
	swap.section = section
	swap.middle = at * box.get_center()
	swap.off_middle_m = off_m + box.get_center().length()
	swap.lod = lod
	_swaps.append(swap)
	return _swaps.size() - 1


# Every mesh under `from` that is shown far away; `at` is `from`'s place in its section's frame. Other bodies and what `apart` names
# stay out.
func _add_shown(from: Node, at: Transform3D, section: int, swap: int, hulls: FarHulls, apart: Array[Node] = []) -> void:
	for child: Node in from.get_children():
		var node := child as Node3D
		if node == null or not node.visible or node.top_level or node is CollisionObject3D or node is HullMarkNode or node in apart:
			continue
		var pose: Transform3D = at * node.transform
		var drawn := node as GeometryInstance3D
		var ends: float = drawn.visibility_range_end if drawn != null else 0.0
		if drawn is MeshInstance3D and (drawn as MeshInstance3D).mesh != null and _is_seen(ends):
			var mesh: Mesh = (drawn as MeshInstance3D).mesh
			_add(hulls.batch_of(FarHullBatch.of_node(drawn, mesh, dark)), mesh.get_aabb(), pose, section, swap, false, -1, ends)
		elif drawn is MultiMeshInstance3D and (drawn as MultiMeshInstance3D).multimesh != null and _is_seen(ends):
			var many: MultiMesh = (drawn as MultiMeshInstance3D).multimesh
			var batch: int = hulls.batch_of(FarHullBatch.of_node(drawn, many.mesh, dark))
			for k: int in many.instance_count:
				_add(batch, many.mesh.get_aabb(), pose * many.get_instance_transform(k), section, swap, false, -1, ends)
		_add_shown(node, pose, section, swap, hulls, apart)


func _add_guns(pair: CapitalGunPair, index: int, hulls: FarHulls) -> void:
	for part: MeshInstance3D in pair.visual_pivot.find_children("*", "MeshInstance3D", true, false):
		if not _is_seen(part.visibility_range_end):
			continue
		if not guns.has(index):
			guns.append(index)
		var held: int = 2 * guns.find(index) + (1 if pair.tilts(part) else 0)
		_add(hulls.batch_of(FarHullBatch.of_node(part, part.mesh, dark)), part.mesh.get_aabb(), part.transform, -1, -1, false, held, part.visibility_range_end)


# The lights at the masts, each to where it is too faint to light a pixel: nearer in a wide view than in a narrow one.
func _add_lights(lights: CapitalTipLights, hulls: FarHulls) -> void:
	var batch: int = hulls.batch_of(FarHullBatch.of_node(lights, lights.multimesh.mesh, false))
	var places: PackedVector3Array = lights.point_places()
	var tints: PackedColorArray = lights.point_tints()
	for i: int in places.size():
		_add(batch, AABB(-Vector3.ONE * CapitalTipLights.CULL_MARGIN_M, Vector3.ONE * 2.0 * CapitalTipLights.CULL_MARGIN_M),
				Transform3D(Basis.IDENTITY, places[i]), -1, -1, false, -1, -CapitalTipLights.seen_m(tints[i]), tints[i])


static func _is_seen(ends_m: float) -> bool:
	return ends_m <= 0.0 or ends_m > NEAREST_M


# One mesh, bounded by `box`, as `tier_set_look` takes it. A negative `ends_m` is for a view of no zoom, and grows with it.
func _add(batch: int, box: AABB, at: Transform3D, section: int = -1, swap: int = -1, far: bool = false, held: int = -1, ends_m: float = 0.0,
		custom: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	if not batches.has(batch):
		batches.append(batch)
	var middle: Vector3 = box.get_center()
	var reach: float = maxf(box.position.length(), box.end.length()) * _widest(at.basis.get_scale())
	var tinted: bool = custom.a == 0.0
	_parts.append_array([batch, swap, float(far), section, held, ends_m, reach, float(tinted), middle.x, middle.y, middle.z,
			at.basis.x.x, at.basis.y.x, at.basis.z.x, at.basis.x.y, at.basis.y.y, at.basis.z.y, at.basis.x.z, at.basis.y.z, at.basis.z.z,
			at.origin.x, at.origin.y, at.origin.z, custom.r, custom.g, custom.b, custom.a])


static func _widest(scale: Vector3) -> float:
	return maxf(absf(scale.x), maxf(absf(scale.y), absf(scale.z)))
