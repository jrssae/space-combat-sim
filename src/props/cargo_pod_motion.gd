class_name CargoPodMotion
extends BotMover
## One cargo pod's flight (M7-T11, Q11; M7-T34: the craft is a cargo pod, T30 flew maintenance bots): it launches from the cargo
## bay's back wall, flies the route out to a freighter's cargo, waits there a few seconds, flies back along its own return lane and
## lands in the bay's wall, where it is hidden for a little before the next trip. Kinematic: it speeds up and slows down at a fixed
## acceleration, stops at the cargo and slows to a crawl as it enters the bay.
##
## When fighting starts near it, a pod on its way out turns round on the same route and goes back to the bay at once, one at the
## cargo leaves for the bay, one on its way back hurries; every pod ends inside, stays there until the quiet has held, and goes on.
##
## **Carrying (M7-T30).** Given a `FerryPod` (the freighter's block, `carry`), the craft is one of its crew: unloading, it flies out
## to its hold on the block, holds it there while the block moves (front or back, at a fixed place), and goes into the wall with it;
## loading, it brings the block out of the wall, lets go at its grab point (or on the hull) and flies home empty. If fighting starts
## while it holds the block away from the bay it lets go and goes home (the far end's pod over the block), and after the quiet comes
## back to the block where it lies.
##
## **The arms (M7-T34).** It reaches out with its jaws open over the last metres to its hold, shuts them once it holds, keeps them
## shut while carrying, and when it lets go it opens them standing still a moment, then folds its arms as it flies off (at once in a
## fight). Pure: the node reads `position`, `heading`, `up`, `is_visible()`, `extend` and `jaw_open`.
##
## **The cargo bay's doors** (the reference station's, `CargoDoorGate`): set every tick by whoever flies it, `door_stop_s` is where
## along its route it stops short of the doors or the back wall, and `wall_hold` keeps it in the wall; it says when it waits to come
## out (`waits_at_wall`), a tick before it does, so of two ready at once on one lane only the first comes.

enum Phase { HIDDEN, OUT, WAIT, BACK, FLEE, CARRY }

const CRUISE_MPS: float = 20.0
## In a hurry (fighting near), m/s; how fast the speed may change, m/s^2; and the speed a pod enters the bay's wall at.
const HURRY_MPS: float = 30.0
const ACCEL_MPS2: float = 4.0
const ENTER_MPS: float = 4.0
const MIN_SPEED_MPS: float = 0.8
## At the cargo, and hidden in the bay between trips (s); a pod also waits its own stagger after the quiet begins.
const WAIT_AT_PODS_S: float = 6.0
const HIDDEN_S: float = 6.0
## The arms: how far from the end of its way out it reaches, how fast the reach and the jaws move (a whole stroke a second times
## the rate), and how long it stands still opening its jaws when it lets go.
const REACH_FROM_M: float = 20.0
const EXTEND_RATE: float = 0.5
const JAW_RATE: float = 0.8
const HURRY_RATE: float = 3.0
const RELEASE_S: float = 1.25
## While it holds a block, the craft counts as hidden once its centre is this far behind the bay's back wall (its nose and hands
## pass the wall last).
const HIDE_PAST_WALL_M: float = 4.0

var out_route: BotRoute = null
var back_route: BotRoute = null
var phase: Phase = Phase.HIDDEN
## Metres along the route in use (`out_route` for OUT and FLEE, `back_route` for BACK).
var s: float = 0.0
var trips: int = 0
var times_hidden: int = 0
var stagger_s: float = 0.0
## Carrying: the freighter's block (`FerryPod`), which of its crew this is, and the times it let go in a fight.
var pod: FerryPod = null
var crew_index: int = 0
var drops: int = 0
## A crew pod with no block this trip stays inside the wall.
var idle: bool = false
## Its job is over: it flies home and its fleet takes it off once it is inside (M10-T101).
var retire: bool = false
## The convoy's lane rules (M10-T101, Q131), set by its job every tick: having let go of its block it waits there before flying
## home (a block is on its way out of the bay), and hidden it waits before flying out (a pod is on its way home, or a block that
## goes ahead of its own is still out); its stagger counts from when it may go.
var hold_home: bool = false
var hold_launch: bool = false
## Once let go, how long after its lane rule frees it it sets off home (the convoy's pods leave one by one), s.
var home_stagger_s: float = 0.0
## One wave (Q134), set by its job every tick: while a block in its own block's way is worked, the place on its way out where it
## waits (metres along it; flying out it stops there, having let go it backs off to it), -1 when it need not.
var stage_s: float = -1.0
## It waited at its stage on this way out: the rest of its way lies past the lane, near its own block.
var waited: bool = false
## Whether fighting near held it on its last tick.
var alarmed: bool = false
## The arms' pose (`CargoPodRig.set_pose`): the reach 0..1 and the jaws, 1 open to 0 shut.
var extend: float = 0.0
var jaw_open: float = 1.0
## The cargo bay's doors (`CargoDoorGate.rule_craft`, every tick): where along the route in use it stops (-1 for nowhere: metres
## along it, ahead of it the way it flies), and whether it stays in the wall. It sets `waits_at_wall` when that held it.
var door_stop_s: float = -1.0
var wall_hold: bool = false
var waits_at_wall: bool = false
## How far it may close on the pod ahead of it on its lane, m (below 0 when too near), and how fast that one goes, m/s
## (`CargoDoorGate.rule_crafts`, every tick).
var follow_m: float = INF
var follow_mps: float = 0.0

var _timer_s: float = 0.0
var _quiet_s: float = 0.0
# The route the current phase flies, a hurry home, and the craft's own clock (it steps its block).
var _route: BotRoute = null
var _hurry: bool = false
var _clock_s: float = 0.0
# After letting go of a pod in a fight: the way back to it, and where along its trip the pod lay.
var _return_route: BotRoute = null
var _return_s: float = -1.0
# The block's drops when this craft took hold (a later one is a new fight).
var _held_drops: int = 0
# Time left standing still with the jaws opening after letting go.
var _release_s: float = 0.0
# At its hold: how long it has steadied itself there to take hold.
var _steady_s: float = 0.0
# Time since its lane rule let it set off home.
var _home_quiet_s: float = 0.0
# How much of its last move was toward its nose: 1 nose first, -1 tail first.
var _along: float = 1.0
# Having let go, it backed off to its stage and waits there.
var _parked: bool = false


func setup(p_out: BotRoute, p_back: BotRoute, p_up: Vector3, p_stagger_s: float) -> void:
	out_route = p_out
	back_route = p_back
	up = p_up
	stagger_s = p_stagger_s
	_route = out_route
	_enter_hidden()
	times_hidden = 0
	_pose()


## Makes the craft crew `k` of the block `p_pod`, out `p_stagger_s` after the quiet; it must be hidden. Null takes it off any block.
func carry(p_pod: FerryPod, k: int, p_stagger_s: float = 0.0) -> void:
	pod = p_pod
	crew_index = k
	stagger_s = p_stagger_s
	up = Vector3.UP
	idle = pod == null
	hold_home = false
	hold_launch = false
	stage_s = -1.0
	waited = false
	waits_at_wall = false
	_return_route = null
	_return_s = -1.0
	if pod != null:
		out_route = pod.trip.out_routes[k]
		_route = out_route
		if pod.state == FerryPod.State.DROPPED:  # sent for a block another pod let go for good
			_return_route = BotRoute.from_points(pod.trip.escape_points(k, pod.s)).reversed()
			_return_s = pod.s
	_enter_hidden()
	_timer_s = HIDDEN_S
	if out_route != null:
		_pose()


## Whether it is on its way home, or about to be (let go, its lane rule not holding it): the job's lane rules read it.
func homing() -> bool:
	if phase == Phase.FLEE:
		return true
	return phase == Phase.BACK and not _parked and (s > 0.0 or _hurry or not hold_home)


## Whether it waits at its stage (`stage_s`): stopped there on its way out, or backed off to it having let go.
func at_stage() -> bool:
	if phase == Phase.BACK:
		return _parked
	return phase == Phase.OUT and stage_s >= 0.0 and _route == out_route and absf(s - stage_s) <= FerryPod.EPS_M


## Whether it hurries home from a block it let go in a fight.
func let_go() -> bool:
	return phase == Phase.BACK and _hurry and pod != null


## The job was aborted and its block needs it no more: on its way out it turns for home, at its hold it takes its place in the file
## home with those that already hold on, hidden it stays in.
func abandon() -> void:
	if phase == Phase.WAIT and _route == out_route:
		_route = out_route.reversed()
		s = out_route.length_m - s
		phase = Phase.BACK
		speed_mps = 0.0
		_release_s = 0.0
		return
	match phase:
		Phase.OUT, Phase.WAIT:
			phase = Phase.FLEE
			_return_route = null
		Phase.HIDDEN:
			carry(null, 0)


## The same block planned again: the craft keeps its phase and its place along the route out.
func retarget(p_pod: FerryPod) -> void:
	pod = p_pod
	out_route = pod.trip.out_routes[crew_index]
	if phase == Phase.OUT or phase == Phase.WAIT or phase == Phase.HIDDEN:
		_route = out_route
		s = minf(s, out_route.length_m)
	_pose()


## The route it flies now (null before its first trip).
func route() -> BotRoute:
	return _route


func nose_speed_mps() -> float:
	return speed_mps * _along


func is_visible() -> bool:
	if phase == Phase.CARRY:
		return position.z - HIDE_PAST_WALL_M < pod.trip.wall_z
	return phase != Phase.HIDDEN


func phase_name() -> String:
	return String(Phase.keys()[phase]).to_lower()


func step(delta: float, alarm: bool) -> void:
	if idle:
		return
	alarmed = alarm
	if pod != null:
		_clock_s += delta
		pod.advance_to(_clock_s, alarm)
		_step_carrying(delta, alarm)
		_pose()
		_move_arms(delta)
		return
	match phase:
		Phase.HIDDEN:
			_timer_s += delta
			_quiet_s = 0.0 if alarm else _quiet_s + delta
			var asked: bool = waits_at_wall
			waits_at_wall = _timer_s >= HIDDEN_S and _quiet_s >= stagger_s and not alarm
			if waits_at_wall and asked and not wall_hold:
				waits_at_wall = false
				phase = Phase.OUT
				_route = out_route
				s = 0.0
				speed_mps = MIN_SPEED_MPS
		Phase.OUT:
			if alarm:
				phase = Phase.FLEE
			else:
				_advance(out_route, delta, CRUISE_MPS, 0.0, 1.0, door_stop_s)
				if s >= out_route.length_m:
					phase = Phase.WAIT
					_timer_s = 0.0
					speed_mps = 0.0
		Phase.WAIT:
			_timer_s += delta
			if alarm or _timer_s >= WAIT_AT_PODS_S:
				phase = Phase.BACK
				_route = back_route
				s = 0.0
				speed_mps = MIN_SPEED_MPS
		Phase.BACK:
			_advance(back_route, delta, HURRY_MPS if alarm else CRUISE_MPS, ENTER_MPS, 1.0, door_stop_s)
			if s >= back_route.length_m:
				trips += 1
				_enter_hidden()
		Phase.FLEE:
			_advance(out_route, delta, HURRY_MPS, ENTER_MPS, -1.0, door_stop_s)
			if s <= 0.0:
				_enter_hidden()
	_pose()
	_move_arms(delta)


## Whether a fight holds its block's work up: fighting near, fleeing, hurrying home after letting go, or on its way back to a
## block it let go.
func held_up() -> bool:
	return not idle and (alarmed or phase == Phase.FLEE or _hurry or _return_route != null)


## Where on its out route the craft is, 0 to 1 (for the stagger and the console).
func progress() -> float:
	var route: BotRoute = _route if _route != null else out_route
	return s / route.length_m if route != null and route.valid() else 0.0


# One tick of a crew pod (after its block has stepped).
func _step_carrying(delta: float, alarm: bool) -> void:
	var k: int = crew_index
	match phase:
		Phase.HIDDEN:
			_timer_s += delta
			_quiet_s = 0.0 if alarm else _quiet_s + delta
			var held_in: bool = hold_launch and not (pod.loading and pod.s >= pod.trip.carry.length_m - FerryPod.EPS_M)
			if held_in:
				_quiet_s = 0.0
			var go: bool = _timer_s >= HIDDEN_S and _quiet_s >= stagger_s and not alarm and not held_in
			var asked: bool = waits_at_wall
			waits_at_wall = false
			if not go or pod.done() or pod.returning:
				return
			if pod.loading and pod.s >= pod.trip.carry.length_m - FerryPod.EPS_M and pod.needs(k):
				_hold()  # it takes the pod behind the wall
			elif pod.needs(k) or (not pod.loading and pod.trip.grab_s[k] > pod.s):
				if wall_hold or not asked:
					waits_at_wall = true
					return
				_route = _way_out()
				phase = Phase.OUT
				s = 0.0
				speed_mps = MIN_SPEED_MPS
		Phase.OUT:
			if alarm or pod.done():
				phase = Phase.FLEE
			else:
				var stop: float = stage_s if stage_s >= 0.0 and _route == out_route and s <= stage_s + FerryPod.EPS_M else -1.0
				if door_stop_s >= 0.0:
					stop = door_stop_s if stop < 0.0 else minf(stop, door_stop_s)
				_advance(_route, delta, CRUISE_MPS, 0.0, 1.0, stop)
				if s >= _route.length_m:
					phase = Phase.WAIT
					speed_mps = 0.0
					_steady_s = 0.0
		Phase.WAIT:
			if alarm or pod.done():
				phase = Phase.FLEE
				s = _route.length_m
			elif pod.needs(k) and pod.state != FerryPod.State.MOVING and (pod.at_grab(k) or _route == _return_route):
				_steady_s += delta
				s = _route.length_m - CargoCrewHand.RETRY_BACK_M * sin(PI * clampf(2.0 * _retry() - 1.0, 0.0, 1.0))
				if _steady_s > pod.hand.steady_s(k, pod.starts) + (CargoCrewHand.RETRY_S if pod.hand.tries_again(k, pod.starts) else 0.0):
					_hold()
		Phase.CARRY:
			if pod.state == FerryPod.State.DROPPED and pod.drops > _held_drops:
				_let_go_in_a_fight()
			elif pod.done() and pod.in_bay():
				pod.holding[k] = 0
				trips += 1
				_enter_hidden()
			elif not pod.needs(k) and pod.state != FerryPod.State.MOVING:
				pod.holding[k] = 0
				_route = pod.trip.out_routes[k].reversed()
				phase = Phase.BACK
				s = 0.0
				speed_mps = 0.0
				_hurry = false
				_release_s = RELEASE_S + pod.hand.linger_s(k)
		Phase.BACK:
			if _release_s > 0.0 and not alarm:
				_release_s -= delta
				return
			_release_s = 0.0
			# Out of the way of a block in its own block's way, at its stage on the way it came.
			var stage: float = _route.length_m - stage_s if stage_s >= 0.0 and not _hurry and not alarm else -1.0
			if stage > 0.0 and s < stage + FerryPod.EPS_M:
				if s >= stage - FerryPod.EPS_M:
					_parked = true
					speed_mps = 0.0
					return
				_advance(_route, delta, CRUISE_MPS, 0.0, 1.0, stage)
				return
			if (s <= 0.0 or _parked) and not alarm and not _hurry:
				_home_quiet_s = 0.0 if hold_home else _home_quiet_s + delta
				if hold_home or _home_quiet_s < home_stagger_s:
					return
			_parked = false
			_advance(_route, delta, HURRY_MPS if alarm or _hurry else CRUISE_MPS, ENTER_MPS, 1.0, door_stop_s)
			if s >= _route.length_m:
				trips += 1 if not _hurry else 0
				_enter_hidden()
		Phase.FLEE:
			_advance(_route, delta, HURRY_MPS, ENTER_MPS, -1.0, door_stop_s)
			if s <= 0.0:
				_enter_hidden()


# The way it flies out next: to the block where its pods let it go, or to its hold on the hull.
func _way_out() -> BotRoute:
	return _return_route if _return_route != null and absf(_return_s - pod.s) <= FerryPod.EPS_M else out_route


# How far through a missed grip and its second try it is, 0 to 1 (0 when it needs none).
func _retry() -> float:
	if phase != Phase.WAIT or pod == null or not pod.hand.tries_again(crew_index, pod.starts):
		return 0.0
	return clampf((_steady_s - pod.hand.steady_s(crew_index, pod.starts)) / CargoCrewHand.RETRY_S, 0.0, 1.0)


func _hold() -> void:
	if phase == Phase.HIDDEN:
		extend = 1.0  # loading: it takes the block behind the wall, already gripping
		jaw_open = 0.0
	pod.holding[crew_index] = 1
	_held_drops = pod.drops
	phase = Phase.CARRY
	speed_mps = 0.0
	_return_route = null
	_return_s = -1.0


# Lets go of the pod where it is and hurries home; the way back to it is kept for after the quiet.
func _let_go_in_a_fight() -> void:
	pod.holding[crew_index] = 0
	drops += 1
	var points: PackedVector3Array = pod.trip.escape_points(crew_index, pod.s)
	points[0] += pod.sway()
	var home: BotRoute = BotRoute.from_points(points)
	_return_route = home.reversed()
	_return_s = pod.s
	_route = home
	phase = Phase.BACK
	_hurry = true
	s = 0.0
	speed_mps = MIN_SPEED_MPS


# Moves along the route `way` (+1 or -1) at about `target` m/s, slowing so it arrives at `end_mps` where the route ends (or
# stops at `stop`, metres along it, when given: ahead of it the way it goes).
func _advance(route: BotRoute, delta: float, target: float, end_mps: float, way: float, stop: float = -1.0) -> void:
	var stops: bool = stop >= 0.0 and (stop >= s - FerryPod.EPS_M if way > 0.0 else stop <= s + FerryPod.EPS_M)
	var end: float = (stop if stops else route.length_m) if way > 0.0 else (stop if stops else 0.0)
	var remaining: float = maxf(end - s, 0.0) if way > 0.0 else maxf(s - end, 0.0)
	var arrive_mps: float = 0.0 if stops else end_mps
	var limit: float = sqrt(maxf(arrive_mps * arrive_mps + 2.0 * ACCEL_MPS2 * remaining, 0.0))
	var closing: float = follow_m + follow_mps * delta
	if closing <= 0.0:
		speed_mps = 0.0
		return
	if not is_inf(closing):
		limit = minf(limit, sqrt(follow_mps * follow_mps + 2.0 * ACCEL_MPS2 * maxf(follow_m, 0.0)))
	speed_mps = maxf(MIN_SPEED_MPS, move_toward(speed_mps, minf(target, limit), ACCEL_MPS2 * delta))
	var moved: float = minf(minf(speed_mps * delta, closing), remaining)
	s += moved * way
	if remaining - moved <= 0.0:
		s = end
		if (way > 0.0 and end < route.length_m) or (way < 0.0 and end > 0.0):
			speed_mps = 0.0


func _enter_hidden() -> void:
	phase = Phase.HIDDEN
	_parked = false
	waited = false
	_release_s = 0.0
	_home_quiet_s = 0.0
	extend = 0.0
	jaw_open = 1.0
	_timer_s = 0.0
	_quiet_s = 0.0
	speed_mps = 0.0
	s = 0.0
	_hurry = false
	times_hidden += 1


func _pose() -> void:
	var was: Vector3 = position
	match phase:
		Phase.HIDDEN:
			var way: BotRoute = _way_out()
			position = way.point_at(0.0)
			heading = way.direction_at(0.0)
		Phase.OUT, Phase.WAIT:
			position = _route.point_at(s)
			heading = _route.direction_at(s)
		Phase.BACK:
			position = _route.point_at(s)
			# Backing off the block it held, nose still toward it, then turning for home.
			heading = -_route.direction_at(s) if pod != null and not _hurry and s < CargoFerryPlan.APPROACH_IN_M else _route.direction_at(s)
		Phase.FLEE:
			position = _route.point_at(s)
			heading = -_route.direction_at(s)
		Phase.CARRY:
			position = pod.trip.bot_position(crew_index, pod.s) + pod.sway()
			heading = pod.trip.bot_heading(crew_index)
			up = pod.trip.bot_up(pod.s)
			speed_mps = pod.speed_mps
	if not position.is_equal_approx(was):
		_along = (position - was).normalized().dot(heading)
	if phase != Phase.CARRY:
		up = Vector3.UP


# The arms follow the phase: out and open near the end of the way out and at the hold, shut while holding, opened then folded
# after letting go, stowed otherwise.
func _move_arms(delta: float) -> void:
	var reach: float = 0.0
	var open: float = 1.0
	var rate: float = 1.0
	match phase:
		Phase.OUT:
			reach = 1.0 if _route != null and _route.length_m - s <= REACH_FROM_M else 0.0
		Phase.WAIT:
			reach = 1.0
			open = 0.25 if _retry() > 0.0 and _retry() < 0.4 else 1.0  # its jaws miss, and open again
		Phase.CARRY:
			reach = 1.0
			open = 0.0
		Phase.BACK:
			reach = 1.0 if _release_s > 0.0 else 0.0
			rate = HURRY_RATE if _hurry else 1.0
		Phase.FLEE:
			rate = HURRY_RATE
	jaw_open = move_toward(jaw_open, open, JAW_RATE * rate * delta)
	# The arms fold only once the jaws are open.
	if reach < extend and jaw_open < 1.0 - 1e-6:
		return
	extend = move_toward(extend, reach, EXTEND_RATE * rate * delta)
