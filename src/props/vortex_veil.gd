class_name VortexVeil
extends RefCounted
## The jump vortex a pilot's ship has come out of, drawn thinner while the pilot's camera, riding behind the ship, looks at it through the
## funnel: the walls let the ship through to the eye and the band round the mouth shows where the way out ends. Seen from anywhere else
## it is as solid as ever.

## The camera looks through the funnel from behind the mouth, up to this many mouth radii off its axis; the walls thicken again over the
## last of it, and as the camera comes out of the mouth.
const RADII: float = 2.0
const FADE_RADII: float = 0.5
const MOUTH_RADII: float = 0.12

var _behind: JumpVortex = null


## The ship is out of `vortex` and its pilot has the view again.
func see_past(vortex: JumpVortex) -> void:
	_behind = vortex


## Each frame, with the pilot's `camera` (null: none).
func update(camera: Camera3D) -> void:
	if not is_instance_valid(_behind):
		_behind = null
	if _behind == null:
		return
	var over: bool = not _behind.is_active() or camera == null
	_behind.veil = 0.0 if over else share(_behind.true_frame().affine_inverse() * camera.global_position, _behind.fit.mouth_radius_m)
	if over:
		_behind = null


## How far the funnel is thinned for a camera at `at` in its frame, 0..1.
static func share(at: Vector3, radius_m: float) -> float:
	var off: float = Vector2(at.x, at.y).length() / radius_m
	return smoothstep(-MOUTH_RADII, MOUTH_RADII, at.z / radius_m) * (1.0 - smoothstep(RADII - FADE_RADII, RADII, off))
