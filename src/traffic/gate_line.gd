class_name GateLine
extends RefCounted
## The line at a gate: one group at a time has the way in, from its place to the mouth, and everybody else waits clear of it.
##
## A group is in line once it has asked and one of its ships is within `LINE_M` of the gate (farther for one that needs longer to
## stop); its number then says when its turn comes, so a ship that asked from far off does not hold up those already here. The first
## in line gets the way (`has_way`) once nothing is in it: the ship before is through and no hull on the path. It
## keeps it until it is through, gives it up, misses the mouth or takes longer than `_limit_s`; the last two go to the back of the
## line (`to_back`), and its ships still far out take a later turn. A ship that can no longer stop short of the plane is let go
## first (Q12), as long as nobody has the way.
##
## Each waiting ship has a place of its own (`place_of`) beside the approach, spaced by the hulls: whoever gets the way flies from
## its place to the axis and in without meeting another's. All points are in the gate's frame.

## A ship this near the gate is in line, m, its stopping distance on top.
const LINE_M: float = 6000.0
## A big ship is in line from this near on, m: it has the last stretch of its lane (`BigLane`) to itself, so it takes its number early, and
## those behind it still go before it until it is this near.
const BIG_LINE_M: float = BigLane.LAST_M + 8000.0
const BIG_TURN_M: float = BigLane.LAST_M + 3000.0
## Half the width kept free round the axis for the hull running in: no hull wider than this passes a gate.
const RUN_HALF_M: float = 700.0
## The least room between a hull on its way in and any other, m, and what the places leave on top (a capital's more: it stops less
## exactly).
const ROOM_M: float = 40.0
const SPARE_M: float = 80.0
const CAPITAL_SPARE_M: float = 200.0
## A capital's place is no nearer the plane than this and looked for in steps of this along the row, m.
const NEAREST_M: float = 1500.0
const STEP_M: float = 100.0
const PLACES: int = 200
## A small ship takes one of this many places nearest to the gate, even if it crosses another small one's way there.
const NEAR_PLACES: int = 12
## A ship of a group this much farther out than its first takes a turn of its own, m.
const STRAGGLE_M: float = 3000.0
## The way is a group's for this long and as long again as its farthest ship takes to the plane at `SLOW_MPS`, s and m/s.
const TURN_S: float = 120.0
const SLOW_MPS: float = 30.0
## How often the way is looked at for ships in it, s.
const LOOK_S: float = 0.2
## An arrival waits no longer than this for its way out to be clear, s.
const CLEAR_OUT_S: float = 120.0
## A group held this long by a hull in its way looks for other places to go in from, s.
const MOVE_ON_S: float = 15.0
## Nobody comes out while a big ship is on the axis this near the gate, m; one within `COMMIT_M` that has the way in keeps it when an arrival asks.
const OUT_M: float = 3000.0
## Nor while a civilian lies on the axis this near the gate, m, unless it flies out ahead at this speed, m/s.
const SMALL_OUT_M: float = 2500.0
const OUT_MPS: float = 80.0
const COMMIT_M: float = 6500.0

var gate: Jumpgate = null
## The group whose turn it is, and whether it has been given the way.
var turn: TrafficTicket = null
var given: bool = false
## Turns that ran out (a readout).
var ran_out: int = 0

var _numbers: int = 0
var _limit_at_s: float = INF
var _back_by_s: float = -INF
var _looked: Dictionary = {}  # ticket id -> [when, blocked]
var _blocker: WeakRef = null  # the hull the last look found in the way
var _blocked_since_s: float = -1.0
var _clearing_since_s: float = -1.0
# The last look at the arrivals' way out: when, for which arrival, and whether something was in it.
var _way_out_at_s: float = -INF
var _way_out_for: int = -1
var _way_out_taken: bool = false
## How often the way out was looked at (a readout for the tests).
var way_out_looks: int = 0


func _init(p_gate: Jumpgate) -> void:
	gate = p_gate


## Whether `entry`'s group has the way in now.
func has_way(entry: Dictionary) -> bool:
	return given and turn != null and TrafficControl.ticket_of_entry(entry) == turn


## How many groups go before `ticket`; -1 when it is not in line.
func ahead_of(control: TrafficControl, ticket: TrafficTicket) -> int:
	if ticket == null or ticket.line_no == 0:
		return -1
	var n: int = 0
	for other: TrafficTicket in control.tickets:
		n += int(other != ticket and other.line_no > 0 and other.line_no < ticket.line_no)
	return n


## The player went through and comes back out within seconds: nobody is given the way before, `limit_s` at most.
func expect_return(limit_s: float) -> void:
	_back_by_s = SimClock.now() + limit_s


## One tick: who is in line, whose turn it is, and whether it may have the way (`arrival`: an arrival has the gate).
func step(control: TrafficControl, arrival: bool) -> void:
	_number(control)
	if turn != null and (not control.tickets.has(turn) or turn.line_no == 0):
		_end_turn()
	var now: float = SimClock.now()
	if given and now > _limit_at_s:
		ran_out += 1
		_to_back(turn)
	if given and arrival:
		given = false  # it waits the arrival out in its place, still the first in line
	if given:
		return
	turn = _next(control)
	if turn == null or arrival or gate.vortex.passing > 0 or now < _back_by_s:
		_blocked_since_s = -1.0
		return
	if blocked(turn):
		_move_on(now)
		return
	_blocked_since_s = -1.0
	if gate.vortex.is_active() and _own_helm(turn):
		return  # it could not stop short of one that folds; an AI ship holds short of it
	given = true
	_leave_stragglers(control)
	_limit_at_s = now + _limit_s(turn)


# The next in line has been held by a hull in its way: every `MOVE_ON_S` its ships look for places with a clear way in.
func _move_on(now: float) -> void:
	if _blocked_since_s < 0.0 or now < _blocked_since_s:
		_blocked_since_s = now
	elif now - _blocked_since_s >= MOVE_ON_S:
		_blocked_since_s = now
		for entry: Dictionary in turn.entries:
			entry.erase("place")


## The hull in the way of the next in line, null when there is none.
func held_by() -> Node3D:
	var hull: Variant = _blocker.get_ref() if _blocker != null else null
	return hull as Node3D if turn != null and not given and blocked(turn) else null


## Whether `body` is destroyed or a hulk: it leaves the line, and its wreck never leaves the way by itself.
static func is_dead(body: Node3D) -> bool:
	return JumpCapability.is_destroyed(body) or JumpCapability.is_disabled(body)


## About how long the ships in line before `ticket` still need, one after the other, s.
func wait_s(control: TrafficControl, ticket: TrafficTicket) -> float:
	var total: float = gate.vortex.left_s() if gate.vortex.is_active() and not given else 0.0
	for other: TrafficTicket in control.tickets:
		if other == ticket or other.line_no == 0 or other.line_no > ticket.line_no:
			continue
		var longest: float = 0.0
		for entry: Dictionary in other.entries:
			if not _near(entry):
				continue
			var body := entry["body"] as Node3D
			var able: ShipCapability = GateDepartureOrder.capability_of(body)
			longest = maxf(longest, GateFacing.eta_s(gate.local_of(body.global_position).length(), maxf(-_outward_mps(body), 0.0),
					float(entry.get("cruise_mps", Jumpgate.AI_RUN_IN_MPS)), able.a_main if able != null else 1.0))
		total += longest + Jumpgate.AI_SWALLOW_S
	return total


## How long the arrival asked for has waited for its way out, s.
func clearing_s() -> float:
	return SimClock.now() - _clearing_since_s if _clearing_since_s >= 0.0 else 0.0


# The ships of the group whose turn it is that are far behind its first take a turn of their own: at full speed from far out they would run
# into those that start from their places. Not the player's own wing, nor one that stays when it comes too late.
func _leave_stragglers(control: TrafficControl) -> void:
	var out_m := func(entry: Dictionary) -> float:
		var body := entry["body"] as Node3D if is_instance_valid(entry["body"]) else null
		return gate.local_of(body.global_position).length() if body != null and body.is_inside_tree() else INF
	var first_m: float = turn.entries.map(out_m).min()
	for entry: Dictionary in turn.entries.duplicate():
		if float(out_m.call(entry)) > first_m + STRAGGLE_M and not entry.has("on_stay") and not entry.get("player", false) \
				and float(entry.get("at_mouth_s", -1.0)) < 0.0:
			control.split(entry)


## Whether an arrival waits for the group that has the way: the player, once cleared, or a capital already coming down to the axis, which
## cannot leave it at once.
func helm_running() -> bool:
	return given and turn != null and turn.entries.any(func(entry: Dictionary) -> bool:
		var body := entry["body"] as Node3D if is_instance_valid(entry["body"]) else null
		return entry.get("player", false) or body is CapitalBody and body.is_inside_tree() \
				and gate.local_of(body.global_position).length() <= COMMIT_M)


## Whether an arrival still waits, `CLEAR_OUT_S` at most, for its way out: for a waiting capital to leave the axis it comes out along, for a big
## ship still on the axis before the gate, for a civilian that lies in front of it, and a big one for the small ships on its own way.
func way_out_taken(control: TrafficControl) -> bool:
	if not _way_out_seen_taken(control):
		_clearing_since_s = -1.0
		return false
	if _clearing_since_s < 0.0:
		_clearing_since_s = SimClock.now()
	return SimClock.now() - _clearing_since_s < CLEAR_OUT_S


# `_is_way_out_taken`, looked at every `LOOK_S` for one arrival. A clear way is looked at again when the gate could open on the answer, so
# nobody comes out on an old look.
func _way_out_seen_taken(control: TrafficControl) -> bool:
	var arrivals: Array[TrafficTicket] = control.arrivals()
	var first: int = arrivals[0].id if not arrivals.is_empty() else 0
	var age_s: float = SimClock.now() - _way_out_at_s
	var cannot_open: bool = gate.vortex.is_active() or gate.is_shut()
	if first != _way_out_for or age_s < 0.0 or age_s >= LOOK_S or not (_way_out_taken or cannot_open):
		_way_out_at_s = SimClock.now()
		_way_out_for = first
		_way_out_taken = _is_way_out_taken(control)
		way_out_looks += 1
	return _way_out_taken


func _is_way_out_taken(control: TrafficControl) -> bool:
	var arrivals: Array[TrafficTicket] = control.arrivals()
	var big: TrafficTicket = arrivals[0] if not arrivals.is_empty() and not arrivals[0].way_out.is_empty() else null
	var transits: VortexTransits = VortexTransits.for_node(gate)
	var in_vortex: Array = transits.bodies_in(gate.vortex) if transits != null and gate.vortex != null else []
	for body: Node3D in _hulls():
		if is_dead(body):
			continue  # waiting does not move a wreck
		if transits != null and transits.is_passing(body):
			if body is Ship and Jumpgate.pilot_of(body) != null:
				continue
			if in_vortex.has(body):
				return true  # the player's or a big ship; while its passage ends it is out, in front of the gate
		var local: Vector3 = gate.local_of(body.global_position)
		var pilot: bool = Jumpgate.pilot_of(body) != null
		if not pilot and local.z < 0.0 and Vector2(local.x, local.y).length() < reach_m(body) + ROOM_M + SPARE_M:
			var ticket: TrafficTicket = control.ticket_of(body)
			if ticket != null and ticket.kind == TrafficTicket.DEPART and ticket.line_no > 0 or body is CapitalBody and local.z > -OUT_M:
				return true
		if (_is_civilian(body) if pilot else body is Ship) and _lies_in_front(body, local):
			return true
		if big != null and body is Ship and _off_path(big.way_out, local) < big.reach_m + reach_m(body) + ROOM_M:
			return true
	return false


# Whether `body` is where a ship that comes out is thrown to (it cannot steer before it has slowed down): one that flies out ahead fast
# enough does not count, but for the player, who may brake at any moment.
func _lies_in_front(body: Node3D, local: Vector3) -> bool:
	return local.z < 0.0 and local.z > -SMALL_OUT_M and Vector2(local.x, local.y).length() < reach_m(body) + 2.0 * SPARE_M \
			and (Jumpgate.pilot_of(body) == null or _outward_mps(body) < OUT_MPS)


## How far to the side an arrival comes out to pass the player's ship, when that is still in front of the gate after all the waiting
## (`CLEAR_OUT_S`), at most `most_m`; zero with the way out clear.
func way_round(most_m: float) -> Vector3:
	for body: Node3D in _hulls():
		var local: Vector3 = gate.local_of(body.global_position)
		if body is Ship and Jumpgate.pilot_of(body) == null and not is_dead(body) and _lies_in_front(body, local):
			var side := Vector3(local.x, local.y, 0.0)
			var away: Vector3 = -side.normalized() if side.length() > 1.0 else Vector3.RIGHT
			return away * clampf(reach_m(body) + 2.0 * SPARE_M - side.length(), 0.0, most_m)
	return Vector3.ZERO


static func _off_path(path: PackedVector3Array, point: Vector3) -> float:
	var least: float = INF
	for i: int in path.size() - 1:
		least = minf(least, _off(point, path[i], path[i + 1]))
	return least


## A ship missed the mouth: it goes to the back of the line, without the rest of its group.
func to_back(control: TrafficControl, entry: Dictionary) -> void:
	var ticket: TrafficTicket = TrafficControl.ticket_of_entry(entry)
	if ticket == null:
		return
	if ticket.entries.size() > 1:
		ticket = control.split(entry)
	_to_back(ticket)


## Whether a hull is in the way of `ticket`'s ships: a capital, the player, a civilian or anybody in line, near the path from any of
## them to the axis and through the mouth. A fighter flown by its own pilot gets out of the way itself. Looked at every `LOOK_S`.
func blocked(ticket: TrafficTicket) -> bool:
	var seen: Array = _looked.get(ticket.id, [-INF, false])
	if SimClock.now() - float(seen[0]) >= LOOK_S or SimClock.now() < float(seen[0]):
		var hull: Node3D = _in_the_way(ticket)
		_blocker = weakref(hull) if hull != null else null
		_looked = {ticket.id: [SimClock.now(), hull != null]}
	return bool((_looked.get(ticket.id, seen) as Array)[1])


## Where `entry`'s ship waits, kept until it is given the way: a small ship in the first free place of the row on its side, a
## capital where it comes to rest if that is clear, else at the nearest clear spot beside the axis.
func place_of(control: TrafficControl, entry: Dictionary) -> Vector3:
	if entry.has("place"):
		return entry["place"]
	var body := entry["body"] as Node3D
	var local: Vector3 = gate.local_of(body.global_position)
	var others: Array[Array] = []  # [where it goes, how far it reaches, whether it is a capital, where it is, whether it stays there]
	for other: Node3D in _hulls():
		if other != body:
			var there: Vector3 = gate.local_of(other.global_position)
			var its: Dictionary = control.entry_of(other)
			var goes: Vector3 = _foot(there, _wide(other)) if has_way(its) else there
			others.append([its.get("place", goes), reach_m(other), _wide(other), there, its.is_empty() or its.has("place")])
	var row: Array[Vector3] = _capital_places(body, local) if _wide(body) else _row_places(local)
	entry["place"] = row[row.size() - 1]
	var big: Array[Array] = others.filter(func(other: Array) -> bool: return other[2])
	# One nobody is met on the way to, if there is one near; small ships fly round each other, but not round a capital.
	for want: Array in [[row if _wide(body) else row.slice(0, NEAR_PLACES), others], [row, big], [row, []]]:
		for at: Vector3 in want[0]:
			if _fits(at, body, others) and _reached_clear(local, at, body, want[1]):
				entry["place"] = at
				return at
	return entry["place"]


## The way from `local` to a waiting place: straight there in front of the gate, round the outside of the arms from beside or
## behind it.
func toward(local: Vector3, place: Vector3, reach: float) -> Vector3:
	if local.z < -reach:
		return place
	var round_it: Vector3 = GateHullRun.join_point(Vector3(local.x, local.y, maxf(local.z, 0.0)), gate.departure_point, reach)
	return place if Vector2(round_it.x, round_it.y).length() < 1.0 else round_it


## How far `body` reaches from its middle, m: any way round, and `across` its nose.
static func reach_m(body: Node3D) -> float:
	var capital := body as CapitalBody
	if capital != null:
		return capital.half_extents().length()
	var damageable: Damageable = Damageable.of(body)
	return damageable.bounding_radius if damageable != null else 0.0


static func across_m(body: Node3D) -> float:
	var capital := body as CapitalBody
	return Vector2(capital.half_extents().x, capital.half_extents().y).length() if capital != null else reach_m(body)


# A capital: it needs its own stretch of the row whatever way it lies.
static func _wide(body: Node3D) -> bool:
	return body is CapitalBody


func _number(control: TrafficControl) -> void:
	for ticket: TrafficTicket in control.tickets:
		if ticket.kind != TrafficTicket.DEPART:
			continue
		var here: bool = ticket.entries.any(_near)
		if here and ticket.line_no == 0:
			_numbers += 1
			ticket.line_no = _numbers
		elif not here:
			ticket.line_no = 0


func _near(entry: Dictionary) -> bool:
	var body := entry["body"] as Node3D if is_instance_valid(entry["body"]) else null
	if body == null or not body.is_inside_tree():
		return false
	if entry.has("driver") or entry.has("place") or entry.get("player", false) or float(entry.get("at_mouth_s", -1.0)) >= 0.0:
		return true
	if not entry.has("stop_capability"):
		entry["stop_capability"] = GateDepartureOrder.capability_of(body)
	var velocity: Variant = body.get("linear_velocity")
	var speed: float = ((velocity as Vector3) - _rest()).length() if velocity is Vector3 else 0.0
	var capability: ShipCapability = entry["stop_capability"]
	var stop: float = GateLineUp.stop_m(speed, capability) if capability != null else 0.0
	return gate.local_of(body.global_position).length() <= (BIG_LINE_M if entry.has("cruise_mps") else LINE_M) + stop


func _next(control: TrafficControl) -> TrafficTicket:
	var best: TrafficTicket = null
	for ticket: TrafficTicket in control.tickets:
		if ticket.kind != TrafficTicket.DEPART or ticket.line_no == 0:
			continue
		if ticket.entries.any(func(entry: Dictionary) -> bool: return GateDepartureOrder.committed(gate, entry)):
			return ticket
		if (best == null or ticket.line_no < best.line_no) and not _is_far_out(ticket):
			best = ticket
	return best


# Whether `ticket` is a big ship's that is in line already but still too far out to use its turn.
func _is_far_out(ticket: TrafficTicket) -> bool:
	return ticket.entries.all(func(entry: Dictionary) -> bool:
		return entry.has("cruise_mps") and is_instance_valid(entry["body"]) and gate.local_of((entry["body"] as Node3D).global_position).length() > BIG_TURN_M)


func _end_turn() -> void:
	turn = null
	given = false


func _to_back(ticket: TrafficTicket) -> void:
	_numbers += 1
	ticket.line_no = _numbers
	if ticket == turn:
		_end_turn()


# How long the way is `ticket`'s. The player's jump ends itself when it takes too long.
func _limit_s(ticket: TrafficTicket) -> float:
	var farthest: float = 0.0
	for entry: Dictionary in ticket.entries:
		if entry.get("player", false):
			return INF
		if _near(entry):
			farthest = maxf(farthest, gate.local_of((entry["body"] as Node3D).global_position).length())
	return TURN_S + farthest / SLOW_MPS


static func _own_helm(ticket: TrafficTicket) -> bool:
	return ticket.entries.any(func(entry: Dictionary) -> bool:
		return is_instance_valid(entry["body"]) and (entry["body"] is Ship or entry["body"] is CapitalBody) \
				and Jumpgate.pilot_of(entry["body"]) == null)


# --- the way in ----------------------------------------------------------------------------------------------------


# The way in from `local`: to the axis, then along it through the mouth.
func _path(local: Vector3, reach: float, wide: bool) -> PackedVector3Array:
	var out := PackedVector3Array([local])
	var at: Vector3 = local
	if local.z > -reach:
		for i: int in 2:  # out past the arms, then to the front
			var next: Vector3 = toward(at, Vector3.ZERO, reach)
			if next == Vector3.ZERO:
				break
			out.append(next)
			at = next
	out.append(_foot(at, wide))
	out.append(Vector3.ZERO)
	return out


# Where a ship at `local` comes onto the axis: a capital where its lane does (`BigLane`), nearer in straight across; a small ship slanting in (`lane_run.rs`).
static func _foot(local: Vector3, wide: bool) -> Vector3:
	return Vector3(0.0, 0.0, minf(maxf(local.z, BigLane.JOIN_Z) if wide else local.z + 1200.0, -300.0))


func _in_the_way(ticket: TrafficTicket) -> Node3D:
	var own: Array = ticket.entries.map(func(entry: Dictionary) -> Variant: return entry["body"])
	var ways: Array[Array] = []
	for entry: Dictionary in ticket.entries:
		if not _near(entry):
			continue
		var body := entry["body"] as Node3D
		ways.append([_path(gate.local_of(body.global_position), reach_m(body), _wide(body)), reach_m(body), across_m(body)])
	var transits: VortexTransits = VortexTransits.for_node(gate)
	for body: Node3D in _hulls():
		if own.has(body) or transits != null and transits.is_passing(body):
			continue
		var local: Vector3 = gate.local_of(body.global_position)
		var across: float = across_m(body)
		var nose: Vector3 = gate.global_basis.inverse() * body.global_basis.z.normalized() * maxf(reach_m(body) - across, 0.0)
		for way: Array in ways:
			var path: PackedVector3Array = way[0]
			for i: int in path.size() - 1:
				var room: float = across + (float(way[2]) if i == path.size() - 2 else float(way[1])) + ROOM_M
				var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(path[i], path[i + 1],
						local - nose, local + nose)
				if near[0].distance_to(near[1]) < room:
					return body
	return null


# The ships and capitals about that a ship on its way in must wait for.
func _hulls() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for damageable: Node in gate.get_tree().get_nodes_in_group(Damageable.GROUP):
		var body := damageable.get_parent() as Node3D
		if (body is Ship or body is CapitalBody) and body.is_visible_in_tree() and _counts(body):
			out.append(body)
	return out


func _counts(body: Node3D) -> bool:
	var ship := body as Ship
	if ship == null:
		return true
	if ship.flown_body() != ship:
		return false  # the seat of a capital the player flies: the capital counts
	return Jumpgate.pilot_of(ship) == null or not gate.traffic.entry_of(ship).is_empty() or _is_civilian(ship)


static func _is_civilian(body: Node3D) -> bool:
	var ship := body as Ship
	return ship != null and ship.spec != null and ShipCatalog.is_civilian(StringName(ship.spec.asset_id))


# How fast `body` flies away from the gate's front, m/s.
func _outward_mps(body: Node3D) -> float:
	var velocity: Variant = body.get("linear_velocity")
	return ((velocity as Vector3) - _rest()).dot((gate.global_basis * gate.arrival_forward).normalized()) if velocity is Vector3 else 0.0


# --- the places ----------------------------------------------------------------------------------------------------


# The places a small ship may take, the nearest to the gate first.
func _row_places(local: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for k: int in PLACES:
		out.append(GateTraffic.hold_point(1.0 if local.x >= 0.0 else -1.0, k))
	return out


# The places a capital may take, the nearest to where it comes to rest first.
func _capital_places(body: Node3D, local: Vector3) -> Array[Vector3]:
	var velocity: Variant = body.get("linear_velocity")
	var moving: Vector3 = gate.global_basis.inverse() * ((velocity as Vector3) - _rest()) if velocity is Vector3 else Vector3.ZERO
	var capability: ShipCapability = GateDepartureOrder.capability_of(body)
	var rests: Vector3 = local
	if capability != null:
		rests += moving.normalized() * GateLineUp.stop_m(moving.length(), capability)
	var reach: float = reach_m(body)
	var off := Vector2(rests.x, rests.y)
	# Above or below the small ships' lanes and their waiting row, unless it is far out to a side.
	var side: Vector2 = off.normalized() if off.length() > 1.5 * GateTraffic.HOLD_SIDE_M else Vector2(0.0, 1.0 if off.y >= 0.0 else -1.0)
	side *= maxf(off.length(), maxf(GateTraffic.HOLD_SIDE_M, RUN_HALF_M + ROOM_M + SPARE_M + reach))
	var nearest_z: float = -maxf(NEAREST_M, reach + STEP_M)
	var out: Array[Vector3] = []
	for k: int in PLACES:
		var step: float = float((k + 1) / 2) * STEP_M * (1.0 if k % 2 == 0 else -1.0)
		var z: float = minf(rests.z, nearest_z) + step
		if z <= nearest_z:
			out.append(Vector3(side.x, side.y, z))
	return out


# Whether `body` at `at` and those at the other places can each go in past the other.
static func _fits(at: Vector3, body: Node3D, others: Array[Array]) -> bool:
	for other: Array in others:
		if not bool(other[4]):
			continue  # on its way in, or yet to be given a place that leaves room for this one
		var there: Vector3 = other[0]
		var need: float = _need_m(body, other)
		if _off(there, at, _foot(at, _wide(body))) < need or _off(at, there, _foot(there, bool(other[2]))) < need:
			return false
		if at.distance_to(there) < GateTraffic.HOLD_SPACING_M - 1.0:
			return false
	return true


# Whether `body` flies from `local` to `at` without meeting any of the others on their way to their places.
static func _reached_clear(local: Vector3, at: Vector3, body: Node3D, others: Array) -> bool:
	for other: Array in others:
		var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(local, at, other[3], other[0])
		if near[0].distance_to(near[1]) < _need_m(body, other):
			return false
	return true


static func _need_m(body: Node3D, other: Array) -> float:
	return reach_m(body) + float(other[1]) + ROOM_M + (CAPITAL_SPARE_M if _wide(body) or bool(other[2]) else SPARE_M)


static func _off(point: Vector3, from: Vector3, to: Vector3) -> float:
	return point.distance_to(Geometry3D.get_closest_point_to_segment(point, from, to))


func _rest() -> Vector3:
	var transits: VortexTransits = VortexTransits.for_node(gate)
	return transits.rest_velocity() if transits != null else Vector3.ZERO
