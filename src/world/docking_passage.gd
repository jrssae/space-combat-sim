class_name DockingPassage
extends RefCounted
## The ships docking and their way through the bay: the visit list, the lane through the inner doors, the stay behind them
## (out of play, the repair clock running), the relaunch from a Cobra bay or back out of the docking bay, and the end of a
## visit, which gives each ship back to whoever flew it. One fighter at a time has the tunnel, with the station's traffic.
##
## A ship inside the station is hidden, touches nothing and is unavailable to everyone outside, held in the void behind the
## doors at rest against the station.

## Why a docking ended when the station lost power.
const POWER_LOST: String = "the station lost power"
## A fighter through the inner doors waits at most this long for them to shut behind it, seconds.
const DOORS_WAIT_S: float = 20.0

# One entry a ship: {visit, combatant, kept, reach, key, brain, docker, stage, place, wing, retry_in_s}.
var entries: Array[Dictionary] = []
## Visits begun, which seeds each docking pilot.
var started: int = 0
var docked_count: int = 0
var relaunched_count: int = 0
## Recalled fighters that docked and stayed inside.
var stowed_count: int = 0
## The latest visit that ended, for the console and the tests.
var last_visit: DockVisit = null

var _services: GameServices = null
var _tuning: DockingTuning = null
var _lane: DockingLane = null
var _camera: DockingCamera = null
var _wing_clear: DockingWingClear = null
var _say: Callable
var _player_docked: Signal
var _player_repaired: Signal
var _player_relaunched: Signal
var _wingman_docked: Signal
var _wingman_rejoined: Signal
## Who has the bay: the docking director's `BayTraffic`.
var bay_rules: BayTraffic = null


func _init(services: GameServices, tuning: DockingTuning, lane: DockingLane, camera: DockingCamera,
		wing_clear: DockingWingClear, say: Callable) -> void:
	_services = services
	_tuning = tuning
	_lane = lane
	_camera = camera
	_wing_clear = wing_clear
	_say = say


## The visits' signals, emitted where each step happens.
func signals(player_docked: Signal, player_repaired: Signal, player_relaunched: Signal, wingman_docked: Signal,
		wingman_rejoined: Signal) -> void:
	_player_docked = player_docked
	_player_repaired = player_repaired
	_player_relaunched = player_relaunched
	_wingman_docked = wingman_docked
	_wingman_rejoined = wingman_rejoined


# --- the visit list ------------------------------------------------------------------------------------------------------


func new_entry(visit: DockVisit, c: Combatant) -> Dictionary:
	return {"visit": visit, "combatant": c, "kept": {}, "reach": StationAirlock.hull_reach(c.ship),
			"key": c.ship.get_instance_id(), "retry_in_s": 0.0}


func player_entry() -> Dictionary:
	for entry: Dictionary in entries:
		if (entry["visit"] as DockVisit).is_player:
			return entry
	return {}


func entry_named(ship_name: String) -> Dictionary:
	for entry: Dictionary in entries:
		if (entry["visit"] as DockVisit).ship_name.to_lower() == ship_name.to_lower():
			return entry
	return {}


## A fighter is on the lane or through the doors, or the player flies out of the bay: the station's traffic starts nothing in the
## bay meanwhile.
func holds_bay() -> bool:
	for entry: Dictionary in entries:
		var state: DockVisit.State = (entry["visit"] as DockVisit).state
		if state == DockVisit.State.LANE or state == DockVisit.State.INSIDE or state == DockVisit.State.UNDOCK:
			return true
	return false


## The player is on its way in: a wingman still at its waiting point lets it take the lane first (`BayTraffic`).
func player_goes_first() -> bool:
	return bay_rules.player_goes_first()


## Whether someone else has the tunnel (`BayTraffic.bay_taken`).
func bay_taken(entry: Dictionary) -> bool:
	return bay_rules.bay_taken(entry)


func let_doors_go(entry: Dictionary, s: Station) -> void:
	if s != null and s.airlock != null:
		s.airlock.doors.release(entry["key"])


## The wing `c` flies in, or null.
func wing_of(c: Combatant) -> Wing:
	if _services.wings == null:
		return null
	for wing: Wing in _services.wings.wings:
		if wing.slot_of(c) > 0:
			return wing
	return null


## The player's hull leaves by the docking bay rather than a Cobra bay: it is no Starfury or Thunderbolt and it fits.
func leaves_by_bay(entry: Dictionary) -> bool:
	return (entry["visit"] as DockVisit).is_player and DockingBayFit.launch_of(_services.player_type()) == DockingBayFit.Launch.DOCKING_BAY


## The player waits inside to fly out of the bay: the traffic starts nothing in it meanwhile.
func waits_to_undock(entry: Dictionary) -> bool:
	return (entry["visit"] as DockVisit).state == DockVisit.State.RELAUNCH and leaves_by_bay(entry)


# --- through the bay -----------------------------------------------------------------------------------------------------


## A fighter on the lane: sheltered once in the void, the inner doors asked ahead of it and let go behind it, docked when they
## have shut.
func fly_in(entry: Dictionary, s: Station, local: Vector3) -> void:
	var visit: DockVisit = entry["visit"]
	var c: Combatant = entry["combatant"]
	var lock: StationAirlock = s.airlock
	if lock == null:
		if local.distance_to(_lane.plan.airlock) < 25.0:
			dock_now(entry)
		return
	c.ship.inside_station = lock.holds(local)
	var depth: float = lock.depth_of(local)
	var reach: Vector2 = entry["reach"]
	if visit.state == DockVisit.State.LANE:
		if depth + reach.x > -lock.ask_ahead_m:
			lock.doors.ask(entry["key"])
		if depth - reach.y > lock.clear_m:
			lock.doors.release(entry["key"])
			visit.enter(DockVisit.State.INSIDE)
	elif lock.doors.is_shut() or visit.state_s > DOORS_WAIT_S:
		dock_now(entry)


## The ship leaves play behind the inner doors and its repair clock starts.
func dock_now(entry: Dictionary) -> void:
	var visit: DockVisit = entry["visit"]
	var c: Combatant = entry["combatant"]
	var s: Station = _lane.station()
	let_doors_go(entry, s)
	var hull: float = c.damageable.hull.fraction() if c.damageable != null else 1.0
	take_out(entry)
	visit.begin_repair(_tuning.repair.time_s(visit.is_player), hull)
	if visit.is_player and visit.repair_s > 0.0:
		_camera.to_stage(&"wait")  # inside: the bay until the launch (none when the repair is at once)
	docked_count += 1
	if not visit.is_player and visit.why == DockVisit.WHY_RECALL:
		_wingman_docked.emit(visit.ship_name)
		stow(entry)
		return
	if visit.is_player:
		_player_docked.emit()
	else:
		var wing: Wing = wing_of(c)
		if wing != null:
			wing.set_away(c, true)
		c.driver.in_passage = true  # nobody flies it while it is inside
		_wingman_docked.emit(visit.ship_name)
	hold(c.ship, s)
	if visit.repair_s <= 0.0 and s != null:
		keep_away(entry, s, 0.0)  # no wait (the player): repaired on the way through, straight to a Cobra bay


## A recalled fighter is home for good: it leaves its wing, which counts nobody lost, is made ready to launch again
## (`LaunchWings.came_home`) and goes back to its pool, whole.
func stow(entry: Dictionary) -> void:
	var c: Combatant = entry["combatant"]
	var visit: DockVisit = entry["visit"]
	var own: Wing = wing_of(c)
	visit.enter(DockVisit.State.DONE)
	bring_back(entry)
	_drop(entry)
	stowed_count += 1
	if own != null:
		_services.wings.leave(own, c)
	if _services.launches != null:
		_services.launches.wings.came_home(entry["wing"])
	if own != null and own.leader != null and own.leader.is_player:
		_say.call("%s DOCKED" % visit.ship_name)
	elif not String(entry["wing"]).is_empty() and recalled(entry["wing"]) == 0:
		_say.call("%s WING DOCKED" % String(entry["wing"]).to_upper())
	if is_instance_valid(c):
		_services.ships.release(c)


## How many recalled fighters of wing `wing` (lower case) are still on their way in; with `loose`, only those that fly in no wing any more.
func recalled(wing: String, loose: bool = false) -> int:
	var n: int = 0
	for entry: Dictionary in entries:
		if _is_recall(entry) and entry["wing"] == wing and not (loose and wing_of(entry["combatant"]) != null):
			n += 1
	return n


## Whether `c` flies home on a recall.
func is_recalled(c: Combatant) -> bool:
	return entries.any(func(entry: Dictionary) -> bool: return is_same(entry["combatant"], c) and _is_recall(entry))


static func _is_recall(entry: Dictionary) -> bool:
	return (entry["visit"] as DockVisit).why == DockVisit.WHY_RECALL


## A ship inside the station: held in the void while its repair runs, then sent to a Cobra bay.
func keep_away(entry: Dictionary, s: Station, delta: float) -> void:
	var visit: DockVisit = entry["visit"]
	var c: Combatant = entry["combatant"]
	hold(c.ship, s)
	if visit.state == DockVisit.State.REPAIR:
		if not visit.repair_tick(delta):
			return
		_restore(c)
		visit.enter(DockVisit.State.RELAUNCH)
		entry["retry_in_s"] = 0.0
		if visit.is_player:
			_player_repaired.emit()
	entry["retry_in_s"] = float(entry["retry_in_s"]) - delta
	if float(entry["retry_in_s"]) > 0.0:
		return
	entry["retry_in_s"] = _tuning.retry_s
	if not visit.is_player and _services.own_ship != null and _services.own_ship.launches.keeps_aboard(entry["combatant"]):
		stow(entry)
	elif _relaunch(entry):
		if visit.state != DockVisit.State.UNDOCK:
			visit.enter(DockVisit.State.LAUNCHING)
	elif visit.state_s > _tuning.give_up_s:
		_put_outside(entry, s)


# Hands the ship to a Cobra bay's launch: the arm the data names (in free flight the player's wing's own), or the next one that is
# not launching. False when none takes it now.
func _relaunch(entry: Dictionary) -> bool:
	var launches: LaunchDirector = _services.launches
	if launches == null or launches.station() == null:
		return false
	var c: Combatant = entry["combatant"]
	var visit: DockVisit = entry["visit"]
	if leaves_by_bay(entry):
		return _undock_player(entry)
	var arms := PackedStringArray([_services.launch_arm(_tuning.relaunch_wing) if visit.is_player else _tuning.relaunch_wing])
	for wing: String in LaunchDirector.WINGS:
		if not arms.has(wing):
			arms.append(wing)
	for wing: String in arms:
		if launches.is_launching(wing):
			continue
		bring_back(entry)
		if not visit.is_player:
			c.driver.in_passage = false
		var why: String = launches.launch_player(wing, _tuning.relaunch_door, false, true) if visit.is_player \
				else launches.launch_ships(wing, _tuning.relaunch_door, [c] as Array[Combatant])
		if why.is_empty():
			return true
		# The launch refused it: inside again until the next try.
		take_out(entry)
		if not visit.is_player:
			c.driver.in_passage = true
	return false


# No Cobra bay took the ship in time: it is let out off the bow instead, at rest, so nobody stays inside for good.
func _put_outside(entry: Dictionary, s: Station) -> void:
	_let_out(entry, s)
	push_warning("DockingDirector: no bay launched %s; released off the bow" % (entry["combatant"] as Combatant).display_name)
	finish(entry)


# The ship comes back into play in the void, nose out and turning with the drum, and asks the inner doors open. False while
# another ship has the tunnel or the doors are not yet shut.
func _undock_player(entry: Dictionary) -> bool:
	var s: Station = _lane.station()
	var plan: DockingPlan = _lane.plan
	if s == null or plan == null or bay_taken(entry) or (s.airlock != null and not s.airlock.doors.is_shut()):
		return false  # loaded behind the doors only while they are shut
	if not _lane.is_way_out_open(s):
		if not entry.has("blocked"):
			entry["blocked"] = true
			_say.call("%s: HOLD, THE WAY OUT IS BLOCKED" % Station.DOCKING_BAY_NAME)
		return false
	var c: Combatant = entry["combatant"]
	var xform: Transform3D = s.global_transform
	var lock: StationAirlock = s.airlock
	var up: Vector3 = _lane.opening_up(s)
	var at: Transform3D = Transform3D(Basis.looking_at(-(xform.basis * _lane.axis()), up), xform * plan.airlock)
	if lock != null:
		at = DockingBayLaunch.start_pose(xform * plan.airlock, xform * lock.doors_at, xform.basis * lock.axis, lock.void_depth_m,
				entry["reach"], up)
	bring_back(entry)
	c.ship.global_transform = at
	c.ship.linear_velocity = _services.world.anchored_velocity()
	c.ship.angular_velocity = _lane.spin_world(s)
	c.ship.inside_station = true
	c.ship.reset_physics_interpolation()
	(entry["visit"] as DockVisit).enter(DockVisit.State.UNDOCK)
	if lock != null:
		lock.doors.ask(entry["key"])
	_camera.depart_stage(&"undock")
	return true


## The station lost power: no docking goes on. A ship still flying in is its pilot's again where it is; one through the doors
## or inside, which no bay can launch now, is let out off the bow. A launch already under way is the launches' to finish.
func abort_unpowered(s: Station) -> void:
	for entry: Dictionary in entries.duplicate():
		var visit: DockVisit = entry["visit"]
		var c: Combatant = entry["combatant"]
		var alive: bool = is_instance_valid(c) and is_instance_valid(c.ship)
		match visit.state:
			DockVisit.State.APPROACH, DockVisit.State.LANE:
				end(entry, POWER_LOST)
			DockVisit.State.INSIDE, DockVisit.State.REPAIR, DockVisit.State.RELAUNCH, DockVisit.State.UNDOCK:
				if alive and _lane.plan != null:
					_let_out(entry, s)
				if alive and not visit.is_player and c.driver != null:
					c.driver.in_passage = false  # its pilot flies it again
				end(entry, POWER_LOST)
			_:
				continue
		if visit.is_player:
			_say.call("%s: NO POWER, DOCKING CALLED OFF" % Station.DOCKING_BAY_NAME)


## The visit is over with the ship flying again: the player has the controls, a wingman its own pilot and its slot.
func finish(entry: Dictionary) -> void:
	var visit: DockVisit = entry["visit"]
	visit.enter(DockVisit.State.DONE)
	relaunched_count += 1
	_drop(entry)
	var s: Station = _lane.station()
	var out := entry["combatant"] as Combatant
	if visit.is_player and s != null and s.docking_bay != null and out != null and is_instance_valid(out.ship):
		out.ship.targeting.let_go_of(s.docking_bay.targetable)  # auto-track would turn it about to the bay it has just left
	if visit.is_player and visit.why != DockVisit.WHY_START:  # a free-flight start repaired nothing
		_player_relaunched.emit()
	else:
		_wingman_rejoined.emit(visit.ship_name)


## Calls a visit off: the doors are let go, a ship inside is brought back where it stands, and everyone gets their ship back.
func end(entry: Dictionary, reason: String) -> void:
	var visit: DockVisit = entry["visit"]
	visit.cancel(reason)
	let_doors_go(entry, _lane.station())
	var c: Combatant = entry["combatant"]
	if is_instance_valid(c) and is_instance_valid(c.ship):
		bring_back(entry)
		if not visit.is_player or _services.player_alive:
			c.ship.inside_station = false
	_drop(entry)
	if visit.why == DockVisit.WHY_RECALL and not visit.is_player and is_instance_valid(c) and wing_of(c) == null \
			and not String(entry["wing"]).is_empty() and WingDirector.is_in_play(c):
		# Its flight broke up at the recall: it flies with its wing's others again.
		var led: Wing = _services.launches.wings.led_by_player(entry["wing"]) if _services.launches != null else null
		_services.wings.take_place(_services.wings.next_flight_place(entry["wing"], 2 if led != null else 1, c.home), c)


# Takes the entry off the list and gives the ship back to whoever flew it.
func _drop(entry: Dictionary) -> void:
	var visit: DockVisit = entry["visit"]
	var c: Combatant = entry["combatant"]
	entries.erase(entry)
	last_visit = visit
	if visit.is_player:
		if entry.get("fold") != null and is_instance_valid(entry["fold"]):
			(entry["fold"] as WingFoldNode).set_folded(false)
		if _services.player_alive and is_instance_valid(_services.ship):
			_services.ship.assist_on = bool(entry.get("assist", true))
		_camera.stop_shots()
		_camera.detach_light()
		_services.adapter.resync_edges(_services.input_source)
		_wing_clear.call_wing_back()
		return
	if not is_instance_valid(c) or not is_instance_valid(c.ship):
		return
	var wing: Wing = wing_of(c)
	if wing != null:
		wing.set_away(c, false)
		wing.set_docking(c, false)
	if c.driver != null and c.driver.brain == entry["docker"]:
		c.driver.brain = entry["brain"]  # its own pilot again: the wing briefs it at the next refresh
		c.ship.tier_exempt = bool(entry.get("exempt", false))


# --- a ship out of play --------------------------------------------------------------------------------------------------


## Hidden, touching nothing, unavailable to everyone outside: the state of a ship inside the station.
func take_out(entry: Dictionary) -> void:
	var ship: Ship = (entry["combatant"] as Combatant).ship
	if not (entry["kept"] as Dictionary).is_empty():
		return
	entry["kept"] = {"layer": ship.collision_layer, "mask": ship.collision_mask}
	ship.collision_layer = 0
	ship.collision_mask = 0
	ship.custom_integrator = true
	ship.clamped = true
	ship.visible = false
	ship.inside_station = true
	ship.set_flight_command(FlightCommand.new())
	ship.set_combat_command(CombatCommand.let_go())


## Back in play as it was before `take_out`.
func bring_back(entry: Dictionary) -> void:
	var c: Combatant = entry["combatant"]
	var kept: Dictionary = entry["kept"]
	if kept.is_empty() or not is_instance_valid(c.ship):
		return
	c.ship.collision_layer = int(kept["layer"])
	c.ship.collision_mask = int(kept["mask"])
	c.ship.custom_integrator = false
	c.ship.clamped = false
	c.ship.visible = true
	c.ship.inside_station = false
	entry["kept"] = {}


## Where a docked ship waits: in the void behind the doors, at rest against the station.
func hold(ship: Ship, s: Station) -> void:
	if s == null or _lane.plan == null:
		return
	ship.global_transform = Transform3D(s.global_basis.orthonormalized(), s.global_transform * _lane.plan.airlock)
	ship.linear_velocity = _services.world.anchored_velocity()
	ship.angular_velocity = Vector3.ZERO


# The repair: a whole hull, charged guns, full missile racks and a full tank.
static func _restore(c: Combatant) -> void:
	if c.damageable != null:
		c.damageable.restore()
	c.rearm(false)
	MissileRack.docked(c.ship)
	c.ship.get_fuel_tank().refuel()
	if c.thrusters != null:
		c.thrusters.reset()


# Back in play at the lane's far end, at rest and facing away from the bay.
func _let_out(entry: Dictionary, s: Station) -> void:
	var c: Combatant = entry["combatant"]
	bring_back(entry)
	var far: Vector3 = _lane.plan.dock_in[0]["at"]
	var out: Vector3 = -_lane.axis()
	c.ship.global_transform = Transform3D(Basis.looking_at(s.global_basis * out, s.global_basis.y), s.global_transform * far)
	c.ship.linear_velocity = _services.world.anchored_velocity()
	c.ship.angular_velocity = Vector3.ZERO
	c.ship.reset_physics_interpolation()
