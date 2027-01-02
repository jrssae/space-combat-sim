class_name GateQueueCase
extends TestSteps
## The shared steps of the tests of a gate's line: the real main scene in free flight, the player's capital asking the gate to
## jump among freighters, a liner and an AI capital that ask too, and a watch, every tick, on who is told what, who crosses the
## mouth when, and how near two hulls come.

const SPEED_UP: float = 8.0
const FREIGHTER: StringName = &"saturn_4_transport"
## The longest wait the gate may tell, s.
const TOLD_MOST_S: int = 600

var main: Main = null
var gate: Jumpgate = null
## Everybody in the line: name -> body, and in which order they crossed the mouth.
var bodies: Dictionary = {}
var crossed: PackedStringArray = []
## The least room between two hulls near the gate, m, and which two.
var least_m: float = INF
var least_who: String = ""
var lost: PackedStringArray = []
## What broke the rule of one group at a time, each once.
var broken: PackedStringArray = []
## How often the gate said its jump point closes, in ticks.
var told_closing: int = 0
var _cleared: bool = false
var log_every_s: float = 0.0
var _next_log_s: float = 0.0
var _aside: bool = false


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	bodies = {}
	crossed = []
	least_m = INF
	least_who = ""
	lost = []
	broken = []
	told_closing = 0
	_cleared = false
	_aside = false


# The scene, the player flying `ship` at `local` in the gate's frame, its bow along the way in, the gate targeted.
func _start(ship: StringName, local: Vector3) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	main.encounters = false
	main.encounter_pools_path = "res://data/encounters/free_flight.json"
	main.raider_pool_size = 0
	main.ally_pool_size = 1
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	gate = main.gates.gate()
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	main.ship.reset_to(Transform3D(Basis.looking_at(gate.global_basis.z, gate.global_basis.y), gate.global_transform * local))
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()))
	_watch("player", main.ship.flown_body(), main.combatant.damageable)


func _watch(label: String, body: Node3D, damageable: Damageable) -> void:
	bodies[label] = body
	damageable.destroyed.connect(func(info: HitInfo) -> void: lost.append("%s (%s)" % [label, info.cause]))


# A civilian freighter at `local`, flying in at `mps`, asking the gate now.
func _freighter(label: String, local: Vector3, mps: float = 60.0, type: StringName = FREIGHTER) -> Ship:
	var brain: AiPilot = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), main.world.to_universe(gate.global_position),
			hash(label))["brain"]
	var basis: Basis = Basis.looking_at(gate.global_basis.z, gate.global_basis.y)
	var at: Vector3 = gate.global_transform * local
	BehaviourFollowPath.attach(brain, gate.departure_route(main.world, 60.0))
	main.services.ensure_free(type, 1)
	var c: Combatant = main.ships.acquire(label, main.world.to_universe(at), basis,
			main.world.rest_velocity() + gate.global_basis.z * mps, brain, type)
	assert_not_null(c, label)
	c.ship.tier_exempt = true
	_watch(label, c.ship, c.damageable)
	gate.traffic.ask_departure([c.ship] as Array[Node3D], func(_b: Node3D) -> void:
		bodies.erase(label)
		main.ships.release(c), {}, label)
	return c.ship


# An AI capital at `local` leaving through the gate on its helm, as one that withdraws does.
func _capital(label: String, type: StringName, local: Vector3, mps: float = 0.0) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, label, main.world.rest_velocity())
	cap.tier_exempt = true
	main.world.spawn(cap, main.world.to_universe(gate.global_transform * local),
			Basis.looking_at(gate.global_basis.z, gate.global_basis.y))
	cap.set_course(Vector3.ZERO, main.world.rest_velocity())
	cap.linear_velocity = main.world.rest_velocity() + gate.global_basis.z * mps
	_watch(label, cap, cap.damageable)
	gate.traffic.ask_departure([cap] as Array[Node3D], func(_b: Node3D) -> void:
		bodies.erase(label)
		cap.leave_play()
		cap.queue_free(), {"cruise_mps": CapitalWithdraw.approach_mps()}, label)
	return cap


# Flies `seconds` of the sim's time at `SPEED_UP`, or until `done`, watching.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	var was_z: Dictionary = {}
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
		_look(was_z)
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


func _look(was_z: Dictionary) -> void:
	var names: Array = bodies.keys()
	var transits: VortexTransits = VortexTransits.of(main.world)
	var spans: Dictionary = {}
	for label: String in names:
		var body: Node3D = bodies[label] if is_instance_valid(bodies[label]) else null
		if body == null or not body.is_inside_tree() or not body.is_visible_in_tree():
			continue
		var z: float = gate.local_of(body.global_position).z
		if float(was_z.get(label, 1.0)) < 0.0 and z >= 0.0:
			crossed.append(label)
		was_z[label] = z
		if transits == null or not transits.is_passing(body):
			spans[label] = body
	var out: Array = spans.keys()
	for i: int in out.size():
		for k: int in range(i + 1, out.size()):
			var room: float = room_between(spans[out[i]], spans[out[k]])
			if room < least_m:
				least_m = room
				least_who = "%s and %s at %.0f s" % [out[i], out[k], SimClock.now()]
	_one_at_a_time()
	_sane_seconds()
	if main.gates.jump.completed > 0 and out.has("player") and spans["player"].linear_velocity.length() > 1.0 and not _aside:
		_aside = true  # back out and done: it flies off to the side
		main.ship.reset_to(Transform3D(main.ship.global_basis, gate.global_transform * Vector3(0.0, 6000.0, -3000.0)))
	if log_every_s > 0.0 and SimClock.now() >= _next_log_s:
		_next_log_s = SimClock.now() + log_every_s
		var line: PackedStringArray = ["%.0f %s v%d" % [SimClock.now(), main.gates.jump.state_name(), int(gate.vortex.is_active())]]
		for label: String in out:
			var body: Node3D = spans[label]
			var at: Vector3 = gate.local_of(body.global_position)
			line.append("%s %s(%d,%d,%d)" % [label, gate.traffic.instruction_of(body), at.x, at.y, at.z])
		gut.p(" | ".join(line))


# Nobody but the group whose turn it is may be told to go, and the player, once cleared, stays so.
func _one_at_a_time() -> void:
	var line: GateLine = (gate.traffic.rules as GateTraffic).line
	for ticket: TrafficTicket in gate.traffic.tickets:
		for entry: Dictionary in ticket.entries:
			var told: StringName = entry["instruction"]
			if ticket.line_no > 0 and ticket != line.turn and (told == TrafficControl.CLEARED or told == TrafficControl.LINE_UP):
				_break("%s is told %s out of its turn" % [ticket.label, told])
	var told_player: StringName = gate.traffic.instruction_of(main.ship.flown_body())
	if _cleared and told_player == TrafficControl.HOLD:
		_break("the player is held after it was cleared")
	_cleared = told_player == TrafficControl.CLEARED


# A wait the gate tells in seconds is one a ship could have.
func _sane_seconds() -> void:
	var line: String = main.interactions.prompt_line()
	told_closing += int(line.contains("JUMP POINT CLOSING"))
	if line.begins_with("GATE") and line.ends_with(" S"):
		var told: String = line.get_slice(" ", line.get_slice_count(" ") - 2)
		if not told.is_valid_int() or told.to_int() < 0 or told.to_int() > TOLD_MOST_S:
			_break("the gate tells \"%s\"" % line)


func _break(what: String) -> void:
	if not broken.has(what):
		broken.append(what)


# The room between two hulls, each taken as a rounded bar along its nose as wide as its larger cross half, m (below 0: they touch).
static func room_between(a: Node3D, b: Node3D) -> float:
	var ha: Vector3 = _half(a)
	var hb: Vector3 = _half(b)
	var ra: float = maxf(ha.x, ha.y)
	var rb: float = maxf(hb.x, hb.y)
	var la: Vector3 = a.global_basis.z.normalized() * maxf(ha.z - ra, 0.0)
	var lb: Vector3 = b.global_basis.z.normalized() * maxf(hb.z - rb, 0.0)
	var ends: PackedVector3Array = Geometry3D.get_closest_points_between_segments(a.global_position - la, a.global_position + la,
			b.global_position - lb, b.global_position + lb)
	return ends[0].distance_to(ends[1]) - ra - rb


static func _half(body: Node3D) -> Vector3:
	if body is CapitalBody:
		return (body as CapitalBody).half_extents()
	var damageable: Damageable = Damageable.of(body)
	return Vector3.ONE * (damageable.bounding_radius if damageable != null else 10.0)
