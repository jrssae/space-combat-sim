extends FleetCase
## No jump point opens in an asteroid field, in the real scene: with a field between the ships and where they are bound, round them and
## beside them, a fleet comes in, a fleet and a ship leave, a raid's carrier comes, and every point lies clear of it with its funnel and
## the way out of it, as big and open as long as ever; the same with 1 and 6 threads. The player's own opens none there and is told why.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const FLEET: Dictionary = {"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0}, {"type": "ea_nova", "offset": [-1500, -150, 400], "fighters": 0}]}
const ROCK: int = 900001
const OMEGA: StringName = &"ea_omega"
## Where the field's middle lies off the first ship, which points along -Z, and its half sizes, m.
const FIELDS: Dictionary[StringName, Array] = {
	&"between": [Vector3(0.0, 0.0, -4500.0), Vector3(4000.0, 1200.0, 2500.0)],
	&"round": [Vector3(300.0, 100.0, 200.0), Vector3(3500.0, 900.0, 3000.0)],
	&"beside": [Vector3(3000.0, 200.0, -1000.0), Vector3(2300.0, 1500.0, 5000.0)],
}

var _threads_backup: Variant
var _boxes: Array[Dictionary] = []  # the field as laid out: its place, World, and half sizes
var _points: Dictionary[String, Dictionary] = {}  # each point's opening seen -> what it was like


func before_each() -> void:
	super.before_each()
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	if get_tree().physics_frame.is_connected(_look):
		get_tree().physics_frame.disconnect(_look)
	StaticRows.unregister(ROCK)
	Settings.set_value(&"perf_threads", _threads_backup)
	Factions.reset()
	super.after_each()


func _begin(threads: int = 6) -> void:
	StaticRows.unregister(ROCK)
	Settings.set_value(&"perf_threads", threads)
	_points.clear()
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)
	if not get_tree().physics_frame.is_connected(_look):
		get_tree().physics_frame.connect(_look)


# A field of `half` sizes with its middle at `at`, World, a little askew.
func _field(at: Vector3, half: Vector3) -> void:
	StaticRows.register(ROCK, at, 0.0)
	var place := Transform3D(Basis(Vector3.UP, 0.2), at)
	StaticRows.register_field(ROCK, AABB(-half, 2.0 * half), place, 200, 40.0)
	_boxes = [{"place": place, "half": half}]


func _look() -> void:
	if main == null or not is_instance_valid(main) or main.world == null:
		return
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var point := node as JumpVortex
		if not point.is_active() or not point.own_point or not is_instance_valid(point.opener):
			continue
		var opener := point.opener as CapitalShip
		var key: String = "%d/%d" % [point.get_instance_id(), point.openings]
		if opener == null:
			continue
		if not _points.has(key):
			var frame: Transform3D = point.true_frame()
			var least: float = INF
			for box: Dictionary in _boxes:
				var before_m: float = opener.length_m() if point.direction == JumpVortex.Direction.ARRIVAL else 0.0
				for i: int in 101:
					var along: Vector3 = frame * Vector3(0.0, 0.0, lerpf(-before_m, point.fit.depth_m, i / 100.0))
					var off: Vector3 = (((box["place"] as Transform3D).affine_inverse() * along).abs() - (box["half"] as Vector3)).max(Vector3.ZERO)
					least = minf(least, off.length())
			_points[key] = {"wide": 2.0 * opener.widest_m(), "size": point.fit.mouth_radius_m, "clear_m": least - point.fit.mouth_radius_m, "open_s": 0.0,
					"most_s": JumpRun.hold_most_s(opener), "at": frame.origin}
		if point.timing.phase(point.age_s) == VortexTiming.Phase.OPEN:
			_points[key]["open_s"] = maxf(_points[key]["open_s"], point.age_s - point.timing.open_at_s)


# Every point seen was clear of the field, and as big and as long as its opener makes it. Returns them as text.
func _check_points(what: String, count: int) -> String:
	var out: PackedStringArray = []
	assert_eq(_points.size(), count, "%s: its points" % what)
	for seen: Dictionary in _points.values():
		assert_gt(float(seen["clear_m"]), 0.0, "%s: neither its funnel nor the way out of it is in the field" % what)
		assert_almost_eq(float(seen["size"]), float(seen["wide"]), 0.5, "%s: its size" % what)
		assert_lte(float(seen["open_s"]), float(seen["most_s"]) + 0.1, "%s: its time" % what)
		out.append("%s %.0f m clear, open %.2f s" % [(seen["at"] as Vector3).round(), seen["clear_m"], seen["open_s"]])
	return "; ".join(out)


func test_a_fleet_comes_in_clear_of_a_field(where: StringName = use_parameters(FIELDS.keys())) -> void:
	var seen: Array[String] = []
	for threads: int in [1, 1, 6]:  # a process's first scene starts a tick off from the later ones
		await _begin(threads)
		_field(AT + (FIELDS[where][0] as Vector3), FIELDS[where][1])
		var rams: Array[String] = _count_rams()
		var group: FleetGroup = _add(FLEET, FleetData.JUMP, AT, &"", &"hold")
		await _fly(120.0, func() -> bool: return _is_here(group))
		assert_eq(group.live_capitals().size(), 2, "%s: both are out: %s" % [where, group.describe()])
		assert_eq(rams, [] as Array[String])
		seen.append(_check_points(String(where), 1))
		main.free()
	gut.p("%s: %s" % [where, seen[-1]])
	assert_eq(seen[2], seen[1], "the same with 1 and 6 threads")


# The fleet, or its first ship alone, stands there and is told to go.
func _leaves(where: StringName, count: int, threads: int) -> String:
	await _begin(threads)
	_field(AT + (FIELDS[where][0] as Vector3), FIELDS[where][1])
	var rams: Array[String] = _count_rams()
	var group: FleetGroup = _add({"capitals": (FLEET["capitals"] as Array).slice(0, count)}, FleetData.PLACED, AT)
	await _fly(3.0)
	var from_s: float = SimClock.now()
	assert_eq(spawner.leave(group), "")
	await _fly(400.0, func() -> bool: return group.live_capitals().is_empty())
	var what: String = "%s, %d ships" % [where, count]
	assert_eq(CapitalBrains.of(main.world).gone, count, "%s: through, not lost: %s" % [what, group.describe()])
	assert_eq(rams, [] as Array[String])
	var out: String = "%s, gone after %.1f s" % [_check_points(what, 1), SimClock.now() - from_s]
	main.free()
	return out


func test_a_fleet_leaves_clear_of_a_field(where: StringName = use_parameters(FIELDS.keys())) -> void:
	var seen: Array[String] = []
	for threads: int in [1, 1, 6]:
		seen.append(await _leaves(where, 2, threads))
	gut.p("%s: %s" % [where, seen[-1]])
	assert_eq(seen[2], seen[1], "the same with 1 and 6 threads")


func test_a_ship_leaves_clear_of_a_field(where: StringName = use_parameters(FIELDS.keys())) -> void:
	gut.p("%s: %s" % [where, await _leaves(where, 1, 6)])


# A foe before its bow and a field behind it, on the way it runs.
func test_a_ship_that_runs_from_a_foe_turns_off_the_field_in_its_way() -> void:
	var seen: Array[String] = []
	for threads: int in [1, 1, 6]:
		await _begin(threads)
		DebugConsole.flags.invulnerable = true
		_field(AT + Vector3(0.0, -300.0, 9000.0), Vector3(4000.0, 900.0, 6000.0))
		var rams: Array[String] = _count_rams()
		var foe: FleetGroup = _add({"capitals": [{"type": "narn_gquan", "offset": [0, 0, 0], "fighters": 0}]}, FleetData.PLACED, AT + Vector3(0.0, 0.0, -9000.0),
				Factions.RAIDERS, &"hold")
		var group: FleetGroup = _add({"capitals": (FLEET["capitals"] as Array).slice(0, 1)}, FleetData.PLACED, AT)
		await _fly(3.0)
		var ship: CapitalShip = group.capitals[0]
		var from_s: float = SimClock.now()
		assert_eq(spawner.leave(group), "")
		await _fly(500.0, func() -> bool: return group.live_capitals().is_empty())
		assert_eq(CapitalBrains.of(main.world).gone, 1, "through, not lost: %s" % CapitalBrains.of(main.world).refused.get(ship, &""))
		assert_eq(foe.live_capitals().size(), 1)
		assert_eq(rams, [] as Array[String])
		seen.append("%s, gone after %.1f s" % [_check_points("from a foe", 1), SimClock.now() - from_s])
		main.free()
	gut.p("from a foe: %s" % seen[-1])
	assert_lt(float(seen[-1].get_slice("gone after ", 1)), 200.0, "it does not fly through the whole field first")
	assert_eq(seen[2], seen[1], "the same with 1 and 6 threads")


func test_a_raids_carrier_comes_out_beside_the_field_it_was_sent_into() -> void:
	await _begin()
	_field(AT, Vector3(3000.0, 800.0, 3000.0))
	var carriers: CarrierJumps = CarrierJumps.attach(main.world)
	carriers.prepare(1)
	var run: CarrierRun = carriers.run_for(main.gates.console_points, main.world.to_universe(AT), Vector3.RIGHT, Factions.RAIDERS)
	if run == null:
		pending("no carrier is built for a raid here")
		return
	await _fly(20.0)
	_check_points("a raid's carrier", 1)


func test_the_players_ship_opens_none_in_a_field_and_is_told_why() -> void:
	StaticRows.unregister(ROCK)
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, func(m: Main) -> void: m.player_ship = OMEGA)
	var own: CapitalShip = (main.ship as FlownCapital).capital
	var jump: OwnJumpPoint = main.own_ship.jump
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0))
	await wait_physics_frames(5)
	var at: Vector3 = own.global_position
	var ahead: Vector3 = -own.global_basis.z
	_field(at, Vector3(2000.0, 500.0, 2000.0))
	assert_string_contains(jump.open(), "asteroid field")
	StaticRows.unregister(ROCK)
	_field(at + ahead * 5000.0, Vector3(2500.0, 500.0, 2500.0))
	assert_string_contains(jump.open(), "asteroid field")
	assert_eq(jump.stage, OwnJumpPoint.Stage.SHUT)
	assert_eq(jump.opened, 0)
	StaticRows.unregister(ROCK)
	_field(at - ahead * 6000.0, Vector3(2500.0, 500.0, 2500.0))
	assert_eq(jump.open(), "", "one well behind it is in nobody's way")
