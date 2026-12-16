class_name Route
extends RefCounted
## A waypoint route a ship leads another along (architecture §16 D37, M3-T09, maintainer Q5): the instructor's lesson. Pure
## data and the pacing rule; `BehaviourFollowPath` flies it and keeps the progress.
##
## - Waypoints are `UniversePos` (rebase-proof), each with an optional `demo` (a `Manoeuvres.NAMES` move shown on arrival)
##   and `hold_s` (brake time there, after the demo).
## - `cruise_mps` is the leading speed; `loop` starts over after the last waypoint, else the route ends.
## - `pace` is who sets the pace (`player` or `none`); `pace_id` is that ship's `Contact.id`, set by whoever spawns the
##   leader, 0 for no pacing.
## - Pacing: the lag is the distance to the pace ship. Full cruise under `FULL_PACE_M`, linear to zero at `STOP_PACE_M`;
##   beyond `WAIT_BEYOND_M` the leader brakes, faces the pace ship and waits until it is within `RESUME_WITHIN_M`.
## - `yield_to_attack` (M3-T10, an AI patrol): the route stands aside while the orders allow an attack on something in
##   sight, then resumes from the waypoint it was flying to.
## - `lane` (M7-T10, a docking lane; flown by the native core only): the ship keeps to the legs between waypoints with every
##   thruster, slows into a waypoint that holds and arrives within `lane_arrival_m`. A waypoint's `face` (a World direction)
##   holds the nose there on the way to it and while it holds (a freighter backs in); its `spin` (a World turn rate, rad/s)
##   is matched about the nose, also while it holds there (a ship rolls with the drum before its tunnel and in its void).
## Scenarios describe routes as `routes[]` (`ScenarioLoader`); an `ai` behaviour's `patrol` builds one (`BrainFactory`).

const DEFAULT_CRUISE_MPS: float = 60.0
const FULL_PACE_M: float = 600.0
const STOP_PACE_M: float = 1500.0
const WAIT_BEYOND_M: float = 1600.0
const RESUME_WITHIN_M: float = 800.0
const ARRIVAL_M: float = 150.0
## The scenario words for `pace`.
const PACE_PLAYER: StringName = &"player"
const PACE_NONE: StringName = &"none"
const PACE_WORDS: Array[StringName] = [PACE_PLAYER, PACE_NONE]


## One point of the route.
class Waypoint extends RefCounted:
	var position: UniversePos = UniversePos.new()
	## A `Manoeuvres.NAMES` move shown on arrival, or `&""`.
	var demo: StringName = &""
	## Seconds held at the waypoint with the brake (after its demo).
	var hold_s: float = 0.0
	## A lane's attitude on the way to this waypoint: where the nose points and the turn rate to match; zero for none.
	var face: Vector3 = Vector3.ZERO
	var spin: Vector3 = Vector3.ZERO
	## How far the hull's top is turned about `spin` from the turning surface's own up, radians (a docking opening turned in
	## its drum); zero for level.
	var roll: float = 0.0


var name: String = ""
var waypoints: Array[Waypoint] = []
var cruise_mps: float = DEFAULT_CRUISE_MPS
var pace: StringName = PACE_PLAYER
## The pace ship's `Contact.id`, 0 for none (no pacing).
var pace_id: int = 0
var loop: bool = false
var yield_to_attack: bool = false
## A docking lane (see above) and how near a waypoint counts as reached on one, metres.
var lane: bool = false
var lane_arrival_m: float = 15.0


## Appends a waypoint.
func add(position: UniversePos, demo: StringName = &"", hold_s: float = 0.0) -> void:
	var w := Waypoint.new()
	w.position = position
	w.demo = demo
	w.hold_s = hold_s
	waypoints.append(w)


## Appends a lane waypoint with its attitude (`lane` routes).
func add_lane(position: UniversePos, hold_s: float = 0.0, face: Vector3 = Vector3.ZERO, spin: Vector3 = Vector3.ZERO,
		roll: float = 0.0) -> void:
	add(position, &"", hold_s)
	waypoints[waypoints.size() - 1].face = face
	waypoints[waypoints.size() - 1].spin = spin
	waypoints[waypoints.size() - 1].roll = roll


func count() -> int:
	return waypoints.size()


func waypoint(index: int) -> Waypoint:
	return waypoints[index]


## The waypoint after `index`: the first again on a loop, -1 after the last of a route that does not loop.
func next_index(index: int) -> int:
	if index + 1 < waypoints.size():
		return index + 1
	return 0 if loop and not waypoints.is_empty() else -1


## What the HUD calls a waypoint: `NAV 2` for index 1.
func label(index: int) -> String:
	return "NAV %d" % (index + 1)


## 0..1: the share of cruise to lead at, by the lag (1 under `FULL_PACE_M`, 0 from `STOP_PACE_M`).
static func pace_factor(lag_m: float) -> float:
	return clampf((STOP_PACE_M - lag_m) / (STOP_PACE_M - FULL_PACE_M), 0.0, 1.0)


## m/s: the speed to lead at with the pace ship `lag_m` away.
func pace_speed(lag_m: float) -> float:
	return cruise_mps * pace_factor(lag_m)


## Whether the leader waits for the pace ship: beyond `WAIT_BEYOND_M` when it is not waiting yet, and once it waits, until
## the pace ship is within `RESUME_WITHIN_M`.
static func should_wait(lag_m: float, waiting: bool) -> bool:
	return lag_m >= RESUME_WITHIN_M if waiting else lag_m > WAIT_BEYOND_M


## m: the distance from the perceiving ship to the pace ship this tick; INF when the pace ship is not in sight (out of
## sensor range, destroyed, parked), 0 when the route has none.
func lag_to(p: Perception) -> float:
	if pace_id == 0:
		return 0.0
	for c: Contact in p.contacts:
		if c.id == pace_id:
			return p.position.distance_to(c.position)
	return INF
