extends GutTest
## No piece of a broken capital passes through another as they part. The bodies of `CapitalBreakup` are flown on the motion the plan gives them,
## points spread over one piece's skin are followed in the frame of every other, and the share of them that goes through the
## other's skin is counted. Points sunk less than `SHALLOW_M` into a neighbor (a deck's end in the plate it is fixed to) do not count.

const FLOWN_S: float = 60.0
const STEP_S: float = 1.0
const TICK_S: float = 0.05
const POINTS: int = 400
const SHALLOW_M: float = 3.0
## The share of a piece's skin that may meet another's: what is sunk in the joint it breaks from.
const JOINT_SHARE: float = 0.2
const TORN_SHARE: float = 0.1
## And with the ship turning as it died.
const TURNING_SHARE: float = 0.22
## The three pieces of the forward hulls that tear in their own way (`core/chunk_tears.py`).
const FORWARD: Array[String] = ["bow", "bridge", "fuel"]
## Whose pieces still leave through each other, each waiting for a cut: the Primus' bridge grips its bay, and the station's quarters wrap
## the drum round its masts.
const DUE: Array[StringName] = [&"centauri_primus", &"centauri_station"]


class Piece:
	extends RefCounted
	var label: String
	var part: CapitalWreckPart
	var points := PackedVector3Array()
	var skin := TriangleMesh.new()
	var box := AABB()
	var at: Array[Transform3D] = []


var _ships: Dictionary = {}  # type -> CapitalShip, for the test
var _skins: Dictionary = {}  # Mesh -> [its skin, points on it, its box]


var _followed: int = POINTS


func after_each() -> void:
	_ships.clear()
	_followed = POINTS


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


# The break-up of a `type` hit in `section` (its reactor for none).
func _broken(type: StringName, section: String = "", turning := Vector3.ZERO) -> CapitalBreakup:
	if not _ships.has(type):
		var made: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "Death", Vector3.ZERO)
		assert_not_null(made, "%s is generated (scripts/gen_assets.sh)" % type)
		if made == null:
			return null
		_ships[type] = add_child_autofree(made)
	var ship: CapitalShip = _ships[type]
	var info: HitInfo = null
	if section != "":
		info = HitInfo.new()
		info.cause = HitInfo.CAUSE_BOLT
		info.set_meta(CapitalShip.SECTION_META, section)
	return CapitalBreakup.from_ship(ship, Transform3D.IDENTITY, Vector3.ZERO, turning, info)


# The parts of `b` with their skins (no torn metal: a wall set across a joint is no hull) and points on them, drawn evenly by area.
func _pieces_of(b: CapitalBreakup) -> Array[Piece]:
	var out: Array[Piece] = []
	for part: CapitalWreckPart in b.parts:
		if part == null or part.mesh == null:
			continue
		var piece := Piece.new()
		piece.part = part
		piece.label = "%s%s" % [b.names[part.section], "" if out.all(func(p: Piece) -> bool: return p.part.section != part.section) else " (%d)" % out.size()]
		if not _skins.has(part.mesh):
			_skins[part.mesh] = _skin_of(part, TornMetalMaterial.of(ShipCatalog.data().text(b.type_id, "asset")))
		piece.skin = _skins[part.mesh][0]
		piece.points = _skins[part.mesh][1]
		piece.box = _skins[part.mesh][2]
		out.append(piece)
	return out


# The skin of `part`, the points on it and its box.
func _skin_of(part: CapitalWreckPart, torn: Material) -> Array:
	var faces := PackedVector3Array()
	for i: int in part.mesh.get_surface_count():
		if part.mesh.surface_get_material(i) == torn:
			continue
		var arrays: Array = part.mesh.surface_get_arrays(i)
		var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for k: int in arrays[Mesh.ARRAY_INDEX]:
			faces.append(part.drawn * corners[k])
	var skin := TriangleMesh.new()
	skin.create_from_faces(faces)
	var box := AABB(faces[0], Vector3.ZERO)
	for p: Vector3 in faces:
		box = box.expand(p)
	return [skin, _scattered(faces), box]


func _scattered(faces: PackedVector3Array) -> PackedVector3Array:
	var sums := PackedFloat64Array()
	var total: float = 0.0
	for i: int in range(0, faces.size(), 3):
		total += (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).length()
		sums.append(total)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var out := PackedVector3Array()
	for n: int in POINTS:
		var i: int = mini(sums.bsearch(rng.randf() * total), sums.size() - 1) * 3
		var u: float = rng.randf()
		var v: float = rng.randf()
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		out.append(faces[i] + u * (faces[i + 1] - faces[i]) + v * (faces[i + 2] - faces[i]))
	return out


# The worst share of a piece of `b` that goes through another, as [share, "which through which"], of the pairs `counts` lets by; the ship
# was turning as it died.
func _worst(b: CapitalBreakup, counts: Callable = Callable()) -> Array:
	var turning: Vector3 = b.wreck.spin
	var step_s: float = minf(STEP_S, deg_to_rad(4.0) / maxf(turning.length(), 1e-6))
	var pieces: Array[Piece] = _pieces_of(b)
	var let_go: Dictionary = {}  # Piece -> [when, place, velocity, spin]
	var steps: int = roundi(FLOWN_S / step_s)
	var ticks: int = ceili(step_s / TICK_S)
	for k: int in steps + 1:
		for piece: Piece in pieces:
			if piece.part.free and not let_go.has(piece):
				let_go[piece] = [b.wreck.age_s, b.held_at(piece.part), b.release_velocity(piece.part), b.release_spin(piece.part)]
			if let_go.has(piece):
				var gone: Array = let_go[piece]
				var loose: float = b.wreck.age_s - float(gone[0])
				var left: Transform3D = gone[1]
				piece.at.append(Transform3D(_turned(gone[3], loose) * left.basis, left.origin + (gone[2] as Vector3) * loose))
			else:
				piece.at.append(b.held_at(piece.part))
		if let_go.size() == pieces.size() and b.wreck.age_s > let_go.values().map(func(g: Array) -> float: return g[0]).max() + 0.5 * PI / maxf(turning.length(), 1e-6):
			steps = k
			break
		for tick: int in ticks:
			b.wreck.advance(step_s / ticks)
			CapitalParting.step(b, step_s / ticks)
	var worst: Array = [0.0, "none"]
	for one: Piece in pieces:
		for other: Piece in pieces:
			if one == other or (counts.is_valid() and not counts.call(b.names[one.part.section], b.names[other.part.section])):
				continue
			var share: float = _share_through(one, other, steps)
			if share > worst[0]:
				worst = [share, "%s through %s" % [one.label, other.label]]
	return worst


static func _turned(spin: Vector3, seconds: float) -> Basis:
	return Basis(spin.normalized(), spin.length() * seconds) if spin.length() > 1e-9 else Basis.IDENTITY


func _share_through(one: Piece, other: Piece, steps: int) -> float:
	var ways: Array[Transform3D] = []
	var near: bool = false
	var reach: AABB = other.box.grow(SHALLOW_M)
	for k: int in steps + 1:
		ways.append(other.at[k].affine_inverse() * one.at[k])
		near = near or (ways[k] * one.box).intersects(reach)
	if not near:
		return 0.0
	var through: int = 0
	for p: Vector3 in one.points.slice(0, _followed):
		var from: Vector3 = ways[0] * p
		for k: int in range(1, steps + 1):
			var to: Vector3 = ways[k] * p
			if to.distance_to(ways[0] * p) > SHALLOW_M and AABB(from, Vector3.ZERO).expand(to).intersects(reach) and _goes_deep(other.skin, from, to):
				through += 1
				break
			from = to
	return float(through) / mini(_followed, one.points.size())


# Whether the way `from`-`to` goes through `skin`, and so do the ones beside it, `SHALLOW_M` to each side.
func _goes_deep(skin: TriangleMesh, from: Vector3, to: Vector3) -> bool:
	if from.is_equal_approx(to) or skin.intersect_segment(from, to).is_empty():
		return false
	var along: Vector3 = (to - from).normalized()
	var side: Vector3 = along.cross(Vector3.RIGHT if absf(along.x) < 0.8 else Vector3.UP).normalized() * SHALLOW_M
	var over: Vector3 = along.cross(side)
	for off: Vector3 in [side, -side, over, -over]:
		if skin.intersect_segment(from + off - along * 12.0, to + off + along * 12.0).is_empty():
			return false
	return true


func test_the_forward_hulls_of_the_omega_and_the_nova_come_apart_with_no_piece_through_another() -> void:
	for type: StringName in [&"ea_omega", &"ea_nova"]:
		for hit: String in ["bow", "bridge", "fuel", "reactor"]:
			var b: CapitalBreakup = _broken(type, hit)
			if b == null:
				return
			assert_eq(b.names[b.plan.order[0]], hit, "it goes first")
			var t0: int = Time.get_ticks_msec()
			var worst: Array = _worst(b, func(a: String, c: String) -> bool: return FORWARD.has(a) or FORWARD.has(c))
			gut.p("%s, %s first: %.0f %%, %s (%d ms)" % [type, hit, 100.0 * worst[0], worst[1], Time.get_ticks_msec() - t0])
			assert_lt(worst[0], TORN_SHARE, "%s, %s first: %s" % [type, hit, worst[1]])


func test_no_piece_of_any_capital_leaves_through_another() -> void:
	for type: StringName in ShipCatalog.data().ids():
		if not ShipCatalog.is_capital(type) or not CapitalData.leaves_pieces(type) or DUE.has(type):
			continue
		var b: CapitalBreakup = _broken(type)
		if b == null:
			continue
		var t0: int = Time.get_ticks_msec()
		var worst: Array = _worst(b)
		gut.p("%s: %.0f %%, %s (%d ms)" % [type, 100.0 * worst[0], worst[1], Time.get_ticks_msec() - t0])
		assert_lt(worst[0], JOINT_SHARE, "%s: %s" % [type, worst[1]])


# A ship seldom lies still as it dies: slow, middling, and as fast as the largest turn, about each axis.
func test_no_piece_leaves_through_another_when_the_ship_dies_turning_slowly() -> void:
	_turning(2.0)


func test_no_piece_leaves_through_another_when_the_ship_dies_turning() -> void:
	_turning(6.0)


func test_no_piece_leaves_through_another_when_the_ship_dies_turning_fast() -> void:
	_turning(18.0)


func _turning(dps: float) -> void:
	_followed = POINTS / 2
	for type: StringName in ShipCatalog.data().ids():
		if not ShipCatalog.is_capital(type) or not CapitalData.leaves_pieces(type) or DUE.has(type):
			continue
		for axis: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.BACK]:
			var b: CapitalBreakup = _broken(type, "", axis * deg_to_rad(dps))
			if b == null:
				break
			var worst: Array = _worst(b)
			if worst[0] >= TURNING_SHARE:
				gut.p("%s at %.0f deg/s about %s: %.0f %%, %s" % [type, dps, axis, 100.0 * worst[0], worst[1]])
			assert_lt(worst[0], TURNING_SHARE, "%s turning at %.0f deg/s about %s: %s" % [type, dps, axis, worst[1]])
