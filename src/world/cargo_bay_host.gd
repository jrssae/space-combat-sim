class_name CargoBayHost
extends Node
## The player's cargo visit at Babylon 5's cargo bay (M10-T101, Q122, Q124, Q127). A cargo vessel (`StationCall`) never docks:
## within the bay's reach, the bay targeted, a short hold of X (the docking request's hold) starts a `CargoVisit`. The autopilot
## flies the ship round the station to the freighters' turning point and backs it in to the hold point, as the traffic's Saturns
## come in; there the station's cargo pods work it as they work an AI freighter of that hull (`FreighterCargo`, for as long as
## `CargoLoadTime` says), the cargo state flips (`StationCall.set_loaded`) and the ship is handed back at rest at the hold point.
## The same hold of X aborts it at any stage (`AutopilotAbort`): the controls come back at once, the blocks already moved stay and a
## block in a pod's grip goes back where it came from (Q131: the cargo state flips only once every block is moved, and the next
## visit moves the rest).
## One ship on the cargo lane at a time (Q138, the cargo bay's traffic control, `CargoTraffic`): while a traffic freighter is worked at the bay (or pulls out) the
## visit starts next in line, the autopilot holding the ship at the waiting spot beside the lane until the bay is free; a freighter
## still positioning gives way and comes in after the player. A ship lying on the cargo lane keeps the traffic's freighters off it.
## Other hulls get no prompt. Main's child, a thin adapter: it fills in the bay's `cargo` interaction and flies the visit.
##
## Console: provider and command `cargo`.

const NODE_NAME: String = "CargoBay"
const PROVIDER: StringName = &"cargo"
const ACTIONS: Array[StringName] = [&"status", &"park", &"start", &"abort", &"load", &"unload", &"time"]
## How long `cargo park` keeps trying to target the bay while the sensors catch up, s.
const SELECT_RETRY_S: float = 2.0
## How long a visit's last line stays on the HUD, s.
const NOTICE_S: float = 4.0
## The console's `pods cargo` scene holds the bay with a Saturn that never leaves, so a visit is refused (not queued) meanwhile.
const BUSY: String = "the cargo scene holds the cargo bay"

signal cargo_changed(ship: Ship, loaded: bool)

## The scene that knows the player.
var services: GameServices = null
## Seconds the pods' work takes when above 0, in place of the traffic's time (`cargo time`, for drives and tests).
var time_override_s: float = 0.0
## Completed loads and unloads, and visits aborted (by the pilot, or lost), with the last one's reason.
var loads: int = 0
var unloads: int = 0
var aborts: int = 0
var last_abort: String = ""
## The visit under way (null for none), and the last one that ended.
var visit: CargoVisit = null
var last_visit: CargoVisit = null

var _wired: Station = null
var _select_left_s: float = 0.0
var _ship: Ship = null
var _capability: ShipCapability = null
var _keep_out: DockKeepOut = null
var _wait_keep_out: DockKeepOut = null
var _assist_was: bool = true
var _cargo: FreighterCargo = null
var _pods_done: bool = false
var _notice: String = ""
var _notice_left_s: float = 0.0
static var _boxes: Array[AABB] = []


## The label the prompt shows: what the visit will do, and how long the pods' work takes (`LOAD CARGO (7:20)`).
static func label_text(loaded: bool, seconds_left: float) -> String:
	return "%s CARGO (%s)" % ["UNLOAD" if loaded else "LOAD", clock_text(seconds_left)]


## Seconds as `m:ss`.
static func clock_text(seconds: float) -> String:
	var total: int = ceili(maxf(seconds, 0.0))
	return "%d:%02d" % [total / 60, total % 60]


## The HUD's line while a visit runs: what the autopilot does, or the pods' progress and time left.
static func status_text(v: CargoVisit) -> String:
	match v.state:
		CargoVisit.State.QUEUE:
			return "%s: HOLD, YOU ARE NEXT" % Station.CARGO_BAY_NAME
		CargoVisit.State.APPROACH:
			return "%s: CLEARED TO DOCK" % Station.CARGO_BAY_NAME
		CargoVisit.State.BACK_IN:
			return "%s: BACKING IN" % Station.CARGO_BAY_NAME
		CargoVisit.State.WORK:
			if v.all_clear_s > 0.0:
				return "%s: ALL CLEAR, WORK RESUMING" % Station.CARGO_BAY_NAME
			return "%s: %s %d%% (%s%s LEFT)" % [Station.CARGO_BAY_NAME, "LOADING" if v.loading else "UNLOADING",
					floori(v.progress() * 100.0), "ON HOLD, " if v.raided else "", clock_text(v.seconds_left())]
	return ""


func _ready() -> void:
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	var s: Station = station()
	if s != _wired:
		_wire(s)
	var interaction: TargetInteraction = _interaction()
	if interaction != null and is_vessel():
		interaction.label = label_text(is_loaded(), hold_s())
	if visit != null:
		_step_visit(s, delta)
	_notice_left_s = maxf(_notice_left_s - delta, 0.0)
	if _select_left_s > 0.0:
		_select_left_s -= delta
		if _select_bay():
			_select_left_s = 0.0


func station() -> Station:
	if services == null or services.far_props == null:
		return null
	var s: Station = services.far_props.station
	return s if s != null and is_instance_valid(s) and s.cargo_bay != null else null


## Whether the player flies a cargo vessel now.
func is_vessel() -> bool:
	return services != null and services.player_alive and services.ship != null and StationCall.is_cargo_vessel(services.player_type())


## Whether the player's ship carries cargo.
func is_loaded() -> bool:
	return services != null and StationCall.is_loaded(services.ship)


## Seconds the pods' work takes for the player's hull: a load when empty, an unload when loaded, of the blocks still to move.
func hold_s() -> float:
	if time_override_s > 0.0:
		return time_override_s
	if services == null:
		return 0.0
	return CargoLoadTime.of(services.player_type(), not is_loaded(), StationCall.blocks_to_move(services.ship))


## Whether the cargo bay offers the player its hold now (the bay targeted, within reach, in a cargo vessel, no visit under way).
func offered() -> bool:
	return services != null and services.interactions != null and services.interactions.offer() != null \
			and services.interactions.offer() == _interaction()


## The visit holds the player's controls (`GameServices.controls_locked`).
func locks_controls() -> bool:
	return visit != null


## The autopilot flies the player's ship: not while the pods work it.
func flies_player() -> bool:
	return visit != null and visit.state != CargoVisit.State.WORK


## The pilot may abort the visit now (`AutopilotAbort`): at any stage.
func abort_offered() -> bool:
	return visit != null and services != null and services.player_alive


## How far the pods' work has run, 0..1.
func progress() -> float:
	return visit.progress() if visit != null else 0.0


## The cargo bay is the player's: its visit is under way (next in line included) or its ship lies on the cargo lane, so the
## traffic sends no freighter onto the lane meanwhile (Q138: one ship on it at a time).
func holds_bay() -> bool:
	return visit != null or on_cargo_lane()


## The player's ship lies on the cargo lane, between the freighters' turning point and the hold point (a visit handed back there,
## or any ship parked in the way).
func on_cargo_lane() -> bool:
	var s: Station = station()
	if s == null or services == null or not services.player_alive or services.ship == null or not is_instance_valid(services.ship):
		return false
	return CargoVisit.on_lane(_local(s, services.ship.global_position), _hold(s), _toward(s), DockingPlan.TURN_SHORT_M)


## How the cargo bay stands for the player's visit (Q138): its traffic freighter's phase, free without traffic.
func bay_phase() -> CargoTraffic.Phase:
	return services.traffic.cargo_bay_phase() if services != null and services.traffic != null else CargoTraffic.Phase.FREE


## Why the player cannot start a visit now, or "".
func refusal() -> String:
	if not is_vessel():
		return "not a cargo vessel"
	var s: Station = station()
	if s == null:
		return "no cargo bay"
	if visit != null:
		return "a cargo visit is under way"
	if services.ship.global_position.distance_to(s.cargo_bay.global_position) > s.cargo_reach_m:
		return "out of the cargo bay's reach (%.0f m)" % s.cargo_reach_m
	var scene: CargoPodScene = s.cargo_pods.cargo if s.cargo_pods != null else null
	if scene != null and scene.loaded():
		return BUSY
	return ""


## Starts the player's visit (the bay's interaction, after the short hold): the controls are held and the autopilot takes the ship
## to the hold point. "" or why not.
func start_player() -> String:
	var why: String = refusal()
	if not why.is_empty():
		return why
	var s: Station = station()
	_ship = services.ship
	_capability = ShipCapability.from_spec(_ship.spec, _ship.get_layout())
	_assist_was = _ship.assist_on
	_ship.assist_on = true
	visit = CargoVisit.new(not is_loaded(), hold_s())  # the ship's cargo state picks the work: a loaded ship unloads
	_keep_out = DockKeepOut.build(_keep_out_boxes(), _turn(s), services.docking.clear_m, services.docking.via_m)
	_go_in_or_wait(s)
	return ""


## The cargo bay's waiting spot in the station's frame (Q138): off the cargo lane, away from the docking lane.
func wait_spot(s: Station) -> Vector3:
	if services != null and services.traffic != null:
		return services.traffic.cargo_wait_spot()
	return CargoTraffic.spot(_hold(s), _toward(s))


# Q138, asked of the cargo bay's traffic control: in at once while the bay is free or its freighter is still positioning (it
# gives way); next in line at the waiting spot while one is worked or pulling out.
func _go_in_or_wait(s: Station) -> void:
	var rules: CargoTraffic = services.traffic.cargo_rules if services.traffic != null else null
	if rules != null and rules.player_asks():
		if visit.state != CargoVisit.State.QUEUE:
			visit.enter(CargoVisit.State.QUEUE)
			_wait_keep_out = DockKeepOut.build(_keep_out_boxes(), wait_spot(s), services.docking.clear_m, services.docking.via_m)
		return
	if CargoVisit.on_lane(_local(s, _ship.global_position), _hold(s), _toward(s), DockingPlan.TURN_SHORT_M):
		visit.enter(CargoVisit.State.BACK_IN)  # already on the lane: straight in
	else:
		visit.enter(CargoVisit.State.APPROACH)


## The pilot's abort: the pods go home, the cargo state stays as it was and the controls come back at once. "" or why not.
func abort(reason: String = "aborted by the pilot") -> String:
	if visit == null:
		return "no cargo visit to abort"
	var working: bool = visit.state == CargoVisit.State.WORK
	visit.abort(reason)
	aborts += 1
	last_abort = reason
	if working and _cargo != null and is_instance_valid(_cargo) and not _cargo.restored:
		# The blocks moved stay; one in a grip goes back while the pilot has the ship again.
		StationCall.record_blocks(_ship, _cargo.abort())
		_cargo = null
	elif working:
		_put_look()
	_end()
	_say("%s: VISIT CALLED OFF, YOU HAVE CONTROL" % Station.CARGO_BAY_NAME)
	return ""


## Whether A may skip the autopilot's way to the hold point (Q136): while it flies there or backs in; the pods' work is not skipped.
func skip_offered() -> bool:
	return visit != null and (visit.state == CargoVisit.State.APPROACH or visit.state == CargoVisit.State.BACK_IN) \
			and station() != null and is_instance_valid(_ship)


## A's skip (Q136): the ship is put at rest at the hold point, stern to the bay as the autopilot would leave it, and the pods start.
func skip() -> void:
	if not skip_offered():
		return
	var s: Station = station()
	_ship.global_transform = Transform3D(Basis.looking_at(-(s.global_basis * _toward(s)), s.global_basis.y), s.to_global(_hold(s)))
	_ship.linear_velocity = services.world.anchored_velocity()
	_ship.angular_velocity = Vector3.ZERO
	_ship.reset_physics_interpolation()
	_start_work(s)


## Ends the player's visit whatever its stage (a respawn, the scene's own reset), as an abort.
func cancel_player(reason: String) -> void:
	if visit != null:
		abort(reason)


## The player's flight command while the autopilot has the ship, null with no visit.
func step_player(_delta: float) -> FlightCommand:
	var s: Station = station()
	if visit == null or s == null or not is_instance_valid(_ship):
		return null
	var xform: Transform3D = s.global_transform
	var velocity: Vector3 = _ship.linear_velocity - services.world.anchored_velocity()
	if visit.state == CargoVisit.State.QUEUE:  # to the waiting spot, and held there
		var spot: Vector3 = _wait_keep_out.next_target(_local(s, _ship.global_position))
		var via: float = 0.0 if spot.is_equal_approx(_wait_keep_out.goal) else services.docking.via_mps
		return DockAutopilot.approach(_ship.global_position, velocity, _ship.global_basis, xform * spot,
				services.docking.approach_mps, via, _capability)
	if visit.state == CargoVisit.State.APPROACH:
		var target: Vector3 = _keep_out.next_target(_local(s, _ship.global_position))
		var arrive: float = 0.0 if target.is_equal_approx(_keep_out.goal) else services.docking.via_mps
		return DockAutopilot.approach(_ship.global_position, velocity, _ship.global_basis, xform * target,
				services.docking.approach_mps, arrive, _capability)
	# Backing in, and held at the hold point while the pods work.
	return CargoVisit.back_in(_ship.global_position, velocity, _ship.global_basis, xform * _hold(s), xform.basis * _toward(s),
			xform.basis.y, DockingPlan.FREIGHTER_CRUISE_MPS, _capability)


## Where the camera looks while the autopilot flies the player (M10-T110, `AutopilotLook`): the cargo bay's mouth, a world point;
## null with no visit.
func autopilot_look_point() -> Variant:
	var s: Station = station()
	if visit == null or s == null:
		return null
	return s.global_transform * (s.hardpoints.cargo_bay["cargo_bay_entry"] as Vector3)


## The HUD's status line while a visit runs (its stage, the pods' progress and time left; above the abort's prompt); "" for none.
func visit_line() -> String:
	return status_text(visit) if visit != null else ""


## The visit's last word on the HUD's answer line for a few seconds after it ends; "" for none.
func notice_text() -> String:
	return _notice if _notice_left_s > 0.0 and visit == null else ""


## A completed visit: the cargo state flips, the pods have gone home, the ship is the pilot's again at the hold point.
func complete() -> void:
	var loaded: bool = visit.loading
	StationCall.record_loaded(_ship, loaded)
	visit.enter(CargoVisit.State.DONE)
	if loaded:
		loads += 1
	else:
		unloads += 1
	_put_look()
	var ship: Ship = _ship
	_end()
	_say("%s: CARGO %s, YOU HAVE CONTROL" % [Station.CARGO_BAY_NAME, "LOADED" if loaded else "UNLOADED"])
	cargo_changed.emit(ship, loaded)


## Puts the player at rest at the cargo bay's hold point (or, `out_m` > 0, that far out from it, off the lane's side, nose to the
## bay), stern to the bay as the traffic's freighters lie, and targets the bay. "" or why not.
func park(out_m: float = 0.0) -> String:
	var s: Station = station()
	if s == null or not services.player_alive:
		return "no station or no player"
	if visit != null:
		return "a cargo visit is under way"
	services.world.return_home()  # the station's rail first (M7-T71)
	var hold: Vector3 = _hold(s)
	var toward: Vector3 = _toward(s)
	var pose := Transform3D(Basis.looking_at(-(s.global_basis * toward), s.global_basis.y), s.to_global(hold))
	if out_m > 0.0:
		var at: Vector3 = s.to_global(hold + (-toward + Vector3.RIGHT).normalized() * out_m)
		pose = Transform3D(Basis.looking_at(s.global_position + s.global_basis * hold - at, s.global_basis.y), at)
	services.ship.reset_to(pose)
	services.ship.linear_velocity = services.world.rest_velocity()
	services.ship.angular_velocity = Vector3.ZERO
	_select_left_s = SELECT_RETRY_S
	_select_bay()
	return ""


# The bay's `cargo` interaction starts the visit, for cargo vessels only and with the docking request's hold: other hulls see no
# prompt.
func _wire(s: Station) -> void:
	_wired = s
	var interaction: TargetInteraction = _interaction()
	if interaction == null:
		return
	interaction.action = start_player
	interaction.offered = func() -> bool: return is_vessel() and visit == null
	interaction.hold_s = 0.0


func _interaction() -> TargetInteraction:
	if _wired == null or not is_instance_valid(_wired) or _wired.cargo_bay == null or _wired.cargo_bay.targetable == null:
		return null
	return _wired.cargo_bay.targetable.interaction


# The visit's stages: on to the lane, backed in, the pods' work, done.
func _step_visit(s: Station, delta: float) -> void:
	if not services.player_alive or services.ship != _ship or not is_instance_valid(_ship) or s == null:
		abort("the ship is lost" if not services.player_alive else "the ship changed")
		return
	visit.held = _cargo != null and is_instance_valid(_cargo) and _cargo.held_up()
	visit.raided = _cargo != null and is_instance_valid(_cargo) and _cargo.raided()
	visit.advance(delta)
	var local: Vector3 = _local(s, _ship.global_position)
	var local_velocity: Vector3 = s.global_basis.inverse() * (_ship.linear_velocity - services.world.anchored_velocity())
	if (visit.state == CargoVisit.State.APPROACH or visit.state == CargoVisit.State.BACK_IN) and services.traffic != null:
		services.traffic.cargo_rules.give_way_to_player()  # one that came onto the lane meanwhile gives way too
	match visit.state:
		CargoVisit.State.QUEUE:
			_go_in_or_wait(s)
		CargoVisit.State.APPROACH:
			if CargoVisit.at_turn(local, local_velocity, _turn(s)):
				visit.enter(CargoVisit.State.BACK_IN)
		CargoVisit.State.BACK_IN:
			var to_station: Basis = s.global_basis.inverse()
			if CargoVisit.at_hold(local, local_velocity, to_station * -_ship.global_basis.z, to_station * _ship.global_basis.y,
					_hold(s), -_toward(s), Vector3.UP):
				_start_work(s)
		CargoVisit.State.WORK:
			if _pods_done or (visit.timed_out() and (time_override_s > 0.0 or _cargo == null)):
				complete()
			elif visit.overdue():
				push_warning("CargoBayHost: the cargo pods are not done %.0f s past the work's time; the visit ends without them"
						% CargoVisit.LATE_S)
				complete()


# The station's cargo pods come for the ship's cargo, as for a traffic freighter of its hull (the Bokmai's pods too, M10-T97).
func _start_work(s: Station) -> void:
	visit.enter(CargoVisit.State.WORK)
	_pods_done = false
	var old: FreighterCargo = _look_of(_ship)
	if old != null:
		old.restore()
	_cargo = FreighterCargo.attach_blocks(_ship, StationCall.blocks_on(_ship), visit.loading)
	if _cargo == null:
		return
	var why: String = _cargo.start(s, false, StationCall.blocks_to_move(_ship))
	if not why.is_empty():
		push_warning("CargoBayHost: the cargo pods stay home: %s" % why)
		_cargo.restore()
		_cargo = null
		return
	_cargo.finished.connect(func() -> void: _pods_done = true)


# Gives the ship back to the pilot: the controls, its assist as it was.
func _end() -> void:
	if is_instance_valid(_ship):
		_ship.assist_on = _assist_was
	last_visit = visit
	visit = null
	_ship = null  # nothing of the old ship's is kept: a change of ship or a respawn starts clean
	_cargo = null
	_pods_done = false


# The ship's look after the pods' work or an abort: the pods still out go home and the hull shows its cargo state.
func _put_look() -> void:
	if _cargo != null and is_instance_valid(_cargo) and not _cargo.restored:
		_cargo.restore()
	_cargo = null
	if is_instance_valid(_ship):
		StationCall.show(_ship)


static func _look_of(ship: Ship) -> FreighterCargo:
	for child: Node in ship.get_children():
		if child is FreighterCargo and not (child as FreighterCargo).restored:
			return child
	return null


func _local(s: Station, world_point: Vector3) -> Vector3:
	return s.global_transform.affine_inverse() * world_point


func _hold(s: Station) -> Vector3:
	return s.hardpoints.cargo_bay["cargo_bay_hold"]


# Into the bay along the lane, in the station's frame.
func _toward(s: Station) -> Vector3:
	return (s.hardpoints.cargo_bay["cargo_bay_hold_forward"] as Vector3).normalized()


# Where the traffic's freighters turn their stern to the bay (`DockingPlan`).
func _turn(s: Station) -> Vector3:
	return _hold(s) - _toward(s) * DockingPlan.TURN_SHORT_M


# The station's solids the docking autopilot flies round (`data/station/docking.json`'s `keep_out`).
static func _keep_out_boxes() -> Array[AABB]:
	if _boxes.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DockingDirector.DATA_PATH)) \
				if FileAccess.file_exists(DockingDirector.DATA_PATH) else null
		_boxes = DockKeepOut.boxes_from((parsed as Dictionary).get("keep_out") if parsed is Dictionary else null)
	return _boxes


func _say(line: String) -> void:
	_notice = line
	_notice_left_s = NOTICE_S


func _select_bay() -> bool:
	var s: Station = station()
	if s == null or services.ship == null:
		return false
	return services.ship.targeting.selected_id() == s.cargo_bay.targetable.get_instance_id() \
			or services.ship.targeting.select_id(s.cargo_bay.targetable.get_instance_id())


# --- console -----------------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"vessel": {"get": is_vessel, "doc": "The player's hull is a cargo vessel (the Saturns, the Bokmai)"},
		&"call": {"get": func() -> String: return StationCall.kind_name(services.player_type()) if services != null else "none",
				"doc": "How the player's hull calls at the station: docking_bay, cargo_bay or standoff"},
		&"loaded": {"get": is_loaded, "doc": "The player's ship carries cargo (loaded until every block is off, empty until every block is on)"},
		&"blocks_on": {"get": func() -> int: return StationCall.blocks_on(services.ship).size() if services != null else 0,
				"doc": "Cargo blocks on the player's ship now"},
		&"blocks_total": {"get": func() -> int: return StationCall.blocks_total(services.ship) if services != null else 0,
				"doc": "Cargo blocks its hull carries when full"},
		&"offered": {"get": offered, "doc": "A short hold of X starts a cargo visit now (the bay targeted, within reach)"},
		&"hold_s": {"get": func() -> float: return hold_s() if is_vessel() else 0.0, "unit": "s",
				"doc": "How long the pods' next load or unload takes (the traffic's own time for the hull)"},
		&"state": {"get": func() -> String: return visit.state_name() if visit != null else "none",
				"doc": "The visit's stage: queue (next in line at the waiting spot), approach, back_in, work, or none"},
		&"bay": {"get": func() -> String: return CargoTraffic.phase_name(bay_phase()),
				"doc": "The traffic's freighter on the cargo lane: free, positioning (gives way to the player), working or leaving (the player waits in line)"},
		&"queue": {"get": queue_text, "doc": "The cargo bay's line: who is at the bay, who waits (the player next in line, a freighter giving way)"},
		&"to_spot_m": {"get": _to_spot_m, "unit": "m", "doc": "From the player to the cargo bay's waiting spot beside the lane"},
		&"to_hold_m": {"get": _to_hold_m, "unit": "m", "doc": "From the player to the cargo bay's hold point"},
		&"progress": {"get": progress, "doc": "How far the pods' work has run, 0..1"},
		&"seconds_left": {"get": func() -> float: return visit.seconds_left() if visit != null else 0.0, "unit": "s",
				"doc": "The pods' work left"},
		&"loads": {"get": func() -> int: return loads, "doc": "Loads completed"},
		&"unloads": {"get": func() -> int: return unloads, "doc": "Unloads completed"},
		&"aborts": {"get": func() -> int: return aborts, "doc": "Visits aborted (nothing changed)"},
		&"last_abort": {"get": func() -> String: return last_abort if aborts > 0 else "none",
				"doc": "Why the last visit was aborted"},
		&"standoff_m": {"get": _standoff_m, "unit": "m",
				"doc": "From the player to the nearest standoff spot for oversize hulls (StandoffArea)"},
		&"in_standoff": {"get": func() -> bool: return _standoff_m() <= StandoffArea.station().room_m,
				"doc": "The player is within a standoff spot's room"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"Cargo at the cargo bay (M10-T101, Q127): status (with the bay's line), park [m] (at rest at the bay's hold point, or m out off the lane's side, the bay targeted), start (as the short hold: the autopilot takes the ship in, or to the waiting spot next in line while a freighter is worked there, Q138), abort (as the abort's hold), load / unload (set the cargo state), time [s] (the pods' work this long; 0 = the traffic's time)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"), ConsoleArg.float_optional(&"value", null, 0.0, 3600.0)] \
					as Array[ConsoleArg]), _cmd_cargo, self)


## The cargo bay's line for `cargo status`: the traffic's freighters there, and the player's place.
func queue_text() -> String:
	var ships: String = services.traffic.cargo_bay_ships() if services != null and services.traffic != null else "none"
	var player: String = "none"
	if visit != null:
		player = "next in line" if visit.state == CargoVisit.State.QUEUE else "at the bay (%s)" % visit.state_name()
	return "bay %s; freighters: %s; player: %s" % [CargoTraffic.phase_name(bay_phase()), ships, player]


func _to_spot_m() -> float:
	var s: Station = station()
	if s == null or services.ship == null:
		return INF
	return services.ship.global_position.distance_to(s.to_global(wait_spot(s)))


func _to_hold_m() -> float:
	var s: Station = station()
	if s == null or services.ship == null:
		return INF
	return services.ship.global_position.distance_to(s.to_global(_hold(s)))


func _standoff_m() -> float:
	var s: Station = station()
	if s == null or services.ship == null:
		return INF
	return StandoffArea.station().distance_to(s.to_local(services.ship.global_position))


func _cmd_cargo(args: Dictionary) -> ConsoleResult:
	var value: float = float(args[&"value"]) if args[&"value"] != null else 0.0
	match StringName(args[&"action"]):
		&"park":
			var why: String = park(value)
			return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("parked at the cargo bay's hold point")
		&"start":
			var why: String = start_player()
			return ConsoleResult.failure(why) if not why.is_empty() \
					else ConsoleResult.line("cargo visit started (%s)" % visit.describe())
		&"abort":
			var why: String = abort()
			return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("cargo visit aborted")
		&"load", &"unload":
			if services.ship == null:
				return ConsoleResult.failure("no player ship")
			if visit != null:
				return ConsoleResult.failure("a cargo visit is under way")
			StationCall.set_loaded(services.ship, StringName(args[&"action"]) == &"load")
			return ConsoleResult.line("cargo %s" % ("loaded" if is_loaded() else "empty"))
		&"time":
			time_override_s = value
			return ConsoleResult.line("the pods' work takes %s" % ("%.1f s" % time_override_s if time_override_s > 0.0 else "the traffic's time"))
	return ConsoleResult.line("%s: %s, cargo %s (blocks %d/%d on), %s; work %.1f s; visit %s; loads %d, unloads %d, aborts %d; %s" % [
			services.player_type(), StationCall.kind_name(services.player_type()), "loaded" if is_loaded() else "empty",
			StationCall.blocks_on(services.ship).size(), StationCall.blocks_total(services.ship),
			"offered" if offered() else "not offered", hold_s() if is_vessel() else 0.0,
			visit.describe() if visit != null else "none", loads, unloads, aborts, queue_text()])
