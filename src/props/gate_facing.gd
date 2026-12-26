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
## A helm leaves to its side thrusters what they make good in this long, and never turns for less than this, s and m/s.
const SIDE_S: float = 30.0
const SIDE_MIN_MPS: float = 2.0
## The share of the room between a hull and the rim that a run-in uses.
const CLEAR_SHARE: float = 0.7
## A helm coming to a turn flies no slower than this, m/s.
const CREEP_MPS: float = 10.0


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
	return ScsLaneRun.turn_s(angle_rad, LaneRun.cap(capability))

## The fastest a ship of `capability`, its jump axis `angle_rad` off the gate's, runs in from `to_plane_m` before the plane:
## slow enough to finish its turn on the way, and while it is not yet aligned, slow enough to stop `HOLD_SHORT_M` short of the
## plane (it holds there and finishes the turn rather than cross off the axis). INF once aligned.
static func run_in_cap_mps(to_plane_m: float, angle_rad: float, capability: ShipCapability) -> float:
	return ScsLaneRun.run_in_cap_mps(to_plane_m, angle_rad, LaneRun.cap(capability))

## The fastest a ship of `capability`, `lateral_m` off its lane, runs in from `to_plane_m` before the plane: slow enough that
## its RCS, pulling it over no faster than it can brake (`lateral_pull`), brings it within `ON_LANE_M` of the lane first. A
## light transport latched far out off its lane otherwise sped up along the axis and crossed 250 m off it. INF on the lane.
static func onto_lane_cap_mps(to_plane_m: float, lateral_m: float, capability: ShipCapability) -> float:
	return ScsLaneRun.onto_lane_cap_mps(to_plane_m, lateral_m, LaneRun.cap(capability))

## Whether `gate` opens its vortex now for the departing `ship` at `local` (gate-local), already lined up
## (`lined_up_to_open`) (Q14): once it would reach the plane (`eta_s`: on its mains up to the run-in's speed, or at a paced
## follower's pace) within the vortex's opening lead and `OPEN_SLACK_S`, so it crosses while the vortex is open instead of
## holding it open while it crawls in; or once it is held short (within `HELD_SHORT_M` of the plane and all but stopped, where
## the player's run-in waits for a shut vortex), so neither waits for the other. Asked every tick: it also keeps the vortex
## open (`Jumpgate`'s extend) only over the ship's last seconds.
static func due_to_open(gate: Jumpgate, entry: Dictionary, ship: Node3D, local: Vector3) -> bool:
	var closing: float = _closing_mps(gate, ship)
	if held_short(gate, ship, local):
		return true
	if not entry.has("stop_capability"):  # read once per entry, shared with `GateDepartureOrder`
		entry["stop_capability"] = GateDepartureOrder.capability_of(ship)
	var capability: ShipCapability = entry["stop_capability"]
	var top: float = minf(Jumpgate.AI_RUN_IN_MPS, float(entry.get("cruise_mps", INF)))  # a capital on its helm flies in no faster
	var at_mouth: float = float(entry.get("at_mouth_s", -1.0))
	if at_mouth >= 0.0:  # paced: at its paced speed, as `GateTraffic` flies it
		top = clampf(-local.z / maxf(at_mouth - SimClock.now(), 0.25), Jumpgate.PACED_MIN_MPS, Jumpgate.PACED_MAX_MPS)
	elif capability != null and entry.has("driver"):
		var lane: Vector2 = entry.get("lane", Vector2.ZERO)
		top = minf(top, onto_lane_cap_mps(-local.z, Vector2(local.x - lane.x, local.y - lane.y).length(), capability))
	var lead: float = gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	if lead == INF:
		lead = GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S
	return eta_s(-local.z, closing, top, capability.a_main if capability != null else 0.0) <= lead + OPEN_SLACK_S


## Whether `ship` at `local` (gate-local) waits just short of the plane, all but stopped.
static func held_short(gate: Jumpgate, ship: Node3D, local: Vector3) -> bool:
	return -local.z <= HELD_SHORT_M and _closing_mps(gate, ship) < HELD_MPS


## Whether a ship held short (`held_short`) needs longer from rest to the plane than a vortex opened for it stays open by itself.
static func slow_from_rest(gate: Jumpgate, entry: Dictionary, ship: Node3D, local: Vector3) -> bool:
	var capability: ShipCapability = entry.get("stop_capability")
	return held_short(gate, ship, local) and capability != null and eta_s(-local.z, 0.0, Jumpgate.AI_RUN_IN_MPS, capability.a_main) \
			> GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S + OPEN_SLACK_S


static func _closing_mps(gate: Jumpgate, ship: Node3D) -> float:
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var moving: Variant = ship.get("linear_velocity")
	var velocity: Vector3 = moving if moving is Vector3 else Vector3.ZERO
	var transits: VortexTransits = VortexTransits.for_node(gate)
	return (velocity - (transits.rest_velocity() if transits != null else Vector3.ZERO)).dot(axis)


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


## The course a ship on its own helm (a capital: `CapitalBody.set_course`) flies on
## its run-in through `gate`, moving at `moving` against the gate's rest (World): its jump axis on the gate's, pulled onto the
## axis, at `speed` but no faster than lets it finish turning and come clear of the rim before the plane. A drift that would
## take it to the rim it burns off first (`helm_heading`), when it has the time to turn there and back; a slow turner slides.
## [heading, velocity against the gate's rest].
static func helm_course(body: Node3D, gate: Jumpgate, speed: float, moving: Vector3) -> Array[Vector3]:
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var heading: Vector3 = nose_for(axis, reverse(body))
	var rel: Vector3 = body.global_position - gate.global_position
	var to_plane_m: float = -rel.dot(axis)
	var lateral: Vector3 = rel + axis * to_plane_m
	var capability: ShipCapability = GateDepartureOrder.capability_of(body)
	if capability == null:
		return [heading, axis * speed + lateral_pull(lateral, null)]
	var room_m: float = clear_m(body, gate.fit)
	speed = minf(speed, run_in_cap_mps(to_plane_m, jump_axis(body).angle_to(axis), capability))
	speed = minf(speed, onto_lane_cap_mps(to_plane_m, lateral.length() - room_m + ON_LANE_M, capability))
	var wanted: Vector3 = axis * speed + lateral_pull(lateral, capability)
	var crosses_s: float = maxf(to_plane_m, 0.0) / maxf(maxf(speed, moving.dot(axis)), 1.0)
	var there_and_back_s: float = 2.0 * turn_s(PI / 2.0, capability)
	if there_and_back_s < crosses_s and (lateral + moving.slide(axis) * crosses_s).length() > room_m:
		heading = helm_heading(heading, wanted, moving, capability)
	return [heading, wanted]


## How far off the axis the middle of `body` still passes `mouth` using `share` of the room between its hull and the rim, m.
static func clear_m(body: Node3D, mouth: VortexFit, share: float = CLEAR_SHARE) -> float:
	var capital := body as CapitalBody
	var half: Vector3 = capital.half_extents() if capital != null else Vector3.ZERO
	var semi: Vector2 = mouth.semi_axes()
	return maxf(share * (minf(semi.x, semi.y) - Vector2(half.x, half.y).length()), 0.0)


## Where a ship on its own helm points its bow to come from `moving` to `wanted` (World): along `heading`, or onto the burn while
## the change across it is more than its side thrusters make in `SIDE_S`. Without that its mains only add speed along the
## heading and it swings wide round the gate.
static func helm_heading(heading: Vector3, wanted: Vector3, moving: Vector3, capability: ShipCapability) -> Vector3:
	var change: Vector3 = wanted - moving
	var across_mps: float = change.slide(heading).length()
	if capability == null or across_mps <= maxf(minf(capability.a_rcs.x, capability.a_rcs.y) * SIDE_S, SIDE_MIN_MPS):
		return heading
	return change.normalized()


## The fastest a ship on its own helm, at `now_mps`, flies to a turn `ahead_m` on: slow enough to come about and stop there on
## its mains, but never slower than `CREEP_MPS`.
static func turn_in_mps(ahead_m: float, now_mps: float, capability: ShipCapability) -> float:
	if capability == null:
		return INF
	var room_m: float = ahead_m - now_mps * turn_s(PI, capability)
	return maxf(GateLineUp.stop_speed_mps(room_m, capability) * StoppingDistance.PLAN_MARGIN, CREEP_MPS)


## The sideways velocity that pulls a ship `lateral` (World) off the axis back onto it: proportional, and never faster than its
## RCS alone can brake before it reaches the axis (the jump axis stays on the gate's, so the mains never turn onto the drift).
## A heavy hull with weak RCS otherwise overshoots the axis and drifts out of the mouth.
static func lateral_pull(lateral: Vector3, capability: ShipCapability) -> Vector3:
	return ScsLaneRun.lateral_pull(lateral, LaneRun.cap(capability))
