class_name ShipDock
extends Node3D
## A capital ship's docking collars (M10-T53, Q84): small craft with a lock of their own (the crew shuttle's stern hatch) fly
## to a collar, back onto it, ride mated with the ship and leave again. A child of every `CapitalShip` whose hull has
## `docking_ports`; M8-T06's docking autopilot and keep-out fly the craft, in the hull's frame instead of the station's.
##
## A visit (`DockVisit`): **approach** round the hull's keep-out boxes to the start of the collar's lane, **lane** (the craft
## turns as it will lie mated, nose out, and backs down the collar's axis), **inside** (mated: held on the collar, moving with
## the ship), **launching** (out along the lane until it is let go). An AI craft's pilot is held for the whole visit and the
## dock commands its ship; the player's command comes from `command_for` through `ShipDocks.step_player`.
##
## The ship holds station while craft dock (Q84): no visit starts while it is under way, without power or lost.
##
## A bay that takes visitors (the Asimov's shuttle bay, stage 2) adds its berths to the collars as places: a craft the berth
## is for (the crew shuttle, the Kestrel with its wings folded) backs down the berth's own lane through the mouth and rests
## on the deck. The berths are the hangar's cradles (`CapitalHangar`, which flies the ship's own craft): the dock asks it
## for a free one, keeps it while the visitor is there, and has the door open while one passes the mouth, one at a time.
## The dock's traffic control (`traffic`, its rules `BerthTraffic`) decides who goes: a visit asked for a place that is taken
## holds at a waiting spot off the place's lane until it frees, in the order asked, the player first over an AI visitor still
## approaching (Q142). A berth for visitors alone (the Asimov's third) takes any craft that fits the bay's mouth (`BayMouthFit`),
## whether the ship's own are aboard or not; a craft with a berth of its own type goes there first while that is free.
## Console: `shipdock`, provider `ship_docks` (`ShipDocks`).

## `craft` is mated on collar `port`.
signal docked(craft: Ship, port: int)
## `craft` left collar `port` and flies on its own again.
signal undocked(craft: Ship, port: int)
## `craft`'s visit ended before it mated (cancelled, timed out, lost).
signal gave_up(craft: Ship, reason: String)

const NODE_NAME: StringName = &"ShipDock"
const GROUP: StringName = &"ship_docks"
const LABEL_DOCK: String = "DOCK"

var ship: CapitalShip = null
var ports: ShipDockPorts = ShipDockPorts.new()
var options: Dictionary = {}
## The place the player targets to dock (HOLD X), ahead of the collars; null on a hull with a bay only.
var nav: NavPoint = null
## The place the player targets to dock in the shuttle bay, ahead of its mouth; null without one.
var bay_nav: NavPoint = null
## Counts so far, for tests and the console.
var dockings: int = 0
var undockings: int = 0
var given_up: int = 0
## Its own cost so far: ticks with a visit and their time, us (a readout).
var ticks: int = 0
var tick_us: float = 0.0
## Who goes to which place, and who waits (`BerthTraffic`); a child of the dock.
var traffic: TrafficControl = null
var rules: BerthTraffic = null
## The collars that move, and letting go of craft when the ship has to go.
var collars: DockCollars = null

# Each {visit, craft, port, lock, mate, capability, cautious, way, driver, tier_exempt, assist, excepted, waiting, named},
# and for a berth {berth, fold, passing, turned_back}. A waiting visit has no place yet: `port` is the place it waits for,
# `way` leads to its waiting spot.
var _entries: Array[Dictionary] = []


## A dock for `capital` from its hull's collars and its visitors' berths; null when it has none. Call before it enters the tree.
static func make(capital: CapitalShip) -> ShipDock:
	var found: ShipDockPorts = ShipDockPorts.of(capital.hardpoints())
	found.add_berths(capital.hardpoints(), BayBerths.of(capital.hardpoints(), HangarRules.options(capital.type_id)))
	if found.count() == 0:
		return null
	var dock := ShipDock.new()
	dock.name = NODE_NAME
	dock.ship = capital
	dock.ports = found
	dock.options = ShipDockRules.options(capital.type_id)
	dock.rules = BerthTraffic.new(dock)
	dock.collars = DockCollars.new(dock)
	return dock


## The dock of `capital`, or null.
static func of(capital: Node) -> ShipDock:
	return capital.get_node_or_null(NodePath(NODE_NAME)) as ShipDock if capital != null else null


## A craft's own lock (`ShipDockPorts.craft_port` of its hardpoints), empty when its hull has none.
static func lock_of(craft: Ship) -> Dictionary:
	if craft == null or craft.spec == null:
		return {}
	var loaded: Hardpoints = Hardpoints.load_file(craft.spec.hardpoints_path())
	return ShipDockPorts.craft_port(loaded.raw) if loaded != null and loaded.valid else {}


func _ready() -> void:
	add_to_group(GROUP)
	set_physics_process(false)
	var hull: Damageable = Damageable.of(ship)
	if hull != null:
		hull.destroyed.connect(_on_hull_destroyed)
	ShipDockNav.add_points(self, _player_action)
	traffic = TrafficControl.new(rules, "%s docking" % ship.targetable.display_name)
	add_child(traffic)


# --- asking --------------------------------------------------------------------------------------------------------------


## Whether place `port` is kept for a craft (on its way, mated or leaving; not one waiting for it); a berth also while the
## hangar uses it or its own craft leave no room.
func is_taken(port: int) -> bool:
	for entry: Dictionary in _entries:
		if int(entry["port"]) == port and not bool(entry["waiting"]):
			return true
	var hangar: CapitalHangar = CapitalHangar.of(ship) if ports.is_berth(port) else null
	return hangar != null and not hangar.free_for_visitor(ports.cradles[port])


## Free collars.
func free_count() -> int:
	var n: int = 0
	for i: int in ports.collar_count():
		n += 0 if is_taken(i) else 1
	return n


## Free berths in the shuttle bay.
func free_berths() -> int:
	var n: int = 0
	for i: int in range(ports.collar_count(), ports.count()):
		n += 0 if is_taken(i) else 1
	return n


## The free place a craft of `type` goes to when none is named: the nearest free collar to `local` (the hull's frame) when
## it has a lock, else its berth, the visitors' last. -1 when there is none.
func place_for(type: String, has_lock: bool, local: Vector3) -> int:
	return ports.place_for(type, has_lock, local, _taken())


func _taken() -> Array[bool]:
	var taken: Array[bool] = []
	for i: int in ports.count():
		taken.append(is_taken(i))
	return taken


## The place called `place_name` for a craft of `type`: a collar's or a berth's own name, or "bay" for the berth that takes it,
## one that is free first. -1 when there is none.
func place_named(place_name: String, type: String) -> int:
	return ports.berth_for(type, _taken()) if place_name.to_lower() == ShipDockPorts.BAY else ports.index_of(place_name)


## Why `place_named` found no place for a craft of `type`.
func no_place_text(place_name: String, type: String) -> String:
	if place_name.to_lower() == ShipDockPorts.BAY and ports.has_visitors_berth():
		return BayMouthFit.refusal(type)
	return "%s has no place '%s' for a %s (%s)" % [ship.targetable.display_name, place_name, type, ", ".join(ports.names)]


## Craft mated now.
func docked_count() -> int:
	var n: int = 0
	for entry: Dictionary in _entries:
		n += 1 if (entry["visit"] as DockVisit).state == DockVisit.State.INSIDE else 0
	return n


## Whether any craft is on its way in, mated or leaving: a ship with visitors stays where it is (stage 3's traffic asks).
func is_busy() -> bool:
	return not _entries.is_empty()


## The visit of `craft`, or null.
func visit_of(craft: Ship) -> DockVisit:
	var entry: Dictionary = _entry_of(craft)
	return entry["visit"] if not entry.is_empty() else null


## Where the camera looks while the autopilot flies `craft` (M10-T110, `AutopilotLook`), a world point: its collar or berth on the
## way in, the ship while mated, out along the lane on the way out; null when it is not visiting.
func look_point_for(craft: Ship) -> Variant:
	var entry: Dictionary = _entry_of(craft)
	if entry.is_empty():
		return null
	var mated: Transform3D = ship.global_transform * (entry["mate"] as Transform3D)
	match (entry["visit"] as DockVisit).state:
		DockVisit.State.APPROACH, DockVisit.State.LANE:
			return mated.origin
		DockVisit.State.LAUNCHING:
			return mated.origin + ship.global_basis * ports.lane_at(int(entry["port"]), AutopilotLook.AHEAD_M).origin
	return ship.global_position


## Seconds until `craft`, on its way out, is let go: its lane as `_command` flies it. INF on any other leg, while it waits for its door,
## and when the ship casts it off, which takes as long as the ship's own turn does.
func control_in_s(craft: Ship) -> float:
	var entry: Dictionary = _entry_of(craft)
	if entry.is_empty() or (entry["visit"] as DockVisit).state != DockVisit.State.LAUNCHING or entry.has("getaway") \
			or entry.has("cast_off") or not bool(entry.get("leaving", false)):
		return INF
	var port: int = int(entry["port"])
	var out_m: float = ports.along_of(port, craft.global_position - ship.global_transform * (entry["mate"] as Transform3D).origin, ship.global_basis)
	var release_m: float = float(options["bay_release_m"] if bool(entry["berth"]) else options["release_m"])
	var speed: float = (craft.linear_velocity - ship.linear_velocity).length()
	return DockAutopilot.lane_time_s([Vector2(release_m - out_m, collars.leave_mps(entry))], speed, entry["capability"])


## The collar `craft` is bound for or mated on, -1 when it is not visiting.
func port_of(craft: Ship) -> int:
	var entry: Dictionary = _entry_of(craft)
	return int(entry["port"]) if not entry.is_empty() else -1


## How far `craft` is from its mated place, m (INF when it is not visiting).
func distance_left(craft: Ship) -> float:
	var entry: Dictionary = _entry_of(craft)
	if entry.is_empty() or not is_instance_valid(craft):
		return INF
	return craft.global_position.distance_to(ship.global_transform * (entry["mate"] as Transform3D).origin)


## Every visit as a line: the craft, its collar, its state and how far it has to go.
func describe_visits() -> PackedStringArray:
	var lines := PackedStringArray()
	for entry: Dictionary in _entries:
		var visit: DockVisit = entry["visit"]
		lines.append("%s -> %s%s, %.0f m, %.0f s" % [visit.describe(), ports.names[int(entry["port"])],
				" (waiting)" if bool(entry["waiting"]) else "", distance_left(entry["craft"]), visit.total_s])
	return lines


## The visits under way, waiting ones too, as the dock keeps them (its traffic rules read them).
func entries() -> Array[Dictionary]:
	return _entries


## Whether `craft` waits for a place.
func is_waiting(craft: Ship) -> bool:
	var entry: Dictionary = _entry_of(craft)
	return not entry.is_empty() and bool(entry["waiting"])


func visits() -> Array[DockVisit]:
	var out: Array[DockVisit] = []
	for entry: Dictionary in _entries:
		out.append(entry["visit"])
	return out


## Whether a craft flying for `faction` may dock here (the hull's `accepts`).
func accepts(faction: StringName) -> bool:
	return ShipDockRules.accepts(options, faction, ship.faction)


## Why nobody can dock here now, or "": the ship holds station with its power on (Q84, Q78), and closed.
func closed_reason() -> String:
	if ship == null or not is_instance_valid(ship) or JumpCapability.is_destroyed(ship):
		return "the ship is lost"
	if ship.is_hulk() or ship.poses != null and ship.poses.stands_open():
		return "%s %s" % [ship.targetable.display_name, "has no power" if ship.is_hulk() else "stands open"]
	return "%s is under way" % ship.targetable.display_name if collars.under_way() else collars.why_closed()


## Why `craft` cannot dock at place `port` (-1: a free collar, or its berth when it has no lock), or "".
func refusal(craft: Ship, port: int = -1) -> String:
	if craft == null or not is_instance_valid(craft) or not craft.is_visible_in_tree():
		return "no such craft in play"
	if not _entry_of(craft).is_empty():
		return "it is docking here already"
	var mark: Targetable = Targetable.of(craft)
	if mark != null and not accepts(mark.faction):
		var own_side: bool = String(options["accepts"]) == ShipDockRules.ACCEPTS_ALLIED
		return "%s takes %s" % [ship.targetable.display_name, "only craft of its own side" if own_side else "no hostile craft"]
	var type: String = craft.spec.asset_id if craft.spec != null else "craft"
	return refusal_for(type, not lock_of(craft).is_empty(), port, ship.global_transform.affine_inverse() * craft.global_position)


## Why a craft of `type` cannot dock at place `port` (-1: as `place_for`), or "".
func refusal_for(type: String, has_lock: bool, port: int = -1, local: Vector3 = Vector3.ZERO) -> String:
	var no_lock: String = "a %s has no docking lock (it lands in bays)" % type
	if not has_lock and ports.berth_for(type) < 0:
		return BayMouthFit.refusal(type) if ports.has_visitors_berth() else no_lock
	var closed: String = closed_reason()
	if not closed.is_empty():
		return closed
	if port >= ports.count():
		return "no such collar"
	if port >= 0 and not ports.takes(port, type, has_lock):
		if ports.is_visitors(port):
			return BayMouthFit.refusal(type)
		return "%s takes %s" % [ports.names[port], ", ".join(ports.crafts[port])] if ports.is_berth(port) else "%s has no room for a %s" % [ports.names[port], type] if has_lock else no_lock
	if port < 0 and rules.place_wanted(type, has_lock, local) < 0:
		return "%s has no place for a %s" % [ship.targetable.display_name, type]
	return ""  # a place that is taken now is waited for (`BerthTraffic`)


## Has the ship hold where it is, at rest against the place (the console and missions call it before a docking).
func hold_station() -> void:
	var world: WorldFrame = WorldFrame.of(ship)
	if world != null:
		ship.set_course(Vector3.ZERO, world.rest_velocity(), true)


# --- visits --------------------------------------------------------------------------------------------------------------


## Sends `craft` to collar `port` (-1: the free one nearest to it). An AI craft's pilot is held and the dock flies it; with
## `is_player` the caller flies `command_for`. A place that is taken is waited for at a waiting spot (`BerthTraffic`).
## Returns "" or why not.
func start(craft: Ship, port: int = -1, is_player: bool = false, why: StringName = DockVisit.WHY_ORDER) -> String:
	var refused: String = refusal(craft, port)
	if not refused.is_empty():
		return refused
	var local: Vector3 = ship.global_transform.affine_inverse() * craft.global_position
	var lock: Dictionary = ShipDockPorts.points_of(craft)
	var has_lock: bool = lock.has("position")
	var index: int = port if port >= 0 else place_for(craft.spec.asset_id, has_lock, local)
	if index < 0:
		index = rules.place_wanted(craft.spec.asset_id, has_lock, local)
	var entry: Dictionary = {
		"visit": DockVisit.new(_label(craft), is_player, why), "craft": craft, "port": index, "lock": lock,
		"mate": Transform3D.IDENTITY, "capability": ShipCapability.from_spec(craft.spec, craft.get_layout()),
		"cautious": ShipDockRules.cautious(ShipCapability.from_spec(craft.spec, craft.get_layout()), options),
		"way": null, "driver": _driver_of(craft), "tier_exempt": craft.tier_exempt, "assist": craft.assist_on,
		"excepted": false, "waiting": false, "named": port >= 0,
		"berth": false, "fold": null, "passing": false, "turned_back": false,
	}
	rules.wait(entry)
	var driver: AiPilotDriver = entry["driver"]
	if driver != null and not is_player:
		driver.in_passage = true
	craft.tier_exempt = true
	if is_player:
		craft.assist_on = true
	_entries.append(entry)
	if rules.goes_now(entry):
		rules.admit(entry)
	set_physics_process(true)
	return ""


## Sends the craft mated here on its way: out along its collar's lane, then its pilot has it again. Returns "" or why not.
func undock(craft: Ship) -> String:
	var entry: Dictionary = _entry_of(craft)
	if entry.is_empty():
		return "it is not docked here"
	var visit: DockVisit = entry["visit"]
	if visit.state != DockVisit.State.INSIDE:
		return "it is not mated (%s)" % visit.state_name()
	visit.enter(DockVisit.State.LAUNCHING)
	return ""


## Calls off the visit of a craft still on its way in. Returns "" or why not.
func cancel(craft: Ship, reason: String = "cancelled") -> String:
	var entry: Dictionary = _entry_of(craft)
	if entry.is_empty():
		return "it is not docking here"
	var visit: DockVisit = entry["visit"]
	if not visit.can_cancel():
		return "it is mated: undock it"
	_call_off(entry, reason)
	return ""


# Ends the visit of a craft on its way in; among the hull's walls it cannot be let go: it flies back out along its lane first.
func _call_off(entry: Dictionary, reason: String) -> void:
	if bool(entry["berth"]) and bool(entry["excepted"]):
		entry["turned_back"] = true
		(entry["visit"] as DockVisit).enter(DockVisit.State.LAUNCHING)
	else:
		_end(entry, reason)


## Lets go of every craft at once, mated or not (the ship is lost, a respawn, a scene's end).
func release_all(reason: String) -> void:
	for entry: Dictionary in _entries.duplicate():
		_end(entry, reason)


## This tick's autopilot command for a visiting `craft` (the player's goes through `Main`); null when it is not visiting.
func command_for(craft: Ship) -> FlightCommand:
	var entry: Dictionary = _entry_of(craft)
	return _command(entry) if not entry.is_empty() else null


func _physics_process(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	collars.watch(delta)
	var closed: String = closed_reason()
	for entry: Dictionary in _entries.duplicate():
		_step(entry, delta, closed)
	collars.move()
	ticks += 1
	tick_us += float(Time.get_ticks_usec() - t0)
	set_physics_process(not _entries.is_empty())


# One visit's tick: its state moves on from what the craft does, and an AI craft gets its command.
func _step(entry: Dictionary, delta: float, closed: String) -> void:
	var visit: DockVisit = entry["visit"]
	var craft: Ship = entry["craft"]
	if not is_instance_valid(craft) or not craft.is_inside_tree() or not craft.is_visible_in_tree() or JumpCapability.is_destroyed(craft):
		_end(entry, "the craft is lost")
		return
	if bool(entry["waiting"]):
		if not closed.is_empty():
			_end(entry, closed)
			return
		if not visit.is_player:
			craft.set_flight_command(_command(entry))  # to its waiting spot; its time runs once it has its place
		return
	visit.advance(delta)
	var mated: Transform3D = ship.global_transform * (entry["mate"] as Transform3D)
	var velocity: Vector3 = craft.linear_velocity - ship.linear_velocity
	match visit.state:
		DockVisit.State.APPROACH, DockVisit.State.LANE:
			if not closed.is_empty():
				_call_off(entry, closed)  # the ship got under way or went dark: the docking is off (Q84, Q78)
				return
			if visit.total_s > float(options["timeout_s"]):
				_call_off(entry, "it took too long")
				return
			if visit.state == DockVisit.State.APPROACH:
				var start_at: Vector3 = ship.global_transform * (entry["way"] as DockKeepOut).goal
				if ShipDockRules.joins(craft.global_position.distance_to(start_at), velocity.length(), options):
					visit.enter(DockVisit.State.LANE)
			elif ShipDockRules.captured(craft.global_position - mated.origin, velocity.length(), options):
				_mate(entry)
				return
			if bool(entry["berth"]):
				if visit.state == DockVisit.State.LANE and _cleared(entry):
					set_excepted(entry, true)  # the lane runs through the mouth with metres to spare: flown true, not felt out
			elif ports.along_of(int(entry["port"]), craft.global_position - mated.origin, ship.global_basis) <= float(options["final_m"]):
				set_excepted(entry, true)  # the locks meet within centimetres
		DockVisit.State.INSIDE:
			_hold(craft, mated)
		DockVisit.State.LAUNCHING:
			var release_m: float = float(options["bay_release_m"] if bool(entry["berth"]) else options["release_m"])
			if bool(entry["berth"]) and not ship.damage.has_power() and not _cleared(entry):  # its door never opens: let out past it
				craft.global_position = mated.origin + ship.global_basis * ports.lane_at(int(entry["port"]), release_m + 1.0).origin
				craft.reset_physics_interpolation()
			if collars.is_clear(entry, ports.along_of(int(entry["port"]), craft.global_position - mated.origin, ship.global_basis), release_m):
				var port: int = int(entry["port"])
				var turned_back: bool = bool(entry["turned_back"])
				visit.enter(DockVisit.State.DONE)
				_drop(entry)
				if turned_back:
					given_up += 1
					gave_up.emit(craft, "cancelled")
				else:
					undockings += 1
					undocked.emit(craft, port)
				return
	if not visit.is_player:
		craft.set_flight_command(_command(entry))


# The craft's command for its visit's state.
func _command(entry: Dictionary) -> FlightCommand:
	var visit: DockVisit = entry["visit"]
	var craft: Ship = entry["craft"]
	var capability: ShipCapability = entry["capability"]
	var port: int = int(entry["port"])
	var hull: Transform3D = ship.global_transform
	var mated: Transform3D = hull * (entry["mate"] as Transform3D)
	var velocity: Vector3 = craft.linear_velocity - ship.linear_velocity
	var out_m: float = ports.along_of(port, craft.global_position - mated.origin, hull.basis)
	var lane: Transform3D = ports.lane_at(port, out_m) if ports.bends[port] != null else Transform3D.IDENTITY  # where it turns, its line here
	var lies: Basis = hull.basis * lane.basis * (entry["mate"] as Transform3D).basis
	var on_lane: Vector3 = mated.origin + hull.basis * lane.origin
	var out: Vector3 = hull.basis * (lane.basis * ports.outs[port])
	var nose: Vector3 = -lies.z
	match visit.state:
		DockVisit.State.APPROACH:
			var way: DockKeepOut = entry["way"]
			var target: Vector3 = way.next_target(hull.affine_inverse() * craft.global_position)
			var arrive: float = 0.0 if target.is_equal_approx(way.goal) else float(options["via_mps"])
			return DockAutopilot.approach(craft.global_position, velocity, craft.global_basis, hull * target,
					float(options["approach_mps"]), arrive, entry["cautious"])
		DockVisit.State.LANE:
			var lined_up: bool = ShipDockRules.aligned(craft.global_basis, nose, lies.y, options) \
					and (_cleared(entry) if bool(entry["berth"]) else collars.is_out(port))
			var speed: float = ShipDockRules.lane_speed(out_m, lined_up,
					ShipDockRules.brake_mps2(nose.dot(-out), capability), options)
			return DockAutopilot.lane(craft.global_position, velocity, craft.global_basis, on_lane, -out, speed, capability,
					PilotSteering.align_roll(craft.global_basis, lies.y, capability.rate_max_rad), nose, true)
		DockVisit.State.LAUNCHING:
			if entry.has("getaway"):
				return (entry["getaway"] as DockGetaway).command(collars.leave_mps(entry), capability)
			var leaves: bool = not bool(entry["berth"]) or _cleared(entry)
			entry["leaving"] = leaves
			return DockAutopilot.lane(craft.global_position, velocity, craft.global_basis, on_lane, out,
					collars.leave_mps(entry) if leaves else 0.0, capability,
					PilotSteering.align_roll(craft.global_basis, lies.y, capability.rate_max_rad), nose)
	return FlightCommand.new()


# Whether a berth's visitor may fly through the mouth now: the mouth is its own (one craft at a time, the hangar's or a
# visitor, `BerthTraffic.mouth_free`), the door is open and its wings are folded. Asking takes the mouth when it is free.
func _cleared(entry: Dictionary) -> bool:
	var bay: String = ports.bays[int(entry["port"])]
	if not bool(entry["passing"]):
		var hangar: CapitalHangar = CapitalHangar.of(ship)
		if not rules.mouth_free(entry) or (hangar != null and hangar.held_back()):
			return false
		entry["passing"] = true
		tell_hangar(entry, true)
	var fold: WingFoldNode = entry["fold"]
	if fold != null and is_instance_valid(fold):
		fold.set_folded(true)
	var door: BayDoorNode = ship.bay_doors.get(bay) as BayDoorNode
	return (door == null or door.amount >= 1.0) and (fold == null or not is_instance_valid(fold) or fold.is_folded())


## Tells the hangar whose berth visitor `entry` has: kept while it visits, the door open while it passes the mouth.
func tell_hangar(entry: Dictionary, here: bool) -> void:
	var hangar: CapitalHangar = CapitalHangar.of(ship)
	if hangar != null:
		hangar.set_visitor(ports.cradles[int(entry["port"])], here, here and bool(entry["passing"]))


# The craft is on the collar from now on: held there, moving with the ship.
func _mate(entry: Dictionary) -> void:
	var visit: DockVisit = entry["visit"]
	var craft: Ship = entry["craft"]
	visit.enter(DockVisit.State.INSIDE)
	if bool(entry["berth"]):
		entry["passing"] = false
		tell_hangar(entry, true)  # in its berth: the mouth is free and the door shuts behind it
	set_excepted(entry, true)
	dockings += 1
	craft.set_flight_command(FlightCommand.new())
	_hold(craft, ship.global_transform * (entry["mate"] as Transform3D))
	docked.emit(craft, int(entry["port"]))


# A mated craft rides with the ship: placed on its collar every tick.
func _hold(craft: Ship, mated: Transform3D) -> void:
	craft.global_transform = Transform3D(mated.basis.orthonormalized(), mated.origin)
	craft.linear_velocity = ship.linear_velocity + ship.angular_velocity.cross(mated.origin - ship.global_position)
	craft.angular_velocity = ship.angular_velocity


# Ends a visit that did not run its course: the craft is let go where it is.
func _end(entry: Dictionary, reason: String) -> void:
	var visit: DockVisit = entry["visit"]
	var craft: Ship = entry["craft"]
	var was_mated: bool = visit.state == DockVisit.State.INSIDE or visit.state == DockVisit.State.LAUNCHING
	visit.cancel(reason)
	_drop(entry)
	if not was_mated:
		given_up += 1
		gave_up.emit(craft, reason)


# The dock's hold on the craft ends: its pilot, its own tier rule and its collisions with the ship are as before.
func _drop(entry: Dictionary) -> void:
	_entries.erase(entry)
	var craft: Ship = entry["craft"]
	if bool(entry["berth"]):
		entry["passing"] = false
		tell_hangar(entry, false)
		var fold: WingFoldNode = entry["fold"]
		if fold != null and is_instance_valid(fold):
			fold.set_folded(false)  # clear of the bay, or never in it: the wings spread
	if is_instance_valid(craft):
		set_excepted(entry, false)
		craft.tier_exempt = bool(entry["tier_exempt"])
		var visit: DockVisit = entry["visit"]
		if visit.is_player:
			craft.assist_on = bool(entry["assist"])
		var driver: AiPilotDriver = entry["driver"]
		if driver != null and is_instance_valid(driver) and not visit.is_player:
			driver.in_passage = false


## Whether visitor `entry`'s craft and the ship pass through each other (the last metres and while mated).
func set_excepted(entry: Dictionary, on: bool) -> void:
	if bool(entry["excepted"]) == on:
		return
	entry["excepted"] = on
	var craft: Ship = entry["craft"]
	if not is_instance_valid(craft) or not is_instance_valid(ship):
		return
	if on:
		craft.add_collision_exception_with(ship)
	else:
		craft.remove_collision_exception_with(ship)


func _entry_of(craft: Ship) -> Dictionary:
	for entry: Dictionary in _entries:
		if entry["craft"] == craft:
			return entry
	return {}


# The player's hold of X on a place of the dock: `place` -1 for the nearest free collar, `bay` for the berth that takes the
# player's craft.
func _player_action(place: Variant) -> String:
	var docks: ShipDocks = ShipDocks.of(get_tree()) if is_inside_tree() else null
	return docks.start_player(self, place) if docks != null else TargetInteraction.NOT_AVAILABLE


func _on_hull_destroyed(_info: HitInfo) -> void:
	release_all("the ship is lost")


static func _label(craft: Ship) -> String:
	var marker: Targetable = Targetable.of(craft)
	return marker.display_name if marker != null else String(craft.name)


static func _driver_of(craft: Node) -> AiPilotDriver:
	for child: Node in craft.get_children():
		if child is AiPilotDriver:
			return child as AiPilotDriver
	return null
