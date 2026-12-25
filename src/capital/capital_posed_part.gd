class_name CapitalPosedPart
extends CapitalRotor
## A part of a capital's hull with two poses, open (as the hull is built) and closed: it turns round its joint between them, in
## place of a spin. Its piece in the manifest has a `swing`: `closed_deg`, the turn from open to closed round `axis` (either way
## round), and `move_s`, how long that takes. When it opens and closes is `CapitalPoses`'.
##
## The core keeps its turn, near and in the low-attention tier alike (`rotors.rs`), so its body, its hit surface, its near and far mesh
## and its wreck all stand the same way.

## How many places on its way stand for the room it needs (`places_of`).
const PLACES: int = 5

## Its closed turn, rad from open, how fast it goes there, rad/s, and whether that is where it is bound.
var closed_rad: float = 0.0
var speed_rad_s: float = 1.0
var shut: bool = false

var _was: float = 0.0  # its turn a tick ago: a frame draws between the two
var _rests_at: float = 0.0  # the turn its shapes on the hull lie at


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
		if closed == 0.0 or absf(closed) > 180.0:
			return "pieces.%s.swing.closed_deg must be a turn of up to 180 degrees either way" % piece
		if _number(swing.get("move_s")) <= 0.0:
			return "pieces.%s.swing.move_s must be above 0" % piece
		if float(entry.get("spin_rad_s", 0.0)) != 0.0:
			return "pieces.%s has a swing and a spin" % piece
		if piece == CapitalSections.HULL or _vec3(entry.get("axis")).is_zero_approx():
			return "pieces.%s has a swing but no axis to turn round" % piece
	return ""


static func _number(value: Variant) -> float:
	return float(value) if (value is float or value is int) and is_finite(float(value)) else 0.0


func setup(cap: CapitalShip, p_name: String, entry: Dictionary, shapes: Array[Dictionary], volumes: Array[HitShape]) -> void:
	super.setup(cap, p_name, entry, shapes, volumes)
	var swing: Dictionary = entry["swing"]
	closed_rad = deg_to_rad(float(swing["closed_deg"]))
	speed_rad_s = absf(closed_rad) / float(swing["move_s"])


func turns() -> bool:
	return true


## How far it is closed, 0 to 1.
func closed_share() -> float:
	return angle / closed_rad


func places_of(p: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in PLACES:
		out.append(pivot + p.rotated(axis, closed_rad * i / (PLACES - 1)))
	return out


func hand_stand(core: Object, body_id: int, index: int) -> void:
	core.capital_set_rotor_swing(body_id, index, closed_rad, speed_rad_s, angle, shut)


## Puts it in its closed or its open pose at once.
func put(p_shut: bool) -> void:
	shut = p_shut
	angle = closed_rad if shut else 0.0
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
