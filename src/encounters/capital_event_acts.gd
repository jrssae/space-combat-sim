class_name CapitalEventActs
extends RefCounted
## What the sides of a capital encounter do that no brain does for them: steam by, limp toward the station, leave through the gate, stop a
## freighter and look it over, pose as somebody else until the player is near (`CapitalEventData`'s `does` and the keys beside it). Looked at
## once a second, for the ships of the one event in play. A ship that flies by these is kept off the small ones in its way (`HullRoom`).

## How fast a fleet that only passes steams by, one that limps goes, and a freighter flies on, m/s.
const PASS_MPS: float = 40.0
const LIMP_MPS: float = 25.0
const FREIGHTER_MPS: float = 60.0
## A ship that limps in stops this far from the station.
const LIMP_TO_M: float = 9000.0
## A ship that checks another stops this far from it, for this long at most on the way and this long there, s.
const CHECK_M: float = 2200.0
const CHECK_MPS: float = 80.0
const CHECK_WAY_S: float = 150.0
const CHECK_S: float = 60.0
## Its fighters fly round the one it checks this far off, m, and guard it as far, m.
const LOOK_M: float = 350.0
const LOOK_REACH_M: float = 3000.0
## The way ahead a ship needs to open its jump point and run in, m, and the room beside its hull; it turns to one for this long at most, s.
const RUN_M: float = 8000.0
const RUN_BESIDE_M: float = 700.0
const TURN_MOST_S: float = 40.0
## How far a freighter's way goes on, m.
const ROUTE_M: float = 40000.0

var services: GameServices = null
var story: CapitalEventStory = null
## Whether a check is over, and the freighter on its way.
var cleared: bool = false

var _groups: Array[FleetGroup] = []
var _sides: Array[Dictionary] = []
var _rooms: Dictionary[CapitalShip, HullRoom] = {}
var _hurt: Dictionary[int, bool] = {}  # the sides that have their damage
var _posed: Dictionary[int, bool] = {}
var _check_since_s: float = -1.0  # the freighter was told to stop; the patrol was free to fly there; it was there
var _way_since_s: float = -1.0
var _checked_s: float = -1.0
var _turns_since_s: float = -1.0
var _flies_on: Variant = null  # whether the freighters were last told so after the check (null: not told yet)


func _init(p_services: GameServices, p_story: CapitalEventStory, sides: Array[Dictionary], groups: Array[FleetGroup]) -> void:
	services = p_services
	story = p_story
	_sides = sides
	_groups = groups


func step() -> void:
	for k: int in _groups.size():
		var group: FleetGroup = _groups[k]
		if group.state == FleetGroup.State.WAITING:
			continue
		_hurt_side(k)
		if float(_sides[k]["clear_m"]) > 0.0:
			for ship: CapitalShip in group.live_capitals():
				StandAside.keep_clear(ship, float(_sides[k]["clear_m"]))
		if _sides[k]["does"] == CapitalEventData.CHECK and _check_since_s < 0.0 and _groups.size() == 2:
			_halt(group, _groups[1 - k])
		if group.state != FleetGroup.State.HERE:
			continue
		_pose(k)
		if not group.leaving:
			_act(k)


## The player's nearness has given `side` away.
func unmask(side: int) -> void:
	for c: Combatant in _groups[side].live_craft():
		c.targetable.reveal()
		c.targetable.broadcast_range_m = 0.0


## Whether every ship of the event that opens its own jump point has a clear way ahead of its bow. One that has not turns to where it is
## clear, for `TURN_MOST_S` at most.
func ready_to_leave() -> bool:
	if _turns_since_s < 0.0:
		_turns_since_s = SimClock.now()
	var ready: bool = true
	for group: FleetGroup in _groups:
		for ship: CapitalShip in group.live_capitals():
			if group.state != FleetGroup.State.HERE or not ship.can_open_jump_point():
				continue
			if not _rooms.has(ship):
				_rooms[ship] = HullRoom.new(ship)
			var half: Vector3 = ship.half_extents()
			var way: Vector3 = _rooms[ship].clear_way(RUN_M, Vector2(half.x, half.y).length() + RUN_BESIDE_M)
			var bow: Vector3 = -TierDirector.flying_basis(ship).z.normalized()
			if bow.angle_to(way) > deg_to_rad(HullRoom.TURN_DEG):
				ready = false
				_steer(ship, way, Vector3.ZERO)
	return ready or SimClock.now() - _turns_since_s > TURN_MOST_S


## The event is over: a ship that can only leave through the gate turns that way and waits there while its fighters come aboard, rather than
## fly on away from it. Once it has asked the gate, that flies it.
func wait_to_leave() -> void:
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	for group: FleetGroup in _groups:
		for ship: CapitalShip in group.live_capitals() if group.leaving else ([] as Array[CapitalShip]):
			var gate: Jumpgate = CapitalWithdraw.gate_for(ship, services.world) if not ship.can_open_jump_point() else null
			if gate != null and brains.withdrawing_via(ship) in [&"", CapitalWithdraw.VIA_NONE]:
				_steer(ship, (gate.global_position - TierDirector.flying_position(ship)).normalized(), Vector3.ZERO)


func _act(k: int) -> void:
	var group: FleetGroup = _groups[k]
	match _sides[k]["does"]:
		CapitalEventData.LIMP:
			_limp(group)
		CapitalEventData.DEPART:
			FleetSpawner.attach(services).leave(group)
		CapitalEventData.CHECK:
			if not _fights_back(group):
				_check(group, _groups[1 - k])
		CapitalEventData.PASS:
			if group.capitals.is_empty():
				_fly_on(group)
			elif group.closing == null and not _fights_back(group):
				var ahead: Vector3 = group.basis * Vector3.FORWARD
				for ship: CapitalShip in group.live_capitals():
					_steer(ship, ahead, ahead * PASS_MPS)
		CapitalEventData.STAND:
			if group.closing == null and not group.capitals.is_empty():
				_fights_back(group)


# A held fleet that is shot at is held no longer; whether its brains have the helm.
func _fights_back(group: FleetGroup) -> bool:
	if not group.held:
		return true
	var ships: Array[CapitalShip] = group.live_capitals()
	if ships.any(func(ship: CapitalShip) -> bool: return ship.damage != null and ship.damage.hull_fraction() < 0.999):
		group.held = false
		for ship: CapitalShip in ships:
			ship.release_helm()
	return not group.held


func _steer(ship: CapitalShip, heading: Vector3, moves: Vector3) -> void:
	if not _rooms.has(ship):
		_rooms[ship] = HullRoom.new(ship)
	var rest: Vector3 = services.world.rest_velocity()
	var safe: Array[Vector3] = _rooms[ship].course(heading, rest + moves, rest)
	ship.set_course(safe[0], safe[1])


# Slowly toward the station, whoever shoots at it.
func _limp(group: FleetGroup) -> void:
	var station: Station = services.far_props.station if services.far_props != null else null
	for ship: CapitalShip in group.live_capitals():
		var way: Vector3 = station.global_position - TierDirector.flying_position(ship) if station != null else group.basis * Vector3.FORWARD * LIMP_TO_M * 2.0
		var going: Vector3 = way.normalized() * LIMP_MPS if way.length() > LIMP_TO_M else Vector3.ZERO
		_steer(ship, way.normalized(), going)


# --- a check ------------------------------------------------------------------------------------------------------------------


# The patrol is out of its jump point: it tells the other side's freighters to stop, and its fighters go there.
func _halt(group: FleetGroup, other: FleetGroup) -> void:
	var transits: VortexTransits = VortexTransits.of(services.world)
	if other.live_craft().is_empty() or group.live_capitals().is_empty() or transits != null and transits.is_passing(group.live_capitals()[0]):
		return
	_check_since_s = SimClock.now()
	story.tell(&"checked")
	_stop(other)


func _send_fighters(group: FleetGroup, other: FleetGroup) -> void:
	for c: Combatant in group.live_craft():
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot != null and pilot.context.guard_name != "":
			BehaviourGuard.attach(pilot, null, other.live_craft()[0].targetable.display_name, Vector3(0.0, LOOK_M, 0.0), LOOK_REACH_M)


func _check(group: FleetGroup, other: FleetGroup) -> void:
	if _check_since_s < 0.0 or other.live_craft().is_empty():
		return
	var freighter: Ship = other.live_craft()[0].ship
	var now: float = SimClock.now()
	if _way_since_s < 0.0:
		_way_since_s = now
		_send_fighters(group, other)
	var ship: CapitalShip = group.live_capitals()[0] if not group.live_capitals().is_empty() else null
	if ship == null or cleared:
		return
	var way: Vector3 = TierDirector.flying_position(freighter) - TierDirector.flying_position(ship)
	var left: float = way.length() - CHECK_M
	if left <= 0.0 or now - _way_since_s > CHECK_WAY_S:
		if _checked_s < 0.0:
			_checked_s = now
		_steer(ship, way.normalized(), Vector3.ZERO)
		if now - _checked_s >= CHECK_S:
			cleared = true
			story.tell(&"cleared")
			_fly_on(other)
		return
	var able: ShipCapability = GateDepartureOrder.capability_of(ship)
	_steer(ship, way.normalized(), way.normalized() * minf(BigLane.speed(0.0, left, able), CHECK_MPS))


# The small craft stop where they are: with no way and no post their pilots brake and wait.
func _stop(group: FleetGroup) -> void:
	for c: Combatant in group.live_craft():
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot != null:
			pilot.context.route = null
			pilot.context.guard_post = null
			pilot.context.guard_name = ""


# Small craft with no warship of their own fly straight on; told once, and again after a check.
func _fly_on(group: FleetGroup) -> void:
	if _check_since_s >= 0.0 and not cleared or _flies_on == cleared:
		return
	_flies_on = cleared
	var on: Vector3 = group.basis * Vector3.FORWARD
	if cleared and not group.live_craft().is_empty():  # away from the ship that looked it over
		for ship: CapitalShip in _groups[1 - _groups.find(group)].live_capitals():
			on = (TierDirector.flying_position(group.live_craft()[0].ship) - TierDirector.flying_position(ship)).normalized()
	for c: Combatant in group.live_craft():
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot == null:
			continue
		var route := Route.new()
		route.name = "ONWARD"
		route.pace = Route.PACE_NONE
		route.cruise_mps = FREIGHTER_MPS
		route.add(services.world.to_universe(TierDirector.flying_position(c.ship) + on * ROUTE_M))
		pilot.context.guard_post = null
		BehaviourFollowPath.attach(pilot, route)


# --- what a side comes with ---------------------------------------------------------------------------------------------------


# Damage it brings along: the hull's share off its middle, one engine, and a drive that needs its time.
func _hurt_side(k: int) -> void:
	var side: Dictionary = _sides[k]
	if _hurt.has(k) or float(side["hull"]) >= 1.0 and float(side["drive_s"]) <= 0.0 or _groups[k].live_capitals().is_empty():
		return
	_hurt[k] = true
	for ship: CapitalShip in _groups[k].live_capitals():
		if float(side["drive_s"]) > 0.0 and ship.jump_drive != null:
			ship.jump_drive.spend(SimClock.now(), float(side["drive_s"]))
		if ship.damage == null or float(side["hull"]) >= 1.0:
			continue
		var engines: Array = ship.damage.engines.keys()
		if engines.size() > 1:
			ship.damage.hit_part("engine:%s" % engines[0], ship.damage.engines[engines[0]].hp)
		CarrierJumpsConsole.hurt(ship, (ship.damage.hull_fraction() - float(side["hull"])) * ship.damage.hull_max)


# A side that poses as another says so on its transponder, and its beacon is heard far off; it stands and waits.
func _pose(k: int) -> void:
	if _posed.has(k):
		return
	_posed[k] = true
	var side: Dictionary = _sides[k]
	if side["does"] == CapitalEventData.STAND and _groups[k].capitals.is_empty():
		_stop(_groups[k])
	for c: Combatant in _groups[k].live_craft():
		if side["poses_as"] != &"":
			c.targetable.disguise_as(side["poses_as"])
		if float(side["beacon_m"]) > 0.0:
			c.targetable.broadcast_range_m = float(side["beacon_m"])
	for ship: CapitalShip in _groups[k].live_capitals():
		if float(side["beacon_m"]) > 0.0:
			ship.targetable.broadcast_range_m = float(side["beacon_m"])
			ship.targetable.transponder_on = true
