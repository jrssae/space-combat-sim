extends GateQueueCase
## A jumpgate's four arms in the real main scene: pilots, wings, freighters and big ships whose way leads through them go round, and
## the way through the mouth stays as it is.

const DEPTH_M: float = 600.0  # the middle of an arm
const TOP: Vector3 = Vector3(0.0, 800.0, DEPTH_M)
const LEFT: Vector3 = Vector3(-1240.0, 0.0, DEPTH_M)
const BOTTOM: Vector3 = Vector3(0.0, -800.0, DEPTH_M)
const RIGHT: Vector3 = Vector3(1240.0, 0.0, DEPTH_M)

var probe: GateArmsProbe = null
# Who crosses: label -> [body, the end of its way, the way's direction], gate frame.
var _ways: Dictionary = {}
var _past: Dictionary = {}
# The least distance between two of them so far, m.
var _least_m: float = INF
var _backup: Variant = null


# A slow file: runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	super()
	_ways = {}
	_past = {}
	_least_m = INF
	_backup = Settings.get_value(&"perf_threads")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _backup)


# The gate alone with its ships, the player well off to the side.
func _open_sky() -> void:
	await _start(&"isa_whitestar", Vector3(0.0, 9000.0, -3000.0))
	probe = GateArmsProbe.new(gate)


# A pilot of `type` whose way leads from `off` this side of `through` to `off` beyond it, gate frame, `aside` off that line.
func _crosser(label: String, type: StringName, through: Vector3, off: Vector3, mps: float, aside: Vector3 = Vector3.ZERO) -> Ship:
	var from: Vector3 = gate.global_transform * (through - off + aside)
	var way: Vector3 = gate.global_basis * (off * 2.0)
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/%s.tres" % type) as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: label,
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	main.world.spawn(c.ship, main.world.to_universe(from), Basis.looking_at(way.normalized(), gate.global_basis * Vector3(0.6, 0.6, 0.6)))
	c.ship.linear_velocity = main.world.rest_velocity() + way.normalized() * mps
	c.ship.tier_exempt = true
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
			"patrol": {"cruise_mps": mps, "waypoints": [[way.x, way.y, way.z], [3.0 * way.x, 3.0 * way.y, 3.0 * way.z]]}},
			main.world.to_universe(from), hash(label))
	assert_true(made["ok"], made["error"])
	c.driver.brain = made["brain"]
	_ways[label] = [c.ship, through + aside, off.normalized()]
	return c.ship


# A big ship told to fly on along its nose, its way through `through`.
func _passer(label: String, type: StringName, through: Vector3, off: Vector3, mps: float) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var nose: Vector3 = (gate.global_basis * off).normalized()
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, label, rest + nose * mps)
	cap.tier_exempt = true
	main.world.spawn(cap, main.world.to_universe(gate.global_transform * (through - off)), Basis.looking_at(nose, gate.global_basis * Vector3(0.6, 0.6, 0.6)))
	cap.set_course(nose, rest + nose * mps)
	_ways[label] = [cap, through, off.normalized()]
	return cap


# Flies until everybody is well past the arm it was bound for, `seconds` at most.
func _fly_past(seconds: float) -> void:
	await _fly(seconds, func() -> bool:
		for label: String in _ways:
			var body := _ways[label][0] as CollisionObject3D
			probe.look(label, body)
			if (gate.local_of(body.global_position) - (_ways[label][1] as Vector3)).dot(_ways[label][2]) > 1200.0:
				_past[label] = true
			for other: String in _ways:
				if other != label:
					_least_m = minf(_least_m, body.global_position.distance_to((_ways[other][0] as Node3D).global_position))
		return _past.size() == _ways.size())
	assert_eq(probe.hits, {}, "nobody touches an arm")
	assert_gt(probe.looked, 0, "they came near the gate")
	for label: String in _ways:
		assert_has(_past, label, "%s got past the arms: %s" % [label, gate.local_of((_ways[label][0] as Node3D).global_position).round()])


func test_the_core_knows_every_gate_there_is() -> void:
	await _open_sky()
	var core: Object = SimCore.for_tree(get_tree()).core
	assert_eq(int(core.gate_count()), get_tree().get_nodes_in_group(Jumpgate.GROUP).size())
	var other: Jumpgate = Jumpgate.create("Second Gate")
	main.world.spawn(other, main.world.to_universe(gate.global_position + Vector3(0.0, 60000.0, 0.0)), Basis.IDENTITY)
	var before: int = int(core.gate_count())
	await _ticks(3)
	assert_eq(int(core.gate_count()), before + 1)
	other.queue_free()
	await _ticks(3)
	assert_eq(int(core.gate_count()), before)


func test_an_arm_is_as_big_as_its_shapes() -> void:
	await _open_sky()
	var arms: Array[HitShape] = GateArms.volumes(gate)
	assert_eq(arms.size(), 4)
	for shape: Node in gate.collision_body.get_children():
		var part := shape as CollisionShape3D
		var half: Vector3 = (part.shape as BoxShape3D).size * 0.5
		var inside: int = 0
		for arm: HitShape in arms:
			var all: bool = true
			for corner: Vector3 in [half, -half, Vector3(half.x, -half.y, half.z), Vector3(-half.x, half.y, -half.z)]:
				all = all and arm.contains(part.transform * corner, 0.1)
			inside += 1 if all else 0
		assert_eq(inside, 1, String(part.name))
	for arm: HitShape in arms:
		assert_false(arm.contains(Vector3(0.0, 0.0, DEPTH_M), 600.0), "the way through the mouth is free")


func test_small_craft_and_freighters_go_round_the_arms() -> void:
	await _open_sky()
	_crosser("starfury", &"starfury_aurora", TOP, Vector3(3000.0, 0.0, 0.0), 120.0)
	_crosser("raider", &"raider_delta_v", BOTTOM, Vector3(0.0, 0.0, -3500.0), 150.0)
	_crosser("skylark", &"skylark_transport", LEFT, Vector3(0.0, 2500.0, 0.0), 60.0)
	_crosser("freighter", &"saturn_4_transport", RIGHT, Vector3(0.0, -2500.0, 0.0), 50.0)
	await _fly_past(150.0)


func test_a_wing_goes_round_an_arm_together() -> void:
	await _open_sky()
	for k: int in 4:
		_crosser("wing %d" % k, &"starfury_aurora", LEFT, Vector3(0.0, -3000.0, 0.0), 140.0, Vector3(0.0, -60.0 * (k % 2), 70.0 * (k - 1.5)))
	await _fly_past(90.0)
	assert_gt(_least_m, 20.0, "and not into each other")


func test_big_ships_that_pass_go_round_the_arms() -> void:
	await _open_sky()
	_passer("omega", &"ea_omega", TOP, Vector3(-9000.0, 0.0, 0.0), 90.0)
	_passer("hyperion", &"ea_hyperion", BOTTOM, Vector3(9000.0, 0.0, 0.0), 90.0)
	await _fly_past(420.0)


func test_ships_from_behind_the_gate_still_go_in_through_the_mouth() -> void:
	await _open_sky()
	_freighter("behind", Vector3(1300.0, 100.0, 2600.0), 0.0)
	_freighter("beside", Vector3(-2600.0, 0.0, 500.0), 0.0)
	_capital("nova", &"ea_nova", Vector3(300.0, 300.0, -5500.0), 20.0)
	await _fly(600.0, func() -> bool:
		for label: String in bodies:
			if is_instance_valid(bodies[label]):
				probe.look(label, bodies[label] as CollisionObject3D)
		return crossed.size() >= 3 and bodies.size() <= 1)
	assert_eq(probe.hits, {})
	assert_eq(lost, PackedStringArray())
	for label: String in ["behind", "beside", "nova"]:
		assert_has(crossed, label)


func test_the_way_round_is_the_same_with_one_thread_and_with_six() -> void:
	var one: PackedStringArray = await _trace(1)
	var six: PackedStringArray = await _trace(6)
	assert_eq(one.size(), six.size())
	assert_gt(one.size(), 60)
	for i: int in mini(one.size(), six.size()):
		if one[i] != six[i]:
			assert_eq(six[i], one[i], "sample %d" % i)
			return


# Where everybody is, twice a second.
func _trace(threads: int) -> PackedStringArray:
	bodies = {}
	_ways = {}
	Settings.set_value(&"perf_threads", threads)
	await _open_sky()
	for k: int in 4:
		_crosser("wing %d" % k, &"starfury_aurora", TOP, Vector3(3000.0, 0.0, 0.0), 140.0, Vector3(0.0, -60.0 * (k % 2), 70.0 * (k - 1.5)))
	_crosser("freighter", &"saturn_4_transport", RIGHT, Vector3(0.0, -1500.0, 0.0), 50.0)
	_passer("omega", &"ea_omega", BOTTOM, Vector3(-4000.0, 0.0, 0.0), 90.0)
	var out: PackedStringArray = []
	var tick: Array[int] = [0]
	await _fly(40.0, func() -> bool:
		if tick[0] % 30 == 0:
			var line: PackedStringArray = []
			for label: String in _ways:
				line.append("%s %s" % [label, gate.local_of((_ways[label][0] as Node3D).global_position).snappedf(0.01)])
			out.append(" | ".join(line))
		tick[0] += 1
		return tick[0] > 2400)
	main.queue_free()
	await _ticks(3)
	return out

