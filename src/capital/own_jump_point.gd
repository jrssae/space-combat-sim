class_name OwnJumpPoint
extends Node
## The jump point of the capital the player flies (Q207): opened where the hull opens its own ahead of the bow, on the ship's course (`OwnJumpCourse`),
## flown through by hand or by the autopilot, or closed again. `OwnShipOrders`' child, on any hull that can open a point.
##
## - **Called** (`open`): with fighters out, or allies that come along (`JumpCalls`), the ship calls its jump first and the point opens
##   once they are close (`OwnJumpCall`); `open` again opens it at once, `close` calls it off. With nobody to wait for it opens at once.
## - **Open**: it is the pilot's selected target at once (`OwnJumpMark`) and the autopilot flies in (`go`), the carrier's
##   fighters called up behind it (`CarrierLeave`). `abort` gives the ship back with the point still open and still a target, the
##   fighters formed up beside the ship. The point waits as long as the ship's drive holds it (`JumpRun.hold_most_s`) while the
##   ship stays in its hold range (`near_edge` warns); past the range it collapses.
## - **Through**: `go` flies the ship in (`GateHullRun`, its drive throwing it forward: `JumpRun`), or the pilot does. `CarrierLeave.TURN_S` before the bow's middle is at the
##   mouth nothing turns it back: only then are the fighters told to follow, so none flies into a point its ship never enters.
##   The point holds behind the ship as any ship's own does, and the screen waits outside for those on their way.
## - **Back**: for now it leads out where it led in, as a gate does: a moment of black, the drive charged on the way, then a point
##   at the same place, facing the other way, brings the ship and its fighters out. A mission may end on `went_through`.
## - **Closed** (`close`, or its time is up): the wings have their earlier orders back; the drive charges anew.

## What the pilot is told.
signal said(line: String)
## The ship is gone down its own point, and out again.
signal went_through(ship: CapitalShip)
signal came_back(ship: CapitalShip)

## From GOING on the ship is out of the pilot's hands.
enum Stage { SHUT, CALLED, OPEN, GOING, PASSING, HOLD, AWAY, ARRIVING }
const STAGE_NAMES: Array[String] = ["shut", "called", "open", "going", "passing", "hold", "away", "arriving"]
## The ship may drift this far at least before the point is out of its hold range, m.
const ROOM_M: float = 1000.0
## The warning comes with this share of that room left, or this long before the range is left at the ship's speed, s.
const WARN_SHARE: float = 0.4
const WARN_S: float = 10.0
## Heading for the mouth, the fighters close up astern this long before the ship is there, s.
const CLOSE_UP_S: float = 20.0
const CALL_EVERY_S: float = 0.5
## The autopilot gives up after a fighter's line-up and this many of the hull's turns end for end.
const TURNS_TO_LINE_UP: float = 8.0
## Past the plane this far, or this long after it should have crossed, it missed the mouth.
const MISSED_M: float = 300.0
const MISSED_S: float = 5.0
const HOLD_MOST_S: float = 30.0
const ARRIVING_MOST_S: float = 30.0
const POOL_SIZE: int = 2

var services: GameServices = null
var stage: Stage = Stage.SHUT
## Seconds in the stage.
var stage_s: float = 0.0
## The ship and its point now, null with none.
var ship: CapitalShip = null
var point: JumpVortex = null
var wing: OwnJumpWing = OwnJumpWing.new()
var call := OwnJumpCall.new()
## The point as the pilot's target, null once nothing turns the ship back.
var mark: NavPoint = null
## Points opened, jumps finished, and fighters that came along or stayed at the last one.
var opened: int = 0
var jumps: int = 0
var came_along: int = 0
var stayed: int = 0

var _pool: JumpPointPool = null
var _shots: OwnJumpShots = null
var _leave: CarrierLeave = null
var _call_s: float = 0.0
var _field_said: String = ""  # the last word on what keeps a called point shut
var _running: bool = false  # the autopilot is past its line-up
var _crosses_s: float = 0.0  # when the ship should cross the mouth, s into PASSING
var _assist_before: bool = true


func _ready() -> void:
	name = "OwnJumpPoint"
	_shots = OwnJumpShots.new(services)


func _physics_process(_delta: float) -> void:
	call.escort.step()
	# Built with the ship that can use it, before it is asked for.
	if _pool == null and services != null and services.effects != null and _flown() != null and _flown().can_open_jump_point():
		_pool = JumpPointPool.new()
		_pool.name = "OwnJumpPoints"
		_pool.world = services.world
		services.effects.add_child(_pool)
		_pool.prepare(POOL_SIZE)


func _process(_delta: float) -> void:
	_shots.update()


# --- what the menu, the HUD and the console read ---------------------------------------------------------------------


## How the jump point of the ship flown stands, {} for a hull that opens none: `open_s` (how long it still waits, -1 with none open),
## `called` (it waits to open), `going`, `crew` (fighters close enough, fighters out), `allies` (warships that come along), `docking`, `edge_m` (how far the ship may still drift) and `near_edge`,
## `hold_s` (how long its drive holds it), `drive_s` and `drive` (its charge: seconds of recharge it lacks, and share), `holding` (it drains, a point open), `recharge_s`.
func state() -> Dictionary:
	var own: CapitalShip = _flown()
	if own == null or not own.can_open_jump_point():
		return {}
	var now_s: float = SimClock.now()
	var out: Dictionary = {"open_s": -1.0, "called": stage == Stage.CALLED, "going": stage > Stage.OPEN, "crew": Vector2i.ZERO, "allies": call.allies(), "docking": false, "edge_m": INF,
			"near_edge": false, "hold_s": JumpRun.hold_most_s(own),
			"drive_s": own.jump_drive.left_s(now_s), "drive": own.jump_drive.level(now_s), "holding": own.jump_drive.is_holding(), "recharge_s": own.jump_drive.recharge_s}
	if stage == Stage.SHUT:
		return out
	out["open_s"] = open_left_s() if point != null else -1.0
	if _leave != null:
		out["crew"] = _leave.count()
		out["docking"] = _leave.stage == CarrierLeave.Stage.DOCKING
	if stage == Stage.OPEN:
		out["edge_m"] = _edge_m()
		out["near_edge"] = near_edge(_edge_m(), point.hold_range_m - JumpRun.mouth_m(ship), maxf(_velocity().dot(_local().normalized()), 0.0))
	return out


## How much longer the point waits for the ship, s.
func open_left_s() -> float:
	return clampf(JumpRun.left_s(point), 0.0, JumpRun.hold_most_s(ship)) if point != null else 0.0


## Whether a ship `edge_m` inside its hold range, `room_m` when the point opened, moving out at `mps`, is about to lose the point.
static func near_edge(edge_m: float, room_m: float, mps: float) -> bool:
	return edge_m <= WARN_SHARE * room_m or edge_m <= mps * WARN_S


## Whether the jump has the ship's controls.
func locks_controls() -> bool:
	return stage > Stage.OPEN


# --- the pilot's orders ------------------------------------------------------------------------------------------------

## Calls the jump and, with nobody to wait for or asked again, opens the point, selects it and starts the way in. "" or why not.
func open() -> String:
	var own: CapitalShip = _flown()
	if own == null or not own.can_open_jump_point():
		return "this ship opens none"
	if stage != Stage.SHUT and stage != Stage.CALLED:
		return "it is open"
	if not services.player_alive or services.controls_locked() or _pool == null:
		return "not now"
	var now_s: float = SimClock.now()
	if not own.jump_drive.is_ready(now_s):
		return "the drive needs %.0f s" % ceilf(own.jump_drive.left_s(now_s))
	if stage == Stage.SHUT:
		_field_said = JumpFields.refusal(own, OwnJumpCourse.mouth_of(own, services.world.rest_velocity()))
		if not _field_said.is_empty():
			return _field_said
		ship = own
		_call_crew()
		call.begin(ship, _leave, CapitalBrains.of(services.world))
		_enter(Stage.CALLED)
		if call.is_waiting():
			return ""
	_field_said = _open_now()
	return _field_said


# The point opens ahead of the bow, and the ship goes in with those that were called.
func _open_now() -> String:
	var why: String = OwnJumpCourse.make_ready(ship, services.world.rest_velocity())
	if not why.is_empty():
		return why  # called still: it opens as soon as there is room and the craft at its collars are clear
	point = _pool.open_with(OwnJumpCourse.mouth_of(ship, services.world.rest_velocity()), OwnJumpCourse.fit_of(ship), JumpVortex.Direction.DEPARTURE, JumpPointPool.BY_RULE, ship)
	if point == null:
		_end()
		return "not now"
	point.hold_by(ship, OwnJumpCourse.hold_range_m(ship.jump_hold_range_m(), ship.half_extents().z, JumpRun.mouth_m(ship)))
	opened += 1
	_running = false
	_call_s = 0.0
	_enter(Stage.OPEN)
	_watch()
	_call_crew()
	call.opened(point)
	mark = OwnJumpMark.put_on(point, go, func() -> bool: return stage == Stage.OPEN)
	OwnJumpMark.select(mark, services.ship)
	return go()


## Flies the ship in. "" or why not.
func go() -> String:
	if stage == Stage.CALLED:
		return _open_now()
	if stage != Stage.OPEN:
		return "it is under way" if stage > Stage.OPEN else "none is open"
	_take_controls()
	_running = false
	if _leave != null:
		_leave.go()
	_enter(Stage.GOING)
	return ""


## Closes it; the wings have their earlier orders back. "" or why not.
func close() -> String:
	if stage == Stage.CALLED:
		_end()
		return ""
	if stage != Stage.OPEN:
		return "it is under way" if stage > Stage.OPEN else "none is open"
	_shut()
	return ""


## Whether the pilot may still turn back from the autopilot's way in.
func abort_offered() -> bool:
	return stage == Stage.GOING


## Ends the way in: the point stays open, and the ship is the pilot's again.
func abort() -> String:
	if not abort_offered():
		return "no jump to abort, or the ship is at the mouth"
	_give_controls()
	CarrierJumps.attach(services.world).set_running(ship, false)
	if _leave != null:
		_leave.form_up()
	_enter(Stage.OPEN)
	said.emit("jump point: it stays open")
	return ""


func skip_offered() -> bool:
	return stage >= Stage.GOING and stage <= Stage.HOLD


## Over the rest of the way in, or of the wait for the fighters: through at once, with those that would have made it.
func skip() -> void:
	if not skip_offered():
		return
	if stage != Stage.HOLD:
		CarrierJumps.attach(services.world).cancel_departure(ship)
		VortexTransits.attach(services.world).cancel(ship)
		_through()
	_go_away(true)


## The pilot gave wing `index` (-1: all) an order while the point is open: it comes back to that one.
func wings_ordered(index: int) -> void:
	if _leave != null and (stage == Stage.OPEN or stage == Stage.CALLED):
		_leave.reordered(index)


## Over at once, whatever it was at (a respawn, another ship): nobody stays hidden, nothing stays open.
func cancel() -> void:
	if stage == Stage.SHUT:
		return
	if is_instance_valid(ship):
		CarrierJumps.attach(services.world).cancel_departure(ship)
		VortexTransits.attach(services.world).cancel(ship)
		if stage >= Stage.HOLD and ship.is_tier_parked() and _flown() == ship:
			services.ship.set_away(false)
	call.settle(false)
	_put_back()
	if point != null and point.is_active():
		point.stop()
	_end()


# --- one tick ------------------------------------------------------------------------------------------------------------


## One tick of it (`PlayerControls` calls it): what the autopilot flies, or null while the pilot does.
func step_player(delta: float) -> FlightCommand:
	if stage == Stage.SHUT:
		return null
	if _flown() != ship or stage != Stage.CALLED and not is_instance_valid(point):
		cancel()
		return null
	if not services.player_alive:
		_lost()
		return null
	stage_s += delta
	if locks_controls():
		VortexWalls.let_pass(services.world, ship)
	if stage == Stage.CALLED:
		_step_call(delta)
		return null
	if stage <= Stage.PASSING and (not point.is_active() or point.collapse_reason != &""):
		said.emit("jump point: lost, too far away" if point.collapse_reason == JumpCapability.OUT_OF_RANGE else "jump point: lost")
		_end()
		return null
	match stage:
		Stage.OPEN:
			_wait(delta)
		Stage.GOING:
			return _fly_in(delta)
		Stage.PASSING:
			if not VortexTransits.carries(services.world, ship) and stage_s > _crosses_s + MISSED_S:
				said.emit("jump point: missed")
				_shut()
				return null
			return FlightCommand.new() if VortexTransits.carries(services.world, ship) else _run_in()
		Stage.HOLD:
			var waits: bool = _leave != null and not _leave.pending().is_empty() and point.is_active() or call.is_pending() or RackJump.of(ship).is_pending()
			if stage_s >= GateJump.RING_HOLD_S and (not waits or stage_s >= HOLD_MOST_S):
				_go_away(false)
		Stage.AWAY:
			if stage_s >= GateJump.AWAY_S:
				_come_back()
		Stage.ARRIVING:
			if not VortexTransits.carries(services.world, ship) or stage_s > ARRIVING_MOST_S:
				_arrived()
				return null
	return FlightCommand.new() if locks_controls() else null


## Where the camera looks while the jump flies the ship, null while it does not.
func autopilot_look_point() -> Variant:
	if not locks_controls() or not is_instance_valid(point):
		return null
	return AutopilotLook.ahead_of(services.ship) if stage == Stage.ARRIVING else point.true_frame().origin


# The ship has called its jump: the point opens once nobody is waited for any more. A gate, a dock or a mission that takes the ship ends it.
func _step_call(delta: float) -> void:
	_call_s += delta
	if services.controls_locked():
		_end()
	elif _call_s >= CALL_EVERY_S:
		_call_s = 0.0
		_call_crew()
		var why: String = _field_said if call.is_waiting() else _open_now()
		if stage >= Stage.OPEN or why != _field_said:
			said.emit("jump point: %s" % ("opening, going in" if why.is_empty() else why))
			_field_said = why


# The point waits for the pilot: open, or flown into by hand, or out of time.
func _wait(delta: float) -> void:
	if services.controls_locked():
		_shut()  # a gate, a dock or a mission has the ship
		return
	_call_s += delta
	if _call_s >= CALL_EVERY_S:
		_call_s = 0.0
		_call_crew()
	var eta_s: float = _crossing_in_s()
	if _is_at_mouth(eta_s):
		_take_controls()
		_commit(eta_s)
		return
	if _leave != null:
		if eta_s <= CLOSE_UP_S and _leave.stage != CarrierLeave.Stage.GOING:
			_leave.go()
		elif eta_s > 2.0 * CLOSE_UP_S and _leave.stage == CarrierLeave.Stage.GOING:
			_leave.form_up()  # the pilot turned away again
	_shut_if_out_of_time()


# The drive holds it no longer: it closes, unless the bow is in its mouth.
func _shut_if_out_of_time() -> bool:
	if open_left_s() > 0.0 or _is_bow_in():
		return false
	said.emit("jump point: closed, the drive held it %.0f s" % JumpRun.hold_most_s(ship))
	if stage != Stage.OPEN:
		_give_controls()
	_shut()
	return true


# The autopilot: onto the mouth's axis, then in.
func _fly_in(delta: float) -> FlightCommand:
	_call_s += delta
	if _call_s >= CALL_EVERY_S and _leave != null:
		_call_s = 0.0
		_leave.let_near(point)
	if _shut_if_out_of_time():
		return null
	var able: ShipCapability = GateDepartureOrder.capability_of(ship)
	if stage_s > GateJump.LINE_UP_TIMEOUT_S + TURNS_TO_LINE_UP * GateFacing.turn_s(PI, able) or (_running and _local().z > MISSED_M):
		abort()
		return null
	var eta_s: float = _crossing_in_s()
	if _running and _is_at_mouth(eta_s):
		_commit(eta_s)
		return _run_in()
	var into: Basis = point.true_frame().basis.inverse()
	var reach_m: float = ship.half_extents().z
	_running = _running or OwnJumpCourse.leads_in(ship, _local(), _velocity(), into * ship.global_basis, point.fit,
			point.open_in_s(JumpVortex.Direction.DEPARTURE) + GateHullRun.OPEN_SPARE_S)
	if _running:
		return _run_in()
	var from := Vector3(0.0, 0.0, -JumpRun.mouth_m(ship))
	return GateHullRun.line_up(_local(), _velocity(), into * ship.global_basis, GateHullRun.join_point(_local(), from, reach_m), able,
			GateFacing.reverse(ship))


func _run_in() -> FlightCommand:
	CarrierJumps.attach(services.world).set_running(ship, true)
	var into: Basis = point.true_frame().basis.inverse()
	var cmd: FlightCommand = GateHullRun.run_in(_local(), _velocity(), into * ship.global_basis, Vector3.ZERO, GateDepartureOrder.capability_of(ship),
			GateFacing.reverse(ship))
	OwnJumpCourse.let_run(cmd, GateFacing.reverse(ship))
	return cmd


# Nothing turns the ship back now, `eta_s` before the mouth: its fighters are told to follow, and the camera goes outside.
func _commit(eta_s: float) -> void:
	_crosses_s = eta_s
	_unmark()
	_enter(Stage.PASSING)
	if _leave != null:
		_leave.go()
		_leave.follow_point(point, CarrierJumps.attach(services.world), eta_s)
	_shots.way_in(point, ship.length_m())


# The ship crossed the mouth: committed or not, it is going.
func _on_mouth(_body: Node3D) -> void:
	if stage == Stage.OPEN or stage == Stage.GOING:
		if stage == Stage.OPEN:
			_take_controls()
		_commit(0.0)


func _on_through(_body: Node3D) -> void:
	if stage == Stage.PASSING:
		_through()


# The ship is through: out of sight behind the point, what was in its bays' hands aboard.
func _through() -> void:
	if ship.hangar != null:
		ship.hangar.take_in_held()
	RackJump.of(ship).part()
	var seat: Ship = services.ship
	seat.reset_to(Transform3D(seat.global_basis, point.true_frame() * Vector3(0.0, 0.0, JumpgateHost.PARK_BEHIND_M)))
	seat.set_away(true)
	_enter(Stage.HOLD)
	went_through.emit(ship)


# To black. A fighter in the funnel goes along and one outside stays; `near_too` takes those that would have made it.
func _go_away(near_too: bool) -> void:
	if _leave != null:
		wing.take_rest(_leave.crew(), ship, point, near_too)
	RackJump.of(ship).settle(near_too)
	call.settle(near_too)
	if point.is_active():
		point.sound_shut()
	services.gates.cover = 1.0
	_enter(Stage.AWAY)


# Out again where it went in, the other way round.
func _come_back() -> void:
	var world: WorldFrame = services.world
	var seat: Ship = services.ship
	var at: Transform3D = point.transform
	if point.is_active():
		point.stop()
	services.gates.cover = 0.0
	var ahead_m: float = 0.5 * ship.widest_m()
	var xform := Transform3D(Basis.looking_at(-at.basis.z, at.basis.y), at * Vector3(0.0, 0.0, -ahead_m))
	var velocity: Vector3 = world.rest_velocity() - at.basis.z.normalized() * JumpPassageRules.SETTLE_MPS
	seat.set_away(false)
	seat.reset_to(xform)
	ship.linear_velocity = velocity
	ship.jump_drive.charge()
	point = _pool.open_with(at, OwnJumpCourse.fit_of(ship), JumpVortex.Direction.ARRIVAL, JumpPointPool.BY_RULE, ship)
	point.hold_by(ship, OwnJumpCourse.hold_range_m(ship.jump_hold_range_m(), ship.half_extents().z, JumpRun.mouth_m(ship)))
	came_along = wing.away.size()
	stayed = _leave.crew().size() if _leave != null else 0
	if _leave != null:
		for c: Combatant in _leave.crew():
			point.let_off(c.ship)  # left behind near its mouth: they keep clear, and it kills none of them
	VortexTransits.attach(world).begin_arrival(ship, point, xform.origin, velocity, true)
	wing.bring_out(point, velocity)
	RackJump.of(ship).bring_out(point, xform, velocity)
	call.escort.bring_out(point, ahead_m, velocity)
	_enter(Stage.ARRIVING)
	_shots.way_out(point, ship)


func _arrived() -> void:
	VortexTransits.attach(services.world).cancel(ship)
	jumps += 1
	var out: CapitalShip = ship
	_shots.see_past(point)
	_end()
	came_back.emit(out)


# --- its ends ------------------------------------------------------------------------------------------------------------


# The point folds with the ship on this side of it.
func _shut() -> void:
	CarrierJumps.attach(services.world).cancel_departure(ship)
	var closing: JumpVortex = point
	_end()
	closing.held = false
	closing.close()


# The ship was destroyed: its point collapses by itself.
func _lost() -> void:
	_put_back()
	_end()


func _put_back() -> void:
	wing.put_back(point)
	RackJump.of(ship).put_back()
	call.escort.put_back(point, services.world.rest_velocity())


func _end() -> void:
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	if brains != null and _leave != null and is_instance_valid(ship):
		brains.call_off(ship)
	call.end()
	_leave = null
	_shots.stop()
	services.gates.cover = 0.0
	if locks_controls() and is_instance_valid(services.ship):
		_give_controls()
		services.camera_rig.snap_chase()
		services.adapter.resync_edges(services.input_source)
	_unmark()
	point = null
	ship = null
	_enter(Stage.SHUT)


# --- inside ---------------------------------------------------------------------------------------------------------------


# The point is no target any more.
func _unmark() -> void:
	if is_instance_valid(mark):
		mark.queue_free()
	mark = null


func _enter(next: Stage) -> void:
	stage = next
	stage_s = 0.0


func _flown() -> CapitalShip:
	return services.own_ship.flown() if services != null and services.own_ship != null else null


# The point is kept open and takes the ship down as it crosses the mouth, whoever flies it.
func _watch() -> void:
	CarrierJumps.attach(services.world).send_through_point(ship, point, _on_through,
			{"on_mouth": _on_mouth, "swallow_s": CapitalWithdraw.PASSAGE_S})


# The fighters out come: home, or beside the ship with hostiles near.
func _call_crew() -> void:
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	if (ship.hangar == null and WarshipRacks.of(ship) == null) or brains == null:
		return
	_leave = brains.call_up(ship)
	_leave.comes_back = true
	_leave.on_followed = func(craft: Ship) -> void: wing.take(craft, point)
	_leave.on_stayed = func(_craft: Ship) -> void: pass
	if point != null:
		_leave.let_near(point)


func _take_controls() -> void:
	_assist_before = services.ship.assist_on
	services.ship.assist_on = true


func _give_controls() -> void:
	services.ship.assist_on = _assist_before


# The ship's middle and its velocity in the point's frame: the way in is +Z, the mouth at 0.
func _local() -> Vector3:
	return point.true_frame().affine_inverse() * ship.global_position


func _velocity() -> Vector3:
	return point.true_frame().basis.inverse() * (ship.linear_velocity - services.world.rest_velocity())


func _crossing_in_s() -> float:
	return OwnJumpCourse.crossing_s(_local(), _velocity(), point.fit)


func _is_at_mouth(eta_s: float) -> bool:
	return eta_s <= CarrierLeave.TURN_S and point.open_in_s(JumpVortex.Direction.DEPARTURE) <= eta_s


# Whether part of the hull is in the mouth already, on its way.
func _is_bow_in() -> bool:
	return _crossing_in_s() < INF and _local().z + ship.half_extents().z > 0.0


func _edge_m() -> float:
	return maxf(point.hold_range_m - JumpPointPool.opener_distance_m(point), 0.0)
