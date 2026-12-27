class_name LinerTraffic
extends RefCounted
## The Asimov liners of the station's traffic (M10-T53, Q85): a liner comes out of the jumpgate, flies to a standoff spot off
## the docking sphere and holds there; its two shuttles (the bay's crew shuttle and Kestrel) leave its bay, fly into
## Babylon 5's main docking bay by the lane, queuing with the other traffic, wait inside to unload, come out and are taken
## back into the bay, then fly the same trip again to load; when its stay is over and its shuttles are home it leaves through
## the gate. `StationTraffic` owns it, steps it once a tick and gives it the console.
##
## - **The liner** is a `CapitalShip` flown by its helm's orders (`set_course`), looked at twice a second; out of the
##   low-attention tier for its visit, as the lane's ships are.
## - **The shuttles** are its hangar's own, flown by `LinerShuttles`.
## - **The schedule** (`LinerSchedule`) runs on the traffic's own clock while the run is on: the next visit is timed from the
##   last liner leaving its spot, and no visit starts while a liner is at the station or on its way in.
## - A liner that is disabled or destroyed ends its visit where it is; its shuttles out leave through the gate.

const TYPE: StringName = &"ea_asimov"
## How often a liner's course and its shuttles are looked at, s.
const DECIDE_S: float = 0.5
## A liner within this of its spot turns its bow to where its shuttles fly, m.
const TURN_IN_M: float = 600.0
## It holds once it is this slow against the station, m/s.
const HOLD_MPS: float = 3.0
## The bow leads off the line to its target by up to this much to take out a drift across it of at least this much, rad, m/s.
const BOW_LEAD_MAX_RAD: float = 0.35
const BOW_LEAD_MIN_MPS: float = 1.0
## A liner whose departure the gate did not take (an arrival had it) is let go this far past the gate, m.
const PAST_GATE_M: float = 1500.0
## One liner at a time comes out of the gate: the next waits until the last is this far from it, m.
const GATE_CLEAR_M: float = 3000.0
## Nor do two fly out together: a liner leaves its spot once the one ahead is this far from it, m.
const OUT_GAP_M: float = 8000.0
## With no gate it is let go this far from its spot, m.
const NO_GATE_OUT_M: float = 12000.0
## Out of the gate a liner leaves the small ships' lanes for the height of its own (`BigLane.LINER_M`) over this far, m; it is there this
## much short of it. How far one reaches from its middle, for the gate to see its way clear, m.
const LANE_OUT_M: float = 7000.0
const LANE_NEAR_M: float = 1000.0
const LINER_REACH_M: float = 320.0
## A wreck this near a standoff spot keeps the next liner off it, m.
const WRECK_CLEAR_M: float = 2000.0
## Where `view` puts the player: this far from the liner on the side away from the docking sphere and this far above it,
## m, looking this far under it (the liner in the upper half of the view, the sphere beyond it).
const VIEW_BACK_M: float = 1000.0
const VIEW_UP_M: float = 300.0
const VIEW_UNDER_M: float = 250.0

var traffic: StationTraffic = null
var schedule: LinerSchedule = LinerSchedule.new()
var visits: Array[LinerVisit] = []
## Its speed on the run and the braking its approach counts on, the standoff spots (station frame), how near a spot counts
## as there.
var cruise_mps: float = 120.0
var brake_mps2: float = 0.2
var spots: Array[Vector3] = StandoffArea.DEFAULT_SPOTS.duplicate()
var arrive_m: float = 150.0
## Visits the schedule started, liners that came and that left.
var visits_started: int = 0
var liners_come: int = 0
var liners_left: int = 0
## The traffic clock time of the next scheduled visit (-1: not drawn yet).
var next_at_s: float = -1.0
## What a tick of the liners costs: the last one and the mean, microseconds (0 with no liner in play).
var last_us: int = 0
var total_us: int = 0
var ticks: int = 0

var shuttles: LinerShuttles = null
var inside_s: Vector2:
	get: return shuttles.inside_s
	set(value): shuttles.inside_s = value
var aboard_s: Vector2:
	get: return shuttles.aboard_s
	set(value): shuttles.aboard_s = value
var trips_flown: int:
	get: return shuttles.trips_flown

var _wrecks: Array[CapitalShip] = []  # liners lost, adrift until the player is far off
var _data: Dictionary = {}
var _decide_s: float = 0.0
var _asked: int = 0


func _init(p_traffic: StationTraffic) -> void:
	traffic = p_traffic
	var has: bool = traffic != null
	shuttles = LinerShuttles.new(visits, traffic.adopt_docking if has else Callable(), traffic.send_out if has else Callable(),
			traffic.forget if has else Callable())


## Reads traffic.json's `liner` block; absent keys keep their defaults.
func load_data(data: Dictionary) -> void:
	_data = data
	cruise_mps = maxf(float(data.get("cruise_mps", cruise_mps)), 1.0)
	brake_mps2 = maxf(float(data.get("brake_mps2", brake_mps2)), 0.01)
	arrive_m = maxf(float(data.get("arrive_m", arrive_m)), 10.0)
	shuttles.home_ahead_m = maxf(float(data.get("home_ahead_m", shuttles.home_ahead_m)), 100.0)
	shuttles.inside_s = LinerSchedule.span_of(data.get("inside_s"), shuttles.inside_s)
	shuttles.aboard_s = LinerSchedule.span_of(data.get("aboard_s"), shuttles.aboard_s)
	# The spots are the oversize hulls' standoff area (M10-T101), shared with the player.
	var area: StandoffArea = StandoffArea.from_data(data)
	if area.spots.size() >= LinerSchedule.MAX_AT_ONCE:
		spots = area.spots
	schedule = LinerSchedule.from_data(data, schedule.seed_value, ShipNames.names_for(TYPE).size())


## Liners in play (asked of the gate, at the station or flying out).
func in_play() -> int:
	return visits.size()


## The liner called `liner_name`, or null.
func visit_named(liner_name: String) -> LinerVisit:
	return shuttles.visit_named(liner_name)


## Every visit in a line each, or "none".
func text() -> String:
	var parts := PackedStringArray()
	for visit: LinerVisit in visits:
		parts.append(visit.text())
	return "; ".join(parts) if not parts.is_empty() else "none"


## Seconds of the traffic's clock until the next scheduled visit (-1: none is timed, as while a liner is at the station).
func next_in_s() -> float:
	return maxf(next_at_s - traffic.elapsed_s, 0.0) if next_at_s >= 0.0 and not _visiting() else -1.0


## The mean cost of a tick with a liner in play, microseconds.
func mean_us() -> float:
	return float(total_us) / float(ticks) if ticks > 0 else 0.0


## A liner comes through the gate and calls at the station for `stay_s` (under 0: drawn from the data's range). `near` starts
## it holding at its spot instead (also the way in a scenario with no gate). Returns "" or why not.
func start(stay_s: float = -1.0, near: bool = false, name_index: int = -1) -> String:
	if not traffic.lanes_ready():
		return "the station takes no traffic now"
	if in_play() >= LinerSchedule.MAX_AT_ONCE:
		return "%d liners are here already" % LinerSchedule.MAX_AT_ONCE
	var gate: Jumpgate = _gate()
	if gate == null and not near:
		return "no jumpgate in this scenario (traffic liner near)"
	_asked += 1
	var visit := LinerVisit.new()
	visit.name = _free_name(name_index if name_index >= 0 else hash([_seed(), "liner asked", _asked]))
	visit.slot = _free_slot()
	visit.stay_s = stay_s if stay_s >= 0.0 else lerpf(schedule.stay_s.x, schedule.stay_s.y, _unit("stay asked", _asked))
	visits.append(visit)
	traffic.last_event = "liner %s" % visit.name
	if not near:
		return ""  # asked of the gate in its turn (`_ask_gate`)
	_place(visit, Transform3D(Basis.looking_at(_face(visit), Vector3.UP), _spot(visit)), Vector3.ZERO)
	if visit.ship == null:
		return "%s is not generated (scripts/gen_assets.sh, then import)" % TYPE
	visit.phase = LinerVisit.HOLDING
	return ""


## Puts the player beside and above the last liner started, the docking sphere beyond it: its shuttles leave its bow and
## come home in view. "" or why not.
func view() -> String:
	var services: GameServices = traffic.services
	if visits.is_empty() or visits[visits.size() - 1].ship == null:
		return "no liner at the station to look at"
	if not services.player_alive:
		return "no player to move"
	services.world.return_home()  # the station's rail first (M7-T71)
	var visit: LinerVisit = visits[visits.size() - 1]
	var station: Station = traffic.station()
	var up: Vector3 = station.global_basis.y
	var spot: Vector3 = visit.ship.global_position
	var at: Vector3 = spot - (station.global_transform * traffic.plan.mouth - spot).normalized() * VIEW_BACK_M + up * VIEW_UP_M
	services.ship.reset_to(Transform3D(Basis.looking_at((spot - up * VIEW_UNDER_M - at).normalized(), up), at))
	services.ship.linear_velocity = services.world.rest_velocity()
	services.ship.angular_velocity = Vector3.ZERO
	return ""


## Ends every visit: the liners leave the world and their shuttles go back to their pools. Returns how many liners.
func clear() -> int:
	var n: int = visits.size()
	for visit: LinerVisit in visits.duplicate():
		_remove(visit)
	return n


## One tick: the schedule, the shuttles kept inside the station, and twice a second every liner's course and shuttles.
func step(delta: float) -> void:
	_run_schedule()
	if not _wrecks.is_empty():
		FleetRelease.drop_far_hulks(_wrecks, traffic.services)
	if visits.is_empty():
		last_us = 0
		return
	var t0: int = Time.get_ticks_usec()
	shuttles.keep_all_inside(traffic.services, traffic.station(), traffic.plan)
	_decide_s += delta
	if _decide_s >= DECIDE_S:
		for visit: LinerVisit in visits.duplicate():
			_step_visit(visit, _decide_s)
		_decide_s = 0.0
	last_us = Time.get_ticks_usec() - t0
	total_us += last_us
	ticks += 1


## A shuttle of ours is through the station's inner doors and they have shut: it waits inside, out of everyone's way.
func shuttle_inside(entry: Dictionary) -> void:
	shuttles.shuttle_inside(entry, traffic.services, traffic.station(), traffic.plan)


## A shuttle of ours is clear of the station's lane: it flies home to its liner instead of leaving. False when it has no
## liner to go to (it leaves as any civilian does).
func take_home(entry: Dictionary) -> bool:
	return shuttles.take_home(entry, traffic.services.world)


# --- the schedule -----------------------------------------------------------------------------------------------


# Starts the next visit when its time has come: the run on, nobody sheltering, and no liner at the station or on its way.
func _run_schedule() -> void:
	if not traffic.auto or traffic.sheltering or _gate() == null:
		return
	if schedule.seed_value != _seed():
		schedule.seed_value = _seed()
		next_at_s = -1.0
	if next_at_s < 0.0:
		next_at_s = traffic.elapsed_s + schedule.wait_s(visits_started)
	if _visiting() or traffic.elapsed_s < next_at_s or not traffic.lanes_ready():
		return
	var index: int = visits_started
	visits_started += 1
	next_at_s = INF  # timed again when its last liner leaves its spot
	for k: int in mini(schedule.liners(index), LinerSchedule.MAX_AT_ONCE - in_play()):
		var why: String = start(schedule.stay(index, k), false, schedule.name_index(index, k))
		if not why.is_empty():
			traffic.last_event = "liner (auto): %s" % why
	_time_next()


func _visiting() -> bool:
	for visit: LinerVisit in visits:
		if visit.visiting():
			return true
	return false


# --- the liner --------------------------------------------------------------------------------------------------


# Builds the visit's liner at `at` (World) with `velocity` against the station, its hangar driven from here.
func _place(visit: LinerVisit, at: Transform3D, velocity: Vector3) -> void:
	var world: WorldFrame = traffic.services.world
	var liner: CapitalShip = CapitalShip.create(TYPE, ShipCatalog.data().faction(TYPE), visit.name, world.rest_velocity() + velocity)
	if liner == null:
		_remove(visit)
		return
	liner.tier_exempt = true  # flown in full for its visit, wherever the player is
	var aboard: Dictionary = liner.hangar.stock.duplicate() if liner.hangar != null else {}
	if liner.hangar != null:
		# Placed empty and stocked on its first look: a hangar placed with its craft builds them into the pool anew, and
		# every visit would leave two more ships there. A launch takes a free one, or builds it then.
		liner.hangar.empty()
	world.spawn(liner, world.to_universe(at.origin), at.basis)
	liner.set_course(-at.basis.z, world.rest_velocity() + velocity, true)
	visit.ship = liner
	visit.phase = LinerVisit.INBOUND
	liners_come += 1
	if liner.hangar == null:
		return
	shuttles.board(visit, liner, aboard, traffic.services)


func _step_visit(visit: LinerVisit, dt: float) -> void:
	if visit.phase == LinerVisit.GATE:
		_ask_gate(visit)
		return
	if not liner_fit(visit):
		_abandon(visit)
		return
	visit.ship.tier_exempt = true
	if not visit.stocked and visit.ship.hangar != null:
		visit.stocked = true
		visit.ship.hangar.stock_from_loadout()
	match visit.phase:
		LinerVisit.INBOUND:
			if visit.on_lane:  # out of the gate, not yet at its lane's height
				var gate: Jumpgate = _gate()
				var top: Vector3 = BigLane.way_out(_lane_m(visit), LANE_OUT_M) if gate != null else Vector3.ZERO
				visit.on_lane = gate != null and gate.local_of(visit.ship.global_position).z > top.z + LANE_NEAR_M
				if visit.on_lane:
					_fly_to(visit, gate.global_transform * top, false)
			elif _fly_to(visit, _spot(visit), true) < arrive_m and _speed(visit) < HOLD_MPS:
				visit.phase = LinerVisit.HOLDING
				traffic.last_event = "liner %s holds off the docking sphere" % visit.name
		LinerVisit.HOLDING:
			_fly_to(visit, _spot(visit), true)
			visit.held_s += dt
			for s: Dictionary in visit.shuttles:
				var stranded: Dictionary = shuttles.strand(visit, s)
				if not stranded.is_empty():
					traffic.send_away(stranded)
				shuttles.step(visit, s, dt, traffic.services, traffic.sheltering, traffic.lanes_ready, traffic.lane_taken)
			var over: bool = visit.held_s >= visit.stay_s
			if over and visit.shuttles_home() and not traffic.sheltering and _way_out_clear(visit):
				_leave(visit)
		LinerVisit.OUTBOUND:
			_fly_out(visit)


# Asks the gate for the visit's arrival once no other liner is waiting for the vortex, still near the gate, or flying out
# toward it (the way out and the way in share the gate's axis).
func _ask_gate(visit: LinerVisit) -> void:
	var gate: Jumpgate = _gate()
	if visit.asked or gate == null:
		return
	for other: LinerVisit in visits:
		if other == visit:
			continue
		if (other.phase == LinerVisit.GATE and other.asked) or other.phase == LinerVisit.OUTBOUND \
				or (other.phase == LinerVisit.INBOUND and is_instance_valid(other.ship)
				and other.ship.global_position.distance_to(gate.global_position) < GATE_CLEAR_M):
			return
	visit.asked = true
	gate.traffic.ask_big_arrival(func() -> void:
		if not visit.in_play():
			return
		var at: Transform3D = gate.arrival_transform()
		_place(visit, at, -at.basis.z * cruise_mps)
		visit.on_lane = true
		if visit.ship != null:
			gate.bring_through(visit.ship), BigLane.first_leg(BigLane.way_out(_lane_m(visit), LANE_OUT_M)), LINER_REACH_M, "liner %s" % visit.name)


# Whether no liner that left before it is still near on the way out.
func _way_out_clear(visit: LinerVisit) -> bool:
	for other: LinerVisit in visits:
		if other != visit and other.phase == LinerVisit.OUTBOUND and is_instance_valid(other.ship) \
				and other.ship.global_position.distance_to(visit.ship.global_position) < OUT_GAP_M:
			return false
	return true


# Flies the liner's helm at `target` (World): at cruise, or with `stop` slowing to rest there. Returns how
# far it is.
func _fly_to(visit: LinerVisit, target: Vector3, stop: bool) -> float:
	var liner: CapitalShip = visit.ship
	var rest: Vector3 = traffic.services.world.rest_velocity()
	var to: Vector3 = target - liner.global_position
	var dist: float = to.length()
	var along: Vector3 = to / dist if dist > 1.0 else Vector3.ZERO
	var speed: float = cruise_mps
	if stop:
		speed = minf(cruise_mps, sqrt(2.0 * brake_mps2 * maxf(dist - 0.3 * arrive_m, 0.0)))
	var wanted: Vector3 = along * speed
	var course: Array[Vector3] = [_bow(along, wanted - (liner.linear_velocity - rest)) if dist > TURN_IN_M or not stop else _face(visit), rest + wanted]
	if visit.phase != LinerVisit.HOLDING:  # at its spot its shuttles come alongside, and it keeps still for them
		if visit.room == null:
			visit.room = HullRoom.new(liner)
		course = visit.room.course(course[0], course[1], rest)
	liner.set_course(course[0], course[1], true)
	return dist


# The way the bow points on the way to a target `along`, the helm `error` from its wanted velocity: turned a little so its
# drive (mains speeding up, retros slowing down) also takes out the drift across the line, which a bow held on the line
# never meets (a liner out of the gate aimed at the station's middle, bound for a spot off its bow 10 km away).
static func _bow(along: Vector3, error: Vector3) -> Vector3:
	var across: Vector3 = error - along * error.dot(along)
	if along == Vector3.ZERO or across.length() < BOW_LEAD_MIN_MPS:
		return along
	var push: Vector3 = error if error.dot(along) >= 0.0 else -error
	var angle: float = minf(along.angle_to(push), BOW_LEAD_MAX_RAD)
	var axis: Vector3 = along.cross(push)
	return along.rotated(axis.normalized(), angle) if axis.length() > 1e-6 else along


func _speed(visit: LinerVisit) -> float:
	return (visit.ship.linear_velocity - traffic.services.world.rest_velocity()).length()


# Its stay is over and its shuttles are home: back to the gate, and the next visit is timed from now.
func _leave(visit: LinerVisit) -> void:
	visit.phase = LinerVisit.OUTBOUND
	traffic.last_event = "liner %s leaves for the gate" % visit.name
	var gate: Jumpgate = _gate()
	if gate != null:
		gate.traffic.ask_departure([visit.ship] as Array[Node3D], func(_body: Node3D) -> void: _gone(visit),
				{"cruise_mps": cruise_mps, "own_way": true, "lane_m": _lane_m(visit)}, "liner %s" % visit.name)
	_time_next()


# The way out: down its lane toward the gate (`BigLane`); once in line the gate's traffic control flies it, to its waiting place and through
# with its turn. With no gate, straight on until it is far off.
func _fly_out(visit: LinerVisit) -> void:
	var gate: Jumpgate = _gate()
	if gate == null:
		var bow: Vector3 = -visit.ship.global_basis.z
		if _fly_to(visit, visit.ship.global_position + bow * 10000.0, false) > 0.0 \
				and visit.ship.global_position.distance_to(_spot(visit)) > NO_GATE_OUT_M:
			_gone(visit)
		return
	var local: Vector3 = gate.local_of(visit.ship.global_position)
	if not (gate.traffic.rules as GateTraffic).flies(visit.ship):
		_fly_to(visit, gate.global_transform * (BigLane.way_in(local, _lane_m(visit)) if local.z < BigLane.JOIN_Z else gate.departure_point), false)
	if local.z > PAST_GATE_M:
		gate.cancel_departure(visit.ship)
		_gone(visit)


# The height of its lane off the gate's axis: over the small ships' lanes for a spot over the docking lane, else under them.
func _lane_m(visit: LinerVisit) -> float:
	return -BigLane.LINER_M if _gate().local_of(_spot(visit)).y > 0.0 else BigLane.LINER_M


# Through the gate: the liner leaves the world.
func _gone(visit: LinerVisit) -> void:
	if not visit.in_play():
		return
	liners_left += 1
	traffic.last_event = "liner %s left" % visit.name
	_remove(visit)


func _remove(visit: LinerVisit) -> void:
	visit.phase = LinerVisit.GONE
	visits.erase(visit)
	_time_next()
	for s: Dictionary in visit.shuttles:
		LinerShuttles.restore(s)
		traffic.forget(s["entry"])
	var liner: CapitalShip = visit.ship
	visit.ship = null
	if liner == null or not is_instance_valid(liner):
		return
	# Craft still out go back to their pools with their liner (a visit cleared midway).
	if liner.hangar != null:
		for out: Dictionary in liner.hangar.craft_out():
			var c: Combatant = out["combatant"]
			if c != null and is_instance_valid(c.ship):
				c.targetable.broadcast_range_m = 0.0
				traffic.services.ships.release(c)
	var gate: Jumpgate = _gate()
	if gate != null:
		gate.cancel_departure(liner)
	liner.leave_play()
	liner.queue_free()


# The liner is disabled or gone: its visit ends, and its shuttles still out leave as any civilian does.
func _abandon(visit: LinerVisit) -> void:
	for s: Dictionary in visit.shuttles:
		if s.get("combatant") == null or not LinerShuttles.flies(s):
			continue
		var entry: Dictionary = s["entry"]
		entry.erase("liner")
		if is_instance_valid(visit.ship) and visit.ship.hangar != null:
			visit.ship.hangar.hand_over((s["combatant"] as Combatant).ship)  # or it would leave play with the lost liner
		if s["leg"] == LinerVisit.INSIDE:
			LinerShuttles.restore(s)
			traffic.send_out(entry)
		elif s["leg"] == LinerVisit.HOME:
			traffic.send_away(entry)
	visit.phase = LinerVisit.GONE
	visits.erase(visit)
	if is_instance_valid(visit.ship):
		if visit.ship.is_hulk():
			_wrecks.append(visit.ship)
		else:
			FleetRelease.free_ship(visit.ship, traffic.services.ships)
	traffic.last_event = "liner %s is lost" % visit.name
	_time_next()


# Once no liner is at the station or on its way, the next visit is timed from now.
func _time_next() -> void:
	if not _visiting() and next_at_s == INF:
		next_at_s = traffic.elapsed_s + schedule.wait_s(visits_started)


## Whether the visit's liner is still in play and able to fly.
static func liner_fit(visit: LinerVisit) -> bool:
	var liner: CapitalShip = visit.ship
	return liner != null and is_instance_valid(liner) and liner.is_inside_tree() and not liner.is_hulk() \
			and not liner.damage.is_destroyed and not JumpCapability.is_destroyed(liner)


# --- places -----------------------------------------------------------------------------------------------------


func _gate() -> Jumpgate:
	return traffic.services.gates.gate() if traffic.services != null and traffic.services.gates != null else null


func _seed() -> int:
	return traffic.services.scenario_seed if traffic.services != null else 0


func _unit(what: String, index: int) -> float:
	return LinerShuttles.unit(_seed(), what, index)


# The visit's standoff spot, World.
func _spot(visit: LinerVisit) -> Vector3:
	return traffic.station().global_transform * spots[visit.slot % spots.size()]


# Where its bow points while it holds: at the docking bay's waiting points, where its shuttles fly.
func _face(visit: LinerVisit) -> Vector3:
	var lane: Array[Dictionary] = traffic.plan.dock_in
	var inward: Vector3 = ((lane[1]["at"] as Vector3) - (lane[0]["at"] as Vector3)).normalized()
	var entry: Vector3 = traffic.station().global_transform * ((lane[0]["at"] as Vector3) - inward * StationTraffic.ENTRY_OUT_M)
	return (entry - _spot(visit)).normalized()


# The lowest standoff spot no liner in play holds, one a wreck lies at only when there is no other.
func _free_slot() -> int:
	var taken: Array = visits.map(func(visit: LinerVisit) -> int: return visit.slot)
	var free: Array = range(taken.size() + spots.size()).filter(func(slot: int) -> bool: return not taken.has(slot))
	for slot: int in free:
		if slot < spots.size() and not _wreck_at(traffic.station().global_transform * spots[slot]):
			return slot
	return free[0]


func _wreck_at(spot: Vector3) -> bool:
	return _wrecks.any(func(wreck: Variant) -> bool:
		return is_instance_valid(wreck) and (wreck as Node3D).global_position.distance_to(spot) < WRECK_CLEAR_M)


# The name at `index` of the hull's list, or the next one no liner in play wears.
func _free_name(index: int) -> String:
	var faction: StringName = ShipCatalog.data().faction(TYPE)
	var count: int = maxi(ShipNames.names_for(TYPE).size(), 1)
	for step: int in count:
		var liner_name: String = ShipNames.pick(TYPE, faction, (absi(index) + step) % count)
		if liner_name.is_empty():
			break
		if visit_named(liner_name) == null:
			return liner_name
	return "%s %d" % [ShipCatalog.entry_text(TYPE, "name"), _asked]
