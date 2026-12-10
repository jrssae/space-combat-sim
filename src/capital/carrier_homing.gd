class_name CarrierHoming
extends RefCounted
## How a craft flying home to its carrier is steered: the carrier's turning frame, the keep-out shell and the command that
## brings the craft's velocity to the one the native rows ask for. Static; everything arrives per call.

## A returning fighter keeps this far outside the carrier's hull while it flies round to its cradle's side, m.
const SHELL_MARGIN_M: float = 40.0
## A returning fighter turns its nose onto its velocity error while that is larger than this, else onto its docked heading.
const FACE_DV_MPS: float = 30.0
## A returning fighter follows the carrier's turning only within this of it, m; by twice this it flies the straight way.
const TURN_FRAME_M: float = 400.0


## The radius a craft flying home keeps from `body`, m.
static func shell_m(body: RigidBody3D) -> float:
	var hull: Damageable = Damageable.of(body)
	return (hull.bounding_radius if hull != null else 0.0) + SHELL_MARGIN_M


## The velocity the kernel asks for (`wanted`), corrected for the carrier's turning: the kernel flies in the carrier's turning
## frame, which is right beside the hull only. Kilometres out a slow turn asked for hundreds of m/s sideways.
static func frame_velocity(ship: Ship, body: RigidBody3D, wanted: Vector3) -> Vector3:
	var offset: Vector3 = ship.global_position - body.global_position
	var far: float = clampf((offset.length() - TURN_FRAME_M) / TURN_FRAME_M, 0.0, 1.0)
	return wanted - body.angular_velocity.cross(offset) * far


## The command that brings a returning ship's velocity to `wanted` (World), its nose on the change or, near it, on `course`.
static func steer(ship: Ship, capability: ShipCapability, wanted: Vector3, course: Vector3) -> void:
	var cmd := FlightCommand.new()
	var change: Vector3 = wanted - ship.linear_velocity
	var nose: Vector3 = change if change.length() > FACE_DV_MPS else course
	if nose.length() > 1e-6:
		cmd.rot = PilotSteering.face(ship.global_basis, nose, capability.rate_max_rad)
	PilotSteering.apply_seek(cmd, PilotSteering.seek(ship.linear_velocity, wanted, ship.global_basis, capability))
	ship.set_flight_command(cmd)
