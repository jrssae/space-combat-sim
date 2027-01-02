class_name DockingWingmen
extends RefCounted
## Fighters docking under AI: the player's wingmen on the wing order and by themselves below the hull threshold, every AI
## flight whose home dock is in range, and the fighters Control recalls. A docking wingman flies a docking pilot
## (`PROFILE_PATH`) on routes the native brains fly: out of its formation if it was fast, or straight out from between the drum's arms, to a waiting point off the bow with
## avoidance on, then `DockingPlan`'s lane (the roster reads DOCKING), one behind the other. Inside it is away (`Wing.set_away`: its slot is
## kept, it is not lost), then it launches from a Cobra bay, gets its own pilot back and rejoins. A recalled one stays inside
## (`DockingPassage`); a recalled AI flight is no flight any more from the order on, so whoever launches meanwhile forms on nobody
## who is on the way in.

const PROFILE_PATH: String = "res://assets/ai/docking.tres"
## A fighter swings out of its formation for at most this many times the swing's planned length.
const PEEL_MOST: float = 2.5
## A fighter among the drum's arms flies straight out for at most this long before it turns for its waiting point, s.
const CLEAR_MOST_S: float = 25.0
## A fighter farther than this from the way's next point flies there at `far_cruise_mps` first, and slows down over the rest, m.
const FAR_M: float = 5000.0

## Recalled fighters still on their launch racks, each with its name: they start for home the moment their bay lets them go.
var called: Array[Dictionary] = []

var _services: GameServices = null
var _tuning: DockingTuning = null
var _lane: DockingLane = null
var _passage: DockingPassage = null
var _dock_refusal: Callable
var _say: Callable


func _init(services: GameServices, tuning: DockingTuning, lane: DockingLane, passage: DockingPassage, dock_refusal: Callable,
		say: Callable) -> void:
	_services = services
	_tuning = tuning
	_lane = lane
	_passage = passage
	_dock_refusal = dock_refusal
	_say = say


## Sends `member` (a wingman in play flying an `AiPilot`) to the bay. Returns "" or why not.
func start(member: Combatant, why: StringName) -> String:
	var refused: String = _lane.ready_plan()
	if not refused.is_empty():
		return refused
	if member == null or not is_instance_valid(member.ship) or member.is_player:
		return "no such wingman"
	if member.driver == null or not (member.driver.brain is AiPilot):
		return "%s flies no AI pilot" % member.display_name
	if member.ship.is_tier_parked() and TierDirector.current() != null:
		TierDirector.current().promote_body(member.ship.get_instance_id())  # far off: only a ship with its body flies to the bay
	if member.damageable == null or not member.damageable.is_active():
		return "%s is not in play" % member.display_name
	if not _passage.entry_named(member.display_name).is_empty():
		return "%s is docking already" % member.display_name
	refused = _dock_refusal.call(member)
	if not refused.is_empty():
		return refused
	var profile: AiProfile = load(PROFILE_PATH) as AiProfile
	if profile == null:
		return "the docking pilot's profile is missing (%s)" % PROFILE_PATH
	# A flight's lead hands the flight to its first wingman and docks as one of its wingmen, so the flight flies on.
	var led: Wing = _wing_led_by(member)
	if why != DockVisit.WHY_RECALL and led != null and not led.members().is_empty():
		_services.wings.hand_lead(led)
	var visit := DockVisit.new(member.display_name, false, why)
	var entry: Dictionary = _passage.new_entry(visit, member)
	entry["brain"] = member.driver.brain
	entry["exempt"] = member.ship.tier_exempt
	entry["place"] = _free_place()
	var flown: Wing = led if led != null else _passage.wing_of(member)
	entry["wing"] = flown.name.to_lower() if flown != null else ""
	var docker := AiPilot.new(profile, hash([member.display_name, "dock", _passage.started]), [] as Array[AiBehaviour],
			AiTemperament.new(profile.skill, profile.aggression))
	docker.context.carrier_wing = true  # it starts among its flight: it keeps off its friends until it is at the lane, as a carrier's craft do
	entry["docker"] = docker
	var first: Route = _out_route(member)
	entry["stage"] = &"out"
	if first == null:
		first = _peel_route(member)
		entry["stage"] = &"peel"
	if first != null:
		BehaviourFollowPath.attach(docker, first)
	else:
		_fly_to_entry(entry)
	member.driver.brain = docker
	member.ship.tier_exempt = true  # the lane is flown in full, wherever the player is
	var wing: Wing = _passage.wing_of(member)
	if why == DockVisit.WHY_RECALL and flown != null and (flown.leader == null or not flown.leader.is_player):
		_services.wings.leave(flown, member)
		_services.wings.drop_empty_flights(flown.name)
	elif wing != null:
		wing.set_docking(member, true)  # the roster reads DOCKING until it is inside
	_passage.entries.append(entry)
	_passage.started += 1
	return ""


## Calls `member` home. One on its launch rack is let go first: the drum turns on meanwhile, and a way home laid from the rack would lead
## through it.
func recall(member: Combatant) -> void:
	if not is_leaving(member):
		start(member, DockVisit.WHY_RECALL)
	elif not called.any(func(one: Dictionary) -> bool: return is_same(one["combatant"], member)):
		var flown: Wing = _wing_led_by(member)
		flown = flown if flown != null else _passage.wing_of(member)
		called.append({"combatant": member, "name": member.display_name, "wing": flown.name.to_lower() if flown != null else ""})


## Whether `c` still hangs on a launch rack.
func is_leaving(c: Combatant) -> bool:
	return c.ship.clamped and _services.launches != null and _services.launches.launches.any(func(launch: Dictionary) -> bool:
			return (launch["ships"] as Dictionary).values().has(c))


## The recalled fighters that their bays have let go by now turn for home.
func send_called() -> void:
	for one: Dictionary in called.duplicate():
		var c: Combatant = one["combatant"]
		if not is_instance_valid(c) or not is_instance_valid(c.ship) or c.display_name != one["name"] or not WingDirector.is_in_play(c):
			called.erase(one)
		elif not is_leaving(c):
			called.erase(one)
			start(c, DockVisit.WHY_RECALL)


## A fighter below the hull threshold docks by itself; a wingman of the player's wing says so.
func watch() -> void:
	if not _tuning.wingman_auto or _services.wings == null or _lane.plan == null and not _lane.ready_plan().is_empty():
		return
	# The player's wingmen and every AI flight alike: whoever has its home dock in range.
	var own: Wing = _services.wings.player_wing()
	for wing: Wing in _services.wings.wings.duplicate():
		var ships: Array[Combatant] = wing.members()
		if wing.leader != null and not wing.leader.is_player:
			ships.append(wing.leader)
		for member: Combatant in ships:
			if not is_instance_valid(member.ship) or member.damageable == null or not member.damageable.is_active() \
					or member.damageable.hull.fraction() >= _tuning.wingman_hull_below:
				continue
			if is_leaving(member) or not _passage.entry_named(member.display_name).is_empty() or not (_dock_refusal.call(member) as String).is_empty():
				continue  # no home dock in range: it stays and fights
			if start(member, DockVisit.WHY_HULL).is_empty() and wing == own and own.leader != null and own.leader.is_player:
				_say.call("%s: HULL CRITICAL, DOCKING FOR REPAIRS" % member.display_name)


## One tick of a wingman's visit.
func step(entry: Dictionary, s: Station, delta: float) -> void:
	var visit: DockVisit = entry["visit"]
	var c: Combatant = entry["combatant"]
	var ours: bool = is_instance_valid(c) and is_instance_valid(c.ship) and c.driver != null and c.driver.brain == entry["docker"]
	if not ours or (not visit.is_away() and not WingDirector.is_in_play(c)):
		_passage.end(entry, "the ship is lost")
		return
	if visit.state == DockVisit.State.REPAIR or visit.state == DockVisit.State.RELAUNCH:
		_passage.keep_away(entry, s, delta)
		return
	if visit.state == DockVisit.State.LAUNCHING:
		if not c.ship.clamped:
			_passage.finish(entry)
			if visit.why == DockVisit.WHY_RECALL:
				recall(c)  # called home while it hung on its rack
		return
	if visit.total_s > 2.0 * _tuning.timeout_s:
		visit.skipped = true
		_passage.dock_now(entry)
		return
	var path := (entry["docker"] as AiPilot).behaviour(&"follow_path") as BehaviourFollowPath
	var done: bool = path != null and path.phase == BehaviourFollowPath.Phase.DONE
	var local: Vector3 = s.global_transform.affine_inverse() * c.ship.global_position
	match entry["stage"]:
		&"out":
			if visit.total_s > CLEAR_MOST_S or _lane.keep_out.inside(local) < 0:
				_fly_to_entry(entry)
		&"peel":
			# One too fast to turn for the point flies past it and would circle it for good: it is out of the way by then.
			if done or visit.total_s > PEEL_MOST * _tuning.peel_ahead_s:
				_fly_to_entry(entry)
		&"far":
			if done or local.distance_to(entry["next"]) < FAR_M:
				_fly_to_entry(entry)
		&"transit":
			if done:
				# Slowing into its waiting point on the lane's line, as the civilians do before they take the lane.
				var wait := Route.new()
				wait.name = "DOCK ENTRY"
				wait.pace = Route.PACE_NONE
				wait.lane = true
				wait.cruise_mps = _tuning.wingman_cruise_mps
				wait.add_lane(_services.world.to_universe(s.global_transform * _lane.entry_point(int(entry["place"]))), 1.0)
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, wait)
				(entry["docker"] as AiPilot).context.carrier_wing = false
				entry["stage"] = &"entry"
		&"entry":
			if done and _passage.bay_rules.may_follow(entry):
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, DockingPlan.route_of(_lane.plan.dock_in, s.global_transform,
						_services.world, DockingPlan.DOCK_CRUISE_MPS, "DOCKING"))
				entry["stage"] = &"lane"
				visit.enter(DockVisit.State.LANE)
		&"lane":
			if not bool(entry.get("inner", false)) and path != null and path.index > DockingPlan.DOCK_INNER_FROM:
				entry["inner"] = true
				var inner: Route = DockingPlan.route_of(_lane.plan.dock_in.slice(DockingPlan.DOCK_INNER_FROM + 1), s.global_transform,
						_services.world, _tuning.wingman_inner_mps, "DOCKING")
				inner.waypoints[-1].hold_s = 0.0  # no braking in the tunnel: the next one is right behind
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, inner)
				return
			_passage.fly_in(entry, s, local)
			if done and (visit.state == DockVisit.State.LANE or visit.state == DockVisit.State.INSIDE):
				_passage.dock_now(entry)  # deep in the bay, whether or not the doors stay open for the next one


# The wing `c` leads, or null.
func _wing_led_by(c: Combatant) -> Wing:
	if _services.wings == null:
		return null
	for wing: Wing in _services.wings.wings:
		if wing.leader == c:
			return wing
	return null


# The first holding place that no fighter waits at or flies to.
func _free_place() -> int:
	var taken: Dictionary[int, bool] = {}
	for entry: Dictionary in _passage.entries:
		if entry.has("place") and (entry["visit"] as DockVisit).state == DockVisit.State.APPROACH:
			taken[int(entry["place"])] = true
	var place: int = 0
	while taken.has(place):
		place += 1
	return place


# Sends the docking fighter on toward its waiting point: fast while the way's next point is far off, then by `_transit_route`.
func _fly_to_entry(entry: Dictionary) -> void:
	var home: Transform3D = _lane.station().global_transform
	var at: Vector3 = (entry["combatant"] as Combatant).ship.global_position
	var next: Vector3 = _lane.way_to_entry(home.affine_inverse() * at, int(entry["place"]))[0]
	if at.distance_to(home * next) <= FAR_M:
		entry["stage"] = &"transit"
		BehaviourFollowPath.attach(entry["docker"] as AiPilot, _transit_route(entry))
		return
	entry["stage"] = &"far"
	entry["next"] = next
	var route := Route.new()
	route.name = "BACK TO THE STATION"
	route.pace = Route.PACE_NONE
	route.cruise_mps = maxf(_tuning.wingman_far_cruise_mps, _tuning.wingman_cruise_mps)
	route.add(_services.world.to_universe(home * next))
	BehaviourFollowPath.attach(entry["docker"] as AiPilot, route)


# The way to the waiting point round the station, as the player's autopilot goes, flown with the brains' avoidance on. Straight at
# the point, a ship just out of a Cobra bay was pressed into the gap between the drum's arms and hung there.
func _transit_route(entry: Dictionary) -> Route:
	var route := Route.new()
	route.name = "TO THE DOCKING BAY"
	route.pace = Route.PACE_NONE
	route.cruise_mps = _tuning.wingman_cruise_mps
	var xform: Transform3D = _lane.station().global_transform
	var from: Vector3 = xform.affine_inverse() * (entry["combatant"] as Combatant).ship.global_position
	for point: Vector3 in _lane.way_to_entry(from, int(entry["place"])):
		route.add(_services.world.to_universe(xform * point))
	return route


# The first leg of a fighter just launched or hovering among the drum's arms: straight out, at the speed it has or the docking pilot's.
# Null for one that is clear of the station.
func _out_route(member: Combatant) -> Route:
	var home: Transform3D = _lane.station().global_transform
	var from: Vector3 = home.affine_inverse() * member.ship.global_position
	if _lane.keep_out.inside(from) < 0:
		return null
	var velocity: Vector3 = member.ship.linear_velocity - _services.world.anchored_velocity()
	var route := Route.new()
	route.name = "CLEAR OF THE STATION"
	route.pace = Route.PACE_NONE
	route.cruise_mps = maxf(velocity.length(), _tuning.wingman_cruise_mps)
	var clear: Vector3 = _lane.keep_out.way_clear(from, home.basis.inverse() * velocity)
	route.add(_services.world.to_universe(home * (clear + (clear - from).normalized() * 2.0 * Route.ARRIVAL_M)))  # clear before it counts as there
	return route


# The first leg of a wingman that leaves a formation at speed: on along its course and out to the side away from its leader,
# at the speed it has. Null for a slow ship, which turns for the bay where it is.
func _peel_route(member: Combatant) -> Route:
	var velocity: Vector3 = member.ship.linear_velocity - _services.world.anchored_velocity()
	var speed: float = velocity.length()
	if speed <= _tuning.peel_above_mps:
		return null
	var along: Vector3 = velocity / speed
	var wing: Wing = _passage.wing_of(member)
	var out: Vector3 = member.ship.global_basis.y
	if wing != null and wing.leader != null and is_instance_valid(wing.leader.ship):
		var from_leader: Vector3 = member.ship.global_position - wing.leader.ship.global_position
		var side: Vector3 = from_leader - along * from_leader.dot(along)
		if side.length() > 1.0:
			out = side.normalized()
	out = (out - along * out.dot(along)).normalized()
	var ahead: Vector3 = member.ship.global_position + along * speed * _tuning.peel_ahead_s
	var home: Transform3D = _lane.station().global_transform.affine_inverse()
	if _lane.keep_out.blocked(home * member.ship.global_position, home * (ahead + out * _tuning.peel_out_m)):
		out = -out  # the station is on that side
		if _lane.keep_out.blocked(home * member.ship.global_position, home * (ahead + out * _tuning.peel_out_m)):
			return null
	var route := Route.new()
	route.name = "LEAVING THE FORMATION"
	route.pace = Route.PACE_NONE
	route.cruise_mps = maxf(speed, _tuning.wingman_cruise_mps)
	route.add(_services.world.to_universe(ahead + out * _tuning.peel_out_m))
	return route
