class_name CargoVisit
extends RefCounted
## The player's call at Babylon 5's cargo bay (M10-T101, Q127), mirroring the docking request: a short hold of X starts it, the
## autopilot flies the ship to the freighters' turning point and backs it in to the hold point as the traffic's Saturns come in,
## holds it there while the station's cargo pods work it, and hands it back at rest when they are done. A hold of X aborts it at
## any stage with nothing changed. Pure: the stages, the work clock and the flight commands; `CargoBayHost` is the node side.
##
## The work clock is the pods' (M10-T101): it waits while a fight holds them up, never reads done before the last block is on the
## hull or in the bay, and the visit ends then; a visit the pods never finish ends `LATE_S` past its time anyway. The HUD says
## when raiders hold the pods up, and for `ALL_CLEAR_S` once they resume (Q131, Q134: `CargoRaidWatch`).
##
## While another freighter is worked at the bay the visit starts next in line (`QUEUE`, Q138: `CargoTraffic`): the autopilot holds
## the ship at the waiting spot beside the lane and goes on in once the bay is free.

enum State { APPROACH, BACK_IN, WORK, DONE, ABORTED, QUEUE }
const STATE_NAMES: Array[String] = ["approach", "back_in", "work", "done", "aborted", "queue"]

## Near enough the turning point to start backing in, m, at no more than this speed, m/s: the back-in leg's own pull onto the lane
## finishes the way there, since a Saturn's slow turns cannot settle nose first on a point (it circles it).
const TURN_AT_M: float = 150.0
const TURN_SLOW_MPS: float = 10.0
## The hold point is reached within this, m, at no more than this speed, m/s, with the stern on the bay and the top up (the
## station's, as the pods' plan lays the freighter) within `FACING_RAD`.
const HOLD_AT_M: float = 4.0
const HOLD_SLOW_MPS: float = 0.5
const FACING_RAD: float = 0.1
## The back-in leg starts moving only once the nose is turned this near away from the bay, rad (it turns where it is first).
const TURN_FIRST_RAD: float = 0.35
## A ship already on the cargo lane, between the turning point and the hold point and this near its line, m, backs straight in.
const ON_LANE_M: float = 60.0
## The back-in leg corrects its last metres finely (no dead band) this near the hold point, m.
const FINE_M: float = 30.0
## The work clock never reads less than this until the pods are done, s.
const LAST_S: float = 1.0
## A visit whose pods are not done this long past its time ends anyway, s.
const LATE_S: float = 300.0
## How long the HUD says the pods resume after raiders held them, s.
const ALL_CLEAR_S: float = 4.0

var state: State = State.APPROACH
## Loading an empty ship (else unloading a loaded one).
var loading: bool = true
## How long the pods' work takes (the traffic's own time, or `cargo time`), and how much of it has run, s.
var work_s: float = 0.0
var worked_s: float = 0.0
## Whether a fight holds the pods' work up now (its clock waits: raiders near, or pods regaining ground they lost to them).
var held: bool = false
## Whether raiders hold the pods up now (`CargoPodFleet.raided`): the HUD's ON HOLD, and its all clear when it ends.
var raided: bool = false
## Seconds in the current stage, and in the visit.
var state_s: float = 0.0
var total_s: float = 0.0
## Why it ended early ("" while it runs or when it completed).
var end_reason: String = ""
## Seconds left of the all clear on the HUD, and the times the pods resumed after a fight.
var all_clear_s: float = 0.0
var resumes: int = 0

var _was_raided: bool = false


func _init(p_loading: bool = true, p_work_s: float = 0.0) -> void:
	loading = p_loading
	work_s = maxf(p_work_s, 0.0)


func state_name() -> String:
	return STATE_NAMES[state]


func enter(next: State) -> void:
	state = next
	state_s = 0.0


func advance(delta: float) -> void:
	state_s += delta
	total_s += delta
	all_clear_s = maxf(all_clear_s - delta, 0.0)
	if state == State.WORK:
		if _was_raided and not raided:
			all_clear_s = ALL_CLEAR_S
			resumes += 1
		_was_raided = raided
	if state == State.WORK and not held:
		worked_s = minf(worked_s + delta, work_s)


func is_active() -> bool:
	return state == State.APPROACH or state == State.BACK_IN or state == State.WORK or state == State.QUEUE


## The autopilot flies the ship (before the pods take it), the wait in line included.
func is_flying() -> bool:
	return state == State.APPROACH or state == State.BACK_IN or state == State.QUEUE


## How far the work has run, 0..1; it reads short of 1 until the pods are really done.
func progress() -> float:
	if state == State.DONE:
		return 1.0
	if state != State.WORK or work_s <= 0.0:
		return 0.0
	return clampf(worked_s / work_s, 0.0, 0.99)


## Seconds of work left (the whole work before it starts); at least `LAST_S` until the pods are done.
func seconds_left() -> float:
	if state == State.DONE:
		return 0.0
	return maxf(work_s - worked_s, LAST_S if state == State.WORK else 0.0)


## The work's clock has run out.
func timed_out() -> bool:
	return state == State.WORK and worked_s >= work_s


## The pods are still not done `LATE_S` after the work's time: the visit ends without them.
func overdue() -> bool:
	return state == State.WORK and state_s >= work_s + LATE_S


func abort(reason: String) -> void:
	end_reason = reason
	enter(State.ABORTED)


func describe() -> String:
	var text: String = "%s %s" % ["loading" if loading else "unloading", state_name()]
	if state == State.WORK:
		text += " %.0f%%, %.0f s left%s" % [progress() * 100.0, seconds_left(), ", held up" if held else ""]
	if state == State.ABORTED:
		text += " (%s)" % end_reason
	return text


## Whether a ship at `local` (the station's frame) is on the cargo lane already: between the turning point and the hold point,
## near the lane's line. `toward` points from the turning point to the hold point.
static func on_lane(local: Vector3, hold: Vector3, toward: Vector3, turn_short_m: float) -> bool:
	var to_go: float = (hold - local).dot(toward)
	var rel: Vector3 = local - hold
	var lateral: float = (rel - toward * rel.dot(toward)).length()
	return to_go >= -HOLD_AT_M and to_go <= turn_short_m + ON_LANE_M and lateral <= ON_LANE_M


## The ship is near the turning point and slow: it may turn its stern to the bay and back in.
static func at_turn(local: Vector3, local_velocity: Vector3, turn: Vector3) -> bool:
	return local.distance_to(turn) <= TURN_AT_M and local_velocity.length() <= TURN_SLOW_MPS


## The ship holds at the hold point, at rest, stern to the bay and upright (`nose` and `top` its nose and top, `away` the way it
## should point, `up` the way its top should; one frame).
static func at_hold(local: Vector3, local_velocity: Vector3, nose: Vector3, top: Vector3, hold: Vector3, away: Vector3,
		up: Vector3) -> bool:
	return local.distance_to(hold) <= HOLD_AT_M and local_velocity.length() <= HOLD_SLOW_MPS and nose.angle_to(away) <= FACING_RAD \
			and top.angle_to(up) <= FACING_RAD


## The flight command that backs the ship in along the lane to `hold` and keeps it there: nose away from the bay (`toward` points
## into it) and its top rolled to `up` (where the pods' plan lays the cargo), turned before it moves, at what its brakes allow up
## to `cruise_mps`, and pulled onto the lane no faster than its side thrusters can stop it there (a Saturn's are weak: a firmer
## pull swings it across the lane and back). World vectors; `velocity` against the station.
static func back_in(position: Vector3, velocity: Vector3, basis: Basis, hold: Vector3, toward: Vector3, up: Vector3,
		cruise_mps: float, capability: ShipCapability) -> FlightCommand:
	var rel: Vector3 = position - hold
	var to_go: float = -rel.dot(toward)
	var speed: float = 0.0
	if (-basis.z).angle_to(-toward) <= TURN_FIRST_RAD:
		var gap: float = absf(to_go)
		speed = signf(to_go) * minf(DockAutopilot.lane_speed(gap, cruise_mps, capability), gap * DockAutopilot.SETTLE_PER_S)
	var lateral: Vector3 = rel + toward * to_go
	var off: float = lateral.length()
	var side_speed: float = minf(StoppingDistance.speed_for_mps(off, minf(capability.a_rcs.x, capability.a_rcs.y)),
			off * DockAutopilot.SETTLE_PER_S)
	var v_des: Vector3 = toward * speed - (lateral / off * side_speed if off > 1e-3 else Vector3.ZERO)
	var cmd := FlightCommand.new()
	cmd.rot = PilotSteering.face(basis, -toward, capability.rate_max_rad)
	cmd.rot.z = PilotSteering.align_roll(basis, up, capability.rate_max_rad)
	PilotSteering.apply_seek(cmd, DockAutopilot.fine_seek(velocity, v_des, basis, capability) if absf(to_go) < FINE_M
			else PilotSteering.seek(velocity, v_des, basis, capability, PilotSteering.HORIZON_S, true))
	return cmd
