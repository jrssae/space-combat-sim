class_name CarrierManeuvers
extends RefCounted
## What a raid carrier decides while it works, at 2 Hz a carrier: launching the fighters it brought in docked, standing off from
## the nearest enemy with its stern to it, calling its fighters home, fleeing through its own point or a jumpgate (asking the
## gate's traffic control, holding short when told to), and its craft still out when it goes through: those that can reach its
## way out within `GateJump.FOLLOW_WINDOW_S` of its crossing follow it, the rest are left behind (Q11). It never touches `CarrierJumps`: the run's lifecycle (leaving, finishing, giving the
## carrier back) arrives as Callables. The numbers are data (`data/capitals/capitals.json`, a raid's `carrier` options over them).
##
## The carrier never sits still (a slow weave of its own, seeded), keeps outside a hostile station's guns and away from fighter
## groups, opens the distance from whoever hits it, and on a run for the gate takes the way that costs least in time and danger.
## Cornered (hit, its drive empty) it throws every docked fighter out at once. Its fighters stay out of the low-attention tier
## while they are its own. Also holds the raids' counters.

## How often a carrier standing off looks for the nearest enemy and decides, s.
const DECIDE_S: float = 0.5
## Enemies further than this many stand-offs away do not concern it.
const THREAT_REACH: float = 2.0
## Before it opens its point out it flies along its bow no faster than its cruise, within this much, m/s, and turns no
## faster than this, rad/s: the point opens ahead of the bow and must still be there when it arrives.
const LINED_UP_MPS: float = 3.0
const LINED_UP_RAD_S: float = 0.01
## The carrier leaves the mouth at its cruise along its nose, m/s, and holds it (a slow fighter still out of its funnel within
## the longest passage, 6 s, leaves it well inside a cruiser's 600 m).
const CARRIER_SPEED_MPS: float = CapitalStandin.CRUISE_MPS
## It starts to leave this long after its last fighter is out, s.
const DEPART_AFTER_S: float = 2.0

var carriers_used: int = 0
var fighters_brought: int = 0
var carriers_departed: int = 0
## Of those, the ones that left through a jumpgate, their drive still recharging.
var gate_departures: int = 0
var departures_watched: int = 0
## Runs refused because every carrier was out.
var refused: int = 0
## Fighters launched from cradles, aboard when their carrier left and left behind, so far.
var fighters_launched: int = 0
var fighters_recovered: int = 0
var fighters_left_behind: int = 0
## Craft that followed their carrier through its way out, not aboard.
var fighters_followed: int = 0

var world: WorldFrame = null
var tree: SceneTree = null
## The lifecycle's own steps: `leave(run)`, `retire(run, carrier)` (finish the run and give the carrier back), `run_of(carrier)`.
var leave: Callable = Callable()
var retire: Callable = Callable()
var run_of: Callable = Callable()


func _run_of(carrier: Node) -> CarrierRun:
	return run_of.call(carrier)


func _rest() -> Vector3:
	return world.rest_velocity() if world != null and is_instance_valid(world) else Vector3.ZERO


# A carrier with cradles, clear of its point: it launches the fighters it brought in docked, whatever it does next.
# True while it still is.
func launching(run: CarrierRun, cap: CapitalStandin, now: float) -> bool:
	close_arrival(run)
	if _scramble_if_cornered(run, cap, now):
		return cap.dock.busy_count() > 0  # hit before it could launch: everyone out at once
	if cap.dock.docked_count() > 0 and now - run.state_at_s < DEPART_AFTER_S:
		return true  # a moment clear of the mouth first
	if cap.dock.docked_count() > 0:
		fighters_launched += cap.dock.launch_all()
		return true
	return cap.dock.busy_count() > 0  # the last launches are still leaving their cradles


# One decision of a carrier standing off, every `DECIDE_S`: it weaves, keeps
# outside a hostile station's guns and away from fighter groups, backs away from the nearest enemy with its stern to it
# (faster from one that hit it), sends a badly hurt fighter home, calls them all home when few are left, and flees when it
# is hurt itself, its raid is over or every survivor has docked. Cornered (under attack, its drive empty) it throws every
# docked fighter out and calls nobody home.
func stand_off(run: CarrierRun, cap: CapitalStandin, now: float) -> void:
	if now - run.decided_s < DECIDE_S:
		return
	run.decided_s = now
	var cornered: bool = _scramble_if_cornered(run, cap, now)
	var standoff_m: float = float(run.options["standoff_m"])
	var attacked: bool = _under_attack(run, now)
	var threat: Variant = _threat(run, cap, THREAT_REACH * standoff_m, now)
	var to_threat: Vector3 = (threat as Vector3) - cap.global_position if threat != null else Vector3.ZERO
	var away: Vector3 = CarrierTactics.cruise(to_threat, threat != null, standoff_m, CARRIER_SPEED_MPS)
	var heading: Vector3 = CarrierTactics.heading(to_threat, threat != null, standoff_m)
	if attacked and threat != null and to_threat.length() > 1e-3:
		heading = -to_threat.normalized()  # it turns away from whoever hit it and opens the distance
		away = heading * float(run.options["flee_mps"])
	_hold_off(run, cap, away, now)
	if heading != Vector3.ZERO:
		cap.heading = heading
	if not cornered:
		for ship: Ship in _fighting(run):
			var hull: Damageable = Damageable.of(ship)
			if hull != null and CarrierTactics.fighter_goes_home(hull.hull.fraction(), float(run.options["fighter_return_hull"])):
				cap.dock.recall(ship)  # with no free cradle it fights on
		if run.recalled_at_s < 0.0 and CarrierTactics.recall_all(run.brought, _fighting(run).size(), int(run.options["recall_left"])):
			_recall_all(run, cap, now)  # it stands off until they are aboard: their time limit starts when it flees
	var over: bool = CarrierTactics.raid_over(run.raid_ended, now - run.started_s, float(run.options["raid_s"]))
	var why: StringName = CarrierTactics.flee_reason(cap.damageable.hull.fraction(), float(run.options["retreat_hull"]), over,
			run.brought, _fighting(run).size(), cap.dock.returning_count())
	if why == CarrierTactics.STAYS:
		return
	run.flee_reason = why
	run.state = CarrierRun.State.FLEEING
	run.state_at_s = now
	run.decided_s = -INF
	flee_step(run, cap, now)


# One decision of a fleeing carrier, every `DECIDE_S`: once it is not cornered it calls its fighters home, and those
# not aboard `wait_s` later are left behind; with its drive recharged it waits for them, weaving, then jumps; until then it
# runs for the nearest gate by the least dangerous way, or with no gate from the enemy.
func flee_step(run: CarrierRun, cap: CapitalStandin, now: float) -> void:
	if now - run.decided_s < DECIDE_S:
		return
	run.decided_s = now
	var cornered: bool = _scramble_if_cornered(run, cap, now)
	if not cornered and run.recalled_at_s < 0.0:
		_recall_all(run, cap, now)
		run.state_at_s = now  # their time to get home starts with the call
	var waited_s: float = now - run.state_at_s
	var wait_s: float = float(run.options["wait_s"])
	var gate: Jumpgate = _nearest_gate(cap)
	run.move = CarrierTactics.flee_move(JumpCapability.drive_ready(cap, now), gate != null, cap.dock.returning_count(), waited_s,
			wait_s)
	if run.move != CarrierTactics.MOVE_GATE:
		drop_gate(run, cap)
	var bow: Vector3 = -cap.global_basis.z
	match run.move:
		CarrierTactics.MOVE_WAIT:
			_hold_off(run, cap, Vector3.ZERO, now)  # it waits for its fighters, never sitting still
		CarrierTactics.MOVE_JUMP:
			var along: float = (cap.linear_velocity - _rest()).dot(bow)
			cap.heading = Vector3.ZERO
			cap.cruise_velocity = _rest() + bow * clampf(along, 0.0, CARRIER_SPEED_MPS)
			if (cap.linear_velocity - cap.cruise_velocity).length() < LINED_UP_MPS and cap.angular_velocity.length() < LINED_UP_RAD_S:
				_count_aboard(run, cap)
				leave.call(run)
		CarrierTactics.MOVE_GATE:
			var aim: Vector3 = gate.global_transform * CarrierTactics.gate_run_target(gate.local_of(cap.global_position),
					gate.departure_point.z, gate.radius_m)
			var zones: Array = _keep_outs(run, cap)
			var via: Vector3 = CarrierTactics.route_via(cap.global_position, aim, zones[0], zones[1],
					float(run.options["flee_mps"]), float(run.options["danger_weight"]))
			_run_along(run, cap, via - cap.global_position)
			var local: Vector3 = gate.local_of(cap.global_position)
			if local.z < 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M \
					and Vector2(local.x, local.y).length() <= CarrierTactics.GATE_AXIS_RADII * gate.radius_m:
				# On the run-in near the gate: its bow on the gate's axis through the plane (Q14), sliding onto the axis; held
				# short there while the gate's traffic control holds it (an arrival has the gate).
				var held: bool = gate.traffic.instruction_of(cap) == TrafficControl.HOLD
				var course: Array[Vector3] = GateFacing.helm_course(cap, gate.global_position,
						(gate.global_basis * gate.departure_forward).normalized(), 0.0 if held else float(run.options["flee_mps"]))
				cap.heading = course[0]
				cap.cruise_velocity = _rest() + course[1]
			if run.gate != gate:
				drop_gate(run, cap)
				run.gate = gate
				_ask_gate(run, cap, gate)
		CarrierTactics.MOVE_RUN:
			var threat: Variant = _threat(run, cap, THREAT_REACH * float(run.options["standoff_m"]), now)
			var zones: Array = _keep_outs(run, cap)
			var way: Vector3 = (cap.global_position - (threat as Vector3)).normalized() if threat != null else bow
			_run_along(run, cap, way + CarrierTactics.keep_out(cap.global_position, zones[0], zones[1]))
			cap.cruise_velocity += _weave(run, now)


# The carrier runs along `way` (World) at its fleeing speed, its bow coming round to it.
func _run_along(run: CarrierRun, cap: CapitalStandin, way: Vector3) -> void:
	var dir: Vector3 = way.normalized() if way.length() > 1e-3 else -cap.global_basis.z
	cap.heading = dir
	cap.cruise_velocity = _rest() + dir * float(run.options["flee_mps"])


# The carrier hangs back (the play-test rules of 2026-11-20): `away` (its move off an enemy, zero for none) plus its way out
# of whatever it keeps clear of, plus its weave, so it is never still; its bow follows where it goes.
func _hold_off(run: CarrierRun, cap: CapitalStandin, away: Vector3, now: float) -> void:
	# With fighters coming aboard and nobody to move off, it holds one straight leg of its weave: a steady course to
	# dock on, and still under way. (Weaving and turning under them, they rammed the hull.)
	if cap.dock != null and cap.dock.returning_count() > 0 and away == Vector3.ZERO:
		if run.recovery_course == Vector3.ZERO:
			run.recovery_course = _weave(run, now)
		cap.cruise_velocity = _rest() + run.recovery_course
		cap.heading = Vector3.ZERO
		return
	run.recovery_course = Vector3.ZERO
	var zones: Array = _keep_outs(run, cap)
	var out: Vector3 = CarrierTactics.keep_out(cap.global_position, zones[0], zones[1]) * CARRIER_SPEED_MPS
	var move: Vector3 = (away + out).limit_length(maxf(away.length(), CARRIER_SPEED_MPS)) + _weave(run, now)
	cap.cruise_velocity = _rest() + move
	cap.heading = move.normalized()


func _weave(run: CarrierRun, now: float) -> Vector3:
	return CarrierTactics.weave(run.weave_seed, now - run.started_s, float(run.options["weave_mps"]),
			float(run.options["weave_period_s"]))


# Whether the carrier was hit lately.
func _under_attack(run: CarrierRun, now: float) -> bool:
	return now - run.attacked_at_s < float(run.options["attack_memory_s"])


# A hit on a carrier at work: when, and by whom. Only an enemy's counts (or the console's): one of its own fighters
# scraping the hull on its way home is no attack.
func on_carrier_hit(info: HitInfo, _applied: float, cap: CapitalStandin) -> void:
	var run: CarrierRun = _run_of(cap)
	if run == null or info == null:
		return
	if info.cause != HitInfo.CAUSE_CONSOLE and not Factions.is_hostile(run.faction, info.faction):
		return
	run.attacked_at_s = SimClock.now()
	run.attacker_id = info.shooter_id


# A tick's beam hits on a carrier at work: an attack when an enemy's took points, the attacker the last hit's
# shooter when it is an enemy, else the last enemy to hit it.
func on_carrier_beamed(summary: HitSummary, cap: CapitalStandin) -> void:
	var run: CarrierRun = _run_of(cap)
	if run == null or not (summary.applied > 0.0):
		return
	if summary.cause == HitInfo.CAUSE_BLAST:
		_on_carrier_blasted(summary, run)
		return
	var attacker: int = 0
	var last: int = summary.last_shooter
	if Factions.is_hostile(run.faction, summary.faction_of(last)):
		attacker = last
	else:
		var ids: PackedInt64Array = summary.attackers
		var sides: Array[StringName] = summary.factions
		for k: int in range(ids.size() - 1, -1, -1):
			if Factions.is_hostile(run.faction, sides[k]):
				attacker = ids[k]
				break
	if attacker == 0:
		return
	run.attacked_at_s = SimClock.now()
	run.attacker_id = attacker


# A batch's blast hits on a carrier at work: an attack when an enemy's blast took points, as each hit's `damaged` was,
# the attacker the last enemy blast's shooter (none for a death's).
func _on_carrier_blasted(summary: HitSummary, run: CarrierRun) -> void:
	var ids: PackedInt64Array = summary.attackers
	var sides: Array[StringName] = summary.factions
	for k: int in range(ids.size() - 1, -1, -1):
		if Factions.is_hostile(run.faction, sides[k]):
			run.attacked_at_s = SimClock.now()
			run.attacker_id = ids[k]
			return


# Cornered (under attack with its drive empty), the carrier throws every docked fighter out at once and turns round those
# on their way home: they are its defence. True while it is cornered.
func _scramble_if_cornered(run: CarrierRun, cap: CapitalStandin, now: float) -> bool:
	if cap.dock == null or not CarrierTactics.cornered(_under_attack(run, now), JumpCapability.drive_ready(cap, now)):
		return false
	if cap.dock.returning_count() > 0:
		cap.dock.abandon()
	fighters_launched += cap.dock.scramble()
	run.recalled_at_s = -1.0
	return true


# Where the enemy the carrier moves off is (World), or null: whoever hit it lately, else the nearest within `reach_m`.
func _threat(run: CarrierRun, cap: CapitalStandin, reach_m: float, now: float) -> Variant:
	if run.attacker_id != 0 and _under_attack(run, now):
		var attacker := instance_from_id(run.attacker_id) as Node3D
		if attacker != null and attacker.is_inside_tree() and attacker != cap:
			return TierDirector.flying_position(attacker)
	return _nearest_enemy(cap, run.faction, reach_m)


# What the carrier keeps clear of now, as `[centres, radii]` (World, m): every hostile station's guns and their margin, and
# each group of hostile fighters it sees. Asked once a decision; the fighters come from the shared contact scan.
func _keep_outs(run: CarrierRun, cap: CapitalStandin) -> Array:
	var centres := PackedVector3Array()
	var radii := PackedFloat32Array()
	for node: Node in tree.get_nodes_in_group(Station.GROUP):
		var station := node as Station
		if station == null or not station.is_inside_tree() or station.grid == null \
				or not Factions.is_hostile(run.faction, station.grid.faction):
			continue
		centres.append(station.global_position)
		radii.append(station.grid.reach_m() + float(run.options["grid_margin_m"]))
	var keepout_m: float = float(run.options["wing_keepout_m"])
	var span_m: float = float(run.options["wing_span_m"])
	var fighters := PackedVector3Array()
	var scan: ContactScan = ContactScan.shared(tree)
	for contact: Contact in scan.contacts_for(cap.get_instance_id(), cap.global_position, run.faction, float(run.options["watch_m"])):
		if contact.relation == Factions.Relation.HOSTILE and contact.kind == BodyKind.SHIP:
			fighters.append(contact.position)
	var first_group: int = centres.size()
	for at: Vector3 in fighters:
		var together: int = 0
		for other: Vector3 in fighters:
			together += 1 if at.distance_to(other) <= span_m else 0
		var known: bool = false
		for i: int in range(first_group, centres.size()):
			known = known or centres[i].distance_to(at) <= 0.5 * keepout_m
		if together >= int(run.options["wing_size"]) and not known:
			centres.append(at)
			radii.append(keepout_m)
	return [centres, radii]


# Every fighter still in the fight is called home; one with no free cradle is left behind at once.
func _recall_all(run: CarrierRun, cap: CapitalStandin, now: float) -> void:
	run.recalled_at_s = now
	for ship: Ship in _fighting(run):
		if not cap.dock.recall(ship):
			_leave_behind(run, ship)


# The fighters still on their way home are let go: they fly on their own again and are the carrier's no longer.
func abandon(run: CarrierRun, cap: CapitalStandin) -> void:
	if cap.dock == null or cap.dock.returning_count() == 0:
		return
	for ship: Ship in cap.dock.abandon():
		_leave_behind(run, ship)


func _leave_behind(run: CarrierRun, ship: Ship) -> void:
	ship.tier_exempt = bool(run.tier_was.get(ship, false))
	run.fighters.erase(ship)
	run.left_behind += 1
	fighters_left_behind += 1


# The carrier is leaving, and again as it crosses its way out's mouth: whoever sits on a cradle goes with it (those still on
# their way home may follow it at its crossing).
func _count_aboard(run: CarrierRun, cap: CapitalStandin) -> void:
	var aboard: int = cap.dock.docked_count()
	fighters_recovered += aboard - run.recovered
	run.recovered = aboard


# The fleeing carrier asks the gate's traffic control to leave; as it crosses the mouth its craft still out join its group.
func _ask_gate(run: CarrierRun, cap: CapitalStandin, gate: Jumpgate) -> void:
	var asked: Array[WeakRef] = []  # weak: the ticket holds this call, which must not hold the ticket
	var on_mouth: Callable = func(_body: Node3D) -> void:
		var ticket := asked[0].get_ref() as TrafficTicket if not asked.is_empty() else null
		if ticket != null:
			_craft_follow_gate(run, gate, ticket)
	var ticket: TrafficTicket = gate.traffic.ask_departure([cap] as Array[Node3D],
			func(_body: Node3D) -> void: _through_gate(run, cap), {"on_mouth": on_mouth}, String(cap.name))
	asked.append(weakref(ticket))


## The carrier's craft still on their way home as it crosses its way out's mouth at `mouth` (World): those with a pilot that can
## fly a way out (an `AiPilot`) and can reach it within `GateJump.FOLLOW_WINDOW_S` (at their own run-in speed) are taken off the
## dock and returned to follow it; the rest are left behind now.
func craft_to_follow(run: CarrierRun, mouth: Vector3) -> Array[Ship]:
	var out: Array[Ship] = []
	var cap: CapitalStandin = run.carrier
	if cap == null or not is_instance_valid(cap) or cap.dock == null:
		return out
	_count_aboard(run, cap)  # those home since it began to leave go with it too
	for ship: Ship in cap.dock.abandon():
		var pilot: AiPilotDriver = Jumpgate.pilot_of(ship) if is_instance_valid(ship) else null
		if pilot == null or not (pilot.brain is AiPilot) or GateWingJump.run_s(ship, mouth, _rest()) > GateJump.FOLLOW_WINDOW_S:
			_leave_behind(run, ship)
			continue
		run.fighters.erase(ship)  # the way out's now: the run's end no longer gives it back to the tier
		out.append(ship)
	for ship: Ship in out:
		for other: Ship in out:
			if other != ship:
				ship.add_collision_exception_with(other)  # flown in together: they never ram each other
	return out


# The carrier crossed the gate's mouth: its craft that can make it join its group, each on its own lane. They are not paced
# as a wing is: coming off their way home they may be fast and facing anywhere, so each lines up and is held short until in line.
func _craft_follow_gate(run: CarrierRun, gate: Jumpgate, ticket: TrafficTicket) -> void:
	var going: Array[Ship] = craft_to_follow(run, gate.vortex.true_frame().origin)
	if going.is_empty():
		return
	var ships: Array[Node3D] = []
	var per_ship: Array = []
	var half: float = float(going.size() - 1) * 0.5
	for i: int in going.size():
		ships.append(going[i])
		per_ship.append({"lane": Vector2((float(i) - half) * GateWingJump.LANE_SPACING_M, 0.0)})
	gate.traffic.join(ticket, ships, craft_through.bind(run), {"on_stay": craft_stays.bind(run), "per_ship": per_ship})


## One of the carrier's craft went through after it: gone with it, back to its pool.
func craft_through(ship: Node3D, run: CarrierRun) -> void:
	run.followed += 1
	fighters_followed += 1
	var pool: ShipPool = ShipPool.for_tree(tree) if tree != null else null
	var c: Combatant = pool.combatant_of(ship as Ship) if pool != null and ship is Ship else null
	if c != null:
		pool.release(c)


## One of the carrier's craft did not make its window: it stays and flies on its own.
func craft_stays(ship: Node3D, run: CarrierRun) -> void:
	var driver: AiPilotDriver = Jumpgate.pilot_of(ship)
	if driver != null and driver.brain is AiPilot:
		(driver.brain as AiPilot).context.route = null  # off the way out
	if ship is Ship:
		_leave_behind(run, ship as Ship)


# The carrier reached a gate's ring: gone with the fighters aboard, its drive never used.
func _through_gate(run: CarrierRun, cap: CapitalStandin) -> void:
	if run.state != CarrierRun.State.FLEEING:
		return
	_count_aboard(run, cap)
	run.left_via = CarrierRun.VIA_GATE
	run.gate = null
	carriers_departed += 1
	gate_departures += 1
	retire.call(run, cap)


# Stops the gate the carrier ran for from watching it (it jumps instead, or its run is over).
func drop_gate(run: CarrierRun, cap: CapitalStandin) -> void:
	if run.gate != null and is_instance_valid(run.gate):
		run.gate.cancel_departure(cap)
	run.gate = null


# The gate nearest `cap` in this World, or null.
func _nearest_gate(cap: CapitalStandin) -> Jumpgate:
	var best: Jumpgate = null
	for node: Node in tree.get_nodes_in_group(Jumpgate.GROUP):
		var gate := node as Jumpgate
		if gate == null or not gate.is_inside_tree() or gate.vortex == null or not world.is_ancestor_of(gate):
			continue
		if best == null or cap.global_position.distance_squared_to(gate.global_position) \
				< cap.global_position.distance_squared_to(best.global_position):
			best = gate
	return best


# The arrival point is let go once everything is through: it closes by its timing instead of collapsing when the carrier
# moves off.
func close_arrival(run: CarrierRun) -> void:
	if is_instance_valid(run.arrival) and run.arrival.opener == run.carrier and run.arrival.held:
		run.arrival.held = false
		run.arrival.close()


# The run's fighters in the fight: flying on their own, not on their way to a cradle.
func _fighting(run: CarrierRun) -> Array[Ship]:
	var out: Array[Ship] = []
	var dock: CarrierDock = run.carrier.dock
	for ship: Ship in _flying(run):
		if dock == null or not dock.is_handling(ship):
			out.append(ship)
	return out


# The run's fighters flying on their own or on their way back: alive, in play, not on a cradle.
func _flying(run: CarrierRun) -> Array[Ship]:
	var out: Array[Ship] = []
	var dock: CarrierDock = run.carrier.dock
	for body: RigidBody3D in run.fighters:
		if body is Ship and is_instance_valid(body) and body.is_inside_tree() and body.is_visible_in_tree() \
				and not JumpCapability.is_destroyed(body) and (dock == null or not dock.is_docked(body as Ship)):
			out.append(body as Ship)
	return out


# Where the nearest ship or capital hostile to `faction` within `reach_m` of `cap` is (World), or null. It asks the pilots'
# shared contact scan, so the search is the native field's, not a walk over every target.
func _nearest_enemy(cap: CapitalStandin, faction: StringName, reach_m: float) -> Variant:
	var best: Variant = null
	var best_d: float = reach_m * reach_m
	var scan: ContactScan = ContactScan.shared(tree)
	for contact: Contact in scan.contacts_for(cap.get_instance_id(), cap.global_position, faction, reach_m):
		if contact.relation != Factions.Relation.HOSTILE or (contact.kind != BodyKind.SHIP and contact.kind != BodyKind.CAPITAL):
			continue
		var d: float = contact.position.distance_squared_to(cap.global_position)
		if d < best_d:
			best = contact.position
			best_d = d
	return best
