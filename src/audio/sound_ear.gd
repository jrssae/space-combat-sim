class_name SoundEar
extends RefCounted
## Where the game is heard from: the camera, and the whole hull of the ship the player flies, whichever is nearer to a sound. The chase
## camera stands thousands of meters behind the longest hulls, and what happens at their bow is heard all the same, as is all that the
## ship does herself. While a cinematic shot plays only the camera counts: it may show a place far from the player.
## Kept by the `AudioDirector`, which moves it once a frame; pure but for `follow`.

## The camera's place (global), and whether there is one.
var camera: Vector3 = Vector3.ZERO
var has_camera: bool = false
## The flown ship's hull: its pose and its box; counted while `hears_ship`.
var ship_pose: Transform3D = Transform3D.IDENTITY
var ship_box: AABB = AABB()
var hears_ship: bool = false

var _to_ship: Transform3D = Transform3D.IDENTITY
var _boxed: int = 0  # the ship the box is of


## Moves the ear to `view` and to the ship `flown` (null: none).
func follow(view: Camera3D, flown: Ship) -> void:
	has_camera = view != null
	if view != null:
		camera = view.global_position
	var rig: CameraRig = view.get_parent() as CameraRig if view != null else null
	var body: Node3D = flown.flown_body() if flown != null and is_instance_valid(flown) else null
	hears_ship = body != null and body.is_inside_tree() and not (rig != null and rig.is_playing_shot())
	if not hears_ship:
		return
	if _boxed != body.get_instance_id():
		_boxed = body.get_instance_id()
		ship_box = flown.chase_outline()
	put_ship(body.global_transform, ship_box)


## The flown ship at `pose` with its hull in `box` (tests put one there without a scene).
func put_ship(pose: Transform3D, box: AABB) -> void:
	ship_pose = pose
	ship_box = box
	_to_ship = pose.affine_inverse()
	hears_ship = true


## How far a sound at `at` is from whoever hears it, m, less the `size_m` of what makes it. 0 when nobody listens (nothing is lost then).
func distance_to(at: Vector3, size_m: float = 0.0) -> float:
	var best: float = INF
	if has_camera:
		best = camera.distance_to(at)
	if hears_ship:
		best = minf(best, ship_distance_to(at))
	return maxf(best - size_m, 0.0) if best < INF else 0.0


## How far `at` is from the flown ship's hull, m; 0 inside its box.
func ship_distance_to(at: Vector3) -> float:
	var local: Vector3 = _to_ship * at
	return local.distance_to(local.clamp(ship_box.position, ship_box.end))


## How far `at` is from the camera, m; 0 with none.
func camera_distance_to(at: Vector3) -> float:
	return camera.distance_to(at) if has_camera else 0.0


## Where the ships near the player are looked for: the middle of the flown hull with its half length, or the camera.
func center() -> Vector3:
	return ship_pose * ship_box.get_center() if hears_ship else camera


func half_length_m() -> float:
	return 0.5 * ship_box.size.length() if hears_ship else 0.0
