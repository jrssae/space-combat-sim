class_name FerryPod
extends RefCounted
## One freighter's cargo block (a pod or a tank) being carried by the station's cargo pods (M7-T30, M7-T34): where it is along its
## `CargoTrip`, and whether it waits for its pods, moves, lies where they let it go, or is done. Unloading carries it from the hull
## into the bay's back wall, loading the other way. It only moves while every pod it needs there holds it; its pods
## (`CargoPodMotion`) read it and step it. (The code's "bot k" is cargo pod k of its crew, as in T30.)
##
## Fighting near: away from the bay its pods let go and it waits where it is; nearer the bay they carry on inside (unloading) or
## back inside (loading), and the trip starts again after the quiet. A block being set on the hull (loading, on its last legs off
## it) is put on in a hurry rather than left floating beside its slot (M10-T101). Pure.
##
## **The convoy (M10-T101, Q131).** Several blocks move at once, so the job hands each one the room it has before it would close on
## the block ahead (`room_m`): it neither starts nor moves past it. **An abort** sends a block its pods hold back where it came
## from (`go_back`: into the bay, or onto its slot), carried by the pods holding it now.

enum State { WAITING, MOVING, DROPPED, DONE }

const CRUISE_MPS: float = 20.0
const HURRY_MPS: float = 30.0
const ACCEL_MPS2: float = 2.0
## The speed it slides into the wall at, and the least speed while moving, m/s.
const ENTER_MPS: float = 4.0
const MIN_SPEED_MPS: float = 0.5
## How long its bots hold it before it moves, and hold still before letting go, s.
const GRAB_S: float = 3.0
const EPS_M: float = 0.01

var trip: CargoTrip = null
var loading: bool = false
var state: State = State.WAITING
## Metres along the trip's path (0 on the hull), the speed along it and which way it goes now (+1 toward the bay).
var s: float = 0.0
var speed_mps: float = 0.0
var dir: float = 1.0
## Which of its bots hold it now (one flag a bot, the trip's order).
var holding := PackedByteArray()
## Whether the freighter is at its hold point: until then the pod waits (its bots may already be on their way).
var berthed: bool = true
## Times its bots let it go in a fight, and times it went back inside instead.
var drops: int = 0
var retreats: int = 0
## The furthest it has come along its work (least `s` loading, most unloading): ground it covers again is lost time.
var best_s: float = 0.0
## How far it may still go along its way before closing on the block ahead, m (the job's, every tick).
var room_m: float = INF
## In a formation: how far it may close on the block ahead of it that it follows, m (below 0 when it is already too near), and how
## fast that one draws away, m/s (the job's, every tick). It brakes with that block, so it needs no room to stop from its own speed.
var follow_m: float = INF
var follow_mps: float = 0.0
## The small differences in how its crew works, and in a formation how much faster than cruise it flies to keep its place (the
## job's, every tick).
var hand := CargoCrewHand.new()
var pace: float = 1.0
## Times it started moving.
var starts: int = 0
## Going back where it came from after an abort, and whether it has got there (`done` then means back, not delivered).
var returning: bool = false

var _clock_s: float = 0.0
var _pending_alarm: bool = false
var _held_s: float = 0.0
# Held and free to go, how long it has waited to; and how long it has moved since it last started off its slot.
var _ready_s: float = 0.0
var _free_s: float = INF
# Its box where it is now, kept until it moves: every block's rules read it many times a tick.
var _here: AABB = AABB()
var _here_s: float = -1.0


func _init(p_trip: CargoTrip, p_loading: bool) -> void:
	trip = p_trip
	loading = p_loading
	holding.resize(trip.bot_count())
	s = trip.carry.length_m if loading else 0.0
	best_s = s
	dir = -1.0 if loading else 1.0


## Carries on from `old` (the same pod, planned again from where the freighter stopped): its clock and who holds it.
func take_over(old: FerryPod) -> void:
	_clock_s = old._clock_s
	holding = old.holding.duplicate()
	hand = old.hand
	best_s = s


func pose() -> Transform3D:
	return trip.pose_at(s).translated(sway())


## How far off its trip's path its crew carries it now.
func sway() -> Vector3:
	return hand.sway(trip, s)


func done() -> bool:
	return state == State.DONE


## Whether it sits on the hull now (still, at the start of its way off it).
func on_hull() -> bool:
	return state != State.MOVING and s <= EPS_M


## Whether it is at the bay's end of its way (behind the back wall).
func in_bay() -> bool:
	return s >= trip.carry.length_m - EPS_M


## Whether it sits on the freighter now: on its slot and still (not yet lifted, set on, or put back there).
func aboard() -> bool:
	return s <= EPS_M and state != State.MOVING


## Whether its pods have it, or it has left where it started.
func started() -> bool:
	return holding.has(1) or moved()


## Its box's extent along the bay's line now (station z): the face toward the bay, the face away from it, and its centre.
func front_z() -> float:
	return _box_now().end.z


func rear_z() -> float:
	return _box_now().position.z


func centre_z() -> float:
	return _box_now().get_center().z


## How far it may go along its way, the way it goes now, before its face passes `limit_z` (toward the bay its front may not pass
## it, toward the hull its back may not go below it): the job keeps blocks in single file with this (`room_m`).
func room_to(limit_z: float) -> float:
	if is_inf(limit_z):
		return INF
	var toward_bay: bool = dir > 0.0
	if not _short_of(s, limit_z, toward_bay):
		return 0.0
	var end: float = trip.carry.length_m if toward_bay else 0.0
	if _short_of(end, limit_z, toward_bay):
		return INF
	# Its faces move one way along its whole path, so the last place short of the limit is found by halving.
	var near: float = s
	var far: float = end
	for i: int in 24:
		var mid: float = (near + far) * 0.5
		if _short_of(mid, limit_z, toward_bay):
			near = mid
		else:
			far = mid
	return absf(near - s)


## The same for a block it follows: below 0 by how far its face is past `limit_z` already.
func follow_to(limit_z: float) -> float:
	var past: float = front_z() - limit_z if dir > 0.0 else limit_z - rear_z()
	return -past if past > 0.0 else room_to(limit_z)


## How fast it moves along the bay's line now, the way it goes, m/s (none while it lifts off the hull or is set on).
func line_mps() -> float:
	return speed_mps * absf(trip.carry.direction_at(s).z) if state == State.MOVING else 0.0


func _short_of(at: float, limit_z: float, toward_bay: bool) -> bool:
	var box: AABB = _box(at)
	return box.end.z <= limit_z if toward_bay else box.position.z >= limit_z


func _box_now() -> AABB:
	if _here_s != s:
		_here = _box(s)
		_here_s = s
	return _here


func _box(at: float) -> AABB:
	return trip.pose_at(at) * AABB(-trip.size * 0.5, trip.size)


## Whether it was carried all the way (into the bay unloading, onto the hull loading), not sent back.
func delivered() -> bool:
	return done() and not returning


## Whether it has left where it started: the pods have carried it (an abort sends such a block back).
func moved() -> bool:
	return state == State.MOVING or absf(s - (trip.carry.length_m if loading else 0.0)) > EPS_M


## After an abort: back where it came from, by the pods holding it now (true), or nobody holds it (false: it is put back at once).
func go_back() -> bool:
	if done() or not holding.has(1):
		return false
	returning = true
	dir = 1.0 if loading else -1.0
	if state == State.DROPPED:
		state = State.WAITING
	return true


## Puts it back where it came from at once (an abort with nobody holding it, or the freighter gone from under it).
func put_back() -> void:
	returning = true
	s = trip.carry.length_m if loading else 0.0
	speed_mps = 0.0
	state = State.DONE
	holding.fill(0)


## Whether a fight has set it back (let go, or going over ground it had already covered): the work's clock waits meanwhile.
func held_up() -> bool:
	if state == State.DROPPED:
		return true
	return s > best_s + EPS_M if loading else s < best_s - EPS_M


## On its last legs onto the hull (lowered onto its slot): a fight no longer stops it there.
func setting_on() -> bool:
	return dir < 0.0 and s <= trip.unberth_s + EPS_M


## Whether bot `k` is needed to hold the pod for its next move from here.
func needs(k: int) -> bool:
	if state == State.DONE:
		return false
	if returning:
		# Those holding it take it back (letting go at their grab point on the way to the hull); no other comes.
		return holding[k] != 0 and (dir > 0.0 or s > trip.grab_s[k] + EPS_M)
	var from: float = trip.grab_s[k]
	return s > from + EPS_M if dir < 0.0 else s >= from - EPS_M


## Whether the pod sits where bot `k` takes hold or lets go (its grab point), still.
func at_grab(k: int) -> bool:
	return state != State.MOVING and absf(s - trip.grab_s[k]) <= EPS_M


## Whether it is inside the bay's back wall (not drawn): its face toward the freighter is past the wall.
func inside_wall() -> bool:
	return centre_z() - trip.size.z * 0.5 > trip.wall_z


## Called by each of its bots every tick with that bot's own clock: the first one this tick moves the pod.
func advance_to(clock_s: float, alarm: bool) -> void:
	if clock_s <= _clock_s:
		_pending_alarm = _pending_alarm or alarm
		return
	var dt: float = clock_s - _clock_s
	_clock_s = clock_s
	var any_alarm: bool = alarm or _pending_alarm
	_pending_alarm = false
	_step(dt, any_alarm)


func _step(dt: float, alarm: bool) -> void:
	match state:
		State.WAITING, State.DROPPED:
			# Held still away from the bay when fighting starts: its bots let go there too.
			if alarm and state == State.WAITING and s <= trip.commit_s and holding.has(1) and not setting_on() and not returning:
				state = State.DROPPED
				drops += 1
			if (not alarm or returning or (setting_on() and state == State.WAITING)) and berthed and gripped():
				_held_s = minf(_held_s + dt, GRAB_S)
				if _held_s < GRAB_S or room_m <= EPS_M or follow_m <= EPS_M:
					return
				_ready_s += dt
				if _ready_s > hand.start_s(starts, s <= EPS_M or setting_on()):
					state = State.MOVING
					_free_s = 0.0 if s <= EPS_M else INF
					starts += 1
					_held_s = 0.0
					_ready_s = 0.0
					speed_mps = MIN_SPEED_MPS
			else:
				_held_s = 0.0
				_ready_s = 0.0
		State.MOVING:
			if alarm and dir * (-1.0 if loading else 1.0) > 0.0 and not setting_on() and not returning:
				if s <= trip.commit_s:
					state = State.DROPPED
					speed_mps = 0.0
					drops += 1
					return
				if loading:
					dir = 1.0  # back inside the wall
					retreats += 1
			_move(dt, alarm)


## Its bots hold it and have for as long as they do before it moves.
func held_fast() -> bool:
	return gripped() and _held_s >= GRAB_S


## Whether it goes on now or any moment: under way, or in every grip it needs.
func held_or_moving() -> bool:
	return state == State.MOVING or (not done() and gripped())


## Every bot needed for the next move holds it and no other does.
func gripped() -> bool:
	for k: int in holding.size():
		if (holding[k] != 0) != needs(k):
			return false
	return true


# Moves toward the next stop (a bot's grab point, the wall, the hull), slowing to arrive there.
func _move(dt: float, alarm: bool) -> void:
	var stop: float = _next_stop()
	var remaining: float = absf(stop - s)
	var end_mps: float = ENTER_MPS if stop >= trip.carry.length_m else 0.0
	var limit: float = sqrt(maxf(end_mps * end_mps + 2.0 * ACCEL_MPS2 * remaining, 0.0))
	var target: float = HURRY_MPS if alarm else CRUISE_MPS * pace
	_free_s += dt
	if _free_s < hand.hang_s():
		target = MIN_SPEED_MPS
	# The block ahead: slow so as to stop short of it, and wait while it is that near.
	var room: float = maxf(room_m, 0.0)
	if room < remaining:
		limit = minf(limit, sqrt(2.0 * ACCEL_MPS2 * room))
		if room <= EPS_M:
			speed_mps = 0.0
			return
	# The block it follows moves on meanwhile.
	var closing: float = follow_m + follow_mps * dt
	if closing <= EPS_M:
		speed_mps = 0.0
		return
	if not is_inf(closing):
		limit = minf(limit, sqrt(follow_mps * follow_mps + 2.0 * ACCEL_MPS2 * maxf(follow_m, 0.0)))
	speed_mps = maxf(MIN_SPEED_MPS, move_toward(speed_mps, minf(target, limit), ACCEL_MPS2 * dt))
	var moved: float = minf(minf(speed_mps * dt, closing), minf(remaining, room))
	s += moved * dir
	best_s = minf(best_s, s) if loading else maxf(best_s, s)
	# Within the stop's own band it has arrived (the next stop is looked for past half of it).
	if remaining - moved > EPS_M:
		if moved >= room - 1e-9 and room < remaining:
			speed_mps = 0.0  # up to the block ahead: it waits there
		return
	s = stop
	best_s = minf(best_s, s) if loading else maxf(best_s, s)
	speed_mps = 0.0
	if stop >= trip.carry.length_m and (not loading or returning):
		state = State.DONE
	elif stop <= 0.0 and (loading or returning):
		state = State.DONE
	elif stop >= trip.carry.length_m:
		dir = -1.0  # went back in: it waits for the quiet with its bots
		state = State.WAITING
	else:
		state = State.WAITING


# The next place it stops: a corner of its way off the hull, a bot's grab point, or the end.
func _next_stop() -> float:
	if dir > 0.0:
		var stop: float = trip.carry.length_m
		for corner: float in trip.stops:
			if corner > s + EPS_M * 0.5:
				stop = minf(stop, corner)
		if not loading and not returning:
			for k: int in holding.size():
				if holding[k] == 0 and trip.grab_s[k] > s + EPS_M * 0.5:
					stop = minf(stop, trip.grab_s[k])
		return stop
	var low: float = 0.0
	for corner: float in trip.stops:
		if corner < s - EPS_M * 0.5:
			low = maxf(low, corner)
	for k: int in holding.size():
		if holding[k] != 0 and trip.grab_s[k] > EPS_M and trip.grab_s[k] < s - EPS_M * 0.5:
			low = maxf(low, trip.grab_s[k])
	return low
