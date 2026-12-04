class_name AutopilotLook
extends RefCounted
## Free look while an autopilot flies the player's ship (M10-T110, Q133), pure. With nothing to steer, the right stick and the
## mouse turn the camera (`CameraLook`) as if L3 were held. Until the pilot moves them the view rests on the autopilot's
## destination and follows it as the ship and the destination move; once moved, the view stays where the pilot put it, and a
## reset (L3 or R3, middle mouse or X) puts it back on the destination.
##
## `step` is called once per physics tick while the autopilot flies; `end` when it hands the controls back.

## Share of the way to the destination's angles the default view covers per second (exponential): a quick, smooth swing.
const TRACK_RATE_PER_S: float = 4.0
## A destination closer than this to the eye gives no direction: the view holds.
const MIN_RANGE_M: float = 1.0
## How far ahead a leg with no place to go (a launch's burn, a ship coming out of a gate) puts its destination, m.
const AHEAD_M: float = 1000.0

## The view rests on the destination (the default), rather than where the pilot left it.
var tracking: bool = true
## An autopilot flies the ship and this has the camera (for the console).
var on: bool = false


## The yaw and pitch, degrees (yaw right, pitch up, `CameraLook`'s), that turn the view along `dir_local` (ship frame: +X right,
## +Y up, -Z forward); null when it is too short to point anywhere.
static func aim_of(dir_local: Vector3) -> Variant:
	if dir_local.length() < MIN_RANGE_M:
		return null
	var flat: float = Vector2(dir_local.x, dir_local.z).length()
	return Vector2(rad_to_deg(atan2(dir_local.x, -dir_local.z)), rad_to_deg(atan2(dir_local.y, flat)))


## A point `AHEAD_M` along `node`'s nose: the destination of a leg that only flies on.
static func ahead_of(node: Node3D) -> Vector3:
	return node.global_position - node.global_basis.z.normalized() * AHEAD_M


## One tick. `aim` is `aim_of`'s answer for the destination now (null: hold), `stick` and `mouse_px` the look input
## (`UiCommand.look_*`), `reset` the press that puts the view back on the destination.
func step(look: CameraLook, dt: float, aim: Variant, stick: Vector2, mouse_px: Vector2, deg_per_px: float, reset: bool) -> void:
	on = true
	if reset:
		tracking = true
	elif stick.length() > CameraLook.STICK_EPS or not mouse_px.is_zero_approx():
		tracking = false
	if not tracking:
		look.step(dt, true, stick, mouse_px, deg_per_px)
		return
	if aim == null:
		return
	var goal: Vector2 = aim
	# The short way round, so a destination behind the ship never swings the view across the nose.
	var yaw: float = look.yaw_deg + wrapf(goal.x - look.yaw_deg, -180.0, 180.0)
	var k: float = 1.0 - exp(-TRACK_RATE_PER_S * maxf(dt, 0.0))
	look.yaw_deg = clampf(lerpf(look.yaw_deg, yaw, k), -look.max_yaw_deg, look.max_yaw_deg)
	look.pitch_deg = clampf(lerpf(look.pitch_deg, goal.y, k), -look.max_pitch_deg, look.max_pitch_deg)


## The autopilot has handed the controls back: the next one starts on its destination again.
func end() -> void:
	on = false
	tracking = true


## For the console: off, default (on the destination) or free (where the pilot put it).
func state_name() -> String:
	if not on:
		return "off"
	return "default" if tracking else "free"
