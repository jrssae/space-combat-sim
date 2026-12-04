class_name CutAngle
extends RefCounted
## The "no same angle after a cut" rule (maintainer, 2026-12-03; architecture §21, "No same angle after a cut"): the camera a cut
## lands on must differ clearly from the one before it, in both where it looks and where it stands. Pure: two camera transforms
## and the subject they film in (`subject_of`); `ShotSequencer`, `GateShotDirector` and `LaunchDirector` refuse takes by it,
## `CameraRig` logs every cut by it.

## The view must turn at least this far, degrees ...
const TURN_DEG: float = 30.0
## ... and the camera move at least this share of its distance to the subject (the nearer camera's), so a close take must move
## tens of metres and a wide one hundreds. Half the distance is about 30 degrees round the subject.
const MOVE_SHARE: float = 0.5


## Whether a cut from `before` to `after` lands on a clearly new angle on `subject`.
static func is_new(before: Transform3D, after: Transform3D, subject: Vector3) -> bool:
	var m: Dictionary = measure(before, after, subject)
	return float(m["turn_deg"]) >= TURN_DEG and float(m["move_m"]) >= MOVE_SHARE * float(m["subject_m"])


## How far the cut turns the view (`turn_deg`) and moves the camera (`move_m`), and the nearer camera's distance to the subject
## (`subject_m`).
static func measure(before: Transform3D, after: Transform3D, subject: Vector3) -> Dictionary:
	return {
		"turn_deg": rad_to_deg((-before.basis.z).angle_to(-after.basis.z)),
		"move_m": before.origin.distance_to(after.origin),
		"subject_m": minf(before.origin.distance_to(subject), after.origin.distance_to(subject)),
	}


## What a view filming `ship` (a position, or null) films: the ship when it is in the picture, else the point the view aims at, so a
## take aiming far ahead of the ship is still measured on the ship.
static func subject_of(camera: Transform3D, look_at: Vector3, fov_deg: float, ship: Variant) -> Vector3:
	if ship is Vector3:
		var to_ship: Vector3 = (ship as Vector3) - camera.origin
		# Half the vertical field of view, widened for a 16:9 picture.
		var half_deg: float = rad_to_deg(atan(tan(deg_to_rad(fov_deg) * 0.5) * 16.0 / 9.0))
		if not to_ship.is_zero_approx() and rad_to_deg((-camera.basis.z).angle_to(to_ship)) <= half_deg:
			return ship
	return look_at


## One line for logs and test messages.
static func describe(before: Transform3D, after: Transform3D, subject: Vector3) -> String:
	var m: Dictionary = measure(before, after, subject)
	return "turn %.0f deg, move %.0f m of %.0f m to the subject" % [m["turn_deg"], m["move_m"], m["subject_m"]]
