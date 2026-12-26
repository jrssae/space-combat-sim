class_name DockingPlayerLeg
extends RefCounted
## The player's docking: the controls are held and `DockAutopilot` flies the ship round the station (`DockKeepOut`) to the lane
## and along it through the mouth and the inner doors, slowing it from whatever speed it had. Near the mouth it holds and turns
## with the drum, a stage the shots film, then goes on in. Behind the doors the repair runs and it launches from a Cobra bay
## through `LaunchDirector`; a hull that does not launch from a Cobra bay flies back out of the docking bay instead
## (`DockingBayLaunch`), its wings folded for the station if it folds them. The skip jumps a stage ahead: to the bay and its
## launch, then to the hand-off.

## The player's ship holds this far short of the mouth until it turns with the drum, metres.
const ROLL_GATE_M: float = 300.0
## And it must turn with the drum this long before it goes on, seconds, and wait at the hold point at least `ROLL_SHOW_S`, so the
## match is always seen, however early it came.
const ROLL_HOLD_S: float = 0.5
const ROLL_SHOW_S: float = 3.5
## Within this of the hold point the ship counts as holding there, metres.
const ROLL_AT_GATE_M: float = 15.0

## How far short of the mouth the player's last visit turned with the drum, metres (-1: not yet).
var roll_matched_at_m: float = -1.0

var _services: GameServices = null
var _tuning: DockingTuning = null
var _lane: DockingLane = null
var _camera: DockingCamera = null
var _wing_clear: DockingWingClear = null
var _passage: DockingPassage = null
var _capability: ShipCapability = null


func _init(services: GameServices, tuning: DockingTuning, lane: DockingLane, camera: DockingCamera,
		wing_clear: DockingWingClear, passage: DockingPassage) -> void:
	_services = services
	_tuning = tuning
	_lane = lane
	_camera = camera
	_wing_clear = wing_clear
	_passage = passage


## Starts the player's visit (the caller has checked it may): the autopilot takes the ship in and the wing breaks off.
func begin(why: StringName) -> void:
	_listed(why)
	_passage.started += 1
	_camera.reset_pose()
	_wing_clear.break_wing_off()


## Starts free flight inside the station, in the void, flying out of the bay as one that docked would.
func begin_from_bay() -> void:
	var entry: Dictionary = _listed(DockVisit.WHY_START)
	_camera.reset_pose()
	_passage.take_out(entry)
	_passage.hold(_services.ship, _lane.station())
	(entry["visit"] as DockVisit).enter(DockVisit.State.RELAUNCH)
	fold_player(entry, 0.0, true)
	_camera.begin_clear(&"wait")


# The player's visit, listed with the assist on and the hull's capability taken.
func _listed(why: StringName) -> Dictionary:
	var ship: Ship = _services.ship
	var visit := DockVisit.new(_services.combatant.display_name, true, why)
	var entry: Dictionary = _passage.new_entry(visit, _services.combatant)
	entry["assist"] = ship.assist_on
	ship.assist_on = true
	_capability = ShipCapability.from_spec(ship.spec, ship.get_layout())
	_passage.entries.append(entry)
	return entry


## Whether A may skip the leg the autopilot flies now (asked only while no shot is on screen): the way to the lane and in (into
## the bay), or out past the mouth (to the hand-over).
func skip_offered() -> bool:
	var entry: Dictionary = _passage.player_entry()
	if entry.is_empty():
		return false
	match (entry["visit"] as DockVisit).state:
		DockVisit.State.APPROACH, DockVisit.State.LANE, DockVisit.State.INSIDE:
			return true
		DockVisit.State.UNDOCK:
			return _passage.leaves_by_bay(entry)
	return false


## The cinematic's skip, and A's on a leg with no shot: the player's visit jumps ahead to the bay, and so straight to its launch;
## on the way out, to the hand-over.
func skip() -> void:
	var entry: Dictionary = _passage.player_entry()
	if entry.is_empty():
		return
	var visit: DockVisit = entry["visit"]
	match visit.state:
		DockVisit.State.APPROACH, DockVisit.State.LANE, DockVisit.State.INSIDE:
			visit.skipped = true
			_passage.dock_now(entry)
		DockVisit.State.REPAIR:
			visit.skipped = true
			visit.repair_left_s = 0.0
		DockVisit.State.RELAUNCH, DockVisit.State.UNDOCK:
			if _passage.leaves_by_bay(entry):
				visit.skipped = true
				_undock_done(entry, true)


## The player's flight command while the autopilot flies it in, a coasting command while the ship is inside, null with no
## visit and while the launch has it.
func step_player(_delta: float) -> FlightCommand:
	var entry: Dictionary = _passage.player_entry()
	var s: Station = _lane.station()
	var plan: DockingPlan = _lane.plan
	if entry.is_empty() or s == null or plan == null:
		return null
	var visit: DockVisit = entry["visit"]
	if visit.state == DockVisit.State.LAUNCHING:
		return null
	if visit.state == DockVisit.State.UNDOCK:
		return _fly_out(entry, s)
	if visit.state != DockVisit.State.APPROACH and visit.state != DockVisit.State.LANE and visit.state != DockVisit.State.INSIDE:
		return FlightCommand.new()
	var ship: Ship = _services.ship
	var xform: Transform3D = s.global_transform
	var velocity: Vector3 = ship.linear_velocity - _services.world.anchored_velocity()
	var local: Vector3 = xform.affine_inverse() * ship.global_position
	if visit.state == DockVisit.State.APPROACH:
		var keep_out: DockKeepOut = _lane.keep_out
		var target: Vector3 = keep_out.next_target(local)
		# The last leg ends at rest on the lane; a turning point is passed at speed.
		var arrive: float = 0.0 if target.is_equal_approx(keep_out.goal) else _tuning.via_mps
		if arrive == 0.0 and _passage.bay_taken(entry):
			target += _lane.below() * _tuning.wait_off_m  # a ship it cannot ask aside has the lane: it waits beside the lane, never on it
		return DockAutopilot.approach(ship.global_position, velocity, ship.global_basis, xform * target, _tuning.approach_mps, arrive,
				_capability)
	var axis: Vector3 = _lane.axis()
	var along: float = (local - plan.mouth).dot(axis)
	var reach: Vector2 = entry["reach"]
	var lock: StationAirlock = s.airlock
	var stop_at: float = (plan.airlock - plan.mouth).dot(axis)
	if lock != null:  # a long hull goes deep enough for the doors to shut behind it
		var doors_along: float = (lock.doors_at - plan.mouth).dot(axis)
		stop_at = doors_along + DockingBayLaunch.stop_depth(stop_at - doors_along, lock.void_depth_m, reach, lock.clear_m)
	if lock != null and not lock.doors.is_open():
		stop_at = (lock.doors_at - plan.mouth).dot(axis) - reach.x - 15.0  # short of the doors until they stand open
	if not bool(entry.get("rolled", false)):
		stop_at = minf(stop_at, -ROLL_GATE_M)  # short of the mouth until it turns with the drum
	var cap: float = _tuning.lane_mps if along < -reach.x else _tuning.inner_mps
	var speed: float = DockAutopilot.lane_speed(stop_at - along, cap, _capability)
	# The match starts at the hold point, so it is seen: the ship comes down the lane at its own roll and turns with the drum there.
	var roll: float = 0.0
	if bool(entry.get("rolled", false)) or along >= -ROLL_GATE_M - ROLL_AT_GATE_M:
		roll = DockAutopilot.roll_with(ship.global_basis, _lane.spin_world(s), _lane.player_ups(s), _capability.rate_max_rad)
	return DockAutopilot.lane(ship.global_position, velocity, ship.global_basis, xform * plan.mouth, xform.basis * axis, speed,
			_capability, roll)


## Seconds until the pilot has the ship back on its way out of the docking bay: the doors, then the lane as `_fly_out` flies it. INF on any
## other leg, and while the ship waits for the bay.
func control_in_s() -> float:
	var entry: Dictionary = _passage.player_entry()
	var s: Station = _lane.station()
	if entry.is_empty() or s == null or _lane.plan == null or _capability == null \
			or (entry["visit"] as DockVisit).state != DockVisit.State.UNDOCK:
		return INF
	var axis: Vector3 = _lane.axis()
	var along: float = (s.global_transform.affine_inverse() * _services.ship.global_position - _lane.plan.mouth).dot(axis)
	var speed: float = -(_services.ship.linear_velocity - _services.world.anchored_velocity()).dot(s.global_basis * axis)
	var wait_s: float = 0.0
	if s.airlock != null and not bool(entry.get("past_doors", false)):
		if not s.airlock.doors.wants_open():
			return INF
		wait_s = (1.0 - s.airlock.doors.fraction) * s.airlock.doors.open_s
	var legs: Array[Vector2] = [Vector2(along, _tuning.inner_mps),
			Vector2(minf(along, 0.0) + DockingBayLaunch.RELEASE_OUT_M, _tuning.lane_mps)]
	return wait_s + DockAutopilot.lane_time_s(legs, speed, _capability)


## Where the camera looks while the autopilot flies the player (`AutopilotLook`), a world point: the bay's mouth on the way in,
## the bay's depths inside, the way out ahead on the way out; null while it does not fly the ship.
func autopilot_look_point() -> Variant:
	var entry: Dictionary = _passage.player_entry()
	var s: Station = _lane.station()
	var plan: DockingPlan = _lane.plan
	if entry.is_empty() or s == null or plan == null:
		return null
	var xform: Transform3D = s.global_transform
	match (entry["visit"] as DockVisit).state:
		DockVisit.State.APPROACH, DockVisit.State.LANE:
			return xform * plan.mouth
		DockVisit.State.INSIDE:
			return xform * plan.airlock
		DockVisit.State.UNDOCK:
			return xform * (plan.mouth - _lane.axis() * AutopilotLook.AHEAD_M)
	return null


## One tick of the player's visit.
func step_visit(entry: Dictionary, s: Station, delta: float) -> void:
	var visit: DockVisit = entry["visit"]
	if not _services.player_alive:
		_passage.end(entry, "the player's ship is lost")
		return
	var ship: Ship = _services.ship
	var local: Vector3 = s.global_transform.affine_inverse() * ship.global_position
	match visit.state:
		DockVisit.State.APPROACH:
			if visit.state_s > _tuning.timeout_s:
				visit.skipped = true
				_passage.dock_now(entry)
			elif _lane.in_corridor(ship, s, local) and not _passage.bay_taken(entry):
				visit.enter(DockVisit.State.LANE)
				_camera.lane_shots()
			else:
				_camera.end_shots_when_held()  # pushed off the lane: the pilot's free look until it is back on it
		DockVisit.State.LANE:
			_passage.fly_in(entry, s, local)
			var along: float = (local - _lane.plan.mouth).dot(_lane.axis())
			fold_player(entry, along)
			_watch_roll(entry, s, along, delta)
			if visit.state == DockVisit.State.LANE and along < 0.0 \
					and DockAutopilot.off_axis_m(local, _lane.plan.mouth, _lane.axis()) > 2.0 * _tuning.corridor_m:
				_passage.let_doors_go(entry, s)
				visit.enter(DockVisit.State.APPROACH)  # pushed off the lane: line up again
			elif visit.state_s > _tuning.timeout_s:
				visit.skipped = true
				_passage.dock_now(entry)
		DockVisit.State.INSIDE:
			_passage.fly_in(entry, s, local)
		DockVisit.State.REPAIR, DockVisit.State.RELAUNCH:
			_passage.keep_away(entry, s, delta)
			if not entry.is_empty() and visit.is_away() and visit.state != DockVisit.State.LAUNCHING:
				if not _camera.shots.is_running():
					_camera.shots.begin(&"wait", _camera.play_shot)  # a skip stopped the shots: the bay stays on screen until the launch's own
				else:
					_camera.to_stage(&"wait")
		DockVisit.State.LAUNCHING:
			if _camera.shots.is_running():
				_camera.shots.stop()  # the launch's own shots take the camera
			if _services.launches == null or _services.launches.player_launch().is_empty():
				_passage.finish(entry)
		DockVisit.State.UNDOCK:
			_step_undock(entry, s, local)
	if not entry.is_empty():
		_camera.tick(delta)
		_camera.light_player()


# The player's ship near the mouth: it holds and turns with the drum (a stage of its own, with its shots), then goes on in once it
# has turned with it for `ROLL_HOLD_S` and held at the hold point `ROLL_SHOW_S`.
func _watch_roll(entry: Dictionary, s: Station, along: float, delta: float) -> void:
	if bool(entry.get("rolled", false)) or along < -ROLL_GATE_M - 80.0:
		return
	_camera.to_stage(&"roll")
	var ship: Ship = _services.ship
	var turning: bool = DockAutopilot.rolls_with(ship.angular_velocity, ship.global_basis, _lane.spin_world(s), _lane.player_ups(s))
	entry["roll_s"] = float(entry.get("roll_s", 0.0)) + delta if turning else 0.0
	if along >= -ROLL_GATE_M - ROLL_AT_GATE_M:
		entry["at_gate_s"] = float(entry.get("at_gate_s", 0.0)) + delta
	if float(entry["roll_s"]) >= ROLL_HOLD_S and float(entry.get("at_gate_s", 0.0)) >= ROLL_SHOW_S:
		entry["rolled"] = true
		roll_matched_at_m = -along
		_camera.to_stage(&"entry")


# The autopilot out of the bay: held still until the doors stand open, then out along the lane (they shut behind it), turning
# with the drum while any of the hull is in the mouth.
func _fly_out(entry: Dictionary, s: Station) -> FlightCommand:
	var ship: Ship = _services.ship
	var xform: Transform3D = s.global_transform
	var axis: Vector3 = _lane.axis()
	var along: float = (xform.affine_inverse() * ship.global_position - _lane.plan.mouth).dot(axis)
	var reach: Vector2 = entry["reach"]
	var open: bool = s.airlock == null or s.airlock.doors.is_open() or bool(entry.get("past_doors", false))
	var speed: float = 0.0 if not open else (_tuning.inner_mps if along > 0.0 else _tuning.lane_mps)
	var roll: float = 0.0
	if DockingBayLaunch.in_mouth(along, reach.y):
		roll = DockAutopilot.roll_with(ship.global_basis, _lane.spin_world(s), _lane.player_ups(s), _capability.rate_max_rad)
	var velocity: Vector3 = ship.linear_velocity - _services.world.anchored_velocity()
	return DockAutopilot.lane(ship.global_position, velocity, ship.global_basis, xform * _lane.plan.mouth, -(xform.basis * axis),
			speed, _capability, roll)


# On the way out: sheltered while in the void, the doors let go once the stern is past them, the bay's shots end at the mouth
# and the pilot takes the ship at the hand-over point (or when it is overdue).
func _step_undock(entry: Dictionary, s: Station, local: Vector3) -> void:
	var visit: DockVisit = entry["visit"]
	var c: Combatant = entry["combatant"]
	var along: float = (local - _lane.plan.mouth).dot(_lane.axis())
	var reach: Vector2 = entry["reach"]
	var lock: StationAirlock = s.airlock
	if lock != null:
		c.ship.inside_station = lock.holds(local)
		if lock.depth_of(local) + reach.y < -lock.clear_m:
			lock.doors.release(entry["key"])
			entry["past_doors"] = true
	fold_player(entry, along)
	# The departure's shots follow the ship out: the void and the doors, the tunnel and the mouth; once its stern is out of the
	# mouth the pilot's free look has the way out until the hand-over.
	if not DockingBayLaunch.in_mouth(along, reach.y):
		_camera.end_shots_when_held()
	elif lock != null and lock.depth_of(local) < 0.0:
		_camera.depart_stage(&"exit")
	if DockingBayLaunch.released(along) or visit.state_s > _tuning.timeout_s:
		_undock_done(entry, visit.state_s > _tuning.timeout_s)


# The ship is out: the doors let go and the controls back. `jump` (a skip, an overdue launch) puts it at the hand-over point
# first, flying out at the lane's speed.
func _undock_done(entry: Dictionary, jump: bool) -> void:
	var s: Station = _lane.station()
	var plan: DockingPlan = _lane.plan
	var c: Combatant = entry["combatant"]
	_passage.let_doors_go(entry, s)
	if jump and s != null and plan != null:
		_passage.bring_back(entry)
		var xform: Transform3D = s.global_transform
		var out: Vector3 = -(xform.basis * _lane.axis()).normalized()
		var up: Vector3 = _lane.opening_up(s)
		c.ship.global_transform = Transform3D(Basis.looking_at(out, up), xform * (plan.mouth - _lane.axis() * DockingBayLaunch.RELEASE_OUT_M))
		c.ship.linear_velocity = _services.world.anchored_velocity() + out * _tuning.lane_mps
		c.ship.angular_velocity = Vector3.ZERO
		c.ship.reset_physics_interpolation()
		c.ship.inside_station = false
		if entry.get("fold") != null:
			(entry["fold"] as WingFoldNode).snap(false)
		_camera.stop_shots()
	_passage.finish(entry)


## A craft that folds its wings for the station (the Centauri shuttle) folds them near the mouth on the way in, keeps them folded
## inside, and spreads them once out, as the traffic's do (`StationTraffic.FOLD_IN_M`, `FOLD_OUT_M`).
func fold_player(entry: Dictionary, along: float, at_once: bool = false) -> void:
	if not entry.has("fold"):
		var ship: Ship = (entry["combatant"] as Combatant).ship
		entry["fold"] = WingFoldNode.attach(ship) if ship.spec != null and WingFold.folds_for_station(ship.spec.asset_id) else null
	var fold: WingFoldNode = entry["fold"]
	if fold == null:
		return
	var visit: DockVisit = entry["visit"]
	var want: bool = true
	if visit.state == DockVisit.State.LANE:
		want = along >= -StationTraffic.FOLD_IN_M
	elif visit.state == DockVisit.State.UNDOCK:
		want = along >= -StationTraffic.FOLD_OUT_M
	if at_once:
		fold.snap(want)
	else:
		fold.set_folded(want)
