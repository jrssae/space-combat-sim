class_name DockingWingmen
extends RefCounted
## Fighters docking under AI: the player's wingmen on the wing order and by themselves below the hull threshold, every AI
## flight whose home dock is in range, and the fighters Control recalls. A docking wingman flies a docking pilot
## (`PROFILE_PATH`) on routes the native brains fly: out of its formation if it was fast, to a waiting point off the bow with
## avoidance on, then `DockingPlan`'s lane (the roster reads DOCKING). Inside it is away (`Wing.set_away`: its slot is kept, it
## is not lost), then it launches from a Cobra bay, gets its own pilot back and rejoins.

const PROFILE_PATH: String = "res://assets/ai/docking.tres"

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
	if led != null and not led.members().is_empty():
		_services.wings.hand_lead(led)
	var visit := DockVisit.new(member.display_name, false, why)
	var entry: Dictionary = _passage.new_entry(visit, member)
	entry["brain"] = member.driver.brain
	entry["exempt"] = member.ship.tier_exempt
	entry["queue"] = _waiting_wingmen()
	var docker := AiPilot.new(profile, hash([member.display_name, "dock", _passage.started]), [] as Array[AiBehaviour],
			AiTemperament.new(profile.skill, profile.aggression))
	docker.context.carrier_wing = true  # it starts among its flight: it keeps off its friends until it is at the lane, as a carrier's craft do
	entry["docker"] = docker
	var peel: Route = _peel_route(member)
	entry["stage"] = &"peel" if peel != null else &"transit"
	BehaviourFollowPath.attach(docker, peel if peel != null else _transit_route(entry))
	member.driver.brain = docker
	member.ship.tier_exempt = true  # the lane is flown in full, wherever the player is
	var wing: Wing = _passage.wing_of(member)
	if wing != null:
		wing.set_docking(member, true)  # the roster reads DOCKING until it is inside
	_passage.entries.append(entry)
	_passage.started += 1
	return ""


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
			if not _passage.entry_named(member.display_name).is_empty() or not (_dock_refusal.call(member) as String).is_empty():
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
		return
	if visit.total_s > 2.0 * _tuning.timeout_s:
		visit.skipped = true
		_passage.dock_now(entry)
		return
	var path := (entry["docker"] as AiPilot).behaviour(&"follow_path") as BehaviourFollowPath
	var done: bool = path != null and path.phase == BehaviourFollowPath.Phase.DONE
	var local: Vector3 = s.global_transform.affine_inverse() * c.ship.global_position
	match entry["stage"]:
		&"peel":
			if done:
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, _transit_route(entry))
				entry["stage"] = &"transit"
		&"transit":
			if done:
				# Slowing into its waiting point on the lane's line, as the civilians do before they take the lane.
				var wait := Route.new()
				wait.name = "DOCK ENTRY"
				wait.pace = Route.PACE_NONE
				wait.lane = true
				wait.cruise_mps = _tuning.wingman_cruise_mps
				wait.add_lane(_services.world.to_universe(s.global_transform * _lane.entry_point(int(entry["queue"]))), 1.0)
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, wait)
				(entry["docker"] as AiPilot).context.carrier_wing = false
				entry["stage"] = &"entry"
		&"entry":
			if done and not _passage.bay_taken(entry) and not _passage.player_goes_first():
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, DockingPlan.route_of(_lane.plan.dock_in, s.global_transform,
						_services.world, DockingPlan.DOCK_CRUISE_MPS, "DOCKING"))
				entry["stage"] = &"lane"
				visit.enter(DockVisit.State.LANE)
		&"lane":
			if not bool(entry.get("inner", false)) and path != null and path.index > DockingPlan.DOCK_INNER_FROM:
				entry["inner"] = true
				BehaviourFollowPath.attach(entry["docker"] as AiPilot, DockingPlan.route_of(
						_lane.plan.dock_in.slice(DockingPlan.DOCK_INNER_FROM + 1), s.global_transform, _services.world,
						DockingPlan.DOCK_INNER_MPS, "DOCKING"))
			_passage.fly_in(entry, s, local)
			if s.airlock == null and done and visit.state == DockVisit.State.LANE:
				_passage.dock_now(entry)


# The wing `c` leads, or null.
func _wing_led_by(c: Combatant) -> Wing:
	if _services.wings == null:
		return null
	for wing: Wing in _services.wings.wings:
		if wing.leader == c:
			return wing
	return null


# Wingmen still on their way to the lane: each waits at its own point.
func _waiting_wingmen() -> int:
	var n: int = 0
	for entry: Dictionary in _passage.entries:
		var visit: DockVisit = entry["visit"]
		n += 1 if not visit.is_player and visit.state == DockVisit.State.APPROACH else 0
	return n


# The way to the waiting point round the station, as the player's autopilot goes, flown with the brains' avoidance on. Straight at
# the point, a ship just out of a Cobra bay was pressed into the gap between the drum's arms and hung there.
func _transit_route(entry: Dictionary) -> Route:
	var route := Route.new()
	route.name = "TO THE DOCKING BAY"
	route.pace = Route.PACE_NONE
	route.cruise_mps = _tuning.wingman_cruise_mps
	var xform: Transform3D = _lane.station().global_transform
	var from: Vector3 = xform.affine_inverse() * (entry["combatant"] as Combatant).ship.global_position
	for point: Vector3 in _lane.way_to_entry(from, int(entry["queue"])):
		route.add(_services.world.to_universe(xform * point))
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
	var route := Route.new()
	route.name = "LEAVING THE FORMATION"
	route.pace = Route.PACE_NONE
	route.cruise_mps = maxf(speed, _tuning.wingman_cruise_mps)
	route.add(_services.world.to_universe(member.ship.global_position + along * speed * _tuning.peel_ahead_s + out * _tuning.peel_out_m))
	return route
