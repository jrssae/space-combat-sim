class_name CapitalPosedPart
extends CapitalRotor
## A part of a capital's hull with two poses, open and closed: it goes between them, in place of a spin. Its piece in the manifest has a
## `swing`, with `move_s`, how long that takes, and one of two ways:
## - `closed_deg`: built open, it closes by turning so far round `axis` (either way round);
## - `open_m`: built closed, it opens by sliding so far along `axis` (either way).
## A part that turns may also draw in as it closes, along its axis, to `closed_width` of its open width (a Vorlon petal). Its picture does so
## evenly on the way; its shapes and hit surface, which cannot be scaled, change to a narrow set as soon as it is told to close.
## When it opens and closes is `CapitalPoses`'.
##
## The core keeps its turn, near and in the low-attention tier alike (`rotors.rs`), so its body, its hit surface, its near and far mesh
## and its wreck all stand the same way. A sliding part's turn (`angle`) is in meters.

## How many places on its way stand for the room it needs (`places_of`).
const PLACES: int = 5

## Its turns open and closed, how fast it goes between them, and whether closed is where it is bound: rad, or m for one that slides.
var open_at: float = 0.0
var closed_at: float = 0.0
var speed: float = 1.0
var slides: bool = false
var closed_width: float = 1.0
var shut: bool = false

var _was: float = 0.0  # its turn a tick ago: a frame draws between the two
var _rests_at: float = 0.0  # the turn its shapes on the hull lie at
# Its collision open and closed when it draws in, else empty: each `shapes` (one a node), `volumes` and `hulls` (as the core takes them).
var _sets: Array[Dictionary] = []


## Whether a manifest's piece `entry` is one.
static func has_poses(entry: Dictionary) -> bool:
	return entry.has("swing")


## What is wrong with the parts among a manifest's `pieces`, "" when nothing is.
static func problem_of(pieces: Dictionary) -> String:
	for piece: String in pieces:
		var entry: Dictionary = pieces[piece]
		if not has_poses(entry):
			continue
		var swing: Dictionary = entry["swing"] if entry["swing"] is Dictionary else {}
		var closed: float = _number(swing.get("closed_deg"))
		if swing.has("open_m"):
			if swing.has("closed_deg") or _number(swing["open_m"]) == 0.0:
				return "pieces.%s.swing.open_m must be a way along its axis, with no closed_deg" % piece
		elif closed == 0.0 or absf(closed) > 180.0:
			return "pieces.%s.swing.closed_deg must be a turn of up to 180 degrees either way" % piece
		if _number(swing.get("move_s")) <= 0.0:
			return "pieces.%s.swing.move_s must be above 0" % piece
		var width: float = _number(swing.get("closed_width", 1.0))
		if width <= 0.0 or width > 1.0 or (width != 1.0 and swing.has("open_m")):
			return "pieces.%s.swing.closed_width must be a share of its open width, on a part that turns" % piece
		if float(entry.get("spin_rad_s", 0.0)) != 0.0:
			return "pieces.%s has a swing and a spin" % piece
		if piece == CapitalSections.HULL or JsonFile.vec3(entry.get("axis")).is_zero_approx():
			return "pieces.%s has a swing but no axis to turn round" % piece
	return ""


## What draws a part `width` as wide along the unit vector `axis_way`, and as it was across it.
static func squeeze(axis_way: Vector3, width: float) -> Basis:
	var by: Vector3 = axis_way * (width - 1.0)
	return Basis(Vector3.RIGHT + by * axis_way.x, Vector3.UP + by * axis_way.y, Vector3.BACK + by * axis_way.z)


static func _number(value: Variant) -> float:
	return float(value) if (value is float or value is int) and is_finite(float(value)) else 0.0


func setup(cap: CapitalShip, p_name: String, entry: Dictionary, shapes: Array[Dictionary], volumes: Array[HitShape]) -> void:
	super.setup(cap, p_name, entry, shapes, volumes)
	var swing: Dictionary = entry["swing"]
	slides = swing.has("open_m")
	shut = slides
	if slides:
		open_at = float(swing["open_m"])
	else:
		closed_at = deg_to_rad(float(swing["closed_deg"]))
	speed = absf(closed_at - open_at) / float(swing["move_s"])
	closed_width = float(swing.get("closed_width", 1.0))
	if closed_width != 1.0:
		_sets = [_set_of(shapes, volumes)]
		var narrow: Array[Dictionary] = []
		narrow.assign(shapes.map(func(shape: Dictionary) -> Dictionary: return narrowed(shape, axis, closed_width)))
		var narrow_volumes: Array[HitShape] = []
		for i: int in volumes.size():
			narrow_volumes.append(_volume_round(volumes[i], narrow[i] if i < narrow.size() else {}))
		_sets.append(_set_of(narrow, narrow_volumes))


## A collision shape (`CapitalSections.shapes_of`) of a part `width` as wide along the unit vector `axis_way`; one that is no convex hull
## stays as it is.
static func narrowed(shape: Dictionary, axis_way: Vector3, width: float) -> Dictionary:
	var hull_shape := shape["shape"] as ConvexPolygonShape3D
	if hull_shape == null or width == 1.0:
		return shape
	var at: Transform3D = shape["transform"]
	var by: Transform3D = at.affine_inverse() * Transform3D(squeeze(axis_way, width), Vector3.ZERO) * at
	var out: Dictionary = shape.duplicate()
	var narrow := ConvexPolygonShape3D.new()
	narrow.points = by * hull_shape.points
	out["shape"] = narrow
	return out


# The box `volume` drawn in to the convex hull `shape`, which it bounds.
static func _volume_round(volume: HitShape, shape: Dictionary) -> HitShape:
	var hull_shape := shape.get("shape") as ConvexPolygonShape3D
	if hull_shape == null or volume.kind != HitShape.Kind.BOX or str(shape["name"]) != volume.shape_name:
		return volume
	var points: PackedVector3Array = volume.transform.affine_inverse() * (shape["transform"] as Transform3D) * hull_shape.points
	var box := AABB(points[0], Vector3.ZERO)
	for p: Vector3 in points:
		box = box.expand(p)
	return HitShape.make_box(volume.transform * Transform3D(Basis.IDENTITY, box.get_center()), box.size, volume.shape_name)


static func _set_of(shapes: Array[Dictionary], volumes: Array[HitShape]) -> Dictionary:
	return {"shapes": shapes.map(func(shape: Dictionary) -> Shape3D: return shape["shape"]),
			"volumes": Station.pack_volumes(volumes), "hulls": Station.pack_hulls(shapes, volumes)}


## Whether it was built closed, so closed is how it stands when nothing is asked of it.
func is_built_shut() -> bool:
	return slides


func turns() -> bool:
	return true


## Sends it to its closed or its open pose; the core moves it there (`capital_close_parts`).
func tell(p_shut: bool) -> void:
	shut = p_shut
	_wear(shut)


## How wide it is drawn at `turn`, as a share of its open width.
func width_at(turn: float) -> float:
	return lerpf(1.0, closed_width, (turn - open_at) / (closed_at - open_at))


func draw_turn(fraction: float) -> void:
	super.draw_turn(fraction)
	if closed_width != 1.0:
		visual_pivot.transform.basis *= squeeze(axis, width_at(visual_angle(fraction)))


## How far it is closed, 0 to 1.
func closed_share() -> float:
	return (angle - open_at) / (closed_at - open_at)


func pose_for(hull_xform: Transform3D, turn: float) -> Transform3D:
	return hull_xform * Transform3D(Basis.IDENTITY, pivot + axis * turn) if slides else super.pose_for(hull_xform, turn)


func places_of(p: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in PLACES:
		var turn: float = lerpf(open_at, closed_at, float(i) / (PLACES - 1))
		out.append(pose_for(Transform3D.IDENTITY, turn) * (squeeze(axis, width_at(turn)) * p))
	return out


func hand_stand(core: Object, body_id: int, index: int) -> void:
	core.capital_set_rotor_swing(body_id, index, PackedFloat64Array([open_at, closed_at, closed_width]), speed, angle, shut, slides)


## Puts it in its closed or its open pose at once.
func put(p_shut: bool) -> void:
	tell(p_shut)
	angle = closed_at if shut else open_at
	var core: Object = capital.surfaces.core
	if core != null and is_instance_valid(core):
		hand_stand(core, capital.get_instance_id(), capital.rotors.find(self))
	snap()


func take(turn: float, near: bool, pose: Transform3D) -> void:
	_was = angle
	super.take(turn, near, pose)
	if not moving and turn == _was:
		_rest_shapes()  # there: its shapes on the hull follow once, not every tick on the way


func snap() -> void:
	_was = angle
	_rest_shapes()
	super.snap()


func visual_angle(fraction: float) -> float:
	return lerpf(_was, angle, fraction)


func _set_moving(on: bool) -> void:
	if not on:
		_rest_shapes()
	super._set_moving(on)


# Puts on its closed or its open set of shapes: its body's, the hull's copies of them and the core's hit surface.
func _wear(p_shut: bool) -> void:
	if _sets.is_empty() or packed_volumes == _sets[int(p_shut)]["volumes"]:
		return
	var worn: Dictionary = _sets[int(p_shut)]
	packed_volumes = worn["volumes"]
	packed_hulls = worn["hulls"]
	var shapes: Array = worn["shapes"]
	var k: int = 0
	for node: Node in get_children():
		if node is CollisionShape3D:
			(node as CollisionShape3D).shape = shapes[k]
			if k < _parked_owners.size():
				capital.shape_owner_clear_shapes(_parked_owners[k])
				capital.shape_owner_add_shape(_parked_owners[k], shapes[k])
			k += 1
	var core: Object = capital.surfaces.core
	if core != null and is_instance_valid(core):
		core.set_surface(get_instance_id(), packed_volumes, packed_hulls, 0.0)


# Lays its shapes on the hull, which stand for it while its body is out of Jolt, at the turn it has.
func _rest_shapes() -> void:
	if _rests_at == angle or _parked_owners.is_empty():
		return
	_rests_at = angle
	var stands: Transform3D = pose_for(Transform3D.IDENTITY, angle)
	var k: int = 0
	for node: Node in get_children():
		if node is CollisionShape3D:
			capital.shape_owner_set_transform(_parked_owners[k], stands * (node as CollisionShape3D).transform)
			k += 1
