class_name ShipCapability
extends RefCounted
## What a ship can do, in the terms a brain steers with (architecture §15.8): the accelerations the mains, retros and RCS
## can give at full level and the turn rates. Pure, from a `ShipSpec` and the thruster layout. A ship keeps one of its own
## (`ShipBody.capability`) and reads it again when its load changes, so whoever holds it plans with the mass the ship has now.

## The numbers were read again: a holder of a copy (the native brain) takes the new ones.
signal changed

## m/s^2 at full level: both mains forward, both retros aft, the RCS sideways (x sway, y heave).
var a_main: float = 10.0
var a_retro: float = 5.0
var a_rcs: Vector2 = Vector2(5.0, 5.0)
## rad/s, body axes (x pitch, y yaw, z roll): the assist's rate target at full deflection.
var rate_max_rad: Vector3 = Vector3(1.0, 1.0, 1.0)
## rad/s^2, body axes: the angular acceleration the RCS gives at full torque (`rcs_torque_max / inertia`), for moves that must
## stop a turn at an angle (the demo roll, M3-T09).
var alpha_max_rad: Vector3 = Vector3(1.0, 1.0, 1.0)


static func from_spec(spec: ShipSpec, layout: ThrusterLayout) -> ShipCapability:
	var cap := ShipCapability.new()
	cap.read(spec, layout)
	return cap


## Takes the numbers of `spec` with `layout`, and says so (`changed`).
func read(spec: ShipSpec, layout: ThrusterLayout) -> void:
	var mains: int = layout.nozzles_in_group(ThrusterLayout.Group.R_MAIN).size() + layout.nozzles_in_group(ThrusterLayout.Group.L_MAIN).size()
	var retros: int = layout.nozzles_in_group(ThrusterLayout.Group.R_RETRO).size() + layout.nozzles_in_group(ThrusterLayout.Group.L_RETRO).size()
	var mass: float = maxf(spec.mass, 1.0)
	a_main = maxf(float(mains) * spec.pod_main_thrust / mass, 0.01)
	a_retro = maxf(float(retros) * spec.pod_retro_thrust / mass, 0.01)
	a_rcs = Vector2(maxf(spec.rcs_force_max.x / mass, 0.01), maxf(spec.rcs_force_max.y / mass, 0.01))
	rate_max_rad = spec.rate_max_rad()
	var inertia: Vector3 = spec.inertia
	alpha_max_rad = Vector3(spec.rcs_torque_max.x / maxf(inertia.x, 1.0), spec.rcs_torque_max.y / maxf(inertia.y, 1.0),
			spec.rcs_torque_max.z / maxf(inertia.z, 1.0))
	changed.emit()
