extends FleetCase
## A ship about to jump calls it, in the real scene: its allies with no enemy near, and those already retreating, go through the same
## point, which is no wider and no longer open for them; the others stay, and nobody is lost. The call is heard once, from friends
## only. A gate's caller is followed through a near gate, each ship in its own turn; an ally that can open a point of its own does so when
## there is no lane for it or the caller takes a gate. Ships of a mission neither call nor follow by themselves.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const OMEGA: StringName = &"ea_omega"
const NOVA: StringName = &"ea_nova"  # opens no point itself

var brains: CapitalBrains
var _threads_backup: Variant
var _calls: Array[Array] = []
var _points: Dictionary[String, Vector3] = {}  # each opening -> its mouth's radius, the hull's own, how long it was open


func before_each() -> void:
	super.before_each()
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	if get_tree().physics_frame.is_connected(_look):
		get_tree().physics_frame.disconnect(_look)
	Settings.set_value(&"perf_threads", _threads_backup)
	Factions.reset()
	super.after_each()


func _begin(threads: int = 6, gate_too: bool = false) -> void:
	Settings.set_value(&"perf_threads", threads)
	_calls.clear()
	_points.clear()
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	brains = CapitalBrains.of(main.world)
	brains.jump_called.connect(func(ship: CapitalShip, via: StringName) -> void: _calls.append([String(ship.name), via]))
	if not gate_too:
		for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
			gate.remove_from_group(Jumpgate.GROUP)
	if not get_tree().physics_frame.is_connected(_look):
		get_tree().physics_frame.connect(_look)


func _look() -> void:
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var point := node as JumpVortex
		var opener := point.opener as CapitalShip if is_instance_valid(point.opener) else null
		if point.is_active() and point.own_point and opener != null and point.direction == JumpVortex.Direction.DEPARTURE:
			_points["%d/%d" % [point.get_instance_id(), point.openings]] = Vector3(point.fit.mouth_radius_m, 2.0 * opener.widest_m(),
					maxf(point.age_s - point.timing.open_at_s, 0.0) - JumpRun.hold_most_s(opener))


# One warship by itself, `off` from the place, its fighters left at home.
func _ship(type: StringName, off: Vector3, faction: StringName = Factions.EARTH_ALLIANCE, at: Vector3 = AT) -> CapitalShip:
	return _add({"faction": String(faction), "capitals": [{"type": String(type), "offset": [0, 0, 0], "fighters": 0}]}, FleetData.PLACED, at + off).capitals[0]


func _order_out(ship: CapitalShip) -> void:
	SimCore.for_tree(get_tree()).core.capital_set_orders(ship.get_instance_id(), 0, 0, false, true)


# An enemy that holds still and cannot die.
func _bandit(at: Vector3) -> Combatant:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var c: Combatant = main.ships.acquire("Bandit", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new(),
			ShipPool.DEFAULT_TYPE)
	c.damageable.invulnerable = true
	c.ship.tier_exempt = true
	return c


func _check_points(n: int) -> void:
	assert_eq(_points.size(), n, "points opened")
	for seen: Vector3 in _points.values():
		assert_almost_eq(seen.x, seen.y, 0.5, "as wide as its opener makes it, no wider")
		assert_lt(seen.z, 0.1, "held no longer than its opener's drive allows")


func test_a_free_ally_goes_through_the_callers_point() -> void:
	var seen: Array[String] = []
	for threads: int in [1, 1, 6]:  # a process's first scene starts a tick off from the later ones
		await _begin(threads)
		var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
		var ally: CapitalShip = _ship(NOVA, Vector3(-1500.0, -150.0, 400.0))
		var rams: Array[String] = _count_rams()
		await _fly(3.0)
		var from_s: float = SimClock.now()
		_order_out(caller)
		await _fly(120.0, func() -> bool: return brains.gone >= 2)
		assert_eq(brains.gone, 2, "both are through: %s" % brains.calls.describe())
		assert_eq(int(brains.exits.get(CapitalWithdraw.VIA_FRIENDLY_POINT, 0)), 1)
		assert_eq(_calls, [[String(caller.name), CapitalWithdraw.VIA_OWN_POINT]] as Array[Array], "called once")
		assert_string_contains(main.capital_orders.last_line, "jumping now")
		assert_false(JumpCapability.is_destroyed(caller) or JumpCapability.is_destroyed(ally))
		assert_eq(rams, [] as Array[String])
		_check_points(1)
		seen.append("%d ticks" % roundi((SimClock.now() - from_s) * 60.0))
		main.free()
	assert_eq(seen[2], seen[1], "the same with 1 and 6 threads")


# The caller goes under fire; its ally with an enemy 15 km off stays, one with the nearest 25 km off comes.
func test_an_ally_in_a_fight_stays(p: Array = use_parameters([[15000.0, 1], [25000.0, 2]])) -> void:
	await _begin()
	var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var ally: CapitalShip = _ship(NOVA, Vector3(-1500.0, -150.0, 400.0))
	_bandit(ally.global_position + Vector3(0.0, 0.0, float(p[0])))
	await _fly(1.0)
	_order_out(caller)
	await _fly(100.0, func() -> bool: return brains.gone >= int(p[1]))
	await _fly(12.0)
	assert_eq(brains.gone, p[1])
	assert_eq(FleetGroup.is_in_play(ally), int(p[1]) == 1)
	assert_false(JumpCapability.is_destroyed(ally))
	_check_points(1)


# One that already runs from the enemy goes through the caller's point, whatever is near.
func test_a_retreating_ally_goes_through_the_callers_point() -> void:
	await _begin()
	var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var ally: CapitalShip = _ship(NOVA, Vector3(-1500.0, -150.0, 400.0))
	_bandit(ally.global_position + Vector3(0.0, 0.0, 9000.0))
	await _fly(1.0)
	ally.damage.hull_hp = 0.2 * ally.damage.hull_max
	ally.damageable.hull.hp = ally.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(ally.get_instance_id(), ally.damageable.hull.hp, ally.damageable.hull.max_hp)
	await _fly(1.0)
	assert_eq(int(brains.exits.get(CapitalWithdraw.VIA_NONE, 0)), 1, "it wants out and has no way")
	_order_out(caller)
	await _fly(120.0, func() -> bool: return brains.gone >= 2)
	assert_eq(brains.gone, 2, brains.calls.describe())
	assert_false(JumpCapability.is_destroyed(ally))
	_check_points(1)


# One that cannot be through in time is not waited for, and flies on by its own brain.
func test_an_ally_too_far_off_stays() -> void:
	await _begin()
	var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var ally: CapitalShip = _ship(NOVA, Vector3(9000.0, 0.0, 0.0))
	await _fly(1.0)
	_order_out(caller)
	await _fly(100.0, func() -> bool: return brains.gone >= 1)
	await _fly(20.0)
	assert_eq(brains.gone, 1)
	assert_true(FleetGroup.is_in_play(ally))
	assert_ne(brains.brain_state(ally)["state"], &"withdraw")
	assert_false(bool(brains.brain_state(ally)["held"]), "its helm is its brain's")
	assert_eq(_calls.size(), 1)
	_check_points(1)


# The caller's order is taken back before its point opens: those who answered stay too.
func test_a_call_taken_back_frees_those_who_answered() -> void:
	await _begin()
	var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var ally: CapitalShip = _ship(NOVA, Vector3(-1500.0, -150.0, 400.0))
	await _fly(1.0)
	_order_out(caller)
	assert_true(await _until(5.0, func() -> bool: return brains.calls.follows(ally)), "it answers: %s" % brains.calls.describe())
	SimCore.for_tree(get_tree()).core.capital_set_orders(caller.get_instance_id(), 0, 0, false, false)
	assert_true(brains.stay(caller))
	await _fly(5.0)
	assert_false(brains.calls.follows(ally))
	assert_eq([brains.brain_state(ally)["state"] == &"withdraw", brains.brain_state(ally)["held"]], [false, false])
	assert_eq(brains.gone, 0)


func _until(seconds: float, done: Callable) -> bool:
	await _fly(seconds, done)
	return bool(done.call())


func test_a_missions_ships_neither_call_nor_follow_unless_told_to(told: bool = use_parameters([false, true])) -> void:
	await _begin()
	brains.calls.by_default = false
	var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var ally: CapitalShip = _ship(NOVA, Vector3(-1500.0, -150.0, 400.0))
	if told:
		caller.set_meta(JumpCalls.META, true)
		ally.set_meta(JumpCalls.META, true)
	await _fly(1.0)
	_order_out(caller)
	await _fly(100.0, func() -> bool: return brains.gone >= (2 if told else 1))
	await _fly(12.0)
	assert_eq([_calls.size(), brains.gone], [1, 2] if told else [0, 1])


func test_an_enemys_call_is_not_heard() -> void:
	await _begin()
	var caller: CapitalShip = _ship(&"centauri_primus", Vector3.ZERO, &"raiders")
	await _fly(1.0)
	_order_out(caller)
	await _fly(100.0, func() -> bool: return brains.gone >= 1)
	assert_eq([_calls.size(), main.capital_orders.last_line], [1, ""])


# Neither has a jump drive: both make for the gate, the second in its own turn.
func test_a_callers_ally_follows_through_the_gate() -> void:
	await _begin(6, true)
	var gate: Jumpgate = main.gates.gate()
	var before: Vector3 = gate.global_transform * Vector3(300.0, 0.0, -3800.0)
	var caller: CapitalShip = _ship(NOVA, Vector3.ZERO, Factions.EARTH_ALLIANCE, before)
	var ally: CapitalShip = _ship(NOVA, Vector3.ZERO, Factions.EARTH_ALLIANCE, gate.global_transform * Vector3(-900.0, 0.0, -4200.0))
	await _fly(1.0)
	_order_out(caller)
	await _fly(400.0, func() -> bool: return brains.gone >= 2)
	assert_eq(brains.gone, 2, brains.calls.describe())
	assert_eq(_calls, [[String(caller.name), CapitalWithdraw.VIA_GATE]] as Array[Array], "called once, for both")
	assert_false(JumpCapability.is_destroyed(ally))


# As far from the gate as its caller, but minutes away: it does not follow.
func test_nobody_follows_to_a_gate_minutes_away() -> void:
	await _begin(6, true)
	var gate: Jumpgate = main.gates.gate()
	var caller: CapitalShip = _ship(NOVA, Vector3.ZERO, Factions.EARTH_ALLIANCE, gate.global_transform * Vector3(300.0, 0.0, -7000.0))
	var ally: CapitalShip = _ship(NOVA, Vector3.ZERO, Factions.EARTH_ALLIANCE, gate.global_transform * Vector3(-900.0, 0.0, -7400.0))
	await _fly(1.0)
	_order_out(caller)
	await _fly(20.0)
	assert_eq(_calls.size(), 1, "it called")
	assert_false(brains.calls.follows(ally), brains.calls.describe())
	assert_eq(brains.withdrawing_via(ally), &"")


# The caller takes the gate, or its point has no lane for an ally this far off: the ally opens a point of its own at once.
func test_an_ally_with_a_charged_drive_opens_its_own_point(by_gate: bool = use_parameters([true, false])) -> void:
	var seen: Array[Array] = []
	for threads: int in [1, 1, 6]:  # a process's first scene starts a tick off from the later ones
		await _begin(threads, by_gate)
		var at: Vector3 = main.gates.gate().global_transform * Vector3(300.0, 0.0, -3800.0) if by_gate else AT
		var caller: CapitalShip = _ship(NOVA if by_gate else OMEGA, Vector3.ZERO, Factions.EARTH_ALLIANCE, at)
		var ally: CapitalShip = _ship(OMEGA, Vector3(-3000.0 if by_gate else 9000.0, 0.0, 0.0), Factions.EARTH_ALLIANCE, at)
		var rams: Array[String] = _count_rams()
		await _fly(1.0)
		var from_s: float = SimClock.now()
		var opened: Array[float] = [INF]
		_order_out(caller)
		await _fly(300.0, func() -> bool:
			if opened[0] == INF and brains.withdrawing_via(ally) == CapitalWithdraw.VIA_OWN_POINT:
				opened[0] = SimClock.now() - from_s
			return brains.gone >= 2)
		assert_eq(brains.gone, 2, brains.calls.describe())
		assert_eq(int(brains.exits.get(CapitalWithdraw.VIA_OWN_POINT, 0)), 1 if by_gate else 2, "the ally's own point")
		assert_lt(opened[0], 40.0, "at once")
		assert_eq(rams, [] as Array[String])
		assert_false(JumpCapability.is_destroyed(caller) or JumpCapability.is_destroyed(ally))
		_check_points(1 if by_gate else 2)
		seen.append([opened[0], roundi((SimClock.now() - from_s) * 60.0)])
		main.free()
	assert_eq(seen[2], seen[1], "the same with 1 and 6 threads")
