class_name GateWingJump
extends RefCounted
## The player's wingmen when the player jumps through the gate. Whatever their order they form up and follow the player through, and
## have that order again after it; the fighters of a carrier the player flies do too (`GateCrewJump`). The wingmen are spared by the
## gate's departure vortex from the start, flown in right behind the player,
## and brought out with the player, side by side, on the round trip. The player and its followers ask the gate's traffic
## control as one group: a wingman whose run to the mouth, at its own run-in speed, ends within
## `GateJump.FOLLOW_WINDOW_S` of the player's is in it, paced in to cross the mouth `GateJump.FOLLOW_TRAIL_S` after the player,
## one `GateJump.FOLLOW_SPACING_S` apart, on its own lane; the vortex is held open for them (`holding`, the jump's `HOLD` with
## the camera on the gate) until the last is through, or at once called off if one dies or the player gives them an order that does not follow. The others stay:
## the wing breaks off while the player is away (`Wing.leader_away`, as while the player docks), so nobody flies formation on
## the hidden player parked behind the gate, and rejoins once it is back. `JumpgateHost` calls it on `GateJump`'s events.

## The orders that, given during the jump, leave the wingmen on their way through with the player.
const FOLLOW_ORDERS: Array[AiContext.Order] = [AiContext.Order.FORM_ON_ME, AiContext.Order.FORM_HOLD_FIRE]
## What the wing says as the player jumps, once for all of them.
const FOLLOWING: String = "%s: RIGHT BEHIND YOU"
## Followers come out this far apart beside the player, alternating sides.
const ARRIVAL_SPREAD_M: float = 120.0
## Followers fly in on lanes this far apart across the mouth (the first this far off the axis), alternating sides, so the ones sent
## together never meet (the maintainer's play-test, 2026-11-20: two met on the axis).
const LANE_SPACING_M: float = 70.0
## A lane keeps its follower's own height, within this of the axis.
const LANE_HEIGHT_M: float = 200.0
## A follower this far in front of the mouth's plane, or nearer, when its hold is called off is in the way of the arrival: it goes
## through with the player instead of being left there.
const IN_THE_MOUTH_M: float = 150.0
## While a follower is on its way the vortex is kept open at least this much longer, each tick.
const KEEP_OPEN_S: float = 1.0
## Where a follower waits while away: behind the gate, beside the player's own wait, this far apart.
const PARK_SPACING_M: float = 300.0

var services: GameServices = null
var gate: Jumpgate = null
var wing: Wing = null
## The wingmen going through with the player, those sent into the funnel and those carried away (hidden, waiting).
var followers: Array[Combatant] = []
var sent: Array[Combatant] = []
var away: Array[Combatant] = []
## The fighters of the carrier the player flies.
var crew := GateCrewJump.new()
## Wingmen that stayed behind this jump (outside the group's window, or let go when the hold was called off).
var stayed: Array[Combatant] = []
## Followers carried through with the player so far, and holds called off early (readouts).
var carried: int = 0
var called_off: int = 0

var _order: AiContext.Order = AiContext.Order.FORM_ON_ME  # the wing's as the jump began
var _sent_all: bool = false  # the followers were sent in (or let go) as the player crossed the mouth
var _kept: Dictionary = {}  # follower -> {layer, mask, tier_exempt} while it is away


## Whether a wing given `order` during the jump goes through all the same.
static func follows(order: AiContext.Order) -> bool:
	return FOLLOW_ORDERS.has(order)


## The jump starts: the player's wing is to follow.
func begin(p_services: GameServices, p_gate: Jumpgate) -> void:
	finish()
	services = p_services
	gate = p_gate
	crew.begin(services, gate)
	wing = services.wings.player_wing() if services.wings != null else null
	if wing == null or wing.leader != services.combatant:
		wing = null
		return
	_order = wing.order
	wing.jumping = true  # in formation through the gate: no breaking off to fight (M8-T13)
	services.wings.refresh(wing)
	for member: Combatant in wing.members():
		if _usable(member) and wing.dock_status(member).is_empty():
			followers.append(member)
	if not followers.is_empty():
		services.wings.report(FOLLOWING % wing.speaker())


## One tick of the jump: the followers are spared by the gate's vortex, and the hold called off when one of them dies or the
## wing's order changes.
func step() -> void:
	crew.step()
	if gate == null or not is_instance_valid(gate) or followers.is_empty():
		return
	if gate.vortex.is_active():
		for member: Combatant in followers:
			if _usable(member) and not away.has(member):
				gate.vortex.spare(member.ship)
	if _sent_all:
		_watch_hold()


## The run-in starts, the player at the mouth in `eta_s`: the player and the followers inside the group's window ask the gate
## as one group (`player` first, `on_player_through` its call), the followers paced to trail the player through the mouth; the
## rest stay.
func on_run_in(eta_s: float, player: RigidBody3D = null, on_player_through: Callable = Callable()) -> void:
	_send_wing(eta_s, player, on_player_through)
	crew.on_run_in()


func _send_wing(eta_s: float, player: RigidBody3D, on_player_through: Callable) -> void:
	if gate == null or not is_instance_valid(gate) or _sent_all:
		if player != null and gate != null and is_instance_valid(gate) and gate.traffic.ticket_of(player) == null:
			gate.traffic.ask_departure([player] as Array[Node3D], on_player_through, {"swallow_s": GateJump.SWALLOW_S},
					String(player.name))
		return
	var going: Array[Combatant] = []
	for member: Combatant in followers.duplicate():
		if _usable(member) and way_in_s(member.ship, gate, services.world.rest_velocity()) <= maxf(eta_s, 0.0) + GateJump.FOLLOW_WINDOW_S:
			going.append(member)
		else:
			_stay(member)  # its run ends too long after the player's: it stays and rejoins after
	var lanes: Dictionary = lanes_for(going, gate)
	var at: float = SimClock.now() + maxf(eta_s, 0.0) + GateJump.FOLLOW_TRAIL_S
	var ships: Array[Node3D] = []
	var per_ship: Array = []
	var asked: TrafficTicket = gate.traffic.ticket_of(player) if player != null else null
	if player != null and asked == null:
		ships.append(player)
		per_ship.append({"on_through": on_player_through, "z": gate.to_local(player.global_position).z})
	for member: Combatant in going:
		gate.vortex.spare(member.ship)
		ships.append(member.ship)
		per_ship.append({"on_through": _through.bind(member), "at_mouth_s": at, "lane": lanes[member],
				"z": gate.to_local(member.ship.global_position).z})
		for other: Combatant in sent:
			member.ship.add_collision_exception_with(other.ship)  # flown in together: they never ram each other
		sent.append(member)
		at += GateJump.FOLLOW_SPACING_S
	if not ships.is_empty():
		for ship: Node3D in ships:
			gate.cancel_departure(ship)
		var extra: Dictionary = {"swallow_s": GateJump.SWALLOW_S, "per_ship": per_ship}
		if asked != null:
			gate.traffic.join(asked, ships, Callable(), extra)  # the player has asked already: they go with it
		else:
			gate.traffic.ask_departure(ships, Callable(), extra, "%s's wing" % player.name if player != null else "wing")
	_sent_all = true


## Seconds `ship` takes to reach `mouth` at its own run-in speed (`GateTraffic`'s: what its mains give it from where it is,
## its speed against `rest` counted, at most `Jumpgate.AI_RUN_IN_MPS`).
static func run_s(ship: Ship, mouth: Vector3, rest: Vector3) -> float:
	var d: float = TierDirector.flying_position(ship).distance_to(mouth)
	var a_main: float = ship.capability().a_main if ship.spec != null else 0.0
	var speed: float = minf(Jumpgate.AI_RUN_IN_MPS, sqrt((TierDirector.flying_velocity(ship) - rest).length_squared() + a_main * d))
	return d / maxf(speed, 1.0)


## Seconds `ship` takes to the mouth of `p_gate`: its run (`run_s`), and for one that raced past the gate to catch up with the player
## also stopping and coming back round to the front first. Nobody waits with the vortex open for one that cannot make it.
static func way_in_s(ship: Ship, p_gate: Jumpgate, rest: Vector3) -> float:
	var mouth: Vector3 = p_gate.vortex.true_frame().origin
	var at: Vector3 = TierDirector.flying_position(ship)
	if p_gate.local_of(at).z < 0.0:
		return run_s(ship, mouth, rest)
	var a_main: float = maxf(ship.capability().a_main, 1.0) if ship.spec != null else 1.0
	var moving: Vector3 = TierDirector.flying_velocity(ship) - rest
	var stop_s: float = moving.length() / a_main
	var front: Vector3 = p_gate.to_global(p_gate.departure_point)
	var back_m: float = (at + 0.5 * stop_s * moving).distance_to(front)
	var back_s: float = back_m / clampf(sqrt(a_main * back_m), 1.0, Jumpgate.AI_RUN_IN_MPS)
	return stop_s + back_s + front.distance_to(mouth) / Jumpgate.AI_RUN_IN_MPS


## Each follower's lane across the mouth (x, y in the gate's frame): lanes `LANE_SPACING_M` apart, handed out in the order the
## followers lie across the axis now, each at its own height (within the mouth), so no two cross on the way in.
static func lanes_for(going: Array[Combatant], p_gate: Jumpgate) -> Dictionary:
	var order: Array[Combatant] = going.duplicate()
	var x_of: Callable = func(c: Combatant) -> float: return p_gate.local_of(c.ship.global_position).x
	order.sort_custom(func(a: Combatant, b: Combatant) -> bool: return x_of.call(a) < x_of.call(b))
	var out: Dictionary = {}
	var half: float = float(order.size() - 1) * 0.5
	for i: int in order.size():
		var y: float = clampf(p_gate.local_of(order[i].ship.global_position).y, -LANE_HEIGHT_M, LANE_HEIGHT_M)
		out[order[i]] = Vector2((float(i) - half) * LANE_SPACING_M, y)
	return out


## Whether the vortex is held for followers still on their way through.
func holding() -> bool:
	return not pending().is_empty() or crew.is_pending()


## Whether this jump held the vortex for followers at all.
func held() -> bool:
	return not sent.is_empty()


## The followers sent in and not yet through.
func pending() -> Array[Combatant]:
	var out: Array[Combatant] = []
	for member: Combatant in sent:
		if not away.has(member) and _usable(member):
			out.append(member)
	return out


## The follower the hold's camera watches: the one still outside nearest the mouth (the next to go in), else the one in the
## funnel (null when none is left).
func lead() -> Combatant:
	var best: Combatant = null
	var best_to_go: float = INF
	var frame: Transform3D = gate.vortex.true_frame() if is_instance_valid(gate) else Transform3D.IDENTITY
	for member: Combatant in pending():
		if not member.ship.visible:
			continue
		var local: Vector3 = frame.affine_inverse() * member.ship.global_position
		var to_go: float = local.length() if local.z < 0.0 else 1.0e6 + local.z  # one already in the funnel only when none is outside
		if to_go < best_to_go:
			best = member
			best_to_go = to_go
	return best


## The last follower still outside the funnel, farthest from the mouth (the lead when none is), for a take framing them all.
func last() -> Combatant:
	var best: Combatant = null
	var best_d: float = -1.0
	var frame: Transform3D = gate.vortex.true_frame() if is_instance_valid(gate) else Transform3D.IDENTITY
	for member: Combatant in pending():
		var local: Vector3 = frame.affine_inverse() * member.ship.global_position
		if member.ship.visible and local.z < 0.0 and local.length() > best_d:
			best = member
			best_d = local.length()
	return best if best != null else lead()


## The cut to black before the arrival (the hold ran out): a follower already in the funnel goes now, nobody sees it, and so does one
## back in front of the gate that needed only a little longer; the others stay behind.
func take_rest() -> void:
	crew.take_rest()
	var transits: VortexTransits = VortexTransits.of(services.world) if services != null else null
	for member: Combatant in pending():
		var comes: bool = transits != null and transits.is_passing(member.ship)
		if is_instance_valid(gate):
			comes = comes or _nearly_in(member)
			gate.cancel_departure(member.ship)
		if comes:
			_take_away(member)
		else:
			_stay(member)


# Whether a follower still outside is in front of the gate with a short run left: one that came round it is slow to line up.
func _nearly_in(member: Combatant) -> bool:
	return gate.local_of(TierDirector.flying_position(member.ship)).z < 0.0 and run_s(member.ship, gate.vortex.true_frame().origin,
			services.world.rest_velocity()) <= GateJump.FOLLOW_WINDOW_S


# A follower died or the order no longer follows while the vortex is held: nobody else is waited for, the vortex closes.
func _watch_hold() -> void:
	var lost: bool = false
	for member: Combatant in sent:
		if not away.has(member) and not _usable(member):
			lost = true
	if not lost and (wing == null or wing.order == _order or follows(wing.order)):
		if holding():
			# Only its own (departure) opening: an arrival running first closes on time, so the player's can open after it.
			if gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
				gate.vortex.extend(KEEP_OPEN_S)
		else:
			_close_behind()
		return
	called_off += 1
	var transits: VortexTransits = VortexTransits.of(services.world)
	var frame: Transform3D = gate.vortex.true_frame()
	for member: Combatant in sent.duplicate():
		if away.has(member):
			continue
		if _usable(member):
			var committed: bool = _committed(member, frame)
			var inside: bool = transits != null and transits.is_passing(member.ship)
			gate.cancel_departure(member.ship)
			if inside or committed:
				_take_away(member)  # in the mouth already, or too fast to stop short of it: it goes through with the player
				continue
			_stay(member)  # still well outside: it keeps clear of the closing vortex and stays
		sent.erase(member)
	_close_behind()


# The last follower is through (or nobody is waited for any more): the departure vortex folds now, its closing sweep at its end.
func _close_behind() -> void:
	var v: JumpVortex = gate.vortex
	if v.is_active() and v.direction == JumpVortex.Direction.DEPARTURE and v.passing == 0 and gate.departing() == 0:
		v.close()


# Whether a follower is past turning back: at the mouth, or closing on it faster than it can stop short of it.
func _committed(member: Combatant, frame: Transform3D) -> bool:
	var local: Vector3 = frame.affine_inverse() * member.ship.global_position
	if local.z >= -IN_THE_MOUTH_M:
		return true
	var closing: float = (member.ship.linear_velocity - services.world.rest_velocity()).dot(frame.basis.z.normalized())
	if closing <= 0.0 or member.ship.spec == null:
		return false
	var brake: float = maxf(member.ship.capability().a_retro, 1.0)
	return closing * closing / (2.0 * brake) >= -local.z - IN_THE_MOUTH_M


# A follower that does not go through after all: no longer spared, so it keeps clear like every AI pilot, and the wing breaks
# off while the player is away: nobody flies formation on the hidden player parked behind the gate.
func _stay(member: Combatant) -> void:
	followers.erase(member)
	_unlink(member)
	if _usable(member) and is_instance_valid(gate):
		gate.vortex.unspare(member.ship)
	if not stayed.has(member):
		stayed.append(member)
	if wing != null and not wing.leader_away:
		wing.leader_away = true
		services.wings.refresh(wing)


## The player is coming out of the arrival: the followers come out beside it, the same way.
func bring_out() -> void:
	crew.bring_out(gate.arrival_velocity() + services.world.rest_velocity())
	var k: int = 0
	for member: Combatant in away:
		if not is_instance_valid(member) or not is_instance_valid(member.ship):
			continue
		var side: float = -1.0 if k % 2 == 0 else 1.0
		var offset := Vector3(side * ARRIVAL_SPREAD_M * float(floori(k / 2.0) + 1), 0.0, 0.0)
		_restore(member, gate.arrival_transform(offset), gate.arrival_velocity() + services.world.rest_velocity())
		gate.bring_through(member.ship, true, true)
		carried += 1
		k += 1
	away.clear()
	sent.clear()  # out again: nobody is waited for any more


## The jump is over (or called off): the wing is the player's again under its own order.
func finish() -> void:
	crew.finish(CapitalBrains.of(services.world) if services != null else null)
	for member: Combatant in sent:
		_unlink(member)
	for member: Combatant in sent:
		if not away.has(member) and _usable(member) and is_instance_valid(gate):
			gate.cancel_departure(member.ship)
	for member: Combatant in away:  # never brought out (the jump ended early): back at the gate's way out, in sight
		if is_instance_valid(member) and is_instance_valid(member.ship) and is_instance_valid(gate):
			_restore(member, gate.arrival_transform(), gate.arrival_velocity() + services.world.rest_velocity())
	if not stayed.is_empty() and wing != null:
		wing.leader_away = false
		services.wings.refresh(wing)
	if wing != null and wing.jumping:
		wing.jumping = false
		services.wings.refresh(wing)
	followers.clear()
	sent.clear()
	_sent_all = false
	away.clear()
	_kept.clear()
	stayed.clear()
	wing = null


# A follower through the ring (or taken in the black): hidden, touching nothing, at rest behind the gate, its slot kept.
func _through(_body: Node3D, member: Combatant) -> void:
	_take_away(member)


func _take_away(member: Combatant) -> void:
	if away.has(member) or not _usable(member):
		return
	_unlink(member)
	var ship: Ship = member.ship
	_kept[member] = {"layer": ship.collision_layer, "mask": ship.collision_mask, "tier": ship.tier_exempt}
	ship.collision_layer = 0
	ship.collision_mask = 0
	ship.tier_exempt = true
	if member.driver != null:
		member.driver.in_passage = true  # nobody flies it while it is away
	ship.set_flight_command(FlightCommand.new())
	ship.set_combat_command(CombatCommand.let_go())
	var park := Vector3(PARK_SPACING_M * float(away.size() + 1), 0.0, JumpgateHost.PARK_BEHIND_M)
	ship.reset_to(Transform3D(ship.global_basis, gate.global_transform * park))
	ship.linear_velocity = services.world.rest_velocity()
	ship.visible = false
	wing.set_away(member, true)
	away.append(member)


# Back in play as before `_take_away`, at `xform` flying at `velocity`.
func _restore(member: Combatant, xform: Transform3D, velocity: Vector3) -> void:
	var ship: Ship = member.ship
	var kept: Dictionary = _kept.get(member, {})
	if not kept.is_empty():
		ship.collision_layer = int(kept["layer"])
		ship.collision_mask = int(kept["mask"])
		ship.tier_exempt = bool(kept["tier"])
	ship.reset_to(xform)
	ship.linear_velocity = velocity
	ship.visible = true
	ship.reset_physics_interpolation()
	if member.driver != null:
		member.driver.in_passage = false
	if wing != null:
		wing.set_away(member, false)
	_kept.erase(member)


# Collides with the other followers again (the exceptions made as they were sent in together).
func _unlink(member: Combatant) -> void:
	if not is_instance_valid(member) or not is_instance_valid(member.ship):
		return
	for other: Combatant in sent:
		if other != member and is_instance_valid(other) and is_instance_valid(other.ship):
			member.ship.remove_collision_exception_with(other.ship)


func _usable(member: Combatant) -> bool:
	return is_instance_valid(member) and is_instance_valid(member.ship) and member.ship.is_inside_tree() \
			and (member.damageable == null or not member.damageable.hull.destroyed)
