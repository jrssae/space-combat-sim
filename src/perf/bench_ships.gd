class_name BenchShips
extends RefCounted
## The bench's ships coming into play (`BenchRunner` holds one): each plan entry placed from the pools or as a capital, and in
## `battle` and `typical` brought in out of jump points (`BattleArrivals`, the bench's own `JumpPointPool` of 100): the first
## wave at the start, the rest in later waves during the warm-up, which the runner stretches until the last wave is in, so the
## measured window holds the whole battle. A capital opens its own point and its riders come out of it; the fighter groups with
## no capital come through the battle's jumpgate. The report's `arrivals` (`summary`) gives the points and the waves.
## `arrive=placed` puts every ship in place at the start instead (the comparison), as a `hull=` run does. A `hull=mix` run takes
## every ship's type from `BenchFleet`, and `fleet_problem` says when a ship of it is not in play.
##
## The capitals are real ships (`CapitalShip`) with empty hangars, held on their cruise into the fight and invulnerable while
## the run is on. While it is, each carrier of the sides' own fleets takes one fighter of its side back every `LAUNCH_PERIOD_S` and sends it
## out below its keel, so the pool's release and acquire run in play and N holds.

## The battle's jumpgate, for the fighter groups with no capital to bring them: this far below the first fight, facing
## up into the battle. Past the low-attention tier's reach from the player (10 km and its 10 % hysteresis, with 3 km to spare)
## and below the battle's lowest layer of fights, so its arrivals come in as far ships, not beside the player.
const GATE_BELOW_M: float = 14000.0
## Ships a tick the gate brings out of its vortex, so a wave's gate groups come in over a few ticks, not in one.
const GATE_ARRIVALS_PER_TICK: int = 4
## Riders a tick brings out of their capitals' points once the battle runs, only in ticks no capital comes in (a capital's
## arrival is the costly part); they wait in their point's opening flash meanwhile, so nothing shows the delay.
const RIDERS_PER_TICK: int = 8
## Ships of one wave come out of the gate on a spiral this far apart, m, at most `GATE_SLOTS` before it starts over.
const GATE_SPACING_M: float = 35.0
const GATE_SLOTS: int = 300
## A carrier's launch comes out this far below its keel, this much faster than the carrier along its nose, m/s.
const BAY_DROP_M: float = 40.0
const LAUNCH_MPS: float = 80.0
## A carrier launches this often, s; the carriers' first launches are spread over one period.
const LAUNCH_PERIOD_S: float = 5.0

## The battle's jump points, made at the first battle that arrives through them and kept.
var jumps: JumpPointPool = null
## This run's arrivals, or null when its ships are placed.
var arrivals: BattleArrivals = null
## The battle's jumpgate while a run that needs one is set up, else null.
var gate: Jumpgate = null
## The most points a wave opens: the pool's hundred; a test asks for fewer to see several waves in a small battle.
var wave_points: int = JumpPointPool.MAX_POINTS
## Ships placed so far this run, by type: the pooled craft and a `hull=` run's real capitals.
var placed_counts: Dictionary = {}
## Fighters the carriers launched this run, and the last tick's launch cycle, us (wall clock, a readout).
var launches: int = 0
var launch_us: int = 0

var _is_running: Callable
var _services: GameServices = null
var _layout: StringName = &""
var _n: int = 0
var _options: Dictionary = {}
var _launch_turn: Dictionary = {}  # carrier -> how many it launched, to take its side's fighters in turn
var _gate_slot: int = 0  # the next spiral spot at the gate
var _riders: Dictionary = {}  # capital unit -> ships brought through its point so far
var _rider_queue: Array[Vector2i] = []  # (plan entry, its capital's unit) still to come out of that point, oldest first
var _plan: Array[Dictionary] = []
var _names := PackedStringArray()
var _anchor: UniversePos = null
var _next_point: int = 0  # the next point of `arrivals` to open
var _capitals: Array[CapitalShip] = []  # the run's capitals, in play until the next run sets up
var _carriers: Array[CapitalShip] = []  # those that launch
var _next_launch: Dictionary = {}  # carrier -> sim time of its next launch
var _bodies: Array[RigidBody3D] = []  # each plan entry's body once in play (null before), for its passage out of its point
var _arrival_spawn_us: int = 0  # the worst tick's own cost of bringing ships in, us


## `is_running` says whether the bench's run is on (a rider then waits for its tick, and a late gate arrival is dropped).
func _init(is_running: Callable) -> void:
	_is_running = is_running


## Takes an earlier run's capitals out of play.
func free_capitals() -> void:
	for cap: CapitalShip in _capitals:
		if is_instance_valid(cap):
			cap.get_parent().remove_child(cap)
			cap.queue_free()
	_capitals.clear()
	_stop_launches()


## The capitals the latest run placed, the destroyed ones among them.
func capitals() -> Array[CapitalShip]:
	return _capitals


## Those not destroyed.
func capitals_in_play() -> int:
	var n: int = 0
	for cap: CapitalShip in _capitals:
		n += 1 if is_instance_valid(cap) and not cap.damageable.hull.destroyed else 0
	return n


## Has `ship` take no damage, or take it again: its hull and everything that turns on it (drums, bands, gun pairs), each of which
## answers for its own hits.
static func set_invulnerable(ship: CapitalShip, on: bool) -> void:
	ship.damageable.invulnerable = on
	for rotor: CapitalRotor in ship.rotors:
		rotor.hull.invulnerable = on


## Why the ships in play are not the mixed fleet their plan asks for: a ship that is not there, or one with no model; "" when
## they are.
func fleet_problem() -> String:
	var wanted: Dictionary[StringName, int] = BenchFleet.counts(_plan)
	for type: StringName in wanted:
		if int(placed_counts.get(type, 0)) != wanted[type]:
			return "%d of %d %s in play" % [int(placed_counts.get(type, 0)), wanted[type], type]
	for cap: CapitalShip in _capitals:
		if is_instance_valid(cap) and cap.drawn_mesh() == null:
			return "%s has no model" % cap.type_id
	for c: Combatant in _services.ships.alive():
		if c.ship.tier_mesh() == null:
			return "%s has no model" % _services.ships.type_of(c)
	return ""


## Starts a run's ships: its plan and frame anchor, its jump points or placed fighters. Every input is this run's.
func begin(services: GameServices, plan: Array[Dictionary], anchor: UniversePos, layout: StringName, n: int,
		options: Dictionary) -> void:
	_services = services
	_layout = layout
	_n = n
	_options = options
	_plan = plan
	_anchor = anchor
	_names = _ship_names(plan, _is_mixed())
	_bodies.clear()
	_bodies.resize(plan.size())
	_arrival_spawn_us = 0
	_next_point = 0
	arrivals = null
	if BenchLayout.has_mix(_layout) and StringName(_options.get("arrive", BenchRunner.ARRIVE_JUMP)) == BenchRunner.ARRIVE_JUMP:
		_ensure_jumps()
		arrivals = BattleArrivals.plan(plan, mini(wave_points, jumps.size()))
	placed_counts = {}
	_riders.clear()
	_rider_queue.clear()
	_gate_slot = 0
	_stop_launches()
	launches = 0
	if arrivals != null and arrivals.count_via(BattleArrivals.VIA_GATE) > 0:
		_ensure_gate()
	for i: int in plan.size():
		if StringName(plan[i]["kind"]) == BenchLayout.KIND_FIGHTER and arrivals == null:
			_place_fighter(i, Vector3.ZERO)  # with arrivals, every fighter comes in with its unit


## The run's arrivals of tick `sim_tick`: the points due open, else a few waiting riders come out; it times itself.
func tick(sim_tick: int) -> void:
	if arrivals != null and (_next_point < arrivals.points.size() or not _rider_queue.is_empty()):
		var spawn_started: int = Time.get_ticks_usec()  # profiling only
		if open_due(float(sim_tick) * SimClock.tick_s()) == 0:
			_bring_riders(RIDERS_PER_TICK)
		_arrival_spawn_us = maxi(_arrival_spawn_us, Time.get_ticks_usec() - spawn_started)
	var launch_started: int = Time.get_ticks_usec()  # profiling only
	_launch_due(SimClock.now())
	launch_us = Time.get_ticks_usec() - launch_started


## Forgets the run's plan and arrivals when it ends; its carriers stop launching.
func end() -> void:
	arrivals = null
	_plan = []
	_stop_launches()


## The run is over and its battle flies on: every capital is mortal, and one of a side in `game_factions` (bench faction ->
## game faction) joins its game faction, or its type's own in a mixed fleet, as the run's fighters do.
func keep_after_run(game_factions: Dictionary) -> void:
	_stop_launches()
	for cap: CapitalShip in _capitals:
		if not is_instance_valid(cap):
			continue
		set_invulnerable(cap, false)
		if game_factions.has(cap.faction):
			cap.set_faction(ShipCatalog.faction_for(cap.type_id) if _is_mixed() else StringName(game_factions[cap.faction]))
			var beams: CapitalBeams = CapitalBeams.of(_services.world)
			if beams != null and beams.ships().has(cap):
				beams.join(cap)  # its emitters know the side they joined with


# Whether this run flies the mixed fleet.
func _is_mixed() -> bool:
	return String(_options.get("hull", "")) == BenchRunner.HULL_MIX


func _stop_launches() -> void:
	_carriers.clear()
	_next_launch.clear()
	_launch_turn.clear()


# Each carrier's launch that is due; new carriers' first launches are spread over one period.
func _launch_due(now_s: float) -> void:
	if _next_launch.size() < _carriers.size():
		var fresh: Array[CapitalShip] = []
		for cap: CapitalShip in _carriers:
			if not _next_launch.has(cap):
				fresh.append(cap)
		for i: int in fresh.size():
			_next_launch[fresh[i]] = now_s + LAUNCH_PERIOD_S * float(i + 1) / float(fresh.size() + 1)
	for cap: CapitalShip in _carriers:
		if is_instance_valid(cap) and cap.can_process() and now_s >= float(_next_launch[cap]) and not VortexTransits.carries(_services.world, cap):  # one parked, or in a funnel, waits
			_next_launch[cap] = float(_next_launch[cap]) + LAUNCH_PERIOD_S
			launches += 1 if launch_from(cap) else 0


# Every plan entry's name: small craft numbered per type, capitals per class or, in a `mixed` fleet, per type, in plan order.
static func _ship_names(plan: Array[Dictionary], mixed: bool) -> PackedStringArray:
	var out := PackedStringArray()
	var numbers: Dictionary = {ShipPool.ALLY_TYPE: ShipPool.ALLY_FIRST_NUMBER, ShipPool.DEFAULT_TYPE: 1}
	for e: Dictionary in plan:
		if StringName(e["kind"]) == BenchLayout.KIND_CAPITAL:
			var cls: String = String(e["type"]) if mixed else String(e["class"])
			numbers[cls] = int(numbers.get(cls, 0)) + 1
			out.append("%s %d" % [cls.to_upper().replace("_", " "), int(numbers[cls])])
			continue
		var type: StringName = e["type"]
		var prefix: String = String(type).to_upper().replace("_", " ")
		if type == ShipPool.ALLY_TYPE:
			prefix = ShipPool.ALLY_NAME_PREFIX
		elif type == ShipPool.DEFAULT_TYPE:
			prefix = ShipPool.NAME_PREFIX
		var number: int = int(numbers.get(type, 1))
		out.append("%s %d" % [prefix, number])
		numbers[type] = number + 1
	return out


## Whether plan entry `i` is in play from the start: every ship when they are placed, else the first wave's.
func arrives_at_start(i: int) -> bool:
	return arrivals == null or int(arrivals.points[arrivals.entry_point[i]]["wave"]) == 0


# Plan entry `i`, a fighter, into play from its pool; `rest` is the frame's rest velocity for a ship arriving mid-run. `xform`
# (World-local) and `velocity` (World) place it elsewhere than its plan's place: at a capital's point or the gate.
func _place_fighter(i: int, rest: Vector3, xform: Variant = null, velocity: Variant = null) -> Combatant:
	var e: Dictionary = _plan[i]
	var type: StringName = e["type"]
	var made: Dictionary = BrainFactory.from_behaviour(e["behaviour"], _anchor, int(e["seed"]))
	if not bool(made["ok"]):
		push_warning("bench: %s: %s" % [_names[i], made["error"]])
		return null
	var at: UniversePos = _anchor.plus_local(e["offset"]) if xform == null \
			else _services.world.to_universe((xform as Transform3D).origin)
	var basis: Basis = e["basis"] if xform == null else (xform as Transform3D).basis
	var v: Vector3 = (e["velocity"] as Vector3) + rest if velocity == null else velocity as Vector3
	var placed: Combatant = _services.ships.acquire(_names[i], at, basis, v, made["brain"] as PilotBrain, type)
	if placed == null:
		return null
	placed.damageable.invulnerable = true
	if placed.faction != StringName(e["faction"]):
		set_faction(placed, StringName(e["faction"]))
	placed_counts[type] = int(placed_counts.get(type, 0)) + 1
	_bodies[i] = placed.ship
	if not String(e["wing"]).is_empty():
		_services.wings.join(String(e["wing"]), placed)
	return placed


## Plan entry `i`, a capital, into play: its hull with nothing aboard, on its cruise.
func place_capital(i: int, rest: Vector3) -> void:
	var e: Dictionary = _plan[i]
	var velocity: Vector3 = (e["velocity"] as Vector3) + rest
	var cap: CapitalShip = CapitalShip.create(StringName(e["type"]), StringName(e["faction"]), _names[i], velocity)
	if cap == null:
		push_error("bench: %s could not be built" % e["type"])
		return
	empty_hangar(cap)
	set_invulnerable(cap, true)  # so the count and every section hold
	_services.world.spawn(cap, _anchor.plus_local(e["offset"]), e["basis"])
	cap.set_course(-(e["basis"] as Basis).z, velocity)
	_capitals.append(cap)
	placed_counts[cap.type_id] = int(placed_counts.get(cap.type_id, 0)) + 1
	if String(e["class"]) == "carrier" and not _is_mixed():
		_carriers.append(cap)
	_bodies[i] = cap


## Nothing aboard `cap`: a bench's fighters are its plan's alone.
static func empty_hangar(cap: CapitalShip) -> void:
	if cap.hangar != null:
		cap.hangar.empty()
	var complement: CarrierComplement = CarrierComplement.of(cap)
	if complement != null:
		complement.empty()
	WarshipRacks.empty_of(cap)


# The bench's pool of jump points, made once with room for the largest wave.
func _ensure_jumps() -> void:
	if jumps == null or not is_instance_valid(jumps):
		jumps = JumpPointPool.new()
		jumps.name = "BenchJumpPoints"
		_services.effects.add_child(jumps)
	jumps.world = _services.world
	jumps.prepare(JumpPointPool.MAX_POINTS)


## Brings in every unit of `arrivals` due by `now_s`: each capital first (the first wave's are in play already; a later
## one is placed), out of the point it opens; then the fighter groups riding a capital's point come out of it round its axis (once
## the battle runs, queued for `_bring_riders`), and the rest come through the gate once its vortex is open. Each ship comes out of
## its black ring and flies out. Returns how many capitals came in.
func open_due(now_s: float) -> int:
	var rest: Vector3 = _services.world.rest_velocity()
	var due: int = _next_point
	while due < arrivals.points.size() and float(arrivals.points[due]["at_s"]) <= now_s:
		due += 1
	var transits: VortexTransits = VortexTransits.attach(_services.world)
	var capitals: int = 0
	for p: int in range(_next_point, due):
		var unit: Dictionary = arrivals.points[p]
		if StringName(unit["via"]) != BattleArrivals.VIA_OWN:
			continue
		capitals += 1
		var i: int = (unit["members"] as PackedInt32Array)[0]
		if int(unit["wave"]) > 0:
			place_capital(i, rest)
		var cap := _bodies[i] as CapitalShip
		if cap == null or not is_instance_valid(cap):
			continue
		var e: Dictionary = _plan[i]
		var opened: JumpVortex = _open_point(cap, _anchor.plus_local(e["offset"]), e["basis"])
		unit["point"] = opened
		if opened != null and transits != null and cap.is_inside_tree():
			transits.begin_arrival(cap, opened, cap.global_position, cap.linear_velocity)
	for p: int in range(_next_point, due):
		var unit: Dictionary = arrivals.points[p]
		match StringName(unit["via"]):
			BattleArrivals.VIA_CAPITAL:
				_ride_in(unit, rest, transits)
			BattleArrivals.VIA_GATE:
				for i: int in unit["members"] as PackedInt32Array:
					_through_gate(i, rest)
	_next_point = due
	return capitals


# The point `cap` comes out of at `at`, held as long as the waves' own pace asks. A hull that cannot open one (the Nova) comes
# out of the bench's own point, held by nothing, so the battle has the same shape whatever its fleets.
func _open_point(cap: CapitalShip, at: UniversePos, basis: Basis) -> JumpVortex:
	if cap.can_open_jump_point():
		return jumps.open_for(at, -basis.z, cap.widest_m(), JumpVortex.Direction.ARRIVAL, false, cap, VortexTiming.DEFAULT_HOLD_S)
	var mouth: Vector3 = _services.world.universe_to_local(at) + basis.z * 0.5 * cap.widest_m()
	return jumps.open_with(Transform3D(basis, mouth), VortexFit.for_ship(cap.widest_m(), cap.length_m()),
			JumpVortex.Direction.ARRIVAL, VortexTiming.DEFAULT_HOLD_S)


# A fighter group comes out of its capital's point with it: at once while the scene is set up, else queued for `_bring_riders`.
func _ride_in(unit: Dictionary, rest: Vector3, transits: VortexTransits) -> void:
	for i: int in unit["members"] as PackedInt32Array:
		if _is_running.call():
			_rider_queue.append(Vector2i(i, int(unit["rides"])))
		else:
			_ride_out(i, int(unit["rides"]), rest, transits)


# Brings up to `budget` queued riders out of their capitals' points, oldest first.
func _bring_riders(budget: int) -> void:
	var take: int = mini(budget, _rider_queue.size())
	if take == 0:
		return
	var rest: Vector3 = _services.world.rest_velocity()
	var transits: VortexTransits = VortexTransits.attach(_services.world)
	for k: int in take:
		_ride_out(_rider_queue[k].x, _rider_queue[k].y, rest, transits)
	_rider_queue = _rider_queue.slice(take)


# Plan entry `i` comes out of the point of capital unit `rides`, round its axis, moving as the capital does; with the capital's
# point gone (refused or taken back) it takes its plan place instead.
func _ride_out(i: int, rides: int, rest: Vector3, transits: VortexTransits) -> void:
	var capital_unit: Dictionary = arrivals.points[rides]
	var point := capital_unit.get("point") as JumpVortex
	if point == null or not point.is_active():
		_place_fighter(i, rest)
		return
	var cap_entry: Dictionary = _plan[(capital_unit["members"] as PackedInt32Array)[0]]
	var velocity: Vector3 = (cap_entry["velocity"] as Vector3) + rest
	var k: int = int(_riders.get(rides, 0))
	_riders[rides] = k + 1
	var placed: Combatant = _place_fighter(i, rest, CarrierJumps.ride_transform(point, k, null), velocity)
	if placed == null:
		return
	var xform: Transform3D = CarrierJumps.ride_transform(point, k, placed.ship)  # clear of the mouth by its own size
	placed.ship.reset_to(xform)
	placed.ship.linear_velocity = velocity
	if transits != null:
		transits.begin_arrival(placed.ship, point, xform.origin, velocity)


# Plan entry `i`, a fighter with no capital to bring it, comes through the battle's gate once its vortex is open: side by side on a
# spiral across the mouth, flying out at the gate's arrival speed.
func _through_gate(i: int, rest: Vector3) -> void:
	if gate == null or not is_instance_valid(gate):
		_place_fighter(i, rest)
		return
	var k: int = _gate_slot % GATE_SLOTS
	_gate_slot += 1
	var r: float = GATE_SPACING_M * sqrt(float(k))
	var angle: float = float(k) * 2.39996323
	var offset := Vector3(cos(angle) * r * Jumpgate.DEFAULT_SIDE_RADIUS_M / Jumpgate.DEFAULT_ARM_RADIUS_M, sin(angle) * r, 0.0)
	var g: Jumpgate = gate
	gate.traffic.ask_arrival(func() -> void:
		if not _is_running.call() or g != gate:
			return
		var placed: Combatant = _place_fighter(i, Vector3.ZERO, g.arrival_transform(offset),
				g.arrival_velocity() + _services.world.rest_velocity())
		if placed != null:
			g.bring_through(placed.ship), false, "bench")


# The battle's gate far below its first fight, facing up into it; made for a run that needs it, freed when it ends.
func _ensure_gate() -> void:
	if gate != null and is_instance_valid(gate):
		return
	var centres: Array[Vector3] = BenchLayout.fight_centres(_layout, _n)
	var below: Vector3 = (centres[0] if not centres.is_empty() else Vector3.ZERO) + Vector3.DOWN * GATE_BELOW_M
	gate = Jumpgate.create("BENCH GATE")
	gate.arrivals_per_tick = GATE_ARRIVALS_PER_TICK
	_services.world.spawn(gate, _anchor.plus_local(below), Basis.looking_at(Vector3.UP, Vector3.BACK), _services.targets)


## Frees the battle's gate at the run's end.
func free_gate() -> void:
	if gate != null and is_instance_valid(gate):
		gate.get_parent().remove_child(gate)
		gate.queue_free()
	gate = null


## A carrier's launch: one fighter of its side goes back to the pool and comes out again at the carrier's bay, so N holds.
func launch_from(carrier: CapitalShip) -> bool:
	var side: Array[Combatant] = []
	for c: Combatant in _services.ships.alive():
		if c.faction == carrier.faction:
			side.append(c)
	if side.is_empty():
		return false
	var turn: int = int(_launch_turn.get(carrier, 0))
	_launch_turn[carrier] = turn + 1
	var leaving: Combatant = side[turn % side.size()]
	var type: StringName = _services.ships.type_of(leaving)
	var ship_name: String = leaving.display_name
	var side_index: int = maxi(0, BenchLayout.sides(_layout).find(carrier.faction))
	_services.ships.release(leaving)
	var at: UniversePos = _services.world.to_universe(carrier.global_position
			- carrier.global_basis.y * (carrier.half_extents().y + BAY_DROP_M))
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": BenchLayout.SIDE_PROFILES[side_index]}, at,
			hash([ship_name, launches, int(_options["seed"])]))
	if not bool(made["ok"]):
		return false
	var nose: Vector3 = -carrier.global_basis.z
	var placed: Combatant = _services.ships.acquire(ship_name, at, carrier.global_basis, carrier.linear_velocity + nose * LAUNCH_MPS,
			made["brain"] as PilotBrain, type)
	if placed == null:
		return false
	placed.damageable.invulnerable = true
	if placed.faction != carrier.faction:
		set_faction(placed, carrier.faction)
	return true


## Gives a pooled ship another faction: its hull, marker, guns, targeting and pilot all read it (the bench's sides 3 and 4).
static func set_faction(c: Combatant, faction: StringName) -> void:
	c.faction = faction
	c.targetable.faction = faction
	c.damageable.faction = faction
	c.cannon.faction = faction
	c.ship.targeting.system.own_faction = faction


## How the ships came in: the points, the waves and the ticks while they arrived.
func summary(warmup_s: float) -> Dictionary:
	if arrivals == null:
		return {"mode": String(BenchRunner.ARRIVE_PLACED)}
	return {"mode": String(BenchRunner.ARRIVE_JUMP), "points": arrivals.points.size(), "waves": arrivals.waves,
			"max_open": arrivals.max_open(), "last_at_s": arrivals.last_at_s(), "pool": jumps.size() if jumps != null else 0,
			"opened": _next_point, "warmup_s": warmup_s,
			"spawn_worst_us": _arrival_spawn_us,
			"capital_points": arrivals.count_via(BattleArrivals.VIA_OWN),
			"groups_via_capital": arrivals.count_via(BattleArrivals.VIA_CAPITAL),
			"groups_via_gate": arrivals.count_via(BattleArrivals.VIA_GATE),
			"fighters_via_capital": arrivals.ships_via(BattleArrivals.VIA_CAPITAL),
			"fighters_via_gate": arrivals.ships_via(BattleArrivals.VIA_GATE),
			"gate_arrived": gate.arrived if gate != null and is_instance_valid(gate) else 0,
			"collapses": jumps.collapses if jumps != null else 0}
