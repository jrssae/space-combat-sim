class_name GateTraffic
extends TrafficRules
## A jumpgate's rules for its traffic control (docs/research/traffic-control-design.md). The
## order: a departure that can no longer stop short of the plane goes first (`GateDepartureOrder`, Q12), then arrivals, then
## departures one group at a time in the order they came into line (`GateLine`); the player's group is never put ahead. What each
## ship is told: one whose turn it is not, or while an arrival has the gate, waits clear of the way in (`HOLD`); an AI ship whose
## turn it is lines up on its lane and runs in (`LINE_UP`, flown by its own pilot from the order `LaneOrder.run`), and is `CLEARED`
## once the vortex opens for it; the player is `CLEARED` as soon as it has the way. The vortex opens only for a ship lined up
## within 5 degrees and due (Q14). The gate keeps the vortex, the mouth and the swallow (`Jumpgate.through_mouth`).
##
## Every user asks the gate's control (`Jumpgate.traffic`), never the gate: `ask_departure` for a group leaving, `ask_arrivals`
## for one coming out of one opening. A group's opening is held at most `GateJump.FOLLOW_WINDOW_S` past its leader's crossing
## (Q11). What a departing ship's entry may carry: `swallow_s` (> 0: from the mouth to the ring in that many seconds, the
## player's jump), `at_mouth_s` (SimClock time: its run-in paced to cross the mouth then, lined up from anywhere), its `lane`
## (x, y in the gate's frame; one asked without gets its place in the group's, `group_lane`), `on_mouth(ship)` (runs as it
## crosses the mouth), `on_stay(ship)` (out of its group's window it is let go, told `STAY`, rather than going through a later
## opening), `cruise_mps` (a capital on its own helm, flown in by these rules through `CapitalShip.set_course` down the big ships' lane, `BigLane`;
## with `own_way` only once it is in line; `lane_m`: that lane's height), `on_leaving(ship)` (it goes through within `LEAVING_S`), and the player's own: `player` (its autopilot flies it) and `lining_up` (it is not on its run-in yet).

## The holding row: this far in front of the plane, this far off the axis on the side the ship is on, ships this far apart
## along it.
const HOLD_OUT_M: float = 1500.0
const HOLD_SIDE_M: float = 1300.0
const HOLD_SPACING_M: float = 300.0
## A waiting capital this near its place rests there, m, and flies there at least this fast, m/s.
const HELM_THERE_M: float = 60.0
const HELM_MPS: float = 60.0
## A vortex opened for a heavy ship at rest just short of it is kept open for that ship at most this long, s: it must not fold ahead
## of it.
const OPEN_FOR_S: float = 40.0
## Two arrivals through one opening come out this far apart, s: both come out at the same point, along the same line.
const ARRIVAL_GAP_S: float = 4.0
## After an opening for arrivals the next in line goes first: the next arrival waits this long for it to be given the way, s, and until it is through.
## An arrival whose own way out is taken holds the line no longer than this either.
const TURN_ABOUT_S: float = 20.0
## A group's lanes lie within this share of the mouth's half width.
const MOUTH_SHARE: float = 0.7
## A capital in line on its way in says that it leaves this long before it crosses the plane, s.
const LEAVING_S: float = 25.0
## A ship this near the plane, m, and slower than this, m/s, while the vortex still opens waits this far short of the plane, m.
const CREEP_M: float = 30.0
const CREEP_MPS: float = 10.0
const CREEP_SHORT_M: float = 10.0

var gate: Jumpgate = null
## Who goes next among the departures, and where the others wait.
var line: GateLine = null
var _order := GateDepartureOrder.new()  # which goes first, an asked-for arrival or a departure that cannot stop
var _arrival_tick: int = -1  # the physics tick `_arrived_this_tick` counts in
var _arrived_this_tick: int = 0
var _big_opening: int = -1  # the vortex's opening a big ship came out of
var _used_opening: int = -1  # and the one anybody did
var _line_first_s: float = -INF  # until when the next in line goes before an arrival
var _came_out_s: float = -INF  # when the last arrival was placed
var _came_out_asked_s: float = -INF  # and when it had asked
var _rooms: Dictionary[Variant, HullRoom] = {}  # what keeps each big ship it flies off the small ones; one lost is a freed key


func _init(p_gate: Jumpgate) -> void:
	gate = p_gate
	line = GateLine.new(p_gate)


func step(control: TrafficControl) -> void:
	_keep_turns()
	step_arrivals(control)
	_step_departures(control)


func asked(control: TrafficControl, ticket: TrafficTicket) -> void:
	for entry: Dictionary in ticket.entries:
		var body := entry["body"] as Node3D
		if (body is Ship or body is CapitalBody) and not entry.has("tier_was"):
			# A ship asked through stays in full play: the low-attention tier would park it, and a parked ship is lost to
			# the gate. One the tier parked before it asked is brought back now.
			entry["tier_was"] = bool(body.get("tier_exempt"))
			body.set("tier_exempt", true)
			if body.has_meta(TierDirector.TIER_META) and TierDirector.current() != null:
				TierDirector.current().promote_body(body.get_instance_id())
		if ticket.kind == TrafficTicket.DEPART and not entry.has("z") and body != null and body.is_inside_tree():
			entry["z"] = gate.to_local(body.global_position).z  # which side of the plane it starts on
		if ticket.kind == TrafficTicket.DEPART and not entry.has("lane"):
			entry["lane"] = group_lane(ticket.entries.find(entry), lane_spacing_m(ticket))
	if ticket.kind == TrafficTicket.ARRIVE:
		_order.arrival_wins = _order.arrival_wins or ticket.wins
		step_arrivals(control)


## The lane across the mouth of a group's `k`-th ship asked without one: the first on the axis, the others `spacing_m` apart,
## alternating sides, so ships going through together never share a line.
static func group_lane(k: int, spacing_m: float = GateWingJump.LANE_SPACING_M) -> Vector2:
	var step: int = (k + 1) / 2
	return Vector2(float(step) * spacing_m * (1.0 if k % 2 == 1 else -1.0), 0.0)


## How far apart the lanes of `ticket`'s ships lie, m: room for its widest two side by side, as far as the mouth is wide enough.
func lane_spacing_m(ticket: TrafficTicket) -> float:
	var widest: float = 0.0
	for entry: Dictionary in ticket.entries:
		if entry["body"] is Ship:
			widest = maxf(widest, GateLine.reach_m(entry["body"]))
	var outermost: float = maxf(float(ticket.entries.size() / 2), 1.0)
	var room: float = (gate.fit.semi_axes().x * MOUTH_SHARE - widest) / outermost
	return maxf(minf(2.0 * widest + GateLine.SPARE_M, room), GateWingJump.LANE_SPACING_M)


## Whether an arrival has the gate now (asked for, or its vortex running): every departure holds back for it, but one asked for
## waits for a departure that goes first (`_departure_first`).
func arrival_first(control: TrafficControl) -> bool:
	return control.pending_arrivals() > 0 and not _departure_first(control) \
			or gate.vortex.is_active() and gate.vortex.direction == JumpVortex.Direction.ARRIVAL


# Whether an arrival asked for waits for a departure: one that can no longer stop short of the plane (`GateDepartureOrder`), or a
# capital or the player on its way in. Nobody holds the player's own return.
func _departure_first(control: TrafficControl) -> bool:
	if _order.arrival_wins:
		return false
	return _order.departure_first(gate, control.departures()) or line.helm_running() or _line_first(control)


# Whether it is the line's turn now: somebody waits in it, and it still has the time `_keep_turns` gave it.
func _line_first(control: TrafficControl) -> bool:
	return SimClock.now() <= _line_first_s and control.tickets.any(func(ticket: TrafficTicket) -> bool:
		return ticket.kind == TrafficTicket.DEPART and ticket.line_no > 0)


# The line's turn comes after every opening for arrivals, and once an arrival has waited long for its own way out. It has `TURN_ABOUT_S` to
# get the way, and then keeps the gate until it is through or gives its turn up.
func _keep_turns() -> void:
	var now: float = SimClock.now()
	if gate.vortex != null and gate.vortex.is_active() and gate.vortex.direction == JumpVortex.Direction.ARRIVAL \
			or line.clearing_s() >= TURN_ABOUT_S and now > _line_first_s + TURN_ABOUT_S:
		_line_first_s = now + TURN_ABOUT_S
	elif line.given and now <= _line_first_s:
		_line_first_s = now + 1.0


## Arrivals: once the blue vortex is open the waiting calls place their ships, those asked in the same instant (a raid) together, the
## others `ARRIVAL_GAP_S` apart (`Jumpgate.arrivals_per_tick` a tick at a gate that has it); until then it opens when no departure
## goes first.
func step_arrivals(control: TrafficControl) -> void:
	var pending: Array[TrafficTicket] = control.arrivals()
	if pending.is_empty() or gate.vortex == null:
		return
	if gate.vortex.is_open_for(JumpVortex.Direction.ARRIVAL):
		var tick: int = Engine.get_physics_frames()
		if tick != _arrival_tick:
			_arrival_tick = tick
			_arrived_this_tick = 0
		var take: int = control.pending_arrivals()
		if gate.arrivals_per_tick > 0:
			take = mini(take, maxi(gate.arrivals_per_tick - _arrived_this_tick, 0))
		var waiting: Array[Callable] = []
		var won: bool = pending.any(func(ticket: TrafficTicket) -> bool: return ticket.wins)
		if _big_opening == gate.vortex.openings:
			return  # a big ship comes out alone: the next opening is for the others
		if gate.arrivals_per_tick == 0:
			var next: TrafficTicket = pending[maxi(pending.find_custom(func(ticket: TrafficTicket) -> bool: return ticket.wins), 0)]
			if not won and next.way_out.is_empty() and next.asked_s != _came_out_asked_s and SimClock.now() - _came_out_s < ARRIVAL_GAP_S:
				gate.vortex.extend(ARRIVAL_GAP_S)  # the last one flies clear first
				return
			pending = pending.filter(func(ticket: TrafficTicket) -> bool: return ticket.asked_s == next.asked_s and ticket.wins == next.wins)
		if not pending[0].way_out.is_empty():
			if _used_opening == gate.vortex.openings:
				return
			_big_opening = gate.vortex.openings
			take = 1
		for ticket: TrafficTicket in pending:
			if take > 1 and not ticket.way_out.is_empty():
				break
			while not ticket.placers.is_empty() and waiting.size() < take:
				waiting.append(ticket.placers.pop_front())
			if ticket.placers.is_empty():
				control.release(ticket)
		if not waiting.is_empty():
			_used_opening = gate.vortex.openings
			if won:
				_big_opening = gate.vortex.openings  # nobody is thrown out after the player: the next opening waits until its way out is clear
			_came_out_s = SimClock.now()
			_came_out_asked_s = pending[0].asked_s
		_order.arrival_wins = control.arrivals().any(func(ticket: TrafficTicket) -> bool: return ticket.wins)
		_arrived_this_tick += waiting.size()
		gate.arrival_shift = Vector3.ZERO if won else line.way_round(gate.fit.semi_axes().x * MOUTH_SHARE)
		for place: Callable in waiting:
			if place.is_valid():
				place.call()
				gate.arrived += 1
		gate.arrival_shift = Vector3.ZERO
		return
	if gate.vortex.open_in_s(JumpVortex.Direction.ARRIVAL) == INF and not _departure_first(control) \
			and (_order.arrival_wins or not line.way_out_taken(control)):  # a waiting capital leaves its way out first
		# The player in the black comes back out even of a gate that is out of action.
		gate.open_vortex(JumpVortex.Direction.ARRIVAL, VortexTiming.DEFAULT_HOLD_S, _order.arrival_wins)  # refused while a departure runs: tried again next tick


func let_go(_control: TrafficControl, entry: Dictionary) -> void:
	var body: Variant = entry.get("body")
	_rooms.erase(body)
	if not is_instance_valid(body):
		entry.erase("order")
		return
	_release_flown(entry)
	var helm := body as CapitalShip
	if helm != null and entry.has("cruise_mps") and not entry.get("through", false):
		helm.release_helm()  # let go short of the mouth: its brain steers again (one through keeps its course down the funnel)
	if entry.has("tier_was"):
		(body as Node).set("tier_exempt", bool(entry["tier_was"]))


func describe() -> PackedStringArray:
	var v: JumpVortex = gate.vortex
	var state: String = "none" if v == null else ("%s %s" % [JumpVortex.Direction.keys()[v.direction].to_lower(),
			"open" if v.is_active() else "shut"])
	var way: String = "nobody" if line.turn == null else "%s%s" % [line.turn.label if not line.turn.label.is_empty() \
			else "#%d" % line.turn.id, "" if line.given else " next"]
	return PackedStringArray(["  vortex %s, %d held back, %d missed, the way in: %s, %d ran out of time" % [state, gate.held_back,
			gate.missed, way, line.ran_out]])


func _step_departures(control: TrafficControl) -> void:
	var entries: Array[Dictionary] = control.departures()
	if entries.is_empty() or gate.vortex == null:
		return
	var shut: bool = gate.is_shut()
	var first: bool = arrival_first(control) or shut
	line.step(control, first)
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	for entry: Dictionary in entries:
		var ship := entry["body"] as Node3D if is_instance_valid(entry["body"]) else null
		if ship == null or not ship.is_inside_tree() or not ship.is_visible_in_tree() or GateLine.is_dead(ship):
			control.drop_entry(entry)
			continue
		if gate.vortex.is_active() and gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
			gate.vortex.spare(ship)  # on its way through: neither killed nor kept out by it
		var ticket: TrafficTicket = TrafficControl.ticket_of_entry(entry)
		# One paced to trail its group's leader keeps its line-up, held short: the leader waits out the arrival too.
		var paced: bool = float(entry.get("at_mouth_s", -1.0)) >= 0.0
		if (first or ticket.line_no > 0 and not line.has_way(entry)) and not (paced and line.has_way(entry) and not shut) \
				and not (shut and goes_on(entry)):
			_hold_back(control, entry, ship)
			continue
		entry.erase("place")
		var local: Vector3 = gate.to_local(ship.global_position)
		if entry.get("lining_up", false):  # the player's autopilot takes it to the axis; the gate opens for its run-in
			entry["z"] = local.z
			entry["instruction"] = TrafficControl.CLEARED
			continue
		var was_z: float = entry.get("z", local.z)
		entry["z"] = local.z
		# Taken only inside the mouth with its jump axis on the gate's (Q14); anything else crossing is a miss and goes round.
		var inside: bool = gate.fit.contains(Vector2(local.x, local.y), Jumpgate.THROUGH_RADIUS) and GateFacing.aligned(ship, axis)
		if was_z < 0.0 and local.z >= 0.0 and inside and gate.vortex.is_passable_for(JumpVortex.Direction.DEPARTURE):
			var swallow: float = float(entry.get("swallow_s", 0.0))
			var on_through: Callable = entry["on_through"]
			if ticket.through_s < 0.0 and ship == ticket.leader:
				ticket.through_s = SimClock.now()
			entry["through"] = true
			control.drop_entry(entry)
			var on_mouth: Callable = entry.get("on_mouth", Callable())
			if on_mouth.is_valid():
				on_mouth.call(ship)
			gate.through_mouth(ship, on_through, swallow if swallow > 0.0 else Jumpgate.AI_SWALLOW_S)
			continue
		if was_z < 0.0 and local.z >= 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M:
			_missed(control, entry)  # past the plane beside the mouth or before it opened (far off, a crossing is no departure)
			continue
		if local.z < 0.0:
			entry.erase("behind")
		# Lined up near the gate, or from anywhere, behind it too, once paced to trail its group's leader (the player's wing).
		if local.z < 0.0 and local.length() <= _line_up_from_m(entry, ship, local) or paced or entry.has("behind") or entry.has("driver"):
			_line_up(entry, ship, local)
		else:
			entry.erase("order")
			entry["instruction"] = &""
		# A ship that strayed into the way since is waited for, by one that can still stop.
		var barred: bool = line.has_way(entry) and line.blocked(ticket) and not GateDepartureOrder.committed(gate, entry)
		_steer(entry, ship, local, barred)
		entry["ready"] = not barred and local.z < 0.0 and local.length() <= Jumpgate.DEPARTURE_OPEN_M \
				and GateFacing.lined_up_to_open(entry, ship, local, axis, gate.fit)  # Q14
		if not entry["ready"]:
			entry.erase("opened_s")
		elif SimClock.now() - float(entry.get("opened_s", -INF)) < OPEN_FOR_S or GateFacing.due_to_open(gate, entry, ship, local):
			if not gate.open_vortex(JumpVortex.Direction.DEPARTURE):
				continue  # an arrival is running: it opens once that one has closed
			if not entry.has("opened_s") and GateFacing.slow_from_rest(gate, entry, ship, local):
				entry["opened_s"] = SimClock.now()
			gate.vortex.extend(Jumpgate.DEPARTURE_KEEP_S)
			entry["instruction"] = TrafficControl.CLEARED
	_hold_for_groups(control)
	if control.departures().is_empty() and gate.vortex.direction == JumpVortex.Direction.DEPARTURE and gate.vortex.passing == 0:
		gate.vortex.close()


## Whether `entry`'s ship flies on into a vortex that is about to collapse: it could no longer stop short of it when it was hit. Every other
## ship breaks off and waits.
func goes_on(entry: Dictionary) -> bool:
	if not gate.vortex.is_passable_for(JumpVortex.Direction.DEPARTURE):
		return false
	if entry.get("hit_opening", -1) != gate.vortex.openings:
		entry["hit_opening"] = gate.vortex.openings
		entry["goes_on"] = GateDepartureOrder.committed(gate, entry)
	return bool(entry["goes_on"])


# A group's opening is held for the rest of it, at most `GateJump.FOLLOW_WINDOW_S` past its leader's crossing (Q11). After that
# a ship that would stay (`on_stay`, a carrier's craft) is let go and its `on_stay` called; the others go through a later opening.
func _hold_for_groups(control: TrafficControl) -> void:
	var hold: bool = false
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.kind != TrafficTicket.DEPART or ticket.through_s < 0.0:
			continue
		if SimClock.now() - ticket.through_s < GateJump.FOLLOW_WINDOW_S:
			hold = hold or not ticket.entries.is_empty()
			continue
		for entry: Dictionary in ticket.entries.duplicate():
			var on_stay: Callable = entry.get("on_stay", Callable())
			if on_stay.is_valid():
				control.drop_entry(entry)
				on_stay.call(entry["body"])
	var v: JumpVortex = gate.vortex
	if hold and v.is_active() and v.direction == JumpVortex.Direction.DEPARTURE:
		v.extend(Jumpgate.DEPARTURE_KEEP_S)


# How far from the gate the line-up takes `ship` over, m: the gate's zone, but as far out as it needs to come to rest at the departure
# point when it flies too fast across the axis to straighten out on its way in (`GateLineUp.straightens_out`). Taken over later, a heavy
# one would still be on its old way when it crosses the plane. The traffic's run brings its ships in slow enough and they keep their speed.
func _line_up_from_m(entry: Dictionary, ship: Node3D, local: Vector3) -> float:
	var body := ship as Ship
	var capability: ShipCapability = entry.get("stop_capability")
	if body == null or capability == null:
		return Jumpgate.LINE_UP_ZONE_M
	var moving: Vector3 = body.linear_velocity - _rest()
	if GateLineUp.straightens_out(local, gate.global_basis.inverse() * moving, capability):
		return Jumpgate.LINE_UP_ZONE_M
	return maxf(Jumpgate.LINE_UP_ZONE_M, GateLineUp.stop_m(moving.length(), capability) + gate.departure_point.length())


# A departing AI ship in front of the gate lines up on its lane and runs in, flown by its own pilot from the order: the line-up
# toward its join point, then latched onto the run-in at the run-in's speed as far as its mains can take it, held short while
# the vortex cannot take it. The player's own jump has its own autopilot (`GateAutopilot` through `JumpgateHost`).
func _line_up(entry: Dictionary, ship: Node3D, local: Vector3) -> void:
	var body := ship as Ship
	var driver: AiPilotDriver = Jumpgate.pilot_of(ship)
	if body == null or body.spec == null or driver == null:
		return
	if not entry.has("capability"):
		entry["capability"] = body.capability()
		entry["driver"] = driver
		if gate.collision_body != null:
			body.add_collision_exception_with(gate.collision_body)  # on its lane: never against the gate's own arms
	var capability: ShipCapability = entry["capability"]
	var rest: Vector3 = _rest()
	var velocity: Vector3 = body.linear_velocity - rest
	var speed: float = minf(Jumpgate.AI_RUN_IN_MPS, sqrt(velocity.length_squared() + capability.a_main * local.length()))
	var at_mouth: float = float(entry.get("at_mouth_s", -1.0))
	if at_mouth >= 0.0:  # paced to cross the mouth on time
		speed = clampf(local.length() / maxf(at_mouth - SimClock.now(), 0.25), Jumpgate.PACED_MIN_MPS, Jumpgate.PACED_MAX_MPS)
	var opens_s: float = gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	if at_mouth < 0.0 and local.z < 0.0 and local.z > -CREEP_M and opens_s > 0.0 and opens_s < INF \
			and velocity.dot(gate.global_basis.z.normalized()) < CREEP_MPS:
		speed = minf(speed, maxf(-local.z - CREEP_SHORT_M, 0.0) / opens_s)  # one that crept up here would drift across too soon
	var lane: Vector2 = entry.get("lane", Vector2.ZERO)
	var lined: bool = local.z < 0.0 and GateLineUp.latched(bool(entry.get("lined_up", false)), local,
			gate.global_basis.inverse() * velocity, lane, gate.fit, capability)
	entry["lined_up"] = lined
	# Held short while the vortex cannot take it (closing, or shut with the ship near and not yet in line to open it).
	var hold_short: bool = gate.vortex.is_active() or local.length() <= Jumpgate.DEPARTURE_OPEN_M and not entry.get("ready", false)
	entry["order"] = LaneOrder.run(world_of(gate), gate, lane, speed, opens_s,
			hold_short, at_mouth >= 0.0, GateFacing.reverse(body), lined)
	if entry.get("instruction", &"") != TrafficControl.CLEARED or not lined:
		entry["instruction"] = TrafficControl.LINE_UP


# A capital asked with `cruise_mps` (a native capital withdrawing) is flown in on its helm: out round the gate to the axis in
# front of it, then in on `GateFacing.helm_course`, its bow on the axis through the mouth's centre (Q14); one in front of the
# gate goes straight across to the axis, clear of those waiting nearer in. Told to hold, it stops on the axis, or where it is off
# it. One asked with `own_way` flies there itself until it is in line.
func _steer(entry: Dictionary, ship: Node3D, local: Vector3, held: bool) -> void:
	var helm := ship as CapitalShip
	if helm == null or not entry.has("cruise_mps") or entry.get("own_way", false) and not _in_line(entry):
		return
	var cruise: float = float(entry["cruise_mps"])
	var rest: Vector3 = _rest()
	# Once running in it stays so while it still fits the mouth: sent round again there it would swing its hull into the arms.
	var axis_m: float = CarrierTactics.GATE_AXIS_RADII * gate.radius_m
	if entry.get("running_in", false):
		axis_m = maxf(axis_m, GateFacing.clear_m(helm, gate.fit, 1.0))
	var on_axis: bool = local.z < 0.0 and (_in_line(entry) or local.length() <= Jumpgate.LINE_UP_ZONE_M) and Vector2(local.x, local.y).length() <= axis_m
	entry["running_in"] = on_axis
	var moving: Vector3 = helm.linear_velocity - rest
	if on_axis:
		var course: Array[Vector3] = GateFacing.helm_course(helm, gate, 0.0 if held else cruise, moving)
		_set_course(helm, course[0], rest + course[1])
		if not held and not entry.has("told") and GateFacing.eta_s(-local.z, moving.dot((gate.global_basis * gate.departure_forward).normalized()),
				cruise, GateDepartureOrder.capability_of(helm).a_main) <= LEAVING_S:
			entry["told"] = true
			var on_leaving: Callable = entry.get("on_leaving", Callable())
			if on_leaving.is_valid():
				on_leaving.call(helm)
	elif held:
		_set_course(helm, Vector3.ZERO, rest)
	elif local.z < BigLane.JOIN_Z:
		# Far out: along the big ships' lane, fast, then down its slope to the axis.
		var join := Vector3(0.0, 0.0, BigLane.JOIN_Z)
		_fly_helm(helm, local, BigLane.way_in(local, float(entry.get("lane_m", BigLane.WARSHIP_M))),
				BigLane.speed(cruise, local.distance_to(join), GateDepartureOrder.capability_of(helm)), false, local.length() < BigLane.LAST_M)
	else:
		var target: Vector3 = CarrierTactics.gate_run_target(local, gate.departure_point.z, gate.radius_m)
		if local.z <= gate.departure_point.z and _in_line(entry):
			target = Vector3(0.0, 0.0, local.z)
		# The last leg: it turns onto the axis at its end.
		_fly_helm(helm, local, target, cruise, Vector2(target.x, target.y).is_zero_approx())
	if held or entry.get("instruction", &"") != TrafficControl.CLEARED:
		entry["instruction"] = TrafficControl.HOLD if held else TrafficControl.LINE_UP


# Flies `helm` at `cruise` straight for `target` (gate-local), slowing to come to rest there when it is to `stop`; round a station on its way
# unless it is to `close_in`.
func _fly_helm(helm: CapitalShip, local: Vector3, target: Vector3, cruise: float, stop: bool, close_in: bool = true) -> void:
	var rest: Vector3 = _rest()
	var moving: Vector3 = helm.linear_velocity - rest
	var way: Vector3 = (gate.global_transform * target - helm.global_position).normalized()
	var able: ShipCapability = GateDepartureOrder.capability_of(helm)
	if stop:
		cruise = minf(cruise, GateFacing.turn_in_mps(local.distance_to(target), moving.length(), able))
	_set_course(helm, GateFacing.helm_heading(way, way * cruise, moving, able), rest + way * cruise, close_in)


# `helm`'s course, kept off whatever is in its way.
func _set_course(helm: CapitalShip, heading: Vector3, velocity: Vector3, close_in: bool = true) -> void:
	if not _rooms.has(helm):
		_rooms[helm] = HullRoom.new(helm)
	var safe: Array[Vector3] = _rooms[helm].course(heading, velocity, _rest())
	helm.set_course(safe[0], safe[1], close_in)


static func _in_line(entry: Dictionary) -> bool:
	var ticket: TrafficTicket = TrafficControl.ticket_of_entry(entry)
	return ticket != null and ticket.line_no > 0


## Whether the gate flies `ship` on its helm now, a capital asked with `own_way` that has come into line.
func flies(ship: Node) -> bool:
	return ship is CapitalShip and _in_line(gate.traffic.entry_of(ship))


# A departing ship that was lining up is let go: its pilot flies it again.
func _release_flown(entry: Dictionary) -> void:
	entry.erase("order")
	var ship: PhysicsBody3D = entry.get("body") as PhysicsBody3D if is_instance_valid(entry.get("body")) else null
	if ship != null and is_instance_valid(ship) and gate.collision_body != null and entry.has("driver"):
		ship.remove_collision_exception_with(gate.collision_body)


# A departing ship crossed the plane near the gate unswallowed: counted; one with an AI pilot is lined up from behind, round
# the arms to the front and in (`lane_run.rs`, the join point behind the plane). The player's or a capital's own helm brings
# it round. It has had its turn: it goes to the back of the line.
func _missed(control: TrafficControl, entry: Dictionary) -> void:
	line.to_back(control, entry)
	if Jumpgate.pilot_of(entry["body"] as Node) != null:
		entry["behind"] = true
	entry["lined_up"] = false
	entry["instruction"] = TrafficControl.HOLD
	gate.missed += 1
	push_warning("Jumpgate: %s crossed the plane without being swallowed" % (entry["body"] as Node).name)


# A departing ship waits: an arrival has the gate, or it is not its turn. Near the gate it is flown to its place clear of the way in
# (`GateLine.place_of`), an AI ship by its pilot's order, a capital on its helm, the player by its own autopilot (`GatePlayerLine`);
# its line-up starts afresh with its turn. Ships farther out fly on by themselves.
func _hold_back(control: TrafficControl, entry: Dictionary, ship: Node3D) -> void:
	var local: Vector3 = gate.to_local(ship.global_position)
	if float(entry.get("z", local.z)) < 0.0 and local.z >= 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M \
			and not entry.get("lining_up", false):
		_missed(control, entry)  # its pilot took it across the plane: it is brought round when its turn comes
	entry["z"] = local.z
	gate.held_back += 1
	for key: String in ["lined_up", "ready", "running_in"]:
		entry.erase(key)
	entry["instruction"] = TrafficControl.HOLD
	var helm: CapitalShip = ship as CapitalShip if entry.has("cruise_mps") else null
	var pilot: bool = Jumpgate.pilot_of(ship) != null
	if not _in_line(entry) or not pilot and helm == null and not entry.get("player", false):
		entry.erase("order")
		_steer(entry, ship, local, true)
		return
	if helm != null and local.length() > BigLane.LAST_M and not entry.has("place"):
		_steer(entry, ship, local, false)  # still on its lane, clear of everybody: it need not stop yet
		return
	var place: Vector3 = line.place_of(control, entry)
	if pilot:
		var at: Vector3 = gate.global_transform * round_to(local, place)
		entry["order"] = LaneOrder.hold(world_of(gate), at, (gate.global_basis * gate.departure_forward).normalized())
	elif helm != null and local.distance_to(place) <= HELM_THERE_M:
		_set_course(helm, Vector3.ZERO, _rest())
	elif helm != null:
		var target: Vector3 = line.toward(local, place, GateLine.reach_m(helm))
		_fly_helm(helm, local, target, maxf(float(entry["cruise_mps"]), HELM_MPS), target == place)


## A small ship's next point on the way to its place: straight there, or round the outside of the arms from behind the plane.
static func round_to(local: Vector3, place: Vector3) -> Vector3:
	return place if local.z < 0.0 else GateLineUp.line_up_target_of(local, Vector2.ZERO)


## The `k`th place of the holding row on `side` (+1 or -1 along the gate's x), gate-local.
static func hold_point(side: float, k: int) -> Vector3:
	return Vector3(side * HOLD_SIDE_M, 0.0, -(HOLD_OUT_M + HOLD_SPACING_M * float(k)))


func _rest() -> Vector3:
	var transits: VortexTransits = VortexTransits.for_node(gate)
	return transits.rest_velocity() if transits != null else Vector3.ZERO


## The World `node` is in, or null.
static func world_of(node: Node) -> WorldFrame:
	var at: Node = node
	while at != null and not (at is WorldFrame):
		at = at.get_parent()
	return at as WorldFrame
