class_name GateJump
extends RefCounted
## The player's jump through a gate (M6-T14, the maintainer's "The player's jump"), as a state machine. Pure: the host feeds it
## each tick's facts (where the ship is in the gate's frame, whether it is alive, whether the gate saw it go through or placed
## it back) and carries out the events it returns; the screen's flash and fade are functions of its state and clock.
##
## The flow: `LINE_UP` (controls locked, the autopilot flies to the departure point), `RUN_IN` (it accelerates along the gate's
## axis, the orange vortex opens, the cinematic follows it in and down the funnel as it shrinks, M6-T22), `FLASH` (through the
## black ring, swallowed within about a second of the mouth: the ring's white flash, then a hard cut, M8-T29), `AWAY` (a moment
## of black; hyperspace goes here),
## `HOLD` (M8-T17: only while following wingmen are still on their way in: the vortex is held open for them, the camera outside on
## the gate, no black; then the black as usual), `ARRIVING` (the arrival side opens on the gate's pylon glow; the gate brings the ship out of its ring, bursting out within about
## a second), `CLEARING` (the ship flies on clear of the mouth), then `IDLE` with the controls
## back. Losing the ship, or a stage that takes too long, ends it early (`ended_why`). The screen shows no flash of its own: the
## flash is the ring's, in the world.

enum State { IDLE, LINE_UP, RUN_IN, FLASH, AWAY, ARRIVING, CLEARING, HOLD }
const STATE_NAMES: Array[String] = ["idle", "line_up", "run_in", "flash", "away", "arriving", "clearing", "hold"]

## Events for the host, at most a few per tick, in order.
const EV_START: StringName = &"start"  # lock the controls, assist on
const EV_RUN_IN: StringName = &"run_in"  # tell the gate a departure is coming; its shots wait for the final run (Q135)
const EV_THROUGH: StringName = &"through"  # hide the ship, close the departure
const EV_HOLD: StringName = &"hold"  # the vortex waits for following wingmen: the camera goes outside on the gate
const EV_HOLD_END: StringName = &"hold_end"  # the last is through (or the hold was called off): on to the black
const EV_ASK_ARRIVAL: StringName = &"ask_arrival"  # ask the gate for an arrival that places the ship
const EV_ARRIVED: StringName = &"arrived"  # the ship is back in sight: the arrival shot follows it out
const EV_DONE: StringName = &"done"  # controls back, shot stopped
const EV_ABORT: StringName = &"abort"  # the same, early (`ended_why` says why)

## Within this of the departure point the line-up is done and the run-in starts.
const LINE_UP_DONE_M: float = 200.0
## The run-in starts only once the ship is no longer flying away from the gate faster than this: one that has just come out of
## the gate crosses the departure point outbound, and must turn round first (M7-T28).
const LINE_UP_RECEDE_MAX_MPS: float = 10.0
## The run-in starts only at a speed it can carry down to its own through the mouth (M8-T18): a faster ship passes the point,
## turns and comes back as one that overshot.
const RUN_IN_ENTRY_MAX_MPS: float = 300.0
## From 10 km the line-up takes well under a minute from rest; past this something is in the way. A jump asked at speed gets
## more (`line_up_timeout_for`): it may first overshoot and come back.
const LINE_UP_TIMEOUT_S: float = 120.0
## Extra line-up time per m/s of the ship's speed at the request, at its braking: stop, come back, slow again.
const LINE_UP_PER_SPEED: float = 4.0
## The run-in is 1 440 m to the mouth and 1 200 m on down the funnel; at the slowest it waits for the vortex and then flies it in
## about 20 s.
const RUN_IN_TIMEOUT_S: float = 45.0
## The jump's beats, from `data/jump/player_jump.json` (maintainer, 2026-11-19): the ring's flash shows this long, then a hard cut
## to black for `AWAY_S` (no fades; hyperspace goes there), then the arrival side opens on the pylons' glow.
const TIMING_PATH: String = "res://data/jump/player_jump.json"
static var RING_HOLD_S: float = _timing("ring_flash_s", 0.3)
static var AWAY_S: float = _timing("black_s", 0.75)
## No fades: the cuts are hard.
const FADE_OUT_S: float = 0.0
const FADE_IN_S: float = 0.0
## The ship goes from the mouth's plane to the ring in this long, and comes back out of the ring to the mouth in this long.
static var SWALLOW_S: float = _timing("swallow_s", 1.2)
static var BURST_OUT_S: float = _timing("burst_out_s", 1.0)
## Coming back out the main engines glow at least this much (0..1), so the ship reads against the vortex.
static var ENGINE_GLOW_FLOOR: float = _timing("engine_glow_floor", 0.35)
## Following wingmen count when their run to the mouth ends within this of the player's; the hold never runs
## longer than `HOLD_MAX_S`.
static var FOLLOW_WINDOW_S: float = _timing("follow_window_s", 20.0)
static var HOLD_MAX_S: float = _timing("follow_hold_max_s", 20.0)
## They cross the mouth this long after the player, the next ones this far apart.
static var FOLLOW_TRAIL_S: float = _timing("follow_trail_s", 3.0)
static var FOLLOW_SPACING_S: float = _timing("follow_spacing_s", 1.5)

## The vortex takes 3.5 s to open; past this the arrival is stuck.
const ARRIVING_TIMEOUT_S: float = 20.0
## Out of the arrival: clear once this far in front of the mouth, or this long after leaving it (M6-T22: the ship first flies out
## of the funnel from its ring, about 6 s at a gate).
const CLEAR_M: float = 500.0
const CLEAR_S: float = 3.0
## Coming out of the funnel takes no longer than this; past it the controls come back wherever the ship is.
const CLEARING_TIMEOUT_S: float = 30.0

var state: State = State.IDLE
## Seconds in the current state.
var state_s: float = 0.0
## Why the last jump ended early ("" when it finished or none ran).
var ended_why: String = ""
## Jumps finished and ended early (console, tests).
var completed: int = 0
var aborted: int = 0
## The flash's peak and the black, 0..1, for this tick (`screen`).
var flash_level: float = 0.0
var black_level: float = 0.0

## Gate-local z of the mouth (CLEARING measures from it).
var arrival_z: float = 0.0
## This jump's line-up limit, s (`start`), and its run-in's.
var line_up_timeout_s: float = LINE_UP_TIMEOUT_S
var run_in_timeout_s: float = RUN_IN_TIMEOUT_S
## Clear of the arrival this far in front of the mouth, or this long after leaving it: set for the ship's size (`set_hull`).
var clear_m: float = CLEAR_M
var clear_s: float = CLEAR_S
## Set by the host before each step: following wingmen are still on their way through (the `HOLD` waits while it is true).
var hold_wanted: bool = false
## A capital's jump (`set_hull`) runs in once the host says it has settled on the axis, set before each step, and ends if the
## host says it went past the plane with no vortex to take it: it cannot stop short of one that is not open.
var for_hull: bool = false
## Set by the host before each step: the gate has not cleared the ship yet. It waits its turn, however long, and lines up after.
var waiting: bool = false
var hull_settled: bool = false
var went_past: bool = false

var _out_s: float = 0.0  # seconds since the ship left the mouth, while clearing


func state_name() -> String:
	return STATE_NAMES[state]


func is_active() -> bool:
	return state != State.IDLE


## The line-up's limit for a ship asking at `speed_mps` that brakes at `decel_mps2`.
static func line_up_timeout_for(speed_mps: float, decel_mps2: float) -> float:
	return LINE_UP_TIMEOUT_S + LINE_UP_PER_SPEED * absf(speed_mps) / maxf(decel_mps2, 0.1)


## Fits the jump to a hull that reaches `half_length_m` past a fighter's each way and takes `turn_s` more than one to come about:
## its stern must be as far out as a fighter is before control returns, and it lines up and runs in more slowly. 0, 0: a fighter.
func set_hull(half_length_m: float, turn_s: float) -> void:
	for_hull = half_length_m > 0.0
	hull_settled = false
	went_past = false
	clear_m = CLEAR_M + maxf(half_length_m, 0.0)
	clear_s = CLEAR_S * clear_m / CLEAR_M
	run_in_timeout_s = RUN_IN_TIMEOUT_S + maxf(turn_s, 0.0)


## Starts a jump, its line-up given `p_line_up_timeout_s`. Nothing when one is under way.
func start(p_line_up_timeout_s: float = LINE_UP_TIMEOUT_S) -> PackedStringArray:
	var out := PackedStringArray()
	if state != State.IDLE:
		return out
	ended_why = ""
	line_up_timeout_s = maxf(p_line_up_timeout_s, LINE_UP_TIMEOUT_S)
	_enter(State.LINE_UP)
	out.append(EV_START)
	return out


## One tick: `dt` seconds, the ship's gate-local position `local`, its departure point `departure` (gate-local), whether it is
## `alive`, and the gate's two reports this tick: `went_through` (the departure handed it back) and `placed` (the arrival put
## it back), and `closing_mps`, its speed toward the gate along the departure axis (negative flying away). Returns the events to
## carry out.
func step(dt: float, local: Vector3, departure: Vector3, alive: bool, went_through: bool, placed: bool,
		closing_mps: float) -> PackedStringArray:
	var out := PackedStringArray()
	if state == State.IDLE:
		return out
	state_s += dt
	if not alive:
		return _abort("the ship was lost")
	match state:
		State.LINE_UP:
			if went_through:
				return _abort("went through before lining up")
			if waiting:
				state_s = 0.0
				return out
			if hull_settled if for_hull else _at_departure(local, departure, closing_mps):
				_enter(State.RUN_IN)
				out.append(EV_RUN_IN)
			elif state_s > line_up_timeout_s:
				return _abort("could not line up in %.0f s" % line_up_timeout_s)
		State.RUN_IN:
			if went_through and hold_wanted:
				# Wingmen follow: the cut goes outside on the gate at the ring flash's peak, never holding on the white.
				_enter(State.HOLD)
				out.append(EV_THROUGH)
				out.append(EV_HOLD)
			elif went_through:
				_enter(State.FLASH)
				out.append(EV_THROUGH)
			elif for_hull and went_past:
				return _abort("passed the gate before its vortex opened")
			elif state_s > run_in_timeout_s:
				return _abort("did not reach the vortex in %.0f s" % run_in_timeout_s)
		State.FLASH:
			if state_s >= RING_HOLD_S + FADE_OUT_S:
				_enter(State.AWAY)
		State.HOLD:
			if not hold_wanted or state_s >= HOLD_MAX_S:
				_enter(State.AWAY)
				out.append(EV_HOLD_END)
		State.AWAY:
			if state_s >= AWAY_S:
				_enter(State.ARRIVING)
				out.append(EV_ASK_ARRIVAL)
		State.ARRIVING:
			if placed:
				_enter(State.CLEARING)
				out.append(EV_ARRIVED)
			elif state_s > ARRIVING_TIMEOUT_S:
				return _abort("the arrival did not open in %.0f s" % ARRIVING_TIMEOUT_S)
		State.CLEARING:
			_out_s = _out_s + dt if local.z < arrival_z else 0.0
			if local.z <= arrival_z - clear_m or _out_s >= clear_s or state_s >= CLEARING_TIMEOUT_S:
				_enter(State.IDLE)
				completed += 1
				out.append(EV_DONE)
	_update_screen()
	return out


static func _at_departure(local: Vector3, departure: Vector3, closing_mps: float) -> bool:
	return local.distance_to(departure) <= LINE_UP_DONE_M and closing_mps >= -LINE_UP_RECEDE_MAX_MPS \
			and closing_mps <= RUN_IN_ENTRY_MAX_MPS


## From the ship coming out of the arrival's ring until control returns, s: the burst to the mouth, then on to `p_clear_m` in
## front of it at `speed_mps`, or `p_clear_s`, whichever is first.
static func way_out_s(speed_mps: float, p_clear_m: float = CLEAR_M, p_clear_s: float = CLEAR_S) -> float:
	return BURST_OUT_S + minf(p_clear_s, p_clear_m / maxf(speed_mps, 1.0))


## Ends a jump under way now (the console, a scene change). Returns the abort event, or nothing when none runs.
func cancel(why: String = "cancelled") -> PackedStringArray:
	if state == State.IDLE:
		return PackedStringArray()
	return _abort(why)


## The pilot's skip of the way in (Q136: A while the line-up or the run-in has no shot on screen): the ship is through at once, as
## if the ring had taken it, and the black and the arrival follow as after the ring. Nothing once it is through.
func skip_through() -> PackedStringArray:
	if state != State.LINE_UP and state != State.RUN_IN:
		return PackedStringArray()
	_enter(State.AWAY)
	return PackedStringArray([EV_THROUGH])


## The ship should be out of sight (between going through and coming back).
func ship_hidden() -> bool:
	return state == State.FLASH or state == State.HOLD or state == State.AWAY or state == State.ARRIVING


## The autopilot flies the ship (line-up and run-in); otherwise it coasts.
func autopilot_on() -> bool:
	return state == State.LINE_UP or state == State.RUN_IN


## The flash and the black for a state and its clock, each 0..1. Static so the curve can be tested on its own.
static func screen_at(p_state: State, t: float) -> Vector2:
	match p_state:
		State.FLASH:
			if FADE_OUT_S <= 0.0:
				return Vector2(0.0, 0.0)  # the flash, then the hard cut to black is the next state's
			return Vector2(0.0, clampf((t - RING_HOLD_S) / FADE_OUT_S, 0.0, 1.0))
		State.AWAY:
			return Vector2(0.0, 1.0 if AWAY_S > 0.0 else 0.0)
		State.ARRIVING:
			return Vector2(0.0, 1.0 - clampf(t / FADE_IN_S, 0.0, 1.0) if FADE_IN_S > 0.0 else 0.0)
	return Vector2.ZERO


func _update_screen() -> void:
	var levels: Vector2 = screen_at(state, state_s)
	flash_level = levels.x
	black_level = levels.y


func _enter(p_state: State) -> void:
	state = p_state
	state_s = 0.0
	_out_s = 0.0
	_update_screen()


func _abort(why: String) -> PackedStringArray:
	ended_why = why
	aborted += 1
	_enter(State.IDLE)
	return PackedStringArray([EV_ABORT])


static func _timing(key: String, fallback: float) -> float:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TIMING_PATH))
	var value: Variant = (parsed as Dictionary).get(key) if parsed is Dictionary else null
	return float(value) if (value is float or value is int) and float(value) >= 0.0 else fallback
