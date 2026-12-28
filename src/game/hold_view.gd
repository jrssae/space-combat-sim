class_name HoldView
extends RefCounted
## Shows the pilot of a ship whose hold opens by order what it does: while the hold moves the chase camera swings to the ship's side
## (`CameraRig.set_aside`), and back once it stops. The pilot who steers, looks round or changes the view has it back at once, and it
## stays so until the hold moves again or the other way.

## A stick or a mouse moved less than this is not steering.
const STEERED: float = 0.15

var _moving: bool = false
var _shuts: bool = false
var _given_up: bool = false


## Once a tick with the ship flown (null for a fighter), before anything but the pilot has touched `pc`.
func step(rig: CameraRig, ship: CapitalShip, pc: PilotCommand) -> void:
	var poses: CapitalPoses = ship.poses if ship != null else null
	var moving: bool = poses != null and poses.opens_by_order() and not poses.is_settled()
	var shuts: bool = moving and poses.is_shut()
	if moving and (not _moving or shuts != _shuts):
		_given_up = false
	_moving = moving
	_shuts = shuts
	if moving and _wants_view(pc):
		_given_up = true
	rig.set_aside(moving and not _given_up, _given_up)


static func _wants_view(pc: PilotCommand) -> bool:
	var f: FlightCommand = pc.flight
	return pc.ui.look_active or pc.ui.look_reset or pc.ui.toggle_camera or pc.ui.camera_steps != 0 or f.brake or f.rot.length() > STEERED or f.strafe.length() > STEERED \
			or maxf(maxf(f.main_left, f.main_right), maxf(f.retro_left, f.retro_right)) > STEERED
