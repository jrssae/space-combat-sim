class_name MotionBlurGate
extends RefCounted
## The blur strength the effect gets each rendered frame. When the drawn view jumps, the velocity the renderer reports is the jump,
## not motion: a rebase moves the camera and every hull by kilometers in one tick, and a cut puts the camera somewhere else, so the
## whole picture would smear. The gate blanks those frames and lets the rest through.

## Frames left unblurred after a jump: the one that draws the new view, and one more for the previous-frame transforms the
## renderer still holds.
const SKIP_FRAMES: int = 2
## A camera that moved faster than this was put there: Jolt's speed limit for a body (`max_linear_velocity`).
const MAX_VIEW_SPEED_MPS: float = 10000.0
## Seconds of flight allowed on top of the frame's own, so a tick more or less between two frames is no jump.
const VIEW_SLACK_S: float = 1.0 / 60.0

var _skip: int = 0
var _camera_id: int = 0
var _view_at: Vector3 = Vector3.ZERO


## A rebase happened: blank the next frames.
func note_rebase() -> void:
	_skip = SKIP_FRAMES


## The view jumped (a camera cut, a teleport of the ship it follows): blank the next frames.
func note_cut() -> void:
	_skip = SKIP_FRAMES


## Shows the gate the camera this frame draws with (its instance id, 0 for none, and its place): another camera, or a step no
## flight covers in `delta` seconds, is a cut. Smaller jumps of the same camera are its owner's to tell (`note_cut`).
func see_view(camera_id: int, at: Vector3, delta: float) -> void:
	if _camera_id != 0 and (camera_id != _camera_id
			or at.distance_to(_view_at) > MAX_VIEW_SPEED_MPS * (delta + VIEW_SLACK_S)):
		note_cut()
	_camera_id = camera_id
	_view_at = at


## Frames still to blank.
func skipping() -> int:
	return _skip


## The strength for this rendered frame (0-1), 0 while a jump's frames run out. Call once per frame, blur on or off.
func take(strength: float) -> float:
	if _skip > 0:
		_skip -= 1
		return 0.0
	return clampf(strength, 0.0, 1.0)
