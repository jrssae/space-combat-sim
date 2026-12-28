class_name FarHullLook
extends RefCounted
## What a kind of ship in the low-attention tier is drawn with, for `FarHulls`: every mesh its body would show out there, as the
## batches of instances the native core fills each frame (`tier_set_look`, `native/src/tier_draw.rs`).
##
## A fighter is one mesh, a freighter its hull and the far mesh that takes over from it. A capital is its body's own picture, taken apart once and shared by every ship
## of its type: each piece's full meshes and the far levels that take over from them (`FarMeshRange.in_tier`), its rotating sections on
## their pivots, its gun pairs in the poses each ship holds them in, and the lights at its masts; a hulk's hull is dark, and one with its outside
## lights off shows its drive's alone.

## What ends nearer than this, m, is never seen in the tier and is left out.
const NEAREST_M: float = 5000.0

## Where its pieces' swaps are, a level each: which of its piece's levels it is, 0 the nearest, and of how many, the look's section (-1
## for the hull), the level's middle and its farthest reach from the ship's, m, and its manifest entry.
class Swap:
	var level: int = 0
	var count: int = 1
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
## How much of its light shows.
var glow: FarHullBatch.Glow = FarHullBatch.Glow.LIT

var _sections := PackedInt32Array()  # the place among the ship's rotors of each section that turns
var _swaps: Array[Swap] = []
var _pieces: int = 0  # how many of its pieces have a far level
var _parts := PackedFloat64Array()


## The look of a ship drawn as `mesh` alone. `dark_with`: its thrusters when its outside lights are off, null when they are on.
static func of_mesh(mesh: Mesh, hulls: FarHulls, dark_with: ThrusterLayout = null) -> FarHullLook:
	var look := FarHullLook.new()
	look.first_batch = hulls.batch_of(_craft_batch(mesh, dark_with))
	look._add(look.first_batch, mesh.get_aabb(), Transform3D.IDENTITY)
	return look


## The look of a ship drawn as `hull`, and past the swap `lod` says as `far`; `dark_with` as for `of_mesh`.
static func of_ship(hull: Mesh, far: Mesh, lod: Dictionary, hulls: FarHulls, dark_with: ThrusterLayout = null) -> FarHullLook:
	var look := FarHullLook.new()
	look.hull_swap = look._add_swap(0, 1, far.get_aabb(), Transform3D.IDENTITY, -1, 0.0, lod)
	look.first_batch = hulls.batch_of(_craft_batch(far, dark_with), true)
	look._add(look.first_batch, far.get_aabb(), Transform3D.IDENTITY, -1, look.hull_swap, 1)
	look.batches.append(look.first_batch + 1)
	look._add(hulls.batch_of(_craft_batch(hull, dark_with)), hull.get_aabb(), Transform3D.IDENTITY, -1, look.hull_swap)
	return look


static func _craft_batch(mesh: Mesh, dark_with: ThrusterLayout) -> FarHullBatch:
	return FarHullBatch.of_mesh(mesh) if dark_with == null else FarHullBatch.of_dark_craft(mesh, dark_with)


## Capital `ship`'s look with as much of its light as `p_glow` says; null before its hull is generated.
static func of_capital(ship: CapitalShip, p_glow: FarHullBatch.Glow, hulls: FarHulls) -> FarHullLook:
	var look := FarHullLook.new()
	look.glow = p_glow
	var apart: Array[Node] = [ship.tip_lights]
	if ship.hull_piece != null:
		apart.append(ship.hull_piece)
		look.hull_swap = look._add_piece(ship.hull_piece, -1, 0.0, hulls)
	for i: int in ship.rotors.size():
		apart.append(ship.rotors[i].visual_pivot)
		if ship.rotors[i].turns():
			var turning: CapitalRotor = ship.rotors[i]
			look._sections.append(i)
			for child: Node in turning.visual_pivot.get_children():
				look._add_piece(child as RenderPiece, look._sections.size() - 1, turning.pivot.length(), hulls)
			look._add_lights(turning.tip_lights, look._sections.size() - 1, hulls)
	look._add_shown(ship, Transform3D.IDENTITY, -1, -1, hulls, apart)
	if look._parts.is_empty():
		return null
	for k: int in ship.gun_pairs.size():
		look._add_guns(ship.gun_pairs[k], k, hulls)
	look._add_lights(ship.tip_lights, -1, hulls)
	return look


## Gives `core` the look as class `index`, its swaps as `FarMeshRange.mode` has them for ships that go into the tier at `edge_m`. They are those of a
## view of no zoom: the core scales what `in_tier` made of them with each view (`FarSwaps.scale`), so a swap brought in to the edge goes
## out again with a long lens. Only a piece's last level is brought in: a nearer one is on screen at the edge as it is on a body.
func hand_to(core: Object, index: int, edge_m: float) -> void:
	var swaps := PackedFloat64Array()
	for swap: Swap in _swaps:
		var lod: Dictionary = FarMeshRange.in_tier(swap.lod, edge_m + swap.off_middle_m) if swap.level == swap.count - 1 else swap.lod
		var fade: Vector2 = FarMeshRange.fade_m(lod, FarMeshRange.mode_of(swap.level, swap.count))
		swaps.append_array([swap.section, swap.middle.x, swap.middle.y, swap.middle.z, fade.x, fade.y, swap.level])
	core.tier_set_look(index, _sections, swaps, _parts)


# A piece of the hull: its far levels, if it has any, and everything else on it but the marks, which are each ship's own. Its swap, or -1.
func _add_piece(piece: RenderPiece, section: int, off_m: float, hulls: FarHulls) -> int:
	if piece == null:
		return -1
	var swap_index: int = -1
	for k: int in piece.far_nodes.size():
		var node: MeshInstance3D = piece.far_nodes[k]
		var box: AABB = node.mesh.get_aabb()
		swap_index = _add_swap(k, piece.far_nodes.size(), box, piece.transform, section, off_m, piece.far_levels[k])
		var batch: int = hulls.batch_of(FarHullBatch.of_node(node, node.mesh, glow), true)
		_add(batch, box, piece.transform, section, swap_index, k + 1)
		batches.append(batch + 1)
	var apart: Array[Node] = []
	apart.assign(piece.far_nodes)
	_add_shown(piece, piece.transform, section, swap_index, hulls, apart)
	return swap_index


# The swap `lod` says to level `level` of `count`, a mesh of `box` at `at`; its piece's place among the look's.
func _add_swap(level: int, count: int, box: AABB, at: Transform3D, section: int, off_m: float, lod: Dictionary) -> int:
	var swap := Swap.new()
	swap.level = level
	swap.count = count
	swap.section = section
	swap.middle = at * box.get_center()
	swap.off_middle_m = off_m + box.get_center().length()
	swap.lod = lod
	_swaps.append(swap)
	if level == 0:
		_pieces += 1
	return _pieces - 1


# Every mesh under `from` that is shown far away; `at` is `from`'s place in its section's frame. Other bodies and what `apart` names
# stay out.
func _add_shown(from: Node, at: Transform3D, section: int, swap: int, hulls: FarHulls, apart: Array[Node] = []) -> void:
	for child: Node in from.get_children():
		var node := child as Node3D
		if node == null or not node.visible or node.top_level or node is CollisionObject3D or node is HullMarkNode or node is MassDriverLook or node in apart:
			continue  # a mass driver's lamps and rock change by themselves, which a far row cannot show
		var pose: Transform3D = at * node.transform
		var drawn := node as GeometryInstance3D
		var ends: float = drawn.visibility_range_end if drawn != null else 0.0
		if drawn is MeshInstance3D and (drawn as MeshInstance3D).mesh != null and _is_seen(ends):
			var mesh: Mesh = (drawn as MeshInstance3D).mesh
			_add(hulls.batch_of(FarHullBatch.of_node(drawn, mesh, glow)), mesh.get_aabb(), pose, section, swap, 0, -1, ends)
		elif drawn is MultiMeshInstance3D and (drawn as MultiMeshInstance3D).multimesh != null and _is_seen(ends):
			var many: MultiMesh = (drawn as MultiMeshInstance3D).multimesh
			var batch: int = hulls.batch_of(FarHullBatch.of_node(drawn, many.mesh, glow))
			for k: int in many.instance_count:
				_add(batch, many.mesh.get_aabb(), pose * many.get_instance_transform(k), section, swap, 0, -1, ends)
		_add_shown(node, pose, section, swap, hulls, apart)


func _add_guns(pair: CapitalGunPair, index: int, hulls: FarHulls) -> void:
	for part: MeshInstance3D in pair.visual_pivot.find_children("*", "MeshInstance3D", true, false):
		if not _is_seen(part.visibility_range_end):
			continue
		if not guns.has(index):
			guns.append(index)
		var held: int = 2 * guns.find(index) + (1 if pair.tilts(part) else 0)
		_add(hulls.batch_of(FarHullBatch.of_node(part, part.mesh, glow)), part.mesh.get_aabb(), pair.place_of(part), -1, -1, 0, held, part.visibility_range_end)


# The lights at the masts, each to where it is too faint to light a pixel: nearer in a wide view than in a narrow one. `section` is
# the turning piece they are on, -1 for the hull; `lights` may be null.
func _add_lights(lights: CapitalTipLights, section: int, hulls: FarHulls) -> void:
	if lights == null or glow == FarHullBatch.Glow.DEAD:
		return
	var batch: int = hulls.batch_of(FarHullBatch.of_node(lights, lights.multimesh.mesh, FarHullBatch.Glow.LIT))
	var places: PackedVector3Array = lights.point_places()
	var tints: PackedColorArray = lights.resting_tints()
	for i: int in places.size():
		if tints[i].get_luminance() <= 0.0:
			continue  # switched off
		_add(batch, AABB(-Vector3.ONE * CapitalTipLights.CULL_MARGIN_M, Vector3.ONE * 2.0 * CapitalTipLights.CULL_MARGIN_M),
				Transform3D(Basis.IDENTITY, places[i]), section, -1, 0, -1, -CapitalTipLights.seen_m(tints[i]), tints[i])


static func _is_seen(ends_m: float) -> bool:
	return ends_m <= 0.0 or ends_m > NEAREST_M


# One mesh, bounded by `box`, as `tier_set_look` takes it; `far` is 0 for one of the full hull's, else the level it is, from 1. A negative `ends_m` is for a view of no zoom, and grows with it.
func _add(batch: int, box: AABB, at: Transform3D, section: int = -1, swap: int = -1, far: int = 0, held: int = -1, ends_m: float = 0.0,
		custom: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	if not batches.has(batch):
		batches.append(batch)
	var middle: Vector3 = box.get_center()
	var reach: float = maxf(box.position.length(), box.end.length()) * _widest(at.basis.get_scale())
	var tinted: bool = custom.a == 0.0
	_parts.append_array([batch, swap, far, section, held, ends_m, reach, float(tinted), middle.x, middle.y, middle.z,
			at.basis.x.x, at.basis.y.x, at.basis.z.x, at.basis.x.y, at.basis.y.y, at.basis.z.y, at.basis.x.z, at.basis.y.z, at.basis.z.z,
			at.origin.x, at.origin.y, at.origin.z, custom.r, custom.g, custom.b, custom.a])


static func _widest(scale: Vector3) -> float:
	return maxf(absf(scale.x), maxf(absf(scale.y), absf(scale.z)))
