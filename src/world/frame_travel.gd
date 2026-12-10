class_name FrameTravel
extends RefCounted
## The console's moves of the `WorldFrame`'s focus (`frame orbit`, `drop`, `rail`, and `return_home`): the focus is carried to
## a new anchor while every other object keeps its universe position and velocity. Static; the World is given per call and
## only its public surface is used.

## Where round the body `frame orbit` and `frame drop` put the player: degrees from the sub-solar point in the orbit's
## direction of travel. Dawn is where the orbit carries the player into daylight, dusk where it carries it into night.
const POSITION_DEG: Dictionary = {&"day": 0.0, &"dusk": 90.0, &"night": 180.0, &"dawn": 270.0}


## Puts the focus (with none, the local origin) on a circular orbit `altitude_m` over `body`, in the game's XZ plane and
## turning about +Y, `around_deg` round it from the sub-solar point, the frame riding a free-falling anchor there; every other
## object keeps its universe position and velocity. Returns "" or why it was refused: no such body, or an altitude at or inside
## its atmosphere, where the impact rule would destroy the ship.
static func orbit_focus(world: WorldFrame, system: StarSystem, body: StringName, altitude_m: float, around_deg: float = 0.0) -> String:
	var refused: String = _altitude_refusal(system, body, altitude_m)
	if not refused.is_empty():
		return refused
	var radius_m: float = float(system.info(body)["radius_m"]) + altitude_m
	var turn: float = deg_to_rad(sunward_deg(world, system, body) + around_deg)
	var speed: float = sqrt(float(system.info(body)["gm"]) / radius_m)
	# Out at `turn` round +Y from +X, prograde a quarter turn on (the 64-bit form of Basis(UP, turn) * X, then UP x out).
	var state := PackedFloat64Array([cos(turn) * radius_m, 0.0, -sin(turn) * radius_m,
			-sin(turn) * speed, 0.0, -cos(turn) * speed])
	return _carry(world, system, body, state, world.fall_in_orbit.bind(system, body, state))


## Puts the focus (with none, the local origin) at rest `altitude_m` over `body`, `around_deg` round it from the sub-solar
## point as `orbit_focus` counts it, the frame riding the body's own rail, so it falls straight in under the body's whole pull;
## every other object keeps its universe position and velocity. Returns "" or why it was refused: no such body, a start at or
## inside its atmosphere (the fall may go on into it), or a place outside the body's zone, where under D66 its pull does not
## reach or another body's wins.
static func drop_toward(world: WorldFrame, system: StarSystem, body: StringName, altitude_m: float, around_deg: float = 0.0) -> String:
	var refused: String = _altitude_refusal(system, body, altitude_m)
	if not refused.is_empty():
		return refused
	var radius_m: float = float(system.info(body)["radius_m"])
	var from_centre_m: float = radius_m + altitude_m
	var zone_m: float = system.zone_radius_m(body)
	if from_centre_m >= zone_m:
		return "%s km over %s is outside its zone, where its pull ends (%s km over it)" % [
				ConsoleFormat.value(altitude_m / 1000.0), body, ConsoleFormat.value(roundf((zone_m - radius_m) / 1000.0))]
	var turn: float = deg_to_rad(sunward_deg(world, system, body) + around_deg)
	var x: float = cos(turn) * from_centre_m
	var z: float = -sin(turn) * from_centre_m
	# The ephemeris's axes: game (x, y, z) is kernel (x, -z, y).
	var winner: StringName = system.dominant_body(PackedFloat64Array([x, -z, 0.0]), body, world.system_time())
	if winner != body:
		return "%s km over %s is inside %s's zone, which pulls there instead" % [
				ConsoleFormat.value(altitude_m / 1000.0), body, winner]
	return _carry(world, system, body, PackedFloat64Array([x, 0.0, z, 0.0, 0.0, 0.0]),
			world.ride_rail.bind(system, body, PackedFloat64Array([x, 0.0, z])))


## Puts the focus (with none, the local origin) at rest beside `place`, riding its rail, as far from it as the scenario's
## origin stands from the place the world was laid out on: for that place, back at the start. Returns "" or why it was refused.
static func rail_focus(world: WorldFrame, system: StarSystem, place: StringName) -> String:
	if system == null or not system.is_valid() or not system.place_ids.has(place):
		return "name a place of the star system, such as %s" % StarSystemHost.DEFAULT_ANCHOR
	var off: PackedFloat64Array = world.anchor.home_offset if world.star_system == system else PackedFloat64Array([0.0, 0.0, 0.0])
	return _carry(world, system, place, PackedFloat64Array([off[0], off[1], off[2], 0.0, 0.0, 0.0]),
			world.ride_rail.bind(system, place, off.duplicate()))


## Where the sub-solar point of `body` stands round its orbit plane (XZ, turning about +Y, the way `frame orbit` travels),
## degrees from +X, with the star where the scaled-space layer draws it (its epoch offset included). 0 for the star itself
## or when it cannot be told.
static func sunward_deg(world: WorldFrame, system: StarSystem, body: StringName) -> float:
	if body == system.star_id():
		return 0.0
	var seen: PackedFloat64Array = system.relative_state(system.star_id(), body, world.system_time() + sky_offset_s(world))
	if seen.size() < 3:
		return 0.0
	var game: PackedFloat64Array = ScaledPlacement.to_game(seen)
	return rad_to_deg(atan2(-game[2], game[0]))


## How far ahead of the system time the scaled-space layer draws the sky (`scaled epoch`), s; 0 with no layer.
static func sky_offset_s(world: WorldFrame) -> float:
	if not world.is_inside_tree():
		return 0.0
	var layer: ScaledSpace = world.get_tree().get_first_node_in_group(ScaledSpace.GROUP) as ScaledSpace
	return layer.epoch_offset_s if layer != null else 0.0


## Degrees round the orbit for a position word (`day`, `night`, `dawn`, `dusk` or a number of degrees), or NAN when it is
## not one.
static func position_deg(word: String) -> float:
	var key := StringName(word.to_lower())
	if POSITION_DEG.has(key):
		return float(POSITION_DEG[key])
	return float(word) if word.is_valid_float() else NAN


# Why an altitude over `body` is refused, or "": no such body, no number, or at or inside the atmosphere's top (the surface
# for a body without one), where the impact rule destroys the ship.
static func _altitude_refusal(system: StarSystem, body: StringName, altitude_m: float) -> String:
	if system == null or not system.is_valid() or system.info(body).is_empty():
		return "no body %s in the star system" % body
	if is_nan(altitude_m):
		return "give an altitude in km"
	var top_m: float = float(system.info(body).get("atmosphere_top_m", 0.0))
	if altitude_m <= top_m:
		var km: float = top_m / 1000.0
		var floor_km: String = "%d" % roundi(km) if is_equal_approx(km, roundf(km)) else "%.1f" % km
		var what: String = "atmosphere (%s km)" % floor_km if top_m > 0.0 else "surface"
		return "at or below %s's %s: pick more than %s km" % [system.display_name(body), what, floor_km]
	return ""


# Carries the focus to `state` (position then velocity, six numbers, game axes) against `id`'s centre and puts the frame on
# a new anchor there with `anchor_call`, riding it. The rest of the world keeps its universe positions and velocities:
# a position rebase the focus sits out, then a velocity rebase by the new anchor's velocity, taken now so the focus never
# holds it (Jolt caps a body at 10 km/s). Typed at the console this runs between ticks, so every mover changes frames at
# once. With no anchor yet, the local space is first taken to stand at the system's default place.
static func _carry(world: WorldFrame, system: StarSystem, id: StringName, state: PackedFloat64Array, anchor_call: Callable) -> String:
	var anchor: FrameAnchor = world.anchor
	if world.star_system != system and not world.anchor_on_rail(system, StarSystemHost.DEFAULT_ANCHOR):
		return "refused (see the log)"
	world.adopt_origin()
	world.sample_gravity(world.system_time())  # bodies and the anchor at one time, now
	var at: PackedFloat64Array = world.body_state(id)
	if at.size() < 6:
		return "cannot place %s (see the log)" % id
	if not anchor.tracks_home and anchor.home_id != &"":
		anchor.pin(world, world.body_state(anchor.home_id))  # leaving the home rail
	var ship: Node3D = world.focus if world.focus != null and is_instance_valid(world.focus) else null
	var here: Vector3 = ship.global_position if ship != null else Vector3.ZERO
	var exact := PackedFloat64Array([at[0] + state[0] - here.x, at[1] + state[1] - here.y, at[2] + state[2] - here.z])
	var shift := Vector3(exact[0], exact[1], exact[2])
	world.rebase(shift)
	# What 32 bits dropped from the shift goes onto the focus, near the origin, so it lands on the point to the millimetre.
	var kept := Vector3(exact[0] - shift.x, exact[1] - shift.y, exact[2] - shift.z)
	world.boost_now(Vector3(at[3] + state[3], at[4] + state[4], at[5] + state[5]))
	if not anchor_call.call():
		return "refused (see the log)"
	world.restart_origin(UniversePos.new(-(here.x + kept.x), -(here.y + kept.y), -(here.z + kept.z), world.origin.system_id))
	if ship != null:
		var pose := Transform3D(ship.global_transform.basis, here + kept)
		if ship.has_method(&"reset_to"):
			ship.call(&"reset_to", pose)
		else:
			ship.global_transform = pose
			ship.reset_physics_interpolation()
		if ship is RigidBody3D:
			(ship as RigidBody3D).linear_velocity = Vector3.ZERO
	world.sample_gravity(world.system_time())
	if not anchor.tracks_home and anchor.unpin(world, world.body_state(anchor.home_id)):
		world.rebase(Vector3.ZERO)  # every holder of the pinned places (bodies, rock bodies, the core's statics) takes them again
	world.focus_carried.emit()
	return ""
