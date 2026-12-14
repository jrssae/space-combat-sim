class_name LaneRun
extends RefCounted
## The lane run's maths lives in the native core (M10-T115, `native/src/lane_run.rs`, `ScsLaneRun`): the gate's line-up and
## run-in that the brains' job flies an AI ship with and the player's gate autopilot calls here. This turns a capability and a
## command between their GDScript and native forms.


## `capability` as the native calls take it: [a_main, a_retro, a_rcs.x, a_rcs.y, rate.x, rate.y, rate.z]; empty for none.
static func cap(capability: ShipCapability) -> PackedFloat64Array:
	if capability == null:
		return PackedFloat64Array()
	return PackedFloat64Array([capability.a_main, capability.a_retro, capability.a_rcs.x, capability.a_rcs.y,
			capability.rate_max_rad.x, capability.rate_max_rad.y, capability.rate_max_rad.z])


## A native command's ten numbers as a `FlightCommand`.
static func command(n: PackedFloat64Array) -> FlightCommand:
	var cmd := FlightCommand.new()
	if n.size() < 10:
		return cmd
	cmd.main_left = n[0]
	cmd.main_right = n[1]
	cmd.retro_left = n[2]
	cmd.retro_right = n[3]
	cmd.strafe = Vector2(n[4], n[5])
	cmd.rot = Vector3(n[6], n[7], n[8])
	cmd.brake = n[9] != 0.0
	return cmd
