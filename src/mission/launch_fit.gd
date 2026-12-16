class_name LaunchFit
extends RefCounted
## How a Cobra-bay launch fits the station: a fighter's room in the arm's doors and hall, and whether a drop stays clear of
## the spine. Pure and static; `LaunchSequence` asks it each tick.
##
## Hold under the spine: the stationary frame passes over each arm once a turn. A drop starts only when the arm stays
## out of every blocked sector (`StationHardpoints.launch_blocked`) from the drop's start to its release; until then the fighter holds
## on its rack while the rest of the wave goes on in order; held fighters that come clear together go at least `stagger_min_s` apart.
## The hold also covers the fighter's way out: let go with the drum's surface velocity it flies straight on while the drum turns under
## it, so its first `FLIGHT_CHECK_S` seconds are checked against the same sectors (where its path from the axis is, out to the frame's
## reach) and a drop waits until that whole path is clear (a release at a sector's edge would skim the spine).

## How finely a drop's sweep of arm angles is checked against the blocked sectors, degrees.
const CLEAR_STEP_DEG: float = 0.5
## How long after its release a fighter's straight flight is checked against the blocked sectors, and how finely, seconds.
const FLIGHT_CHECK_S: float = 5.0
const FLIGHT_STEP_S: float = 0.1


## How a fighter of bounds `fighter_aabb` (its own frame) fits the arm `cobra_arm` lays out, in metres to spare (negative: it does
## not fit): through the door nose first (`door_across_m`, `door_along_m`), turning in the clamp at the rack (`turn_ceiling_m` to
## the hall's ceiling, `turn_floor_m` to the doors' plane, `turn_neighbour_m` to the next rack's stored fighter along the arm) and
## let go (`release_tail_m`, its tail past the arm's top). It turns about the arm's bearing (`turn_pivot_m`, from where it hangs)
## where the arm gives one, and drops beside the door's middle by the turn's sideways part. Where the arm gives them, the deck's
## narrower well under each door (`well_half_m`) is the door's room, and the track's slot spacing (`slot_pitch_m`) the next
## fighter's distance.
static func clearances(fighter_aabb: AABB, arm: Dictionary, p_profile: LaunchProfile) -> Dictionary:
	var floor_r: float = float(arm["door_floor_r"])
	var hang_y: float = float(arm["hang_r"]) - floor_r
	var ceiling_y: float = float((arm["hall"] as Dictionary)["ceiling_r"]) - floor_r
	var top_y: float = float(arm.get("door_depth_m", 0.0))
	var half: Array = arm["door_half_m"]
	if arm.get("well_half_m") is Array:
		var well: Array = arm["well_half_m"]
		half = [minf(float(half[0]), float(well[0])), minf(float(half[1]), float(well[1]))]
	var corners: Array[Vector3] = []
	for i: int in 8:
		corners.append(fighter_aabb.get_endpoint(i))
	var launch: Basis = p_profile.launch_basis()
	var stored: Basis = p_profile.stored_basis()
	var pivot_m: Array = arm.get("turn_pivot_m", [0.0, 0.0])
	var pivot := Vector3(0.0, float(pivot_m[0]), float(pivot_m[1]))
	var aside: Vector3 = turn_shift(pivot, stored, launch) * Vector3(1.0, 0.0, 1.0)
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for c: Vector3 in corners:
		var p: Vector3 = launch * c + aside
		lo = lo.min(p)
		hi = hi.max(p)
	var turn_lo: float = INF
	var turn_hi: float = -INF
	var turn_z: float = 0.0
	var qs: Quaternion = stored.get_rotation_quaternion()
	var ql: Quaternion = launch.get_rotation_quaternion()
	for step: int in 61:
		var b := Basis(qs.slerp(ql, float(step) / 60.0))
		for c: Vector3 in corners:
			var p: Vector3 = turn_shift(pivot, stored, b) + b * c
			turn_lo = minf(turn_lo, hang_y + p.y)
			turn_hi = maxf(turn_hi, hang_y + p.y)
			turn_z = maxf(turn_z, absf(p.z))
	var stored_z: float = 0.0
	for c: Vector3 in corners:
		stored_z = maxf(stored_z, absf((stored * c).z))
	var release_y: float = float(arm["release_r"]) - floor_r + p_profile.release_extra_m
	return {"door_across_m": float(half[0]) - maxf(absf(lo.x), absf(hi.x)), "door_along_m": float(half[1]) - maxf(absf(lo.z), absf(hi.z)),
			"turn_ceiling_m": turn_lo - ceiling_y, "turn_floor_m": -turn_hi,
			"turn_neighbour_m": float(arm.get("slot_pitch_m", arm.get("pitch_m", 0.0))) - turn_z - stored_z, "release_tail_m": release_y + lo.y - top_y}


## How far a fighter's middle moves as it turns from `stored` to `now` about `pivot` (from its middle, the same frame as the bases).
static func turn_shift(pivot: Vector3, stored: Basis, now: Basis) -> Vector3:
	return pivot - (now * stored.inverse()) * pivot


## How fast a fighter turns from `stored` to `launch` (eased over `turn_s`, `u` of the way through), rad/s in the bases' frame.
static func turn_rate(stored: Basis, launch: Basis, u: float, turn_s: float) -> Vector3:
	var qs: Quaternion = stored.get_rotation_quaternion()
	var delta_q: Quaternion = qs.inverse() * launch.get_rotation_quaternion()
	if delta_q.w < 0.0:
		delta_q = -delta_q  # the short way round, as the slerp turns it
	return qs * delta_q.get_axis().normalized() * (delta_q.get_angle() * 6.0 * u * (1.0 - u) / turn_s)


## Room across between a nose-first fighter of bounds `fighter_aabb` and the leaves of `bay`'s door slid `share` of their way back
## (0 shut to 1 open), m (negative: they meet). Shut, a leaf's teeth reach `reach_m` past the door's middle; it draws back
## `travel_m`, and once it is out of the well the well's own walls are what is left beside the fighter.
static func leaf_clearance(fighter_aabb: AABB, bay: Dictionary, share: float, p_profile: LaunchProfile) -> float:
	var half_span: float = 0.0
	for i: int in 8:
		half_span = maxf(half_span, absf((p_profile.launch_basis() * fighter_aabb.get_endpoint(i)).x))
	var room: float = (bay["door_half_m"] as Vector2).x - half_span
	for leaf: Dictionary in bay.get("leaves", []) as Array:
		room = minf(room, share * float(leaf["travel_m"]) - float(leaf["reach_m"]) - half_span)
	return room


## Whether the arm, now at `start_deg` and turning at `spin` rad/s, stays clear of every blocked sector to the end of a drop of
## `drop_s` started now.
static func clear_for_drop(hardpoints: StationHardpoints, start_deg: float, spin: float, drop_s: float) -> bool:
	var sweep: float = rad_to_deg(spin * drop_s)
	var steps: int = ceili(absf(sweep) / CLEAR_STEP_DEG)
	for s: int in steps + 1:
		var a: float = start_deg + (sweep * float(s) / float(steps) if steps > 0 else 0.0)
		if hardpoints.launch_blocked(a):
			return false
	return true


## Whether a fighter's first seconds of flight after a release `lead_s` from now stay out of every blocked sector at the radii the
## frame reaches: straight on from its release point at the hand-off velocity (`point` and `rail_velocity` in the drum's frame),
## while the drum, at `drum_angle` and turning at `spin`, turns beneath it.
static func flight_clear(hardpoints: StationHardpoints, drum_angle: float, spin: float, lead_s: float, point: Vector3,
		rail_velocity: Vector3) -> bool:
	var reach: float = float(hardpoints.launch_clearance.get("clear_distance_m", 0.0))
	var turn := Basis(Vector3.BACK, drum_angle + spin * lead_s)
	var start: Vector3 = turn * point
	var velocity: Vector3 = turn * rail_velocity + Vector3(0.0, 0.0, spin).cross(start)
	var start_r: float = Vector2(start.x, start.y).length()
	for step: int in ceili(FLIGHT_CHECK_S / FLIGHT_STEP_S) + 1:
		var at: Vector3 = start + velocity * (float(step) * FLIGHT_STEP_S)
		if Vector2(at.x, at.y).length() > start_r + reach:
			break
		if hardpoints.launch_blocked(rad_to_deg(atan2(at.y, at.x))):
			return false
	return true


## A polyline's length.
static func path_length(path: Array[Vector3]) -> float:
	var total: float = 0.0
	for i: int in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	return total


## The point `s` metres along a polyline.
static func along(path: Array[Vector3], s: float) -> Vector3:
	var left: float = s
	for i: int in range(1, path.size()):
		var seg: float = path[i - 1].distance_to(path[i])
		if left <= seg or i == path.size() - 1:
			return path[i - 1].lerp(path[i], clampf(left / seg, 0.0, 1.0) if seg > 0.0 else 1.0)
		left -= seg
	return path[-1]


## The unit direction of a polyline `s` metres along it.
static func tangent(path: Array[Vector3], s: float) -> Vector3:
	var left: float = s
	for i: int in range(1, path.size()):
		var seg: float = path[i - 1].distance_to(path[i])
		if seg > 0.0 and (left < seg or i == path.size() - 1):
			return (path[i] - path[i - 1]) / seg
		left -= seg
	return Vector3.ZERO
