class_name CarrierJumps
extends Node3D
## Fighters coming in behind a jump-capable ship (M6-T23, the maintainer's rule of 2026-11-13): a fighter cannot open a jump point,
## so a mission's or an encounter's raid that says `via: "carrier"` brings a carrier out of its own point first, and the
## fighters come out of that point with it. One carrier brings its whole group (fighters of one side arriving within `SHARE_M` in
## its first `SHARE_S`). Once its fighters are out it jumps back through a point it opens ahead of itself (or stays, by data), and
## leaves play at that point's black ring. One per World (at the identity under it), made on first use.
##
## The carriers are pooled (D22): `prepare` builds them at load, hidden and out of play; a run takes one and gives it back. The
## carrier holds its points (`JumpPointPool`'s rule): destroyed, or out of its hold range, its point collapses and kills the
## fighters still in the funnel. Its helm is the raid's from its arrival to its jump back (`CapitalBody.set_course`). Any ship may also leave
## through a capable ship's open departure point (`send_through_point`), as through a gate. Console: provider `carriers`.
##
## A raid comes behind the strike carrier (`CarrierPool.STRIKE_CARRIER`, a `CapitalShip`). Its fighters
## come in docked on its cradles and are launched once it is clear of its point, or out of its point beside it, by the raid's
## data (`carrier.arrival`). What a carrier decides while it works (standing off, calling fighters home, fleeing) is
## `CarrierManeuvers`; the pool is `CarrierPool`; the console is `CarrierJumpsConsole` (command `carrier`).

## A raid's carrier became a hulk: a kill. Its raid is over; the wreck stays in play until it is shot apart.
signal carrier_disabled(carrier: CapitalBody)

const NODE_NAME: StringName = &"CarrierJumps"
const CARRIER_SPEED_MPS: float = CarrierManeuvers.CARRIER_SPEED_MPS
const DEPART_AFTER_S: float = CarrierManeuvers.DEPART_AFTER_S
const DEFAULT_CLASS: StringName = CarrierPool.DEFAULT_CLASS
const RIDING_META: StringName = CarrierPool.RIDING_META
## What a carrier does once its fighters are out.
const THEN_DEPART: StringName = &"depart"
const THEN_STAY: StringName = &"stay"
const THENS: Array[StringName] = [THEN_DEPART, THEN_STAY]
## A fighter this close to a run's first, within its first second, comes through the same carrier.
const SHARE_M: float = 2000.0
const SHARE_S: float = 1.0
## Fighters coming out beside no hull are this far from the point's axis, as a share of the mouth's radius.
const RING_SHARE: float = 0.6
## Its departure point's mouth sits this many seconds of its speed ahead of its bow: the point is passable as its bow arrives.
const DEPART_LEAD_S: float = 1.5
## A carrier that has not gone through its departure point this long after starting to leave is taken out anyway, s.
const LEAVE_LIMIT_S: float = 60.0
## On its run into its own point its helm is told to fly this much faster than it does, m/s.
const RUN_AHEAD_MPS: float = 20.0
## Its departure point takes the carrier from the mouth to the ring in this long, s, as its arrival point brought it out: at its
## own cruise a big hull would crawl down its deep funnel, in the way of its craft flying in after it.
const SWALLOW_S: float = VortexTransit.MAX_TRANSIT_S
## A ship watched for a departure point keeps it open this much longer each tick, s.
const DEPARTURE_KEEP_S: float = 1.5
## A ship behind a point's opener is let go this much before the point stops taking ships in, s.
const LATE_S: float = 0.2

## The carrier pool, and what the carriers decide and count while they work.
var fleet: CarrierPool = CarrierPool.new()
var maneuvers: CarrierManeuvers = CarrierManeuvers.new()
var carriers_used: int:
	get: return maneuvers.carriers_used
	set(value): maneuvers.carriers_used = value
var fighters_brought: int:
	get: return maneuvers.fighters_brought
	set(value): maneuvers.fighters_brought = value
var carriers_departed: int:
	get: return maneuvers.carriers_departed
	set(value): maneuvers.carriers_departed = value
## Of those, the ones that left through a jumpgate, their drive still recharging.
var gate_departures: int:
	get: return maneuvers.gate_departures
	set(value): maneuvers.gate_departures = value
var departures_watched: int:
	get: return maneuvers.departures_watched
	set(value): maneuvers.departures_watched = value
## Runs refused because every carrier was out.
var refused: int:
	get: return maneuvers.refused
	set(value): maneuvers.refused = value
## Fighters launched from cradles, aboard when their carrier left and left behind, so far.
var fighters_launched: int:
	get: return maneuvers.fighters_launched
	set(value): maneuvers.fighters_launched = value
var fighters_recovered: int:
	get: return maneuvers.fighters_recovered
	set(value): maneuvers.fighters_recovered = value
var fighters_left_behind: int:
	get: return maneuvers.fighters_left_behind
	set(value): maneuvers.fighters_left_behind = value

## Carriers left dead in space by their raids so far.
var carriers_disabled: int = 0

var _runs: Array[CarrierRun] = []
var _wrecks: Array[CapitalBody] = []  # hulks whose raids are over: back to the pool once they are destroyed
var _departures: Array[Dictionary] = []  # {body, point, on_through, z, on_mouth, on_stay}
var departures: Array[Dictionary] = _departures  # the same list, for `JumpCollapser`: an entry's `until_s` set to 0 lets its ship go
var _crossed: Dictionary = {}  # points whose opener has crossed their mouth
var _due: Array[Dictionary] = []  # calls to make later: {at_s, call}
var _world: WorldFrame = null


## The carriers of `world`, made on first use.
static func attach(world: Node) -> CarrierJumps:
	if world == null or not is_instance_valid(world):
		return null
	var found := world.get_node_or_null(NodePath(NODE_NAME)) as CarrierJumps
	if found != null:
		return found
	var made := CarrierJumps.new()
	made.name = NODE_NAME
	world.add_child(made)
	return made


func _ready() -> void:
	_world = get_parent() as WorldFrame
	fleet.world = _world
	fleet.owner_node = self
	fleet.hooks = {"launched": _on_launched, "hit": maneuvers.on_carrier_hit, "beamed": maneuvers.on_carrier_beamed}
	maneuvers.world = _world
	maneuvers.tree = get_tree()
	maneuvers.leave = _leave
	maneuvers.retire = _retire
	maneuvers.run_of = run_of
	CarrierJumpsConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Builds carriers of `cls` (hidden, out of play) until there are `count` of them. Call at load: nothing is made in play.
func prepare(count: int, cls: StringName = DEFAULT_CLASS) -> void:
	fleet.prepare(count, cls)


## The class `faction`'s raids come behind.
static func class_for(faction: StringName) -> StringName:
	return CarrierPool.class_for(faction)


## Makes sure a carrier of `cls` is free, building one when none is (a hitch: for the console and tests, never in play).
func ensure_free(cls: StringName) -> void:
	fleet.ensure_free(cls)


## Carriers built, and free now.
func size() -> int:
	return fleet.size()


func free_count() -> int:
	return fleet.free_count()


## The carrier run a fighter of `faction` coming out at universe `at`, flying along `forward`, comes in with: one started close by
## in the last second, else a new one: a free carrier (of `options.class` when one is free, its faction's by default) opening a point
## from `pool` and slowing down at `at`, clear of it. `options.then` is `depart` (the default) or `stay`; `options.name` is what it is
## called while the raid lasts. In an asteroid field it comes out beside it (`JumpFields`). Null when it cannot (every carrier out, no point).
func run_for(pool: JumpPointPool, at: UniversePos, forward: Vector3, faction: StringName, options: Dictionary = {}) -> CarrierRun:
	if _world == null or pool == null:
		return null
	var local: Vector3 = _world.universe_to_local(at)
	var now: float = SimClock.now()
	for run: CarrierRun in _runs:
		if run.pool == pool and run.faction == faction and run.state == CarrierRun.State.ARRIVING \
				and now - run.started_s < SHARE_S and run.first_place.distance_to(local) < SHARE_M:
			return run
	var cap: CapitalBody = fleet.take(StringName(str(options.get("class", class_for(faction)))))
	if cap == null:
		refused += 1
		push_warning("CarrierJumps: no free carrier (%d built); prepare more at load" % fleet.size())
		return null
	var ahead: Vector3 = forward.normalized() if forward.length() > 1e-3 else Vector3.FORWARD
	var back: Vector3 = local - ahead * JumpPassageRules.out_m(cap.length_m())  # it has slowed down where it was asked for
	var place: Vector3 = back + JumpFields.room_for(cap, back, ahead)
	var up: Vector3 = Vector3.UP if absf(ahead.dot(Vector3.UP)) < 0.99 else Vector3.BACK
	var velocity: Vector3 = _rest() + ahead * CARRIER_SPEED_MPS
	fleet.unpark(cap, faction, Transform3D(Basis.looking_at(ahead, up), place), velocity)
	if not str(options.get("name", "")).strip_edges().is_empty():
		cap.targetable.display_name = str(options["name"]).strip_edges()
	var point: JumpVortex = pool.open_for(_world.to_universe(place), ahead, cap.widest_m(), JumpVortex.Direction.ARRIVAL, false, cap)
	if point == null:
		fleet.give_back(cap)
		return null
	carriers_used += 1
	var run := CarrierRun.new()
	run.carrier = cap
	run.pool = pool
	run.arrival = point
	run.faction = faction
	run.then = StringName(str(options.get("then", THEN_DEPART)))
	if not THENS.has(run.then):
		run.then = THEN_DEPART
	run.options = CarrierTactics.options(options, CapitalData.doctrine(faction))
	run.first_place = local
	run.started_s = now
	run.state_at_s = now
	run.weave_seed = hash([String(cap.name), carriers_used])  # its own weave, the same every time this raid is flown
	run.exit_velocity = velocity
	_runs.append(run)
	var transits: VortexTransits = VortexTransits.attach(_world)
	if transits != null:
		transits.begin_arrival(cap, point, cap.global_position, velocity)
	set_physics_process(true)
	return run


## Brings `body` (a fighter just taken from its pool) out of `run`'s point: it is moved to its own place round the point's axis,
## facing the carrier's way, and comes out of the ring there, leaving the mouth at `exit_velocity` (World frame).
func bring_through(run: CarrierRun, body: RigidBody3D, exit_velocity: Vector3) -> void:
	if run == null or body == null or not is_instance_valid(run.arrival):
		return
	# Docked on a cradle when the raid says so and one is free (M10-T19, Q29): it rides the carrier out and is launched after.
	# The carrier's fighters stay out of the low-attention tier while they are its own: parked there they read as lost,
	# and a carrier far from the player called the rest home at once (the maintainer's play-test, 2026-11-20).
	if body is Ship:
		run.tier_was[body] = (body as Ship).tier_exempt
	var dock: CarrierDock = run.carrier.pads if is_instance_valid(run.carrier) else null
	if dock != null and body is Ship and String(run.options["arrival"]) == String(CarrierTactics.ARRIVAL_DOCKED) \
			and dock.dock_now(body as Ship):
		body.set_meta(RIDING_META, true)
		run.arrival.spare(body)
		run.fighters.append(body)
		run.brought += 1
		fighters_brought += 1
		return
	var xform: Transform3D = ride_transform(run.arrival, run.fighters.size(), body)
	var exit_at: Vector3 = xform.origin
	if body is Ship:
		(body as Ship).reset_to(xform)
		(body as Ship).tier_exempt = true
	else:
		body.global_transform = xform
	body.linear_velocity = exit_velocity
	run.fighters.append(body)
	run.brought += 1
	fighters_brought += 1
	var transits: VortexTransits = VortexTransits.attach(_world)
	if transits != null:
		transits.begin_arrival(body, run.arrival, exit_at, exit_velocity)


## Where the `k`-th ship riding another's point comes out of it, World-local: its own spot round the axis, midway between the
## opener's hull and the rim, just in front of the mouth, facing the way out.
static func ride_transform(point: JumpVortex, k: int, body: Node) -> Transform3D:
	var frame: Transform3D = point.true_frame()
	var angle: float = float(k) * 2.39996323  # the golden angle: each ship its own spot
	var r: float = RING_SHARE * point.fit.mouth_radius_m
	if point.opener is CapitalBody:
		r = 0.5 * ((point.opener as CapitalBody).cross_radius_m() + point.fit.mouth_radius_m)
	var damageable: Damageable = Damageable.of(body)
	var ahead_m: float = damageable.bounding_radius if damageable != null and damageable.bounding_radius > 0.0 else 10.0
	return Transform3D(Basis.looking_at(-frame.basis.z, frame.basis.y), frame * Vector3(cos(angle) * r, sin(angle) * r, -ahead_m))


## Watches `body` (any ship) flying in to `point`, a departure point a capable ship holds: once it crosses the mouth it goes on down
## the funnel (`VortexTransits`) and `on_through(body)` runs at the ring. The point is kept open while it comes, and once its
## opener is through for as long as its own hold lasts (`JumpVortex.behind_opener_s`): one not in by then is let go, `extra.on_stay(body)`
## told. `extra.until_s` lets it go at that time whatever its opener does. `extra.on_near(body, seconds)` runs once when it is
## `extra.near_s` from the mouth, `extra.on_mouth(body)` as it crosses it; `extra.swallow_s` is the time the funnel takes it down in, where
## it is not left to fly it at its own speed.
func send_through_point(body: RigidBody3D, point: JumpVortex, on_through: Callable, extra: Dictionary = {}) -> void:
	cancel_departure(body)
	if body == null or point == null:
		return
	var entry: Dictionary = {"body": body, "point": point, "on_through": on_through,
			"z": PointRoute.start_z(point, body.global_position)}
	entry.merge(extra)  # `line_z`: how far before the mouth its middle is as the funnel takes it, m
	point.spare(body)  # going in on purpose: its pilot does not keep clear of the funnel, and the funnel does not kill it
	_departures.append(entry)
	departures_watched += 1
	set_physics_process(true)


## Stops watching `body` for a departure point: it keeps clear of the point again, as any ship does.
func cancel_departure(body: Node) -> void:
	for i: int in range(_departures.size() - 1, -1, -1):
		if _departures[i]["body"] == body:
			_keep_clear(_departures[i])
			_departures.remove_at(i)


# A ship no longer going in is not spared by the point it was sent to (the point's opener always is).
func _keep_clear(entry: Dictionary) -> void:
	var point := entry["point"] as JumpVortex
	if is_instance_valid(point) and is_instance_valid(entry["body"]) and entry["body"] != point.opener:
		point.unspare(entry["body"] as Node)


## The open departure points a capable ship holds now (where a ship with no gate in reach can leave).
func held_departures() -> Array[JumpVortex]:
	var out: Array[JumpVortex] = []
	for run: CarrierRun in _runs:
		if run.departure != null and is_instance_valid(run.departure) and run.departure.held \
				and run.departure.open_in_s(JumpVortex.Direction.DEPARTURE) < INF:
			out.append(run.departure)
	return out


## Calls `what` in `seconds` of the sim's time (at once when that is past).
func later(seconds: float, what: Callable) -> void:
	if seconds <= 0.0:
		what.call()
		return
	_due.append({"at_s": SimClock.now() + seconds, "call": what})
	set_physics_process(true)


func runs() -> Array[CarrierRun]:
	return _runs


## Ends `run`'s raid (its script, the console): a carrier standing off calls its fighters home and flees.
func end_raid(run: CarrierRun) -> void:
	if run != null:
		run.raid_ended = true


## Takes `carrier` out of play now, its docked fighters with it, with no point and no explosion (a mission's skip).
func dismiss(carrier: CapitalBody) -> void:
	if _wrecks.has(carrier):
		_wrecks.erase(carrier)
		fleet.give_back(carrier)
		return
	var run: CarrierRun = run_of(carrier)
	if run == null:
		return
	cancel_departure(carrier)
	_finish(run)
	fleet.give_back(carrier)


## Whether `carrier` is the wreck of a raid's carrier left a hulk (told as a kill then), still in play.
func is_wreck(carrier: CapitalBody) -> bool:
	return _wrecks.has(carrier)


## The run `carrier` flies now, or null.
func run_of(carrier: Node) -> CarrierRun:
	for run: CarrierRun in _runs:
		if run.carrier == carrier:
			return run
	return null


func _physics_process(_delta: float) -> void:
	for i: int in range(_runs.size() - 1, -1, -1):
		if i < _runs.size():
			_step_run(_runs[i])
	for due: Dictionary in _due.duplicate():
		if SimClock.now() >= float(due["at_s"]):
			_due.erase(due)
			(due["call"] as Callable).call()
	_step_departures()
	for i: int in range(_wrecks.size() - 1, -1, -1):
		if not is_instance_valid(_wrecks[i]) or JumpCapability.is_destroyed(_wrecks[i]):
			fleet.give_back(_wrecks[i])
			_wrecks.remove_at(i)
	set_physics_process(not _runs.is_empty() or not _departures.is_empty() or not _crossed.is_empty() or not _wrecks.is_empty() \
			or not _due.is_empty())


# One tick of one run: waiting for its fighters, holding, and leaving.
func _step_run(run: CarrierRun) -> void:
	var cap: CapitalBody = run.carrier
	if cap == null or not is_instance_valid(cap) or not cap.is_inside_tree() or JumpCapability.is_destroyed(cap):
		_finish(run)  # its pool collapses its points
		fleet.give_back(cap)
		return
	var transits: VortexTransits = VortexTransits.of(_world)
	if cap.is_hulk():
		# Dead in space: a kill. Its raid is over, the fighters it had called home fight on, those on its cradles stay
		# clamped, and the wreck stays in play until it is shot apart.
		maneuvers.abandon(run, cap)
		_finish(run)
		_wrecks.append(cap)
		carriers_disabled += 1
		carrier_disabled.emit(cap)
		return
	var now: float = SimClock.now()
	match run.state:
		CarrierRun.State.ARRIVING:
			if now - run.started_s < SHARE_S or _any_passing(run):
				return
			run.state = CarrierRun.State.HOLDING
			run.state_at_s = now
		CarrierRun.State.HOLDING:
			if cap.pads != null:
				if maneuvers.launching(run, cap, now):
					return
				if run.then != THEN_STAY:
					run.state = CarrierRun.State.STANDOFF
					run.state_at_s = now
					return
			if run.then == THEN_STAY:
				run.state = CarrierRun.State.STAYING  # it stays in play, drifting on its course, until the scene ends
				_clear_riding(run)
				_runs.erase(run)
				return
			if now - run.state_at_s < DEPART_AFTER_S:
				return
			maneuvers.close_arrival(run)
			if JumpCapability.drive_ready(cap, now) and maneuvers.has_way_to_open(cap):  # until then it holds its course (M8-T08)
				_leave(run)
		CarrierRun.State.STANDOFF:
			maneuvers.stand_off(run, cap, now)
		CarrierRun.State.FLEEING:
			if transits != null and transits.is_passing(cap):
				maneuvers.abandon(run, cap)  # in the gate's funnel: whoever is not aboard stays behind
				return
			maneuvers.flee_step(run, cap, now)
		CarrierRun.State.LEAVING:
			if now - run.state_at_s > LEAVE_LIMIT_S:
				_gone(run, cap)
			elif not cap.jump_anchor.is_empty() and (transits == null or not transits.is_passing(cap)):
				var bow: Vector3 = -cap.global_basis.z  # its engines stay open on the run
				cap.set_course(Vector3.ZERO, _rest() + bow * maxf((cap.linear_velocity - _rest()).dot(bow) + RUN_AHEAD_MPS, CARRIER_SPEED_MPS), true)


# The carrier lets its arrival point close and opens a departure point ahead of its bow, then flies into it.
func _leave(run: CarrierRun) -> void:
	var cap: CapitalBody = run.carrier
	maneuvers.close_arrival(run)
	var fwd: Vector3 = -cap.global_basis.z
	var mouth: Vector3 = cap.global_position + fwd * (cap.length_m() * 0.5 + CARRIER_SPEED_MPS * DEPART_LEAD_S)
	if not cap.jump_anchor.is_empty():  # a real hull says where it opens its point (M10-T19)
		mouth = cap.global_transform * (cap.jump_anchor["position"] as Vector3)
	cap.set_course(Vector3.ZERO, _rest() + fwd * maxf(run.out_mps, CARRIER_SPEED_MPS), true)  # under way again, into its point
	var xform := Transform3D(Basis.looking_at(-fwd, cap.global_basis.y), mouth)  # its way out faces the carrier: it flies in along +Z
	run.departure = run.pool.open_with(xform, VortexFit.for_ship(cap.widest_m(), cap.length_m()), JumpVortex.Direction.DEPARTURE,
			JumpPointPool.BY_RULE, cap)
	run.state = CarrierRun.State.LEAVING
	run.left_via = CarrierRun.VIA_POINT
	run.state_at_s = SimClock.now()
	if run.departure == null:
		_gone(run, cap)
		return
	if run.leave != null:
		run.leave.let_near(run.departure)
	send_through_point(cap, run.departure, func(_body: Node3D) -> void: _gone(run, cap),
			{"on_near": func(_body: Node3D, crosses_in_s: float) -> void: _craft_follow_point(run, run.departure, crosses_in_s),
			"near_s": CarrierLeave.TURN_S, "swallow_s": SWALLOW_S, "runs": true,
			"on_stay": func(_body: Node3D) -> void: _shut_out(run)})


# Its point closed before it was in: it flees on, by a gate or until its drive is ready again.
func _shut_out(run: CarrierRun) -> void:
	if run.state != CarrierRun.State.LEAVING:
		return
	run.state = CarrierRun.State.FLEEING
	run.state_at_s = SimClock.now()
	run.decided_s = -INF


# The carrier crosses its own point's mouth in `crosses_in_s`: its craft that can make it in time fly in after it (`CarrierManeuvers`).
func _craft_follow_point(run: CarrierRun, point: JumpVortex, crosses_in_s: float) -> void:
	if point == null or not is_instance_valid(point):
		return
	maneuvers.craft_to_follow(run, func(leave: CarrierLeave) -> void: leave.follow_point(point, self, crosses_in_s))


# The carrier went through its departure point's ring (or gave up): back to the pool.
func _gone(run: CarrierRun, cap: CapitalBody) -> void:
	cancel_departure(cap)
	if run.state == CarrierRun.State.LEAVING:
		carriers_departed += 1
	_finish(run)
	fleet.give_back(cap)


# The run is over and its carrier goes back to the pool.
func _retire(run: CarrierRun, cap: CapitalBody) -> void:
	_finish(run)
	fleet.give_back(cap)


func _finish(run: CarrierRun) -> void:
	if is_instance_valid(run.carrier):
		maneuvers.drop_gate(run, run.carrier)
	if run.leave != null:
		run.leave.cancel()
		run.leave = null
	_clear_riding(run)
	for body: RigidBody3D in run.fighters:  # those still flying are the tier's again
		if is_instance_valid(body) and body is Ship and body.is_visible_in_tree():
			(body as Ship).tier_exempt = bool(run.tier_was.get(body, false))
	run.state = CarrierRun.State.DONE
	_runs.erase(run)


# A fighter left its cradle: it rides in no longer.
func _on_launched(ship: Ship) -> void:
	if is_instance_valid(ship) and ship.has_meta(RIDING_META):
		ship.remove_meta(RIDING_META)
	for run: CarrierRun in _runs:
		if is_instance_valid(ship) and run.fighters.has(ship):
			ship.tier_exempt = true


# None of the run's fighters is riding in any more (launched, or the run is over).
func _clear_riding(run: CarrierRun) -> void:
	for body: RigidBody3D in run.fighters:
		if is_instance_valid(body) and body.has_meta(RIDING_META):
			body.remove_meta(RIDING_META)


# Whether the carrier or any of its fighters is still in its arrival point's funnel.
func _any_passing(run: CarrierRun) -> bool:
	var transits: VortexTransits = VortexTransits.of(_world)
	if transits == null:
		return false
	if transits.is_passing(run.carrier):
		return true
	for body: RigidBody3D in run.fighters:
		if is_instance_valid(body) and transits.is_passing(body):
			return true
	return false


# Hands each watched ship to its point's funnel once it crosses the mouth while the point lets it pass; once the point's opener
# is through, the rest have the point's own hold to follow it in.
func _step_departures() -> void:
	var transits: VortexTransits = VortexTransits.of(_world)
	var now: float = SimClock.now()
	for i: int in range(_departures.size() - 1, -1, -1):
		if i >= _departures.size():
			continue
		var entry: Dictionary = _departures[i]
		var body := entry["body"] as RigidBody3D
		var point := entry["point"] as JumpVortex
		if not is_instance_valid(body) or not body.is_inside_tree() or not is_instance_valid(point) or not point.is_active() \
				or JumpCapability.is_destroyed(body):
			_departures.remove_at(i)
			if is_instance_valid(body) and body.is_inside_tree() and not JumpCapability.is_destroyed(body):
				_tell_stay(entry)  # the point went without it
			continue
		var own := body as CapitalBody if body == point.opener and bool(entry.get("runs", false)) else null  # it runs in
		if own != null:
			body.apply_central_force(JumpRun.push(own, point, _rest()) * body.mass)
		if JumpRun.left_s(point) <= 0.0 and not JumpRun.nearly_in(body, point, _rest()):  # the drive holds it no longer
			_departures.remove_at(i)
			if body == point.opener:
				point.held = false
				point.close()
			_keep_clear(entry)
			_tell_stay(entry)
			continue
		if point.behind_opener_s() <= LATE_S or now >= float(entry.get("until_s", INF)):
			_departures.remove_at(i)  # too late to follow its opener: it stays
			point.let_off(body)
			_keep_clear(entry)
			_tell_stay(entry)
			continue
		var local: Vector3 = point.true_frame().affine_inverse() * body.global_position
		var was_z: float = entry["z"]
		entry["z"] = local.z
		if entry.has("on_near"):
			var closing_mps: float = (body.linear_velocity - _rest()).dot(point.true_frame().basis.z)
			var left_s: float = minf(JumpRun.cross_s(-local.z, maxf(closing_mps, 1.0), JumpRun.accel_mps2(own) if own != null else 0.0), 1.0e4)
			if left_s <= float(entry["near_s"]):
				var on_near: Callable = entry["on_near"]
				entry.erase("on_near")
				on_near.call(body, left_s)
		point.extend(DEPARTURE_KEEP_S)
		var inside: bool = point.fit.contains(Vector2(local.x, local.y), 1.1)
		if was_z < float(entry.get("line_z", 0.0)) and local.z >= float(entry.get("line_z", 0.0)) and inside and point.is_passable_for(JumpVortex.Direction.DEPARTURE):
			_departures.remove_at(i)
			if body == point.opener:
				_crossed[point] = true
			var on_mouth: Callable = entry.get("on_mouth", Callable())
			if on_mouth.is_valid():
				on_mouth.call(body)
			var on_through: Callable = entry["on_through"]
			if transits == null or not transits.begin_departure(body, point, on_through, float(entry.get("swallow_s", 0.0))):
				on_through.call(body)
	_hold_for_craft(now)


## `body` runs into its own point from now on (`runs`), or no longer.
func set_running(body: Node, runs: bool) -> void:
	for entry: Dictionary in _departures:
		if entry["body"] == body:
			entry["runs"] = runs


func _tell_stay(entry: Dictionary) -> void:
	var on_stay: Callable = entry.get("on_stay", Callable())
	if on_stay.is_valid():
		on_stay.call(entry["body"])


# A point whose opener has gone through holds while ships that followed it are in its funnel.
func _hold_for_craft(now: float) -> void:
	for point: Variant in _crossed.keys():
		if not is_instance_valid(point) or not (point as JumpVortex).is_active():
			_crossed.erase(point)
			continue
		var p := point as JumpVortex
		if p.passing > 0:
			p.craft_until_s = now + DEPARTURE_KEEP_S
			p.extend(DEPARTURE_KEEP_S)


func _rest() -> Vector3:
	return _world.rest_velocity() if _world != null and is_instance_valid(_world) else Vector3.ZERO
