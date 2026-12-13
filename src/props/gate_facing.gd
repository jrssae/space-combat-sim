class_name GateFacing
extends RefCounted
## How a ship faces the gate's axis on its way through (Q14): its jump-facing axis, the nose for every hull but those that go
## through tail first (`CapitalData.jump_reverse`, the Vorlons), is within `JUMP_FACING_DEG` of the gate's axis as it crosses
## the plane. Pure: poses and capabilities in, angles, times and speeds out.

## The most the jump-facing axis may be off the gate's axis at the plane, degrees.
const JUMP_FACING_DEG: float = 5.0
## The run-in turns the axis to within this before it lets the ship cross, degrees: the margin under `JUMP_FACING_DEG` that the
## last of the turn and a sideways correction use.
const ALIGNED_DEG: float = 3.0
## The face loop's settling after the turn's rate-limited part, s^-1 (`PilotSteering.K_FACE`), and the extra the planning
## allows for the assist's own lag.
const TURN_MARGIN: float = 1.5
const TURN_SETTLE_S: float = 1.0
## An unaligned ship stops no nearer the plane than this, m.
const HOLD_SHORT_M: float = 150.0
## The run-in slows for a ship farther than this off its lane, m (`onto_lane_cap_mps`).
const ON_LANE_M: float = 50.0
## The vortex opens this much before a departing ship would reach the plane after the vortex's opening lead, s
## (`due_to_open`).
const OPEN_SLACK_S: float = 2.0
## A ship this near the plane and closing on it slower than `HELD_MPS` is held short, waiting for the vortex (the player's
## run-in holds at `GateAutopilot.WAIT_SHORT_M`), m and m/s.
const HELD_SHORT_M: float = GateAutopilot.WAIT_SHORT_M + 50.0
const HELD_MPS: float = 5.0


## Whether `body` goes through tail first (its hull listed under `jump_facing.reverse`).
static func reverse(body: Node) -> bool:
	var type_id: Variant = body.get("type_id")
	if type_id is StringName and not (type_id as StringName).is_empty():
		return CapitalData.jump_reverse(type_id)
	var spec := body.get("spec") as ShipSpec
	return spec != null and CapitalData.jump_reverse(StringName(spec.asset_id))


## The axis `body` (World) must hold along the gate's axis through the plane: its nose, or its tail for a reverse hull.
static func jump_axis(body: Node3D) -> Vector3:
	var nose: Vector3 = -body.global_basis.z.normalized()
	return -nose if reverse(body) else nose


## Where the nose points while the jump axis lies along `axis` (World, unit): along it, or against it for a reverse hull.
static func nose_for(axis: Vector3, is_reverse: bool) -> Vector3:
	return -axis if is_reverse else axis


## Whether `body`'s jump axis is within `limit_deg` of `axis` (World, unit).
static func aligned(body: Node3D, axis: Vector3, limit_deg: float = JUMP_FACING_DEG) -> bool:
	return jump_axis(body).angle_to(axis) <= deg_to_rad(limit_deg)


## Seconds a ship of `capability` takes to turn `angle_rad` and settle within `ALIGNED_DEG`: the rate-limited part at its
## slower pitch or yaw rate, then the face loop's settling, with a margin for the assist.
static func turn_s(angle_rad: float, capability: ShipCapability) -> float:
	var rate: float = maxf(minf(capability.rate_max_rad.x, capability.rate_max_rad.y), 0.005)
	var settle_from: float = rate / PilotSteering.K_FACE
	var target: float = deg_to_rad(ALIGNED_DEG)
	if angle_rad <= target:
		return 0.0
	var t: float = maxf(angle_rad - settle_from, 0.0) / rate
	t += log(maxf(minf(angle_rad, settle_from), target) / target) / PilotSteering.K_FACE
	return t * TURN_MARGIN + TURN_SETTLE_S


## The fastest a ship of `capability`, its jump axis `angle_rad` off the gate's, runs in from `to_plane_m` before the plane:
## slow enough to finish its turn on the way, and while it is not yet aligned, slow enough to stop `HOLD_SHORT_M` short of the
## plane (it holds there and finishes the turn rather than cross off the axis). INF once aligned.
static func run_in_cap_mps(to_plane_m: float, angle_rad: float, capability: ShipCapability) -> float:
	if angle_rad <= deg_to_rad(ALIGNED_DEG):
		return INF
	var room: float = maxf(to_plane_m - HOLD_SHORT_M, 0.0)
	var stop: float = GateLineUp.stop_speed_mps(room, capability) * StoppingDistance.PLAN_MARGIN
	return minf(stop, room / turn_s(angle_rad, capability))


## The fastest a ship of `capability`, `lateral_m` off its lane, runs in from `to_plane_m` before the plane: slow enough that
## its RCS, pulling it over no faster than it can brake (`lateral_pull`), brings it within `ON_LANE_M` of the lane first. A
## light transport latched far out off its lane otherwise sped up along the axis and crossed 250 m off it. INF on the lane.
static func onto_lane_cap_mps(to_plane_m: float, lateral_m: float, capability: ShipCapability) -> float:
	var off: float = lateral_m - ON_LANE_M
	if off <= 0.0:
		return INF
	var a_side: float = maxf(minf(capability.a_rcs.x, capability.a_rcs.y), 0.01)
	return maxf(to_plane_m, 0.0) * StoppingDistance.PLAN_MARGIN / sqrt(2.0 * off / a_side)


## Whether `gate` opens its vortex now for the departing `ship` at `local` (gate-local), already lined up
## (`lined_up_to_open`) (Q14): once it would reach the plane (`eta_s`: on its mains up to the run-in's speed, or at a paced
## follower's pace) within the vortex's opening lead and `OPEN_SLACK_S`, so it crosses while the vortex is open instead of
## holding it open while it crawls in; or once it is held short (within `HELD_SHORT_M` of the plane and all but stopped, where
## the player's run-in waits for a shut vortex), so neither waits for the other. Asked every tick: it also keeps the vortex
## open (`Jumpgate`'s extend) only over the ship's last seconds.
static func due_to_open(gate: Jumpgate, entry: Dictionary, ship: Node3D, local: Vector3) -> bool:
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var moving: Variant = ship.get("linear_velocity")
	var velocity: Vector3 = moving if moving is Vector3 else Vector3.ZERO
	var transits: VortexTransits = VortexTransits.for_node(gate)
	var closing: float = (velocity - (transits.rest_velocity() if transits != null else Vector3.ZERO)).dot(axis)
	if -local.z <= HELD_SHORT_M and closing < HELD_MPS:
		return true
	if not entry.has("stop_capability"):  # read once per entry, shared with `GateDepartureOrder`
		entry["stop_capability"] = GateDepartureOrder.capability_of(ship)
	var capability: ShipCapability = entry["stop_capability"]
	var top: float = Jumpgate.AI_RUN_IN_MPS
	var at_mouth: float = float(entry.get("at_mouth_s", -1.0))
	if at_mouth >= 0.0:  # paced: at its paced speed, as `Jumpgate._fly_in` flies it
		top = clampf(-local.z / maxf(at_mouth - SimClock.now(), 0.25), Jumpgate.PACED_MIN_MPS, Jumpgate.PACED_MAX_MPS)
	elif capability != null and entry.has("driver"):
		var lane: Vector2 = entry.get("lane", Vector2.ZERO)
		top = minf(top, onto_lane_cap_mps(-local.z, Vector2(local.x - lane.x, local.y - lane.y).length(), capability))
	var lead: float = gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	if lead == INF:
		lead = GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S
	return eta_s(-local.z, closing, top, capability.a_main if capability != null else 0.0) <= lead + OPEN_SLACK_S


## Seconds a ship closing on the plane at `closing_mps` takes to fly `to_plane_m`, speeding up at `accel` to `top_mps`.
static func eta_s(to_plane_m: float, closing_mps: float, top_mps: float, accel: float) -> float:
	var v0: float = maxf(closing_mps, 0.0)
	if accel <= 0.0 or v0 >= top_mps:
		return to_plane_m / v0 if v0 > 0.0 else INF
	var t_top: float = (top_mps - v0) / accel
	var d_top: float = (v0 + top_mps) * 0.5 * t_top
	if d_top >= to_plane_m:
		return (sqrt(v0 * v0 + 2.0 * accel * to_plane_m) - v0) / accel
	return t_top + (to_plane_m - d_top) / top_mps


## Whether a departing `ship` at `local` (gate-local) is lined up for the gate to open its vortex: its jump axis within
## `JUMP_FACING_DEG` of `axis` (World, unit), and one the gate flies latched onto its lane (`entry`'s `lined_up`: a heavy hull
## down the route latches far off it and cannot close it before the plane, but the latch keeps it inside the mouth), any other
## (the player, a capital on its own helm) inside the `mouth`.
static func lined_up_to_open(entry: Dictionary, ship: Node3D, local: Vector3, axis: Vector3, mouth: VortexFit) -> bool:
	if not aligned(ship, axis):
		return false
	if entry.has("driver"):
		return bool(entry.get("lined_up", false))
	return mouth.contains(Vector2(local.x, local.y))


## The course a ship on its own helm (a capital: `CapitalShip.set_course`, a stand-in's heading and cruise velocity) flies on
## its run-in through `centre` along `axis` (World, unit): its jump axis on the gate's, at `speed` but no faster than lets it
## finish turning before the plane, and pulled onto the axis. [heading, velocity against the gate's rest].
static func helm_course(body: Node3D, centre: Vector3, axis: Vector3, speed: float) -> Array[Vector3]:
	var rel: Vector3 = body.global_position - centre
	var lateral: Vector3 = rel - axis * rel.dot(axis)
	var capability: ShipCapability = GateDepartureOrder.capability_of(body)
	if capability != null:
		speed = minf(speed, run_in_cap_mps(-rel.dot(axis), jump_axis(body).angle_to(axis), capability))
	return [nose_for(axis, reverse(body)), axis * speed + lateral_pull(lateral, capability)]


## The sideways velocity that pulls a ship `lateral` (World) off the axis back onto it: proportional, and never faster than its
## RCS alone can brake before it reaches the axis (the jump axis stays on the gate's, so the mains never turn onto the drift).
## A heavy hull with weak RCS otherwise overshoots the axis and drifts out of the mouth.
static func lateral_pull(lateral: Vector3, capability: ShipCapability) -> Vector3:
	var limit: float = GateAutopilot.MAX_LATERAL_MPS
	if capability != null:
		var a_side: float = maxf(minf(capability.a_rcs.x, capability.a_rcs.y), 0.01)
		limit = minf(limit, sqrt(2.0 * a_side * lateral.length()) * StoppingDistance.PLAN_MARGIN)
	return (-lateral * GateAutopilot.K_LATERAL).limit_length(limit)
