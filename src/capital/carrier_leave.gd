class_name CarrierLeave
extends RefCounted
## A carrier leaving with its fighters, from the call to the last one through (`CapitalBrains` and the raids run it for AI
## carriers; a flown one's pilot calls the same steps).
##
## - **Called up** (`call_up`): with hostiles near nobody docks, the fighters form up; else they dock first.
## - **When to go** (`verdict`, asked again all the while): once every fighter is close enough; at once when the ship would be lost
##   before the last one is there (`SinkingClock`); or when they have had their time. A pilot who decides alone calls `go`.
## - **On the way out** (`go`) they trail the ship in a cluster as narrow as its mouth. To a far way out they cover it first and
##   close up for the last stretch.
## - **Through**: the ship first, so its point never closes on them; as it crosses the mouth they follow on lanes of their own
##   (`follow_point`, `follow_gate`) while the point holds for them. Through, they are gone with their ship, not lost: back to
##   their pool. One that cannot make it stays and flies on.
## - **Called off** (`cancel`): the wings have their earlier orders back.

## One of its fighters is off on its own: out after the ship (`went`), or left behind.
signal crossed(craft: Ship, went: bool)

enum Stage { HERE, DOCKING, FORMING, COVERING, GOING, FOLLOWING }
const STAGE_NAMES: Array[String] = ["here", "docking", "forming up", "covering", "closing up", "following"]

## Why it goes now (`verdict`); empty while it waits.
const WAITS: StringName = &""
const HOME: StringName = &"home"
const FORMED: StringName = &"formed"
const SINKING: StringName = &"sinking"
const LATE: StringName = &"late"

## A fighter this near its place is close enough, m.
const CLOSE_M: float = 500.0
## The ship counts as lost this much earlier than its rate of loss says, s.
const SPARE_S: float = 5.0
## Covering the ship to a far way out, they close up this much earlier than the last one needs, s.
const LINE_UP_S: float = 15.0
## The trail: how far behind the stern it starts, the gap between two fighters across it, and its rows' depth, m.
const ASTERN_M: float = 250.0
const GAP_M: float = 70.0
const ROW_M: float = 80.0
const ROWS: int = 3
## How far they pass beside the hull of a friendly ship whose point they use, m.
const BESIDE_M: float = 150.0
## The share of the mouth's radius they keep within.
const MOUTH_SHARE: float = 0.6

var carrier: CapitalBody = null
var stage: Stage = Stage.HERE
var clock := SinkingClock.new()
## How long it waits for them to form up, s.
var wait_s: float = 90.0
## The verdict it went on.
var reason: StringName = WAITS
## Fighters that went through after it, and that did not make it.
var followed: int = 0
var stayed: int = 0
## `func(ship: Ship)`: told of each instead of the default, which gives one through back to its pool and lets one left fly on.
var on_followed: Callable = Callable()
var on_stayed: Callable = Callable()

var _crew_of: Callable = Callable()
var _since_s: float = 0.0
var _exit: UniversePos = null  # its far way out
var _speed_mps: float = 1.0
var _orders: Array[Dictionary] = []
var _places: Dictionary = {}  # ship instance id -> its place astern


## `crew_of` returns the fighters out (`Array[Combatant]`); by default a capital's hangar's and complement's.
func _init(p_carrier: CapitalBody, crew_of: Callable = Callable()) -> void:
	carrier = p_carrier
	_crew_of = crew_of
	var hangar: CapitalHangar = _hangar()
	if hangar != null:
		wait_s = float(hangar.options["wait_s"])


## Whether `ship` has a hostile within its launch reach, as its brain counts them.
static func hostiles_near(ship: CapitalShip) -> bool:
	var complement: CarrierComplement = CarrierComplement.of(ship)
	return (ship.hangar != null and ship.hangar.threat_fighters + ship.hangar.threat_warships > 0) \
			or (complement != null and complement.threat > 0)


## The verdict by the numbers: `close` of `out` fighters are close enough, the last one needs `last_s`; the ship has `left_s` to
## live, needs `exit_s` to its way out, and has waited `waited_s` of `wait_most_s`. To a `far` way out they catch up under way.
static func judge(close: int, out: int, last_s: float, left_s: float, exit_s: float, far: bool, waited_s: float,
		wait_most_s: float) -> StringName:
	if out <= 0:
		return HOME
	if left_s <= last_s + exit_s + SPARE_S:
		return SINKING
	if close >= out or (far and last_s <= exit_s):
		return FORMED
	return LATE if waited_s >= wait_most_s else WAITS


## The fighters out and flying whose pilots take orders.
func crew() -> Array[Combatant]:
	var out: Array[Combatant] = []
	var all: Array[Combatant] = _crew_of.call() if _crew_of.is_valid() else _own_crew()
	for c: Combatant in all:
		if c != null and is_instance_valid(c.ship) and c.ship.is_inside_tree() and c.ship.is_visible_in_tree() \
				and not JumpCapability.is_destroyed(c.ship) and WingBriefing.pilot_of(c) != null:
			out.append(c)
	return out


## The fighters out now are the ones it leaves with, whoever's they are from here on.
func keep_crew() -> void:
	var now: Array[Combatant] = crew()
	_crew_of = func() -> Array[Combatant]: return now


## The ship wants to leave: its fighters form up `in_combat`, else dock. Asked again, those docking form up when a fight starts;
## those forming up stay at it.
func call_up(in_combat: bool) -> void:
	if in_combat and stage <= Stage.DOCKING:
		form_up()
	elif stage == Stage.HERE:
		stage = Stage.DOCKING
		_since_s = SimClock.now()


func form_up() -> void:
	stage = Stage.FORMING
	_since_s = SimClock.now()
	var hangar: CapitalHangar = _hangar()
	if hangar != null:
		_keep_orders(hangar)
		hangar.form_to_jump(true)
		hangar.wings.give(-1, CarrierWing.Order.FORM_UP)
	if carrier.pads != null:
		carrier.pads.abandon()
	_trail(crew().filter(func(c: Combatant) -> bool: return not _in_wings(c)))


## Several times a second while it waits and on its way: how fast it is dying, and when those covering it close up.
func step() -> void:
	clock.sample(SimClock.now(), SinkingClock.margins(carrier))
	if stage == Stage.COVERING:
		var way_m: float = carrier.global_position.distance_to(_world().universe_to_local(_exit))
		if way_m / _speed_mps <= last_s() + LINE_UP_S:
			_close_up()
	if stage == Stage.GOING or stage == Stage.FORMING:
		_keep_told()


## How many fighters are close enough to go with it (x), of how many out (y).
func count(within_m: float = CLOSE_M) -> Vector2i:
	var out: Array[Combatant] = crew()
	var in_wings: bool = stage == Stage.FORMING and _hangar() != null
	var n: int = _hangar().wings.formed_up(within_m).x if in_wings else 0
	for c: Combatant in out:
		n += 1 if not (in_wings and _in_wings(c)) and c.ship.global_position.distance_to(_place_of(c)) <= within_m else 0
	return Vector2i(n, out.size())


## How long the last fighter needs to be with the ship, s.
func last_s() -> float:
	var out: float = 0.0
	for c: Combatant in crew():
		out = maxf(out, GateWingJump.run_s(c.ship, _place_of(c), _rest()))
	return out


## Whether to go now, and why; the way out takes the ship `exit_s`, `far` when it is flown to and not opened ahead of the bow.
func verdict(exit_s: float, far: bool) -> StringName:
	step()
	if stage == Stage.DOCKING:
		if _home():
			return HOME
		if clock.left_s() > last_s() + exit_s + SPARE_S:
			return WAITS
		form_up()
	var here: Vector2i = count()
	return judge(here.x, here.y, last_s(), clock.left_s(), exit_s, far, SimClock.now() - _since_s, wait_s)


## Go now: they trail the ship into the point ahead of its bow.
func go(why: StringName = FORMED) -> void:
	reason = why
	_close_up()


## Go now, to a far way out at `at`, at `speed_mps`: they cover the ship on its way.
func go_far(at: UniversePos, speed_mps: float, why: StringName = FORMED) -> void:
	reason = why
	_exit = at
	_speed_mps = maxf(speed_mps, 1.0)
	stage = Stage.COVERING
	if _hangar() != null:
		var cover: Array[Dictionary] = []
		for w: CarrierWing in _hangar().wings.list:
			cover.append({"order": CarrierWing.Order.DEFEND, "target": 0})
		_hangar().wings.put_back(cover)
	step()


## It stays after all: the wings have the orders they had, and the hangar works as before.
func cancel() -> void:
	if stage == Stage.HERE or stage == Stage.FOLLOWING:
		return
	var hangar: CapitalHangar = _hangar()
	if hangar != null:
		hangar.form_to_jump(false)
		hangar.wings.lent = false
		if not _orders.is_empty():
			hangar.wings.put_back(_orders)
	var complement: CarrierComplement = CarrierComplement.of(carrier)
	if complement != null:
		complement.jumping = false
	for c: Combatant in crew():
		if _places.has(c.ship.get_instance_id()) and not _in_wings(c):
			_let_go(c)
	if complement != null:
		complement.keep_near()
	_orders.clear()
	_places.clear()
	stage = Stage.HERE


## The ship crosses `point`'s mouth: those that can make it fly in after it, watched by `jumps`. They start as late as lets
## none of them in while the ship is still in the funnel, where its death would close the point on them.
func follow_point(point: JumpVortex, jumps: CarrierJumps) -> void:
	if point == null or not is_instance_valid(point):
		return
	var first_s: float = INF
	for c: Combatant in crew():
		c.ship.add_collision_exception_with(carrier)  # it goes down its funnel faster than one just launched gets out of its way
		first_s = minf(first_s, GateWingJump.run_s(c.ship, point.true_frame().origin, _rest()))
	jumps.later(CapitalWithdraw.PASSAGE_S - first_s, _follow_now.bind(point, jumps, self))


# `_held` keeps this alive until its turn.
func _follow_now(point: JumpVortex, jumps: CarrierJumps, _held: CarrierLeave) -> void:
	if not is_instance_valid(point) or not point.is_active():
		return
	for c: Combatant in crew():
		point.let_off(c.ship)  # its close kills none of them, in time or not
	var frame: Transform3D = point.true_frame()
	var going: Array[Combatant] = _going(frame.origin)
	var lanes: PackedVector2Array = _lanes_in(going, frame, point.fit.mouth_radius_m)
	for i: int in going.size():
		var ship: Ship = going[i].ship
		_drawn_to(going[i], frame * Vector3(lanes[i].x, lanes[i].y, point.fit.depth_m))
		BehaviourFollowPath.attach(WingBriefing.pilot_of(going[i]),
				_way_in(point, lanes[i], frame.affine_inverse() * ship.global_position))
		jumps.send_through_point(ship, point, func(_body: Node3D) -> void: _through(ship),
				{"on_stay": func(_body: Node3D) -> void: _stays(ship), "until_s": SimClock.now() + GateJump.FOLLOW_WINDOW_S})


# The way into `point` on `lane` from `from` (its frame): round the hull of a friendly opener lying before its own mouth.
func _way_in(point: JumpVortex, lane: Vector2, from: Vector3) -> Route:
	var way: Route = CarrierJumps.departure_route(point, _world(), Jumpgate.AI_RUN_IN_MPS, lane, from)
	var opener: CapitalBody = point.opener as CapitalBody if is_instance_valid(point.opener) and point.opener != carrier else null
	if opener == null or not opener.is_visible_in_tree():
		return way
	var frame: Transform3D = point.true_frame()
	var size: Vector3 = opener.half_extents()
	var bow_m: float = (frame.affine_inverse() * opener.global_position).z + size.z
	if bow_m >= 0.0 or from.z > bow_m:
		return way if bow_m >= 0.0 else _through_at(way, frame, [Vector3(lane.x, lane.y, 0.5 * bow_m)], point.fit.depth_m)
	var out: Vector2 = Vector2(from.x, from.y).normalized() * (Vector2(size.x, size.y).length() + BESIDE_M)
	return _through_at(way, frame, [Vector3(out.x, out.y, minf(from.z, bow_m - 2.0 * size.z)), Vector3(out.x, out.y, bow_m),
			Vector3(lane.x, lane.y, 0.5 * bow_m)], point.fit.depth_m)


# `way` anew over `places`, then in at the mouth's plane and down the funnel, in line with the last of them.
func _through_at(way: Route, frame: Transform3D, places: Array[Vector3], depth_m: float) -> Route:
	var last: Vector3 = places[-1]
	way.waypoints.clear()
	for at: Vector3 in places + ([Vector3(last.x, last.y, 0.0), Vector3(last.x, last.y, depth_m)] as Array[Vector3]):
		way.add(_world().to_universe(frame * at))
	return way


## The ship crossed `gate`'s mouth: those that can make it join its group.
func follow_gate(gate: Jumpgate, ticket: TrafficTicket) -> void:
	var frame: Transform3D = gate.vortex.true_frame()
	var going: Array[Combatant] = _going(frame.origin)
	if going.is_empty():
		return
	var lanes: PackedVector2Array = _lanes_in(going, frame, gate.radius_m)
	var ships: Array[Node3D] = []
	var per_ship: Array = []
	for i: int in going.size():
		ships.append(going[i].ship)
		per_ship.append({"lane": lanes[i]})
	gate.traffic.join(ticket, ships, func(body: Node3D) -> void: _through(body as Ship),
			{"on_stay": func(body: Node3D) -> void: _stays(body as Ship), "per_ship": per_ship})


## What the console shows of it.
func describe() -> String:
	var here: Vector2i = count()
	var left: float = clock.left_s()
	return "%s, %d of %d close enough%s%s" % [STAGE_NAMES[stage], here.x, here.y, ", %.0f s to live" % left if left < INF else "",
			", went: %s" % reason if reason != WAITS else ""]


# --- places ----------------------------------------------------------------------------------------------------------


## `n` spots across a mouth, `GAP_M` or more apart where `within_m` has the room: round the axis, each at its own angle.
static func spots(n: int, within_m: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var step_m: float = minf(GAP_M, within_m / sqrt(maxf(float(n), 1.0)))
	for k: int in n:
		out.append(Vector2.from_angle(float(k) * 2.39996323) * step_m * sqrt(float(k) + 0.5))  # the golden angle
	return out


## A lane for each of `at`, where they lie across a mouth now: their own when it is inside `within_m` and clear of the others',
## else the nearest spot still free.
static func lanes(at: PackedVector2Array, within_m: float) -> PackedVector2Array:
	var out: PackedVector2Array = at.duplicate()
	var taken := PackedVector2Array()
	var free: Array[int] = []
	var clear: Callable = func(p: Vector2, gap_m: float) -> bool:
		for other: Vector2 in taken:
			if other.distance_to(p) < gap_m:
				return false
		return true
	for i: int in at.size():
		if at[i].length() <= within_m and clear.call(at[i], 0.5 * GAP_M):
			taken.append(at[i])
		else:
			free.append(i)
	var ring: PackedVector2Array = spots(3 * at.size(), within_m)
	for i: int in free:
		var best := Vector2.ZERO
		var best_d: float = INF
		for gap_m: float in [0.5 * GAP_M, 0.25 * GAP_M, 0.0]:
			for p: Vector2 in ring:
				var d: float = p.distance_to(at[i])
				if d < best_d and clear.call(p, gap_m):
					best = p
					best_d = d
			if best_d < INF:
				break
		out[i] = best
		taken.append(best)
	return out


# --- inside ----------------------------------------------------------------------------------------------------------


# They close up astern now, whatever they were at.
func _close_up() -> void:
	if stage == Stage.DOCKING or stage == Stage.HERE:
		form_up()
	stage = Stage.GOING
	if _hangar() != null:
		_hangar().wings.give(-1, CarrierWing.Order.FORM_UP)
		_hangar().wings.lent = true
	_trail(crew())


# The fighters of `out` fly their places behind the stern, handed out so that they cross as little as can be.
func _trail(out: Array[Combatant]) -> void:
	_places.clear()
	var across: PackedVector2Array = spots(out.size(), MOUTH_SHARE * 0.5 * VortexFit.POINT_RADII_PER_SHIP * carrier.cross_radius_m())
	var into: Transform3D = carrier.global_transform.affine_inverse()
	var ids := PackedInt64Array()
	var waiting: Array[Combatant] = out.duplicate()
	for c: Combatant in out:
		ids.append(c.targetable.get_instance_id())
	for k: int in across.size():
		var place := Vector3(across[k].x, across[k].y, carrier.half_extents().z + ASTERN_M + float(k % ROWS) * ROW_M)
		var best: Combatant = waiting[0]
		for c: Combatant in waiting:
			if (into * c.ship.global_position).distance_squared_to(place) < (into * best.ship.global_position).distance_squared_to(place):
				best = c
		waiting.erase(best)
		_places[best.ship.get_instance_id()] = place
		CarrierWings.tell_place(best, carrier, place, ids)


# Whether `c` flies in one of the hangar's wings, which know its place beside the ship.
func _in_wings(c: Combatant) -> bool:
	return _hangar() != null and _hangar().wings.flies(c)


# Tells those again whom something else has told otherwise (a raid's wing that lost its lead).
func _keep_told() -> void:
	var out: Array[Combatant] = crew()
	var ids := PackedInt64Array()
	for c: Combatant in out:
		ids.append(c.targetable.get_instance_id())
	for c: Combatant in out:
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot != null and pilot.context.leader_id != carrier.targetable.get_instance_id() and _places.has(c.ship.get_instance_id()):
			CarrierWings.tell_place(c, carrier, _places[c.ship.get_instance_id()], ids)


# Where `c` should be now, World.
func _place_of(c: Combatant) -> Vector3:
	var place: Vector3 = _places.get(c.ship.get_instance_id(), Vector3(0.0, 0.0, carrier.half_extents().z + ASTERN_M))
	return carrier.global_transform * place


# Those who can reach the mouth at `at` in time, off the dock and out of formation; the others stay now.
func _going(at: Vector3) -> Array[Combatant]:
	stage = Stage.FOLLOWING
	var out: Array[Combatant] = []
	var all: Array[Combatant] = crew()
	var hangar: CapitalHangar = _hangar()
	if hangar != null:
		all = all.filter(func(c: Combatant) -> bool: return hangar.hand_over(c.ship))
	var complement: CarrierComplement = CarrierComplement.of(carrier)
	if complement != null:
		all = all.filter(func(c: Combatant) -> bool: return complement.hand_over(c))
	for c: Combatant in all:
		_let_go(c)
		_only_fly(c)
		if WingBriefing.pilot_of(c) == null or GateWingJump.run_s(c.ship, at, _rest()) > GateJump.FOLLOW_WINDOW_S:
			_stays(c.ship)
			continue
		c.ship.add_collision_exception_with(carrier)
		for other: Combatant in out:
			c.ship.add_collision_exception_with(other.ship)  # flown in together: they never ram each other
		out.append(c)
	return out


# `ship` is on its own again: it meets the others as anyone does.
func _solid(ship: Ship) -> void:
	for body: PhysicsBody3D in ship.get_collision_exceptions():
		if body == carrier or body is Ship:
			ship.remove_collision_exception_with(body)
			body.remove_collision_exception_with(ship)


func _lanes_in(going: Array[Combatant], frame: Transform3D, radius_m: float) -> PackedVector2Array:
	var at := PackedVector2Array()
	for c: Combatant in going:
		var local: Vector3 = frame.affine_inverse() * c.ship.global_position
		at.append(Vector2(local.x, local.y))
	return lanes(at, MOUTH_SHARE * radius_m)


func _through(ship: Ship) -> void:
	followed += 1
	crossed.emit(ship, true)
	_solid(ship)
	if on_followed.is_valid():
		on_followed.call(ship)
		return
	var pool: ShipPool = ShipPool.for_tree(ship.get_tree())
	var c: Combatant = pool.combatant_of(ship) if pool != null else null
	if c != null:
		pool.release(c)


func _stays(ship: Ship) -> void:
	stayed += 1
	crossed.emit(ship, false)
	_solid(ship)
	var driver: AiPilotDriver = Jumpgate.pilot_of(ship)
	if driver != null and driver.brain is AiPilot:
		(driver.brain as AiPilot).context.route = null  # off the way out
		(driver.brain as AiPilot).context.clear_wing()
	if on_stayed.is_valid():
		on_stayed.call(ship)
		return
	ship.tier_exempt = false


func _let_go(c: Combatant) -> void:
	var pilot: AiPilot = WingBriefing.pilot_of(c)
	if pilot != null:
		pilot.context.clear_wing()


# `c` flies its way out and attacks nobody on it; its own wing, if it has one, does not tell it otherwise.
func _only_fly(c: Combatant) -> void:
	var pilot: AiPilot = WingBriefing.pilot_of(c)
	if pilot != null:
		pilot.context.carrier_wing = true
		pilot.context.order = AiContext.Order.FORM_HOLD_FIRE


# Chased, `c` jinks its way to `at` (World) instead of where its chaser drives it.
func _drawn_to(c: Combatant, at: Vector3) -> void:
	var ctx: AiContext = WingBriefing.pilot_of(c).context
	ctx.leader_link_position = _world().to_universe(at)
	ctx.leader_link_velocity = _rest()
	ctx.leash_m = 1.0


func _keep_orders(hangar: CapitalHangar) -> void:
	if _orders.is_empty():
		_orders = hangar.wings.orders()


# Whether everyone is aboard, or had the time to be. Asking calls them home.
func _home() -> bool:
	var complement: CarrierComplement = CarrierComplement.of(carrier)
	var hangar: CapitalHangar = _hangar()
	if hangar != null:
		_keep_orders(hangar)
	var bays_ready: bool = hangar == null or hangar.ready_to_jump()
	return (complement == null or complement.ready_to_jump()) and bays_ready


func _own_crew() -> Array[Combatant]:
	var out: Array[Combatant] = []
	if _hangar() != null:
		for entry: Dictionary in _hangar().craft_out():
			out.append(entry["combatant"])
	var complement: CarrierComplement = CarrierComplement.of(carrier)
	if complement != null:
		out.append_array(complement.craft_out())
	return out


func _hangar() -> CapitalHangar:
	var ship: CapitalShip = carrier as CapitalShip if is_instance_valid(carrier) else null
	return ship.hangar if ship != null else null


func _world() -> WorldFrame:
	return WorldFrame.of(carrier)


func _rest() -> Vector3:
	var world: WorldFrame = _world()
	return world.rest_velocity() if world != null else Vector3.ZERO
