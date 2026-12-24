class_name GateTraffic
extends TrafficRules
## A jumpgate's rules for its traffic control (docs/research/traffic-control-design.md). The
## order: a departure that can no longer stop short of the plane goes first (`GateDepartureOrder`, Q12), then arrivals, then
## departures in the order asked among the ships lined up and due; the player's group is never put ahead. What each ship is
## told: a departing AI ship within the line-up zone lines up on its lane and runs in (`LINE_UP`, flown by its own pilot from
## the order `LaneOrder.run`), and is `CLEARED` once the vortex opens for it; while an arrival has the gate it waits in the
## holding row beside the approach (`HOLD`). The vortex opens only for a ship in line within 5 degrees and due (Q14); only that
## open time is bounded. The gate keeps the vortex, the mouth and the swallow (`Jumpgate.through_mouth`).
##
## Every user asks the gate's control (`Jumpgate.traffic`), never the gate: `ask_departure` for a group leaving, `ask_arrivals`
## for one coming out of one opening. A group's opening is held at most `GateJump.FOLLOW_WINDOW_S` past its leader's crossing
## (Q11). What a departing ship's entry may carry: `swallow_s` (> 0: from the mouth to the ring in that many seconds, the
## player's jump), `at_mouth_s` (SimClock time: its run-in paced to cross the mouth then, lined up from anywhere), its `lane`
## (x, y in the gate's frame; one asked without gets its place in the group's, `group_lane`), `on_mouth(ship)` (runs as it
## crosses the mouth), `on_stay(ship)` (out of its group's window it is let go, told `STAY`, rather than going through a later
## opening) and `cruise_mps` (a capital on its own helm, flown in by these rules through `CapitalShip.set_course`).

## The holding row: this far in front of the plane, this far off the axis on the side the ship is on, ships this far apart
## along it.
const HOLD_OUT_M: float = 1500.0
const HOLD_SIDE_M: float = 1300.0
const HOLD_SPACING_M: float = 300.0

var gate: Jumpgate = null
var _order := GateDepartureOrder.new()  # which goes first, an asked-for arrival or a departure that cannot stop
var _arrival_tick: int = -1  # the physics tick `_arrived_this_tick` counts in
var _arrived_this_tick: int = 0


func _init(p_gate: Jumpgate) -> void:
	gate = p_gate


func step(control: TrafficControl) -> void:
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
			entry["lane"] = group_lane(ticket.entries.find(entry))
	if ticket.kind == TrafficTicket.ARRIVE:
		_order.arrival_wins = _order.arrival_wins or ticket.wins
		step_arrivals(control)


## The lane across the mouth of a group's `k`-th ship asked without one: the first on the axis, the others
## `GateWingJump.LANE_SPACING_M` apart, alternating sides, so ships going through together never share a line.
static func group_lane(k: int) -> Vector2:
	var step: int = (k + 1) / 2
	return Vector2(float(step) * GateWingJump.LANE_SPACING_M * (1.0 if k % 2 == 1 else -1.0), 0.0)


## Whether an arrival has the gate now (asked for, or its vortex running): every departure holds back for it, but one asked for
## waits for a departure that can no longer stop short of the plane (`GateDepartureOrder`).
func arrival_first(control: TrafficControl) -> bool:
	return control.pending_arrivals() > 0 and not _order.departure_first(gate, control.departures()) \
			or gate.vortex.is_active() and gate.vortex.direction == JumpVortex.Direction.ARRIVAL


## Arrivals: once the blue vortex is open every waiting call places its ship (`Jumpgate.arrivals_per_tick` at most a tick);
## until then it opens when no departure goes first.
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
		for ticket: TrafficTicket in pending:
			while not ticket.placers.is_empty() and waiting.size() < take:
				waiting.append(ticket.placers.pop_front())
			if ticket.placers.is_empty():
				control.release(ticket)
		_order.arrival_wins = _order.arrival_wins and control.pending_arrivals() > 0
		_arrived_this_tick += waiting.size()
		for place: Callable in waiting:
			if place.is_valid():
				place.call()
				gate.arrived += 1
		return
	if gate.vortex.open_in_s(JumpVortex.Direction.ARRIVAL) == INF and not _order.departure_first(gate, control.departures()):
		gate.open_vortex(JumpVortex.Direction.ARRIVAL)  # refused while a departure runs: tried again next tick


func let_go(_control: TrafficControl, entry: Dictionary) -> void:
	_release_flown(entry)
	var helm := entry.get("body") as CapitalShip if is_instance_valid(entry.get("body")) else null
	if helm != null and entry.has("cruise_mps") and not entry.get("through", false):
		helm.release_helm()  # let go short of the mouth: its brain steers again (one through keeps its course down the funnel)
	var body: Variant = entry.get("body")
	if is_instance_valid(body) and entry.has("tier_was"):
		(body as Node).set("tier_exempt", bool(entry["tier_was"]))


func describe() -> PackedStringArray:
	var v: JumpVortex = gate.vortex
	var state: String = "none" if v == null else ("%s %s" % [JumpVortex.Direction.keys()[v.direction].to_lower(),
			"open" if v.is_active() else "shut"])
	return PackedStringArray(["  vortex %s, %d held back, %d missed" % [state, gate.held_back, gate.missed]])


func _step_departures(control: TrafficControl) -> void:
	var entries: Array[Dictionary] = control.departures()
	if entries.is_empty() or gate.vortex == null:
		return
	var first: bool = arrival_first(control)
	var held: Dictionary = {}  # side -> ships held on it this tick
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	for entry: Dictionary in entries:
		var ship := entry["body"] as Node3D
		if not is_instance_valid(ship) or not ship.is_inside_tree() or not ship.is_visible_in_tree():
			control.drop_entry(entry)
			continue
		if gate.vortex.is_active() and gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
			gate.vortex.spare(ship)  # on its way through: neither killed nor kept out by it
		# One paced to trail its group's leader keeps its line-up, held short: the leader waits out the arrival too.
		if first and float(entry.get("at_mouth_s", -1.0)) < 0.0:
			_hold_back(entry, ship, held)
			_steer(entry, ship, gate.to_local(ship.global_position), true)
			continue
		var local: Vector3 = gate.to_local(ship.global_position)
		var was_z: float = entry.get("z", local.z)
		entry["z"] = local.z
		# Taken only inside the mouth with its jump axis on the gate's (Q14); anything else crossing is a miss and goes round.
		var inside: bool = gate.fit.contains(Vector2(local.x, local.y), Jumpgate.THROUGH_RADIUS) and GateFacing.aligned(ship, axis)
		if was_z < 0.0 and local.z >= 0.0 and inside and gate.vortex.is_passable_for(JumpVortex.Direction.DEPARTURE):
			var swallow: float = float(entry.get("swallow_s", 0.0))
			var on_through: Callable = entry["on_through"]
			var ticket: TrafficTicket = TrafficControl.ticket_of_entry(entry)
			if ticket != null and ticket.through_s < 0.0 and ship == ticket.leader:
				ticket.through_s = SimClock.now()
			entry["through"] = true
			control.drop_entry(entry)
			var on_mouth: Callable = entry.get("on_mouth", Callable())
			if on_mouth.is_valid():
				on_mouth.call(ship)
			gate.through_mouth(ship, on_through, swallow if swallow > 0.0 else Jumpgate.AI_SWALLOW_S)
			continue
		if was_z < 0.0 and local.z >= 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M:
			_missed(entry)  # past the plane beside the mouth or before it opened (far off, a crossing is no departure)
		if local.z < 0.0:
			entry.erase("behind")
		# Lined up near the gate, or from anywhere once paced to trail its group's leader (the player's wing).
		var paced: bool = float(entry.get("at_mouth_s", -1.0)) >= 0.0
		if local.z < 0.0 and (local.length() <= Jumpgate.LINE_UP_ZONE_M or paced) or entry.has("behind") or entry.has("driver"):
			_line_up(entry, ship, local)
		else:
			entry.erase("order")
			entry["instruction"] = &""
		_steer(entry, ship, local, false)
		entry["ready"] = local.z < 0.0 and local.length() <= Jumpgate.DEPARTURE_OPEN_M \
				and GateFacing.lined_up_to_open(entry, ship, local, axis, gate.fit)  # Q14
		if entry["ready"] and GateFacing.due_to_open(gate, entry, ship, local):
			if not gate.open_vortex(JumpVortex.Direction.DEPARTURE):
				continue  # an arrival is running: it opens once that one has closed
			gate.vortex.extend(Jumpgate.DEPARTURE_KEEP_S)
			entry["instruction"] = TrafficControl.CLEARED
	_hold_for_groups(control)
	if control.departures().is_empty() and gate.vortex.direction == JumpVortex.Direction.DEPARTURE and gate.vortex.passing == 0:
		gate.vortex.close()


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


# A departing AI ship in front of the gate lines up on its lane and runs in, flown by its own pilot from the order: the line-up
# toward its join point, then latched onto the run-in at the run-in's speed as far as its mains can take it, held short while
# the vortex cannot take it. The player's own jump has its own autopilot (`GateAutopilot` through `JumpgateHost`).
func _line_up(entry: Dictionary, ship: Node3D, local: Vector3) -> void:
	var body := ship as Ship
	var driver: AiPilotDriver = Jumpgate.pilot_of(ship)
	if body == null or body.spec == null or driver == null:
		return
	if not entry.has("capability"):
		entry["capability"] = ShipCapability.from_spec(body.spec, body.get_layout())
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
	var lane: Vector2 = entry.get("lane", Vector2.ZERO)
	var lined: bool = local.z < 0.0 and GateLineUp.latched(bool(entry.get("lined_up", false)), local,
			gate.global_basis.inverse() * velocity, lane, gate.fit, capability)
	entry["lined_up"] = lined
	# Held short while the vortex cannot take it (closing, or shut with the ship near and not yet in line to open it).
	var hold_short: bool = gate.vortex.is_active() or local.length() <= Jumpgate.DEPARTURE_OPEN_M and not entry.get("ready", false)
	entry["order"] = LaneOrder.run(_world(), gate, lane, speed, gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE),
			hold_short, at_mouth >= 0.0, GateFacing.reverse(body), lined, rest)
	if entry.get("instruction", &"") != TrafficControl.CLEARED or not lined:
		entry["instruction"] = TrafficControl.LINE_UP


# A capital asked with `cruise_mps` (a native capital withdrawing) is flown in on its helm: out round the gate to the axis in
# front of it, then in on `GateFacing.helm_course`, its bow on the axis through the mouth's centre (Q14). Told to hold, it stops
# on the axis, or where it is off it.
func _steer(entry: Dictionary, ship: Node3D, local: Vector3, held: bool) -> void:
	var helm := ship as CapitalShip
	if helm == null or not entry.has("cruise_mps"):
		return
	var cruise: float = float(entry["cruise_mps"])
	var rest: Vector3 = _rest()
	# Once running in it stays so while it still fits the mouth: sent round again there it would swing its hull into the arms.
	var axis_m: float = CarrierTactics.GATE_AXIS_RADII * gate.radius_m
	if entry.get("running_in", false):
		axis_m = maxf(axis_m, GateFacing.clear_m(helm, gate.fit, 1.0))
	var on_axis: bool = local.z < 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M and Vector2(local.x, local.y).length() <= axis_m
	entry["running_in"] = on_axis
	var moving: Vector3 = helm.linear_velocity - rest
	if on_axis:
		var course: Array[Vector3] = GateFacing.helm_course(helm, gate, 0.0 if held else cruise, moving)
		helm.set_course(course[0], rest + course[1], true)
	elif held:
		helm.set_course(Vector3.ZERO, rest, true)
	else:
		var target: Vector3 = CarrierTactics.gate_run_target(local, gate.departure_point.z, gate.radius_m)
		var way: Vector3 = (gate.global_transform * target - helm.global_position).normalized()
		var able: ShipCapability = GateDepartureOrder.capability_of(helm)
		if Vector2(target.x, target.y).is_zero_approx():  # the last leg: it turns onto the axis at its end
			cruise = minf(cruise, GateFacing.turn_in_mps(local.distance_to(target), moving.length(), able))
		helm.set_course(GateFacing.helm_heading(way, way * cruise, moving, able), rest + way * cruise, true)
	if held or entry.get("instruction", &"") != TrafficControl.CLEARED:
		entry["instruction"] = TrafficControl.HOLD if held else TrafficControl.LINE_UP


# A departing ship that was lining up is let go: its pilot flies it again.
func _release_flown(entry: Dictionary) -> void:
	entry.erase("order")
	var ship := entry.get("body") as PhysicsBody3D
	if ship != null and is_instance_valid(ship) and gate.collision_body != null and entry.has("driver"):
		ship.remove_collision_exception_with(gate.collision_body)


# A departing ship crossed the plane near the gate unswallowed: counted; one with an AI pilot is lined up from behind, round
# the arms to the front and in (`lane_run.rs`, the join point behind the plane). The player's or a capital's own helm brings
# it round.
func _missed(entry: Dictionary) -> void:
	if Jumpgate.pilot_of(entry["body"] as Node) != null:
		entry["behind"] = true
	entry["lined_up"] = false
	gate.missed += 1
	push_warning("Jumpgate: %s crossed the plane without being swallowed" % (entry["body"] as Node).name)


# A departing ship waits while an arrival has the gate. An AI ship near the gate is told to hold in the holding row on its
# side; its line-up starts afresh once the arrival is through. Ships farther
# out fly on under their own pilots.
func _hold_back(entry: Dictionary, ship: Node3D, held: Dictionary) -> void:
	var local: Vector3 = gate.to_local(ship.global_position)
	if float(entry.get("z", local.z)) < 0.0 and local.z >= 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M:
		_missed(entry)  # its pilot took it across the plane: it is brought round once the arrival is through
	entry["z"] = local.z
	gate.held_back += 1
	for key: String in ["lined_up", "ready"]:
		entry.erase(key)
	var near: bool = local.length() <= Jumpgate.LINE_UP_ZONE_M or entry.has("driver")
	if Jumpgate.pilot_of(ship) == null or not near:
		entry.erase("order")
		entry["instruction"] = TrafficControl.HOLD
		return
	var side: float = 1.0 if local.x >= 0.0 else -1.0
	var k: int = int(held.get(side, 0))
	held[side] = k + 1
	var at: Vector3 = gate.global_transform * hold_point(side, k)
	var facing: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	entry["order"] = LaneOrder.hold(_world(), at, facing, _rest())
	entry["instruction"] = TrafficControl.HOLD


## The `k`th place of the holding row on `side` (+1 or -1 along the gate's x), gate-local.
static func hold_point(side: float, k: int) -> Vector3:
	return Vector3(side * HOLD_SIDE_M, 0.0, -(HOLD_OUT_M + HOLD_SPACING_M * float(k)))


func _rest() -> Vector3:
	var transits: VortexTransits = VortexTransits.for_node(gate)
	return transits.rest_velocity() if transits != null else Vector3.ZERO


func _world() -> WorldFrame:
	var at: Node = gate
	while at != null and not (at is WorldFrame):
		at = at.get_parent()
	return at as WorldFrame
