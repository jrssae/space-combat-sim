class_name VortexTransits
extends Node3D
## Every ship flying a jump vortex's funnel (M6-T22, the maintainer's answers of 2026-11-13), one per World, made on first use.
## Whoever opens a vortex or brings a ship to it (a gate, a jump point, a mission, the encounters, the battle's arrivals, the
## player's jump) hands the ship over here; the rules are `VortexTransit`'s and the scaling `TransitScale`'s.
##
## Arriving (`begin_arrival`): the ship waits on the funnel's base, not there yet for anybody (`VortexCover`), through its vortex's opening flash, then
## comes out at the black ring in a white flash of its own, shrunk to the ring, and bursts straight out to its place in the mouth, growing back to its whole
## size by the mouth. It keeps that speed until its stern is out too, then normal space takes the speed from it, the most at once and ever less (`JumpPassageRules`), with
## no engine at work and none of its pilot's or helm's orders flown (`brings_out`); so nobody behind it catches up with it in
## the funnel, and is let go. Departing (`begin_departure`, from the moment it crosses the mouth): it is carried down the funnel and in to its axis,
## shrinking, and when its nose touches the base it vanishes in a white flash in the middle of the ring and its opener is told. In between
## it is an ordinary ship, scaled: targetable, hittable and colliding, except with the other ships in the same funnel (they start together at the ring). An AI
## pilot is held for the passage; the player's ship is flown by its jump.
## A ship in a funnel stays out of the low-attention tier, and the vortex stays open until its last ship is through.
##
## Nothing new sits in World space (this node is a bare holder at the World's origin and joins no shift group: an extra member would reorder the
## rebase's walk and the seeded battles' sums). Console: provider `transit`.

const NODE_NAME: StringName = &"VortexTransits"
## Each tick a ship is in its funnel the vortex is kept open for the rest of its passage plus this.
const KEEP_OPEN_S: float = 0.3
## The ships whose shapes and hit volumes may be rebuilt to their scale in one tick (`TransitScale`); the rest wait their turn.
const COLLISION_STEPS_PER_TICK: int = 6
# Ships side by side are drawn in to the axis this fast (1/s), and make room for each other in this many passes a tick.
const CLOSE_UP_RATE: float = 15.0
const CLOSE_UP_PASSES: int = 12
## A passage taking this many times its planned time (or a departure this long) is ended anyway: something stopped the ship.
const STALL_FACTOR: float = 3.0
const DEPARTURE_LIMIT_S: float = 30.0

## Passages begun and finished (arrivals out of the mouth, departures through the ring) so far.
var arrivals_begun: int = 0
var arrivals_done: int = 0
var departures_begun: int = 0
var departures_done: int = 0
## Arrivals too small on screen to fly their passage (`VortexTransit.worth_flying`): placed as before, with the ring's flash.
var arrivals_unseen: int = 0
## The last tick's own cost, us, and the worst so far: a profiling readout, never gameplay time.
var step_us: int = 0
var worst_step_us: int = 0

## The white flashes at the rings.
var flashes := TransitFlashes.new()

var _passages: Array[VortexPassage] = []
var _unseen: Array[VortexPassage] = []  # arrivals placed at once, too small on screen, whose vortex lets nobody out yet
var _steps_left: int = 0  # this tick's shape rebuilds still allowed
var _by_body: Dictionary = {}  # body -> VortexPassage
var _world: WorldFrame = null


## The transits of `world`, or null.
static func of(world: Node) -> VortexTransits:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as VortexTransits


## The transits of `world`, made on first use.
static func attach(world: Node) -> VortexTransits:
	var found: VortexTransits = of(world)
	if found != null or world == null or not is_instance_valid(world):
		return found
	var made := VortexTransits.new()
	made.name = NODE_NAME
	world.add_child(made)
	return made


## The transits of the World `node` is in (null outside one).
static func for_node(node: Node) -> VortexTransits:
	var at: Node = node
	while at != null and not (at is WorldFrame):
		at = at.get_parent()
	return attach(at)


func _ready() -> void:
	_world = get_parent() as WorldFrame
	flashes.build(get_world_3d().scenario)
	_sync_processing()
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	for p: VortexPassage in _passages + _unseen:
		VortexCover.show(p.body_id)
	flashes.free_drawn()


## Brings `body` out of `vortex`: it starts at the ring now, shrunk, and bursts out by where it was placed (`exit_position`, World), then
## slows to `JumpPassageRules.SETTLE_MPS` the way of `exit_velocity` (World-local, the frame's rest included), or to that velocity itself when
## it is `planned` (a fleet whose ships keep their places by it). `glows`: the ring's flash holds behind it until it is at the mouth.
## A ship too small on screen to see stays at its place, not there yet for anybody until it is due, unless `always` (the player's own). `after_s`: it waits in hyperspace that much longer, for those before it. `fighting`: it comes
## to attack, which a ship that jumps tail first does bow first (`ArrivalFacing`). False when it cannot (no such vortex).
func begin_arrival(body: RigidBody3D, vortex: JumpVortex, exit_position: Vector3, exit_velocity: Vector3,
		always: bool = false, glows: bool = false, after_s: float = 0.0, fighting: bool = false, planned: bool = false) -> bool:
	if body == null or vortex == null or not body.is_inside_tree():
		return false
	cancel(body)
	vortex.spare(body)  # its own vortex never kills it, however it comes out (M8-T17)
	var frame: Transform3D = vortex.true_frame()
	var local: Vector3 = frame.affine_inverse() * exit_position
	ArrivalFacing.turn(body, frame, fighting)
	var settle: Vector3 = exit_velocity - _rest()
	if not planned:
		settle = (settle.normalized() if settle.length() > 1.0 else -frame.basis.z.normalized()) * JumpPassageRules.SETTLE_MPS
	if not always and after_s <= 0.0 and not _seen(body, exit_position):
		# Too small on screen to see it shrink: it stays at its place, and only the ring's flash shows.
		flash(vortex, frame * VortexTransit.arrival_start(vortex.fit, Vector2(local.x, local.y)))
		arrivals_unseen += 1
		body.linear_velocity = _rest() + settle
		var early := VortexPassage.new()
		early.body = body
		early.vortex = vortex
		if not _due(early):
			early.take_hold(true)
			_unseen.append(early)
			_sync_processing()
		return true
	var p: VortexPassage = _start(body, vortex, VortexPassage.Kind.ARRIVAL)
	p.lateral = VortexTransit.clamp_lateral(vortex.fit, Vector2(local.x, local.y), p.lateral_radius_m if vortex.own_point else 0.0)
	p.exit_velocity_rel = settle
	vortex.run_out_m = maxf(vortex.run_out_m, p.half_length_m)
	p.glows = glows
	p.after_s = after_s
	p.fighting = fighting
	if _due(p):
		_emerge(p, frame)
	else:
		VortexCover.hide(body)
		_hold(p, frame)
	arrivals_begun += 1
	return true


## Takes `body` on down `vortex`'s funnel from its mouth; `on_through(body)` runs once its nose touches the base (it has vanished
## in the flash by then and is whole again). False when it cannot.
func begin_departure(body: RigidBody3D, vortex: JumpVortex, on_through: Callable, swallow_s: float = 0.0) -> bool:
	if body == null or vortex == null or not body.is_inside_tree():
		return false
	cancel(body)
	vortex.spare(body)
	var p: VortexPassage = _start(body, vortex, VortexPassage.Kind.DEPARTURE)
	p.on_through = on_through
	p.limit_s = DEPARTURE_LIMIT_S
	var axis: Vector3 = vortex.true_frame().basis.z.normalized()
	p.speed_mps = VortexTransit.transit_speed(vortex.fit.depth_m, (body.linear_velocity - _rest()).dot(axis))
	var at: Vector3 = body.global_position * vortex.true_frame()
	p.lateral = Vector2(at.x, at.y)
	p.across = p.lateral
	if swallow_s > 0.0:  # swallowed in a set time: carried down the axis at the speed that takes
		p.burst_s = swallow_s
		p.speed_mps = vortex.fit.depth_m / swallow_s
	else:
		for ahead: VortexPassage in _passages:  # no faster than those it follows down
			if ahead != p and ahead.vortex == vortex and ahead.kind == VortexPassage.Kind.DEPARTURE:
				p.speed_mps = minf(p.speed_mps, ahead.speed_mps)
	var ship := body as Ship
	if p.driver != null and ship != null and ship.spec != null:
		p.capability = ship.capability()
	if p.hull != null:
		var ring: float = VortexTransit.ring_scale(vortex.fit, p.lateral_radius_m)
		p.end_m = p.hull.deepest_m(VortexShape.whole(vortex.fit), ring, _astern(p), p.lateral.length() * ring if p.closes_in else 0.0)
	departures_begun += 1
	return true


## Ends `body`'s passage now, whole again and its pilot let go (a scene change, a cancelled jump). Nothing when it has none.
func cancel(body: Node) -> void:
	var p: VortexPassage = _by_body.get(body)
	if p != null:
		_end(p)
	for early: VortexPassage in _unseen:
		if early.body == body:
			early.let_go()
			_unseen.erase(early)
			return


## Ends `body`'s departure now (its opener changed its mind), leaving an arrival under way alone.
func cancel_departure(body: Node) -> void:
	var p: VortexPassage = _by_body.get(body)
	if p != null and p.kind == VortexPassage.Kind.DEPARTURE:
		_end(p)


## The bodies in `vortex`'s funnel now, arriving or departing (M6-T23).
func bodies_in(vortex: JumpVortex) -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	for p: VortexPassage in _passages:
		if p.vortex == vortex and p.clear_s < 0.0 and is_instance_valid(p.body):
			out.append(p.body)
	return out


## Destroys every ship in `vortex`'s funnel (its point collapsed, M6-T23): no shooter, no kill credit. Returns how many died.
func kill_in(vortex: JumpVortex) -> int:
	var killed: int = 0
	for body: RigidBody3D in bodies_in(vortex):
		var damageable: Damageable = Damageable.of(body)
		if damageable != null and body.is_inside_tree() and damageable.kill(HitInfo.CAUSE_VORTEX_COLLAPSE):
			killed += 1
		cancel(body)
	return killed


## Whether `body` is in a funnel now.
func is_passing(body: Node) -> bool:
	return _by_body.has(body)


## Seconds until `body`, waiting in an arrival's ring, comes out (0 once it has; INF in no arrival).
func emerges_in_s(body: Node) -> float:
	var p: VortexPassage = _by_body.get(body)
	if p == null or p.kind != VortexPassage.Kind.ARRIVAL:
		return INF
	if p.emerged:
		return 0.0
	var vortex: JumpVortex = p.vortex
	return maxf(VortexTransit.emerge_age_s(vortex.timing.lead_s) + p.after_s - vortex.age_s, 0.0) if is_instance_valid(vortex) else INF


## Seconds until normal space takes hold of `body`, its stern out of the mouth, once it has come out of the ring (0 from then on; INF
## before, and in no arrival).
func clears_in_s(body: Node) -> float:
	var p: VortexPassage = _by_body.get(body)
	if p == null or p.kind != VortexPassage.Kind.ARRIVAL or not p.emerged:
		return INF
	if p.clear_s >= 0.0 or not is_instance_valid(p.vortex):
		return 0.0
	return maxf((p.vortex.true_frame().affine_inverse() * p.body.global_position).z + p.vortex.run_out_m, 0.0) / maxf(p.speed_mps, 1.0)


## Whether a funnel of `world`'s carries `body` now.
static func carries(world: Node, body: Node) -> bool:
	var transits: VortexTransits = of(world)
	return transits != null and transits.is_passing(body)


## Whether `body` comes out of a vortex, from its wait for the ring until it has slowed down: the passage moves it, so nothing it has may.
func brings_out(body: Node) -> bool:
	var p: VortexPassage = _by_body.get(body)
	return p != null and p.kind == VortexPassage.Kind.ARRIVAL


## Whether `body` has come out of an arrival's ring (false while it waits "in hyperspace" for its vortex, or is in no funnel).
func has_emerged(body: Node) -> bool:
	var p: VortexPassage = _by_body.get(body)
	return p != null and p.kind == VortexPassage.Kind.ARRIVAL and p.emerged


## The scale `body` is drawn at now (1 when it is in no funnel).
func scale_of(body: Node) -> float:
	var p: VortexPassage = _by_body.get(body)
	return p.scaler.scale if p != null else 1.0


## Ships in funnels now.
func count() -> int:
	return _passages.size()


## Shows a ship's white flash at `at` (World) in `vortex`, sized to its ring and in its flash colour; it stays with the vortex.
## It holds at its peak `hold_s` before it fades (one flash per ship, never a train of them).
func flash(vortex: JumpVortex, at: Vector3, hold_s: float = 0.0, rise_s: float = VortexTransit.FLASH_RISE_S) -> void:
	flashes.add(vortex, at, hold_s, rise_s)
	vortex.sound_passage(at)
	_sync_processing()


func _physics_process(delta: float) -> void:
	var started: int = Time.get_ticks_usec()  # profiling readout only
	_steps_left = COLLISION_STEPS_PER_TICK
	_close_up(delta)
	for i: int in range(_passages.size() - 1, -1, -1):
		if i < _passages.size():
			_step(_passages[i], delta)
	for i: int in range(_unseen.size() - 1, -1, -1):
		if _unseen[i].is_over() or _due(_unseen[i]):
			if is_instance_valid(_unseen[i].body) and is_instance_valid(_unseen[i].vortex):
				_unseen[i].vortex.came_out(_unseen[i].body)
			_unseen[i].let_go()
			_unseen.remove_at(i)
	flashes.step(delta)
	_sync_processing()
	step_us = Time.get_ticks_usec() - started
	worst_step_us = maxi(worst_step_us, step_us)


# One tick of one passage.
func _step(p: VortexPassage, delta: float) -> void:
	var body: RigidBody3D = p.body
	if p.is_over():
		_end(p)  # gone back to its pool, destroyed or parked: whole again for its next life
		return
	p.age_s += delta
	if p.clear_s >= 0.0:
		_slow_down(p, delta)
		return
	var fit: VortexFit = p.vortex.fit
	var frame: Transform3D = p.vortex.true_frame()
	if p.kind == VortexPassage.Kind.ARRIVAL and not p.emerged:
		if not _due(p):
			_hold(p, frame)
			p.vortex.extend(KEEP_OPEN_S)
			return
		_emerge(p, frame)
	if p.kind == VortexPassage.Kind.ARRIVAL:
		body.angular_velocity = Vector3.ZERO  # nothing swings its stern into the wall
	var local: Vector3 = frame.affine_inverse() * body.global_position
	var factor: float = _scale_at(p, p.drawn_at(local, delta))
	# A big hull growing out of the base has no solid shape to speak of before the ring's size.
	if p.scaler.apply(factor, _steps_left > 0 and (p.hull == null or factor >= 0.5 * VortexTransit.RING_SHARE)):
		_steps_left -= 1
	var left_m: float = maxf(local.z + p.vortex.run_out_m, 0.0) if p.kind == VortexPassage.Kind.ARRIVAL else maxf(fit.depth_m - local.z, 0.0)
	p.vortex.extend(left_m / maxf(p.speed_mps, 1.0) + KEEP_OPEN_S)
	if p.kind == VortexPassage.Kind.ARRIVAL:
		p.out = -frame.basis.z.normalized()
		if (local.z <= -p.vortex.run_out_m and factor >= 1.0) or p.age_s > p.limit_s:
			_come_clear(p)
			return
		var place: Vector2 = p.lateral  # straight out from its place in the ring to the one in the mouth, then straight on
		if p.closes_in:
			place *= _scale_at(p, local - Vector3(0.0, 0.0, p.speed_mps * delta))
		elif local.z > 0.0:
			place *= lerpf(1.0, VortexTransit.RING_SHARE, clampf((local.z - p.speed_mps * delta) / fit.depth_m, 0.0, 1.0))
		_carry(p, frame, local, place, -p.speed_mps, delta)
		return
	_carry(p, frame, local, p.across, p.speed_mps, delta)
	if p.capability != null and body is Ship:
		var axis: Vector3 = frame.basis.z.normalized()
		var ship := body as Ship
		# It is carried: its pilot only holds its nose down the axis.
		ship.set_flight_command(GateAutopilot.follow_axis(frame.origin + axis * local.z, axis * p.speed_mps, ship.global_basis,
				frame.origin, axis, GateAutopilot.roll_up(frame.basis.y, fit.mouth_radius_m, p.bounding_radius_m), p.speed_mps,
				p.capability, GateFacing.reverse(ship)))
	# Its one flash starts a moment before it reaches the ring and peaks as it does.
	var nose_m: float = p.bounding_radius_m * factor
	var end_m: float = minf(fit.depth_m - p.bounding_radius_m * VortexTransit.ring_scale(fit, p.lateral_radius_m), p.end_m)
	var to_ring_s: float = maxf(end_m - local.z, 0.0) / maxf(p.speed_mps, 1.0) + delta
	if not p.flashed and to_ring_s <= VortexTransit.FLASH_LEAD_S:
		p.flashed = true
		flash(p.vortex, frame * Vector3(local.x, local.y, fit.depth_m - nose_m), 0.0, to_ring_s)
	if VortexTransit.reached_base(fit, local.z, nose_m) or local.z + p.speed_mps * delta >= p.end_m or p.age_s > p.limit_s:
		if not p.flashed:
			flash(p.vortex, body.global_position)
		if p.vortex.opener == body and p.vortex.held:
			p.vortex.opener_through_at_s = SimClock.now()  # its own point holds a moment for the ships behind it (M6-T23)
			p.vortex.extend(JumpCapability.OWN_DEPARTURE_HOLD_S + KEEP_OPEN_S)
		var on_through: Callable = p.on_through
		departures_done += 1
		_end(p)
		if on_through.is_valid():
			on_through.call(body)


# The passage's start: the body scaled, held and kept out of the tier, exempt from its funnel's other ships.
func _start(body: RigidBody3D, vortex: JumpVortex, kind: VortexPassage.Kind) -> VortexPassage:
	var p := VortexPassage.new()
	p.kind = kind
	p.body = body
	p.vortex = vortex
	p.scaler = TransitScale.new(body)
	var damageable: Damageable = Damageable.of(body)
	if damageable != null and damageable.bounding_radius > 0.0:
		p.lateral_radius_m = VortexTransit.lateral_radius(damageable.ram_bounds)
		p.bounding_radius_m = damageable.bounding_radius
	else:
		p.lateral_radius_m = 10.0
		p.bounding_radius_m = 10.0
	p.half_length_m = (body as CapitalBody).half_extents().z if body is CapitalBody else p.bounding_radius_m
	if body is CapitalShip:
		p.hull = VortexHull.of_capital(body as CapitalShip, vortex.fit)
		p.half_length_m = maxf(p.half_length_m, p.hull.reach_m())
		p.closes_in = vortex.limit_s < INF and body != vortex.opener
	p.take_hold(false)
	for other: VortexPassage in _passages:
		if other.vortex == vortex and is_instance_valid(other.body):
			body.add_collision_exception_with(other.body)
			other.body.add_collision_exception_with(body)
			p.exempt.append(other.body)
			other.exempt.append(body)
	vortex.passing += 1
	_passages.append(p)
	_by_body[body] = p
	_sync_processing()
	return p


# Whether an arriving ship comes out now: once its vortex's opening flash has faded and the funnel has begun to unfold from the
# base (`VortexTransit.emerge_age_s`), so the ring's own flash is seen apart from it and the ship stays inside the drawn funnel.
func _due(p: VortexPassage) -> bool:
	var vortex: JumpVortex = p.vortex
	return not vortex.is_active() or vortex.direction != JumpVortex.Direction.ARRIVAL \
			or vortex.age_s >= VortexTransit.emerge_age_s(vortex.timing.lead_s) + p.after_s


# Waits "in hyperspace" until it is due: on the base, as good as gone (`VortexTransit.HELD_SCALE`), at rest in the vortex's frame,
# hidden in the vortex's own flash.
func _hold(p: VortexPassage, frame: Transform3D) -> void:
	var body: RigidBody3D = p.body
	var at: Vector3 = frame * VortexTransit.arrival_start(p.vortex.fit, p.lateral)
	if p.scaler.scale == VortexTransit.HELD_SCALE and body.global_position.distance_to(at) < 0.5:
		return  # at rest where it waits
	ArrivalFacing.place(body, Transform3D(body.global_basis, at))
	body.linear_velocity = _rest()
	p.scaler.apply(VortexTransit.HELD_SCALE)
	body.reset_physics_interpolation()


# Comes out: on the base at the ring in its white flash, shrunk to the ring, heading out along its line to its place in the mouth.
func _emerge(p: VortexPassage, frame: Transform3D) -> void:
	var fit: VortexFit = p.vortex.fit
	var start: Vector3 = VortexTransit.arrival_start(fit, p.lateral)
	if p.closes_in:
		start = Vector3(p.lateral.x, p.lateral.y, 0.0) * _scale_at(p, start) + Vector3(0.0, 0.0, start.z)
	var out: Vector3 = VortexTransit.arrival_exit(fit, Vector2(start.x, start.y) if p.closes_in else p.lateral) - start
	if p.vortex.exit_mps <= 0.0:
		p.vortex.exit_mps = JumpPassageRules.exit_mps(out.length() + p.vortex.run_out_m, p.vortex.left_s())
	p.speed_mps = p.vortex.exit_mps
	p.limit_s = p.age_s + STALL_FACTOR * (out.length() + p.vortex.run_out_m) / maxf(p.speed_mps, 1.0)
	p.emerged = true
	VortexCover.show(p.body_id)
	var at: Vector3 = frame * start
	var body: RigidBody3D = p.body
	p.stern_first = ArrivalFacing.turn(body, frame, p.fighting)
	ArrivalFacing.place(body, Transform3D(body.global_basis, at))
	body.linear_velocity = _rest() + frame.basis * out.normalized() * p.speed_mps
	p.scaler.apply(_scale_at(p, start))
	body.reset_physics_interpolation()  # no blend from where it waited, or from its held size
	# The player's one flash holds behind the ship all the way out, so the ship reads as a silhouette.
	flash(p.vortex, at, out.length() / maxf(p.speed_mps, 1.0) if p.glows else 0.0)


# The scale of a passing ship whose middle is at `local` in its vortex's frame: a big hull's no larger than fits into the funnel as it
# is drawn now, so one coming out grows out of the base as the funnel unfolds round it.
func _scale_at(p: VortexPassage, local: Vector3) -> float:
	var fit: VortexFit = p.vortex.fit
	var factor: float = VortexTransit.scale_at(fit, local.z, p.lateral_radius_m)
	if p.hull == null or not p.vortex.is_active():
		return factor
	if p.closes_in:
		return maxf(p.hull.largest_closing(p.vortex.shape(), local.z, p.lateral.length(), _astern(p), factor), VortexTransit.HELD_SCALE)
	return maxf(p.hull.largest(p.vortex.shape(), local, fit.aspect(), _astern(p), factor), VortexTransit.HELD_SCALE)


# Which way its stern points along the funnel: 1 down it, coming out; -1 out of it, going in.
func _astern(p: VortexPassage) -> float:
	return 1.0 if p.body.global_basis.z.dot(p.vortex.true_frame().basis.z) >= 0.0 else -1.0


# Carries the ship on through the funnel for one tick: `along_mps` down it, and aside to `place` across it.
func _carry(p: VortexPassage, frame: Transform3D, local: Vector3, place: Vector2, along_mps: float, delta: float) -> void:
	var aside: Vector2 = ((place - Vector2(local.x, local.y)) / delta).limit_length(VortexTransit.ASIDE_MOST * absf(along_mps))
	p.body.linear_velocity = _rest() + frame.basis * Vector3(aside.x, aside.y, along_mps)


# Where every departing ship belongs across its funnel after this tick: drawn in to the axis, and those beside each other as near to it
# as they leave room for. All of a funnel's ships are settled together, each pair giving way half and half, so no ship is pushed onto
# a third.
func _close_up(delta: float) -> void:
	var going: Array[VortexPassage] = []
	for p: VortexPassage in _passages:
		if p.kind != VortexPassage.Kind.DEPARTURE or p.is_over():
			continue
		var fit: VortexFit = p.vortex.fit
		p.next_m = (p.vortex.true_frame().affine_inverse() * p.body.global_position).z + p.speed_mps * delta
		p.middle = VortexTransit.drawn_in(fit, p.lateral, p.next_m, minf(fit.depth_m - p.bounding_radius_m * p.scaler.scale, p.end_m))
		if p.closes_in:
			p.middle *= p.scaler.scale
		going.append(p)
	var pairs: Array[VortexPassage] = []  # two by two
	for i: int in going.size():
		for j: int in range(i + 1, going.size()):
			if going[i].is_beside(going[j]):
				pairs.append(going[i])
				pairs.append(going[j])
				going[i].abreast = true
				going[j].abreast = true
	var pull: float = 1.0 - exp(-CLOSE_UP_RATE * delta)
	for p: VortexPassage in going:
		p.across = p.across.lerp(p.middle, pull) if p.abreast else p.middle
	for pass_index: int in (CLOSE_UP_PASSES if not pairs.is_empty() else 0):
		for k: int in range(0, pairs.size(), 2):
			var apart: Vector2 = VortexTransit.pushed_apart(pairs[k].across, pairs[k + 1].across, pairs[k].room_beside(pairs[k + 1]),
					pairs[k].lateral - pairs[k + 1].lateral)
			pairs[k].across += apart
			pairs[k + 1].across -= apart


# Its stern is out of the mouth: the funnel need not wait for it any more, and normal space takes its speed. Its engines have no part in
# that, so none glows any more than on a ship that coasts.
func _come_clear(p: VortexPassage) -> void:
	p.clear_s = 0.0
	var plumes: ThrusterVisuals = ThrusterVisuals.of(p.body)
	if plumes != null:
		plumes.main_glow_floor = 0.0
	p.scaler.apply(1.0)
	p.vortex.passing = maxi(p.vortex.passing - 1, 0)
	_slow_down(p, 0.0)


# One tick of a ship that is clear of the mouth, on its way down to the speed it flies on with.
func _slow_down(p: VortexPassage, delta: float) -> void:
	p.clear_s += delta
	p.body.linear_velocity = _rest() + JumpPassageRules.leaving_velocity(p.out, p.exit_velocity_rel, p.clear_s, p.speed_mps)
	if p.stern_first:
		p.body.angular_velocity = Vector3.ZERO
	if p.clear_s >= JumpPassageRules.SLOW_S:
		arrivals_done += 1
		if is_instance_valid(p.vortex):
			p.vortex.came_out(p.body)
		_end(p)


# The passage's end: the body whole, its pilot let go, back in the tier's reach, colliding with everything again.
func _end(p: VortexPassage) -> void:
	_passages.erase(p)
	_by_body.erase(p.body)
	if is_instance_valid(p.vortex) and p.clear_s < 0.0:
		p.vortex.passing = maxi(p.vortex.passing - 1, 0)
	p.scaler.restore()
	var body: RigidBody3D = p.body if is_instance_valid(p.body) else null
	for other: RigidBody3D in p.exempt:
		if body != null and is_instance_valid(other):
			body.remove_collision_exception_with(other)
			other.remove_collision_exception_with(body)
			var theirs: VortexPassage = _by_body.get(other)
			if theirs != null:
				theirs.exempt.erase(body)
	p.exempt.clear()
	p.let_go()


# Whether `body` at `at` is big enough on the viewport's camera to fly its passage (always, with no camera).
func _seen(body: RigidBody3D, at: Vector3) -> bool:
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return true
	var damageable: Damageable = Damageable.of(body)
	var radius: float = damageable.bounding_radius if damageable != null and damageable.bounding_radius > 0.0 else 10.0
	var px: float = VortexLod.px_per_unit(camera.fov, get_viewport().get_visible_rect().size.y)
	return VortexTransit.worth_flying(radius, camera.global_position.distance_to(at), px)


## The frame's rest velocity, World (what "at rest" means for a gate and its funnels).
func rest_velocity() -> Vector3:
	return _rest()


func _rest() -> Vector3:
	return _world.rest_velocity() if _world != null and is_instance_valid(_world) else Vector3.ZERO


# Ticks only while a ship is in a funnel or a flash shows.
func _sync_processing() -> void:
	set_physics_process(not _passages.is_empty() or not _unseen.is_empty() or flashes.count() > 0)


func _register_console() -> void:
	DebugConsole.registry.register_provider(&"transit", ConsoleVars.new({
		&"passing": {"get": func() -> int: return _passages.size(), "doc": "Ships flying a jump vortex's funnel now (M6-T22)"},
		&"arrivals": {"get": func() -> int: return arrivals_begun, "doc": "Ships brought out of a funnel so far"},
		&"arrived": {"get": func() -> int: return arrivals_done, "doc": "Ships out of a funnel's mouth at their whole size so far"},
		&"unseen": {"get": func() -> int: return arrivals_unseen,
				"doc": "Arrivals too small on screen to fly their passage, placed at once with the ring's flash"},
		&"departures": {"get": func() -> int: return departures_begun, "doc": "Ships taken down a funnel so far"},
		&"departed": {"get": func() -> int: return departures_done, "doc": "Ships gone through a funnel's ring so far"},
		&"flashes": {"get": func() -> int: return flashes.count(), "doc": "Ring flashes showing now"},
		&"flashes_shown": {"get": func() -> int: return flashes.shown, "doc": "Ring flashes shown so far"},
		&"step_us": {"get": func() -> int: return step_us, "unit": "us", "doc": "The last tick's cost of every passage and flash (profiling)"},
		&"worst_step_us": {"get": func() -> int: return worst_step_us, "unit": "us", "doc": "The worst tick's cost so far (profiling)"},
	}), self)
