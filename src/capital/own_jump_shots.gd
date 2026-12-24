class_name OwnJumpShots
extends RefCounted
## The camera outside the player's own jump point (`OwnJumpPoint`): the ship going in and its fighters after it, and all of them
## coming out. The takes stand still in the point's frame, off by the size of the mouth and of the hull, and repeat until the
## jump goes on.

const TAKE_S: float = 2.8
const FOV_DEG: float = 60.0
## Each take's place and aim in the point's frame (+Z down the funnel): shares of the mouth's radius, then shares of the hull's length.
## Going in: from the side, from behind and above, from below the rim on the other side.
const WAY_IN: Array[Array] = [
	[Vector3(1.6, 0.5, 0.0), Vector3(0.35, 0.0, -0.9), Vector3(0.0, 0.0, -0.25)],
	[Vector3(-0.9, 1.3, 0.0), Vector3(0.0, 0.0, -1.5), Vector3.ZERO],
	[Vector3(-1.4, -0.8, -1.6), Vector3(0.0, 0.0, -0.1), Vector3.ZERO],
]
## Coming out: from ahead of the bow, then from the other side.
const WAY_OUT: Array[Array] = [
	[Vector3(1.0, 0.4, 0.0), Vector3(0.2, 0.0, -1.2), Vector3.ZERO],
	[Vector3(-1.5, 0.6, 0.0), Vector3(-0.35, 0.0, -0.5), Vector3(0.0, 0.0, -0.1)],
]
## How much nearer a take ends than it began.
const PUSH_IN: float = 0.06
## The funnel is not drawn for a pilot's camera behind its mouth and this many mouth radii from its axis at most.
const VEIL_RADII: float = 2.0

var _services: GameServices = null
var _point: JumpVortex = null
var _at: Transform3D = Transform3D.IDENTITY
var _playing: CinematicShot = null
var _behind: JumpVortex = null  # the point the ship came out of, while its funnel may stand before the camera


func _init(services: GameServices) -> void:
	_services = services


func way_in(point: JumpVortex, length_m: float) -> void:
	_play(&"own_point_in", WAY_IN, point, length_m)


func way_out(point: JumpVortex, length_m: float) -> void:
	_play(&"own_point_out", WAY_OUT, point, length_m)


## The pilot's own view again.
func stop() -> void:
	if _playing != null and _services.camera_rig.is_playing_shot():
		_services.camera_rig.stop_shot()
	_playing = null


## The ship is out of `point` and its pilot has the view again: the camera rides so far behind a long hull that it is still in the
## funnel, which would hide the ship until it folds.
func see_past(point: JumpVortex) -> void:
	_behind = point


## Each frame: draws that point only when it does not stand between the camera and the ship.
func update() -> void:
	if not is_instance_valid(_behind):
		_behind = null
	if _behind == null:
		return
	var camera: Camera3D = _services.camera_rig.active_camera()
	var over: bool = not _behind.is_active() or camera == null
	_behind.visible = over or not is_veiled(_behind.true_frame().affine_inverse() * camera.global_position, _behind.fit.mouth_radius_m)
	if over:
		_behind = null


## Whether a camera at `at` in the point's frame looks at the ship through the funnel.
static func is_veiled(at: Vector3, radius_m: float) -> bool:
	return at.z > 0.0 and Vector2(at.x, at.y).length() < VEIL_RADII * radius_m


## A shot of `takes` at a mouth `radius_m` wide for a hull `length_m` long.
static func shot(id: StringName, takes: Array[Array], radius_m: float, length_m: float) -> CinematicShot:
	var made: Array[Dictionary] = []
	for take: Array in takes:
		var from: Vector3 = (take[0] as Vector3) * radius_m + (take[1] as Vector3) * length_m
		var look_at: Dictionary = _spot((take[2] as Vector3) * length_m)
		var to: Vector3 = from.lerp((take[2] as Vector3) * length_m, PUSH_IN)
		made.append({"keys": [{"t": 0.0, "position": _spot(from), "look_at": look_at, "fov": FOV_DEG},
				{"t": TAKE_S, "position": _spot(to), "look_at": look_at, "fov": FOV_DEG}]})
	var read: Dictionary = CinematicShot.from_dict(id, {"takes": made, "loop": true})
	if not bool(read["ok"]):
		push_error("OwnJumpShots: %s" % read["error"])
		return null
	return read["shot"]


static func _spot(offset: Vector3) -> Dictionary:
	return {"actor": "point", "offset": [offset.x, offset.y, offset.z]}


func _play(id: StringName, takes: Array[Array], point: JumpVortex, length_m: float) -> void:
	_point = point
	_playing = shot(id, takes, point.fit.mouth_radius_m, length_m)
	if _playing != null:
		_services.camera_rig.play_shot(_playing, _pose, func(_offset: PackedFloat64Array) -> Vector3: return Vector3.ZERO)


# The point's frame; the last one while it is shut.
func _pose(actor: String) -> Variant:
	if actor == "point" and is_instance_valid(_point):
		_at = _point.true_frame()
	return _at if actor == "point" else null
