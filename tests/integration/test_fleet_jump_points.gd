extends FleetCase
## A fleet's jump points in the real scene: each is four times as wide as its opener's larger side from opening to close and is held no
## longer than its opener's drive allows; the fleet comes in and leaves through them whole, and it is the same with 1 and 6 threads.

const AT: Vector3 = Vector3(36000.0, 9000.0, 0.0)  # Babylon 5 out of a captain's sight, or a hostile fleet turns to it first
const ONE_LARGE: Dictionary = {"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0},
		{"type": "ea_nova", "offset": [-1500, -150, 400], "fighters": 0}, {"type": "ea_nova", "offset": [1500, 150, 300], "fighters": 0}],
		"wings": [{"type": "starfury_ally", "count": 4, "offset": [500, 300, -1300]}]}
const FLEETS: Array[StringName] = [&"brakiri_convoy", &"centauri_squadron", &"ea_line", &"ea_picket", &"ea_renegades", &"minbari_guard", &"raider_band"]

var _threads_backup: Variant
var _points: Dictionary[String, Dictionary] = {}  # each opening seen -> what it was like
var _watched: FleetGroup = null
var _destroyed: Array[String] = []
var _from_s: float = 0.0


func before_each() -> void:
	super.before_each()
	_threads_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	if get_tree().physics_frame.is_connected(_look):
		get_tree().physics_frame.disconnect(_look)
	Settings.set_value(&"perf_threads", _threads_backup)
	Factions.reset()
	super.after_each()


# The first scene of a process starts a tick off from the later ones: that is not what the comparisons are about.
func _warm_up() -> void:
	await _begin(1)
	main.free()


func _begin(threads: int) -> void:
	Settings.set_value(&"perf_threads", threads)
	_points.clear()
	_destroyed.clear()
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)


func _watch(group: FleetGroup) -> void:
	_watched = group
	if not get_tree().physics_frame.is_connected(_look):
		get_tree().physics_frame.connect(_look)


# Every tick: the size of each point a ship of the fleet opened, how long it has been open, and how near two ships come to each other.
func _look() -> void:
	if main == null or not is_instance_valid(main) or main.world == null:
		return
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var point := node as JumpVortex
		if not point.is_active() or not point.own_point or point.timing.collapsed:
			continue
		var key: String = "%d/%d" % [point.get_instance_id(), point.openings]
		if not _points.has(key):
			var opener := point.opener as CapitalShip if is_instance_valid(point.opener) else null
			if opener == null or not _watched.capitals.has(opener):
				continue
			_points[key] = {"opener": String(opener.type_id), "wide": 2.0 * opener.widest_m(), "least": INF, "most": 0.0, "open_s": 0.0,
					"limit": JumpRun.hold_most_s(opener), "frame": point.true_frame(), "fit": VortexFit.for_ship(opener.widest_m(), opener.length_m())}
		var seen: Dictionary = _points[key]
		seen["least"] = minf(seen["least"], point.fit.mouth_radius_m)
		seen["most"] = maxf(seen["most"], point.fit.mouth_radius_m)
		if point.timing.phase(point.age_s) == VortexTiming.Phase.OPEN:
			seen["open_s"] = maxf(seen["open_s"], point.age_s - point.timing.open_at_s)
	for ship: CapitalShip in _watched.hulls():
		if JumpCapability.is_destroyed(ship) and not _destroyed.has(String(ship.name)):
			_destroyed.append(String(ship.name))


func _check_points(what: String) -> void:
	assert_gt(_points.size(), 0, "%s: a point was opened" % what)
	for seen: Dictionary in _points.values():
		assert_almost_eq(float(seen["least"]), float(seen["wide"]), 0.5, "%s: %s's point is four times its larger side across" % [what, seen["opener"]])
		assert_almost_eq(float(seen["most"]), float(seen["least"]), 0.01, "%s: and keeps its size" % what)
		assert_lte(float(seen["open_s"]), float(seen["limit"]) + 0.1, "%s: held no longer than its drive allows" % what)
	assert_eq(_destroyed, [] as Array[String], "%s: nobody lost" % what)


# What came of it, for the comparison between thread counts.
func _as_text() -> String:
	var out: PackedStringArray = []
	for seen: Dictionary in _points.values():
		out.append("%s %.0f m %.2f s" % [seen["opener"], seen["most"], seen["open_s"]])
	return "%s; %d ticks" % [", ".join(out), roundi((SimClock.now() - _from_s) * 60.0)]


func test_the_sandbox_fleets_come_in(id: StringName = use_parameters(FLEETS)) -> void:
	var seen: Array[String] = []
	await _warm_up()
	for threads: int in [1, 6]:
		await _begin(threads)
		var fleet: Dictionary = FleetData.load_fleet(id)
		_from_s = SimClock.now()
		var group: FleetGroup = spawner.add({"fleet": fleet, "faction": fleet["faction"], "arrive": FleetData.JUMP, "at": main.world.to_universe(AT),
				"forward": Vector3.FORWARD, "helm": &"hold", "closing": false})
		_watch(group)
		var rams: Array[String] = _count_rams()
		await _fly(200.0, func() -> bool: return _is_here(group))
		assert_true(_is_here(group), group.describe())
		assert_eq(group.live_capitals().size(), (fleet["capitals"] as Array).size(), "every warship")
		assert_eq(group.live_craft().size(), group.craft.size(), "every craft")
		assert_eq(rams, [] as Array[String], "%s: nobody touches another" % id)
		_check_points(String(id))
		assert_eq(_points.size(), 1, "%s: its largest hull opens for them all" % id)
		seen.append(_as_text())
		gut.p("%s, %d threads: %s" % [id, threads, seen[-1]])
		main.free()
	assert_eq(seen[1], seen[0], "the same with 1 and 6 threads")


# `data` where it stands: one of the sandbox's, or a file's contents.
func _placed(data: Dictionary) -> FleetGroup:
	if not data.has("id"):
		return _add(data, FleetData.PLACED, AT)
	return spawner.add({"fleet": data, "faction": data["faction"], "arrive": FleetData.PLACED, "at": main.world.to_universe(AT),
			"forward": Vector3.FORWARD, "helm": &"free", "closing": false})


# Sends `data` away and waits for the last of it to be gone, or for `stay` warships to be left.
func _leaves(what: String, data: Dictionary, points: int, stay: int = 0) -> void:
	var seen: Array[String] = []
	await _warm_up()
	for threads: int in [1, 6]:
		await _begin(threads)
		var group: FleetGroup = _placed(data)
		await _fly(3.0)
		_watch(group)
		var rams: Array[String] = _count_rams()
		var craft: int = group.live_craft().size()
		_from_s = SimClock.now()
		assert_eq(spawner.leave(group), "")
		await _fly(120.0, func() -> bool: return group.live_capitals().size() <= stay and (stay > 0 or _craft_here(group) == 0))
		assert_eq(group.live_capitals().size(), stay, "%s: %s" % [what, group.describe()])
		assert_eq(CapitalBrains.of(main.world).gone, (data["capitals"] as Array).size() - stay, "%s: through, not lost" % what)
		if stay == 0:
			assert_eq(_craft_here(group), 0, "%s: %d loose craft after them, or to the gate" % [what, craft])
		await _fly(12.0)
		assert_eq(rams, [] as Array[String], "%s: nobody touches another" % what)
		_check_points(what)
		assert_eq(_points.size(), points, "%s: its points" % what)
		_check_apart(what)
		seen.append(_as_text())
		gut.p("%s leaves, %d threads: %s" % [what, threads, seen[-1]])
		main.free()
	assert_eq(seen[1], seen[0], "the same with 1 and 6 threads")


# Its loose craft that are not on a way out: one that no point had time for flies to the gate, far off.
func _craft_here(group: FleetGroup) -> int:
	var gate: Jumpgate = main.services.gates.gate()
	return group.live_craft().filter(func(c: Combatant) -> bool: return gate.traffic.ticket_of(c.ship) == null).size()


# No funnel reaches into another point's funnel.
func _check_apart(what: String) -> void:
	var all: Array[Dictionary] = _points.values()
	for i: int in all.size():
		for j: int in range(i + 1, all.size()):
			var fit: VortexFit = all[i]["fit"]
			var other: VortexFit = all[j]["fit"]
			var into: Transform3D = (all[i]["frame"] as Transform3D).affine_inverse() * (all[j]["frame"] as Transform3D)
			for z: int in 11:
				var r: float = VortexTransit.radius_share_at(z / 10.0) * other.mouth_radius_m
				for k: int in 12:
					var at: Vector3 = into * Vector3(cos(TAU * k / 12.0) * r, sin(TAU * k / 12.0) * r, z / 10.0 * other.depth_m)
					assert_false(VortexHazard.inside(fit, at), "%s: points %d and %d stand clear" % [what, i, j])


func test_a_fleet_with_one_large_ship_leaves_by_its_point() -> void:
	await _leaves("one large ship", ONE_LARGE, 1)


func test_the_sharlin_and_its_wings_leave() -> void:
	await _leaves("minbari_guard", FleetData.load_fleet(&"minbari_guard"), 1)


# The largest ship's point takes everybody.
func test_a_fleet_with_several_large_ships_leaves(p: Array = use_parameters([[&"ea_line", 1], [&"ea_picket", 1], [&"centauri_squadron", 1],
		[&"raider_band", 1], [&"brakiri_convoy", 1]])) -> void:
	await _leaves(String(p[0]), FleetData.load_fleet(p[0]), p[1])


func test_two_ships_too_far_apart_to_go_in_together_open_a_point_each() -> void:
	await _leaves("two far apart", {"capitals": [{"type": "ea_hyperion", "offset": [0, 0, 0], "fighters": 0},
			{"type": "ea_hyperion", "offset": [6000, 0, 0], "fighters": 0}]}, 2)


func test_a_ship_too_far_off_is_not_waited_for() -> void:
	await _leaves("one far off", {"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0},
			{"type": "ea_nova", "offset": [9000, 0, 0], "fighters": 0}]}, 1, 1)


func test_with_its_opener_lost_a_fleet_goes_to_another_point() -> void:
	await _begin(1)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0},
			{"type": "ea_nova", "offset": [900, 0, 1800], "fighters": 0}, {"type": "ea_hyperion", "offset": [1800, 0, 400], "fighters": 0}]}, FleetData.PLACED, AT)
	await _fly(3.0)
	_watch(group)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	spawner.leave(group)
	await _fly(60.0, func() -> bool: return brains.withdrawing_via(group.capitals[0]) == CapitalWithdraw.VIA_OWN_POINT)
	await _fly(4.5)
	# The Omega's magazine goes up seconds later: near as they fly, the blast would take the others' engines.
	group.capitals[1].damageable.invulnerable = true
	group.capitals[2].damageable.invulnerable = true
	DebugConsole.flags.invulnerable = false
	group.capitals[0].damageable.kill(HitInfo.CAUSE_VORTEX)
	DebugConsole.flags.invulnerable = true
	await _fly(200.0, func() -> bool: return brains.gone >= 2)
	assert_eq(brains.gone, 2, "the Nova left through the Hyperion's point: %s" % group.describe())
	assert_eq(_destroyed.size(), 1, "only the opener is lost")
