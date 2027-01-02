class_name DockingDirector
extends Node
## Docking for repair in the main docking bay (M8-T06, D82, AC5). Main's child; the node side of `DockVisit`.
##
## - **The player** holds X on the bay's navigation target within its reach and the autopilot takes the ship in
##   (`DockingPlayerLeg`); behind the doors the ship leaves play, is repaired and launches from a Cobra bay through
##   `LaunchDirector` (`DockingPassage`). The shots film only the lane and the bay (`DockingCamera`).
## - **By hull** (M10-T100, Q122; `DockingBayFit`): only Starfuries and Thunderbolts relaunch from a Cobra bay; any other hull that
##   docks flies back out of the docking bay (`UNDOCK`, `DockingBayLaunch`), and a hull too big for the bay is refused. Free flight
##   starts there too: `launch_player_from_bay` for a hull that fits, `place_player_outside` off the docking sphere for one that
##   does not.
## - **Wingmen** of the player's wing dock on the wing order (key 6, the comms menu's DOCK) and by themselves below the hull
##   threshold (`DockingWingmen`); while the player docks, its own wingmen stand off (`DockingWingClear`).
## - **Home docks** (maintainer, 2026-11-18): a fighter docks only at its own home (`Combatant.home`), found among the nav
##   points that offer `dock`, and only with that dock's bay within `dock_range_m`. Otherwise it stays and fights, the bay
##   offers the player nothing and the wing's order cannot be given (`order_available`).
## - **Taking turns** in the tunnel with the station's traffic: a fighter waits at its own place off the bow while a civilian or the player
##   has the lane, and the traffic starts nothing while a fighter is on it. Fighters follow each other in (`BayTraffic.may_follow`).
## - The lane and its geometry are `DockingLane`'s, the numbers `DockingTuning`'s (`DATA_PATH`).
##
## Console: provider and command `dock` (`DockingConsole`).

signal player_docked
signal player_repaired
signal player_relaunched
signal wingman_docked(ship_name: String)
signal wingman_rejoined(ship_name: String)
## Control offered the bay to a damaged player (D79 beat 13); a mission that speaks its own line turns `offer_line` off.
signal dock_offered
signal noticed(line: String)

const NODE_NAME: StringName = &"DockingDirector"
const DATA_PATH: String = "res://data/station/docking.json"
const PROVIDER: StringName = &"dock"
const ACTIONS: Array[StringName] = [&"status", &"player", &"wing", &"cancel", &"skip", &"launch", &"fit"]
## After the launches (-45), before the tier (-12) and the core's sync (-11).
const PRIORITY: int = -44
const NOTICE_S: float = 4.0
const STAND_OFF_ROUTE: String = DockingWingClear.STAND_OFF_ROUTE
const POWER_LOST: String = DockingPassage.POWER_LOST
const ROLL_GATE_M: float = DockingPlayerLeg.ROLL_GATE_M

var services: GameServices = null
## Whether Control's offer is posted on the HUD's line (the signal is sent either way).
var offer_line: bool = true
var last_notice: String = ""
## The numbers and the shots exist from the start; the rest is made in `_ready`, once `services` is set.
var tuning := DockingTuning.new()
var camera := DockingCamera.new()
var lane: DockingLane = null
var wing_clear: DockingWingClear = null
var passage: DockingPassage = null
var player_leg: DockingPlayerLeg = null
var wingmen: DockingWingmen = null

var plan: DockingPlan:
	get: return lane.plan if lane != null else null
## The player's docking shots.
var shots: ShotSequencer:
	get: return camera.shots
var docked_count: int:
	get: return passage.docked_count
	set(value): passage.docked_count = value
var relaunched_count: int:
	get: return passage.relaunched_count
## Recalled fighters that docked and stayed inside.
var stowed_count: int:
	get: return passage.stowed_count
## The latest visit that ended, for the console and the tests.
var last_visit: DockVisit:
	get: return passage.last_visit
## How far short of the mouth the player's last visit turned with the drum, metres (-1: not yet).
var roll_matched_at_m: float:
	get: return player_leg.roll_matched_at_m
var approach_mps: float:
	get: return tuning.approach_mps
var via_mps: float:
	get: return tuning.via_mps
var via_m: float:
	get: return tuning.via_m
var clear_m: float:
	get: return tuning.clear_m
var yield_off_m: float:
	get: return tuning.yield_off_m
var commit_out_m: float:
	get: return tuning.commit_out_m
var corridor_m: float:
	get: return tuning.corridor_m
var relaunch_wing: String:
	get: return tuning.relaunch_wing
var relaunch_door: int:
	get: return tuning.relaunch_door
var wingman_hull_below: float:
	get: return tuning.wingman_hull_below
var dock_range_m: float:
	get: return tuning.dock_range_m
	set(value): tuning.dock_range_m = value
var wingman_auto: bool:
	get: return tuning.wingman_auto
	set(value): tuning.wingman_auto = value
var offer_hull_below: float:
	get: return tuning.offer_hull_below
	set(value): tuning.offer_hull_below = value

## The docking bay's traffic control (`BayTraffic`): who has the bay, fighters first, the player's wing as one group.
var bay_traffic: TrafficControl = null
var bay_rules: BayTraffic = null

var _wired: Station = null
var _notice_left_s: float = 0.0
var _offer_armed: bool = true


func _init() -> void:
	name = NODE_NAME
	process_physics_priority = PRIORITY
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	bay_rules = BayTraffic.new(self)
	bay_traffic = TrafficControl.new(bay_rules, "Babylon 5 docking bay")
	add_child(bay_traffic)
	lane = DockingLane.new(services, tuning)
	wing_clear = DockingWingClear.new(services, tuning, lane)
	passage = DockingPassage.new(services, tuning, lane, camera, wing_clear, _say)
	passage.signals(player_docked, player_repaired, player_relaunched, wingman_docked, wingman_rejoined)
	passage.bay_rules = bay_rules
	player_leg = DockingPlayerLeg.new(services, tuning, lane, camera, wing_clear, passage)
	wingmen = DockingWingmen.new(services, tuning, lane, passage, dock_refusal, _say)
	if tuning.load_file(DATA_PATH) and not camera.shots.pool.error.is_empty():
		push_warning("DockingDirector: %s" % camera.shots.pool.error)
	DockingConsole.register(self)
	camera.wire(services, lane)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func station() -> Station:
	return lane.station()


# --- asking ------------------------------------------------------------------------------------------------------------


## The player's visit under way, or null.
func player_visit() -> DockVisit:
	var entry: Dictionary = passage.player_entry()
	return entry["visit"] if not entry.is_empty() else null


## The visit of the ship called `ship_name`, or null.
func visit_of(ship_name: String) -> DockVisit:
	var entry: Dictionary = passage.entry_named(ship_name)
	return entry["visit"] if not entry.is_empty() else null


func visits() -> Array[DockVisit]:
	var out: Array[DockVisit] = []
	for entry: Dictionary in passage.entries:
		out.append(entry["visit"])
	return out


## The docking holds the player's controls (`GameServices.controls_locked`).
func locks_controls() -> bool:
	return not passage.player_entry().is_empty()


## A fighter is cleared to dock (`BayTraffic.fighters_claim`): the station's civilians keep off the lane meanwhile.
func claims_bay() -> bool:
	return bay_rules.fighters_claim()


## A fighter is on the lane or through the doors, or the player flies out of the bay: the station's traffic starts nothing in the bay
## meanwhile.
func holds_bay() -> bool:
	return passage.holds_bay()


## The HUD's line for a few seconds after something was said ("" otherwise).
func notice_text() -> String:
	return last_notice if _notice_left_s > 0.0 else ""


## Why the player cannot dock now, or "".
func player_refusal() -> String:
	if services == null or not services.player_alive:
		return "the player's ship is lost"
	if _hostile_to_player():
		return "%s is hostile to the player" % Station.DISPLAY_NAME
	if not passage.player_entry().is_empty():
		return "docking is under way (%s)" % player_visit().state_name()
	if services.launches != null and services.launches.locks_controls():
		return "the player is launching"
	if services.gates != null and services.gates.jump.is_active():
		return "a jump is under way"
	var plan_problem: String = lane.ready_plan()
	if not plan_problem.is_empty():
		return plan_problem
	var too_big: String = DockingBayFit.refusal(services.player_type())  # Q122: whatever fits may dock, a bigger hull may not
	return too_big if not too_big.is_empty() else dock_refusal(services.combatant)


## The dock `c` belongs to (M8-T06): the nav point that offers `dock` under the id `c.home` names, wherever it is; null with
## no home or when its home is gone. Any docking bay in `NavPoint.DOCKS_GROUP` counts, a later station's or a carrier's too.
func home_dock(c: Combatant) -> NavPoint:
	if c == null or c.home == &"" or not is_inside_tree():
		return null
	for node: Node in get_tree().get_nodes_in_group(NavPoint.DOCKS_GROUP):
		var point := node as NavPoint
		if point != null and point.home_id == c.home and point.is_inside_tree():
			return point
	return null


## Why `c` cannot dock for repair now, or "": it needs a home dock, within `dock_range_m`, that this director flies ships into.
func dock_refusal(c: Combatant) -> String:
	if c == null or not is_instance_valid(c.ship):
		return "no such ship"
	if c.home == &"":
		return "%s has no home dock" % c.display_name
	var dock: NavPoint = home_dock(c)
	if dock == null:
		return "%s's home dock (%s) is not here" % [c.display_name, c.home]
	if c.ship.global_position.distance_to(dock.global_position) > tuning.dock_range_m:
		return "%s's home dock is out of range (%.0f km)" % [c.display_name, tuning.dock_range_m / 1000.0]
	var s: Station = station()
	if s == null or dock != s.docking_bay:
		return "%s's home dock (%s) takes its ships in itself" % [c.display_name, c.home]
	return ""


## Whether the wing's DOCK order can be given (M8-T06; maintainer, 2026-11-18): a wingman of the player's wing has its home dock
## in range. Otherwise the comms menu leaves the entry out and the key does nothing.
func order_available() -> bool:
	var wing: Wing = services.wings.player_wing() if services != null and services.wings != null else null
	if wing == null or not lane.ready_plan().is_empty():
		return false
	for member: Combatant in wing.members():
		if dock_refusal(member).is_empty():
			return true
	return false


## Starts the player's docking: the controls are held and the autopilot takes the ship in. Returns "" or why not.
func start_player(why: StringName = DockVisit.WHY_HOLD) -> String:
	var refused: String = player_refusal()
	if not refused.is_empty():
		if _hostile_to_player():
			services.standing.refuse_dock()
		return refused
	player_leg.begin(why)
	_say("%s: CLEARED TO DOCK" % Station.DOCKING_BAY_NAME)
	return ""


# Babylon 5 has turned on him (`PlayerStanding`).
func _hostile_to_player() -> bool:
	return services.standing != null and services.standing.station_hostile()


## Free flight's start in a hull that launches from the docking bay (M10-T100, Q122): the ship begins inside, in the void, and
## flies out of the bay as one that docked would. Returns "" or why not.
func launch_player_from_bay() -> String:
	if services == null or not services.player_alive:
		return "no player to launch"
	if not passage.player_entry().is_empty():
		return "docking is under way (%s)" % player_visit().state_name()
	if services.launches != null and services.launches.locks_controls():
		return "the player is launching"
	var problem: String = lane.ready_plan()
	if not problem.is_empty():
		return problem
	if DockingBayFit.launch_of(services.player_type()) != DockingBayFit.Launch.DOCKING_BAY:
		return "the %s does not launch from the docking bay (%s)" % [services.player_type(), DockingBayFit.launch_name(services.player_type())]
	player_leg.begin_from_bay()
	_say("%s: CLEARED TO DEPART" % Station.DOCKING_BAY_NAME)
	return ""


## Free flight's start in a hull too big for the docking bay (M10-T100, Q122): off the docking sphere, beside the lane and above
## it, nose on the mouth, at rest (`DockingBayLaunch.outside_pose`). Returns "" or why not.
func place_player_outside() -> String:
	if services == null or not services.player_alive:
		return "no player to place"
	var problem: String = lane.ready_plan()
	if not problem.is_empty():
		return problem
	var s: Station = station()
	var cap := services.ship.flown_body() as CapitalBody
	var pose: Transform3D = s.global_transform * outside_pose(cap.half_extents().length() if cap != null else 0.0)
	services.ship.reset_to(services.world.global_transform.affine_inverse() * pose)
	services.ship.linear_velocity = services.world.anchored_velocity()
	services.ship.reset_physics_interpolation()
	services.camera_rig.snap_chase()
	return ""


## Where `place_player_outside` puts the ship, in the station's frame: a capital by how far it reaches from its origin.
func outside_pose(reach_m: float = 0.0) -> Transform3D:
	return lane.outside_pose(reach_m)


## The lane's direction into the bay, World (M8-T18: the approach cue judges a bay's approach by it); zero with no lane.
func lane_axis() -> Vector3:
	return lane.lane_axis()


## Sends `member` (a wingman in play flying an `AiPilot`) to the bay. Returns "" or why not.
func start_wingman(member: Combatant, why: StringName = DockVisit.WHY_ORDER) -> String:
	return wingmen.start(member, why)


## The wing order (key 6, the comms menu's DOCK): every damaged wingman of the player's wing docks. Returns `{ok, line}`.
func order_wing() -> Dictionary:
	var wing: Wing = services.wings.player_wing() if services != null and services.wings != null else null
	if wing == null or wing.members().is_empty():
		return _answer(false, "%s: NO WINGMEN" % (wing.name if wing != null else Wing.DEFAULT_NAME))
	var speaker: String = wing.speaker()
	if not order_available():
		return _answer(false, "%s: NEGATIVE, NO DOCK IN RANGE" % speaker)  # the console's answer: the key and the menu never ask
	var sent := PackedStringArray()
	var busy: int = 0
	for member: Combatant in wing.members():
		if visit_of(member.display_name) != null:
			busy += 1
		elif member.damageable != null and member.damageable.hull.fraction() < 1.0 \
				and start_wingman(member, DockVisit.WHY_ORDER).is_empty():
			sent.append(member.display_name)
	if sent.is_empty():
		return _answer(false, "%s: %s" % [speaker, "ALREADY DOCKING" if busy > 0 else "NEGATIVE, NO DAMAGE TO REPAIR"])
	return _answer(true, "%s: COPY, DOCKING FOR REPAIRS" % sent[0])


## Control's recall (M8-T34): every fighter whose home is this station, AI wings and the player's wingmen alike, flies home and
## docks, and stays inside (back to its pool), ready to launch again. One under repair stays where it is; one on its rack comes back once
## it is out. `only` (lower case): that wing alone; `again`: those of it that could not start before, in
## the same count. Returns how many are on their way home.
func recall_all(only: String = "", again: bool = false) -> int:
	if services == null or services.wings == null or not lane.ready_plan().is_empty():
		return 0
	var inside: int = 0
	if services.launches != null and not again:
		for wing: String in LaunchDirector.WINGS:
			if only.is_empty() or wing == only:
				services.launches.wings.recalled(wing)
	for wing: Wing in services.wings.wings.duplicate():
		if not only.is_empty() and wing.name.to_lower() != only:
			continue
		var ships: Array[Combatant] = wing.members()
		if wing.leader != null and not wing.leader.is_player:
			ships.append(wing.leader)
		for member: Combatant in ships:
			var entry: Dictionary = passage.entry_named(member.display_name)
			if entry.is_empty():
				wingmen.recall(member)
				continue
			var visit: DockVisit = entry["visit"]
			visit.why = DockVisit.WHY_RECALL  # already on its way in: it stays inside too
			if visit.state == DockVisit.State.REPAIR or visit.state == DockVisit.State.RELAUNCH:
				passage.stow(entry)
				inside += 1
	return inside + wingmen.called.size() + visits().filter(func(visit: DockVisit) -> bool: return visit.why == DockVisit.WHY_RECALL).size()


## How many fighters of wing `wing` (lower case) are on their way home from a recall: docking, or on a launch rack still to be let go.
func returning(wing: String) -> int:
	return passage.recalled(wing) + wingmen.called.filter(func(one: Dictionary) -> bool: return one["wing"] == wing).size()


## Whether `c` is one of those.
func is_returning(c: Combatant) -> bool:
	return passage.is_recalled(c) or wingmen.called.any(func(one: Dictionary) -> bool: return is_same(one["combatant"], c))


## Calls off the visit of `ship_name` (default: the player's) while the ship is still outside the inner doors. "" or why not.
func cancel(ship_name: String = "", reason: String = "cancelled") -> String:
	var entry: Dictionary = passage.player_entry() if ship_name.is_empty() else passage.entry_named(ship_name)
	if entry.is_empty():
		return "nothing is docking" if ship_name.is_empty() else "%s is not docking" % ship_name
	var visit: DockVisit = entry["visit"]
	if not visit.can_cancel():
		return "%s is inside the station already (%s)" % [visit.ship_name, visit.state_name()]
	passage.end(entry, reason)
	return ""


## Whether the pilot may abort the docking now (M8-T32): while the autopilot approaches and flies the lane, until the ship is
## through the inner doors.
func abort_offered() -> bool:
	var visit: DockVisit = player_visit()
	return visit != null and (visit.state == DockVisit.State.APPROACH or visit.state == DockVisit.State.LANE)


## The pilot's abort (`AutopilotAbort`): the ship flies on with its velocity, the shots stop and the controls come back. "" or
## why not.
func abort() -> String:
	if not abort_offered():
		return "no docking to abort, or the ship is through the inner doors"
	return cancel("", "aborted by the pilot")


## Ends the player's visit whatever its state (a respawn, the scene's own reset): the ship is in the pilot's hands again.
func cancel_player(reason: String) -> void:
	var entry: Dictionary = passage.player_entry()
	if not entry.is_empty():
		passage.end(entry, reason)


## Whether A may skip the leg the autopilot flies now (Q136; `Main` asks only while no shot is on screen).
func skip_offered() -> bool:
	return player_leg.skip_offered()


## The cinematic's skip (`Main`), and A's on a leg with no shot (Q136).
func skip() -> void:
	player_leg.skip()


## The player's flight command while the autopilot flies it in (`Main` flies it as the gate jump's), or null.
func step_player(delta: float) -> FlightCommand:
	return player_leg.step_player(delta)


## Seconds until the pilot has the ship back (`DockingPlayerLeg.control_in_s`), INF when that is not known.
func control_in_s() -> float:
	return player_leg.control_in_s()


## Where the camera looks while the autopilot flies the player (M10-T110, `AutopilotLook`), a world point, or null.
func autopilot_look_point() -> Variant:
	return player_leg.autopilot_look_point()


## Ends the player's docking shots now, the ones still to come included: the one call an abort makes (M8-T32).
func stop_shots() -> void:
	camera.stop_shots()


## Every visit's state, one line.
func describe() -> String:
	var parts := PackedStringArray()
	for entry: Dictionary in passage.entries:
		parts.append((entry["visit"] as DockVisit).describe())
	return ", ".join(parts) if not parts.is_empty() else "nothing docking"


# --- each tick ---------------------------------------------------------------------------------------------------------


func _physics_process(delta: float) -> void:
	_notice_left_s = maxf(_notice_left_s - delta, 0.0)
	var s: Station = station()
	_wire(s)
	if s == null:
		for entry: Dictionary in passage.entries.duplicate():
			passage.end(entry, "the station is gone")
		return
	if not s.has_power():
		passage.abort_unpowered(s)
	for entry: Dictionary in passage.entries.duplicate():
		var visit: DockVisit = entry["visit"]
		visit.advance(delta)
		if visit.is_player:
			player_leg.step_visit(entry, s, delta)
		else:
			wingmen.step(entry, s, delta)
	wingmen.send_called()
	wingmen.watch()
	_watch_offer()
	wing_clear.keep_wing_clear(s, not passage.player_entry().is_empty())


# The bay's `dock` interaction runs the player's docking (it answered "not available" before M8-T06).
func _wire(s: Station) -> void:
	if s == _wired:
		return
	_wired = s
	lane.forget()
	if s == null or s.docking_bay == null or s.docking_bay.targetable == null:
		return
	var interaction: TargetInteraction = s.docking_bay.targetable.interaction
	if interaction != null:
		interaction.action = func() -> String: return start_player(DockVisit.WHY_HOLD)
		# A hull too big for the bay is never offered the dock: an expected case, not an error, so no refusal on the HUD (Q124).
		interaction.offered = func() -> bool: return passage.player_entry().is_empty() \
				and home_dock(services.combatant) == s.docking_bay and DockingBayFit.fits(services.player_type())


# Control offers the bay once to a player whose hull has fallen below the offer's threshold (D79 beat 13).
func _watch_offer() -> void:
	if services == null or not services.player_alive or services.combatant == null or not lane.ready_plan().is_empty():
		return  # no bay to offer (a station with no power takes nobody in)
	var hull: float = services.combatant.damageable.hull.fraction()
	if hull >= tuning.offer_hull_below:
		_offer_armed = true
		return
	if not _offer_armed or not passage.player_entry().is_empty() or not dock_refusal(services.combatant).is_empty() \
			or not DockingBayFit.fits(services.player_type()):
		return
	_offer_armed = false
	dock_offered.emit()
	if offer_line and not tuning.offer_text.is_empty():
		_say(tuning.offer_text)


func _say(line: String) -> void:
	last_notice = line
	_notice_left_s = NOTICE_S
	noticed.emit(line)


func _answer(ok: bool, line: String) -> Dictionary:
	_say(line)
	return {"ok": ok, "line": line}
