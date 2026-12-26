extends TestSteps
## The capital the player flies calls its jump, on the real main scene: its fighters follow it whatever their orders and however far out,
## through its own point, which waits for them, and through a gate; an ally free to go comes along through the point and back beside
## the ship. A call can be called off, or cut short.

const SPEED_UP: float = 8.0
const Stage = OwnJumpPoint.Stage

var main: Main = null
var cap: CapitalShip = null
var jump: OwnJumpPoint = null
var _kills: Array[StringName] = []


@warning_ignore("untyped_declaration")
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


# Free flight in `type`, 30 km off the station and its traffic, or `at` a place before the gate.
func _start(type: StringName, at_gate: Vector3 = Vector3.INF) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 0
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	var gate: Jumpgate = main.gates.gate()
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0) if at_gate == Vector3.INF
			else Transform3D(Basis.looking_at(gate.global_basis * gate.departure_forward, gate.global_basis.y), gate.global_transform * at_gate))
	await _ticks(3)
	cap = (main.ship as FlownCapital).capital
	jump = main.own_ship.jump
	_kills.clear()


func _fly(seconds: float, done: Callable) -> bool:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not bool(done.call()):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	return bool(done.call())


# The first wing out under `order`, its deaths noted.
func _wing_out(order: String) -> int:
	assert_true(_exec("shipcmd wings %s 1" % order).ok)
	assert_true(await _fly(150.0, func() -> bool: return not cap.hangar.is_launching()), "launched")
	for entry: Dictionary in cap.hangar.craft_out():
		(entry["combatant"] as Combatant).damageable.destroyed.connect(func(info: HitInfo) -> void: _kills.append(info.cause))
	return cap.hangar.out_count()


# Every fighter `off` from where it is, World.
func _send_off(off: Vector3) -> void:
	for entry: Dictionary in cap.hangar.craft_out():
		var craft: Ship = entry["ship"]
		craft.reset_to(Transform3D(craft.global_basis, craft.global_position + off))
	await _ticks(2)


func _order() -> StringName:
	return cap.hangar.wings.state(0)["order"]


func _reached(stage: OwnJumpPoint.Stage) -> Callable:
	return func() -> bool: return jump.stage == stage


func test_fighters_far_out_are_waited_for_and_come_along() -> void:
	await _start(&"ea_omega")
	var out: int = await _wing_out("will")
	await _send_off(cap.global_basis * Vector3(6000.0, 0.0, 3000.0))
	assert_true(_exec("shipcmd jump open").ok)
	assert_eq([jump.stage, main.controls_locked(), jump.point], [Stage.CALLED, false, null], "called: it waits with its point")
	assert_eq(_order(), &"form")
	assert_string_starts_with(_row()["state"], "CALLED")
	assert_string_contains(main.capital_orders.last_line.to_lower(), "follow")
	assert_string_starts_with(str(DebugConsole.registry.read("own_ship.jump")["value"]), "called, ")
	assert_true(await _fly(90.0, _reached(Stage.GOING)), "all close: it opens and goes in")
	assert_true(await _fly(90.0, _reached(Stage.ARRIVING)))
	assert_eq([jump.came_along, jump.stayed], [out, 0])
	assert_true(await _fly(60.0, _reached(Stage.SHUT)))
	assert_eq([_order(), _kills], [&"will", [] as Array[StringName]], "their orders are back")
	assert_push_error_count(0)


func _row() -> Dictionary:
	for row: Dictionary in main._build_hud_input().ship_rows:
		if row["label"] == "JUMP POINT":
			return row
	return {}


func test_the_call_is_called_off_or_cut_short() -> void:
	await _start(&"ea_omega")
	await _wing_out("will")
	await _send_off(cap.global_basis * Vector3(9000.0, 0.0, 3000.0))
	assert_true(_exec("shipcmd jump open").ok)
	await _ticks(10)
	assert_true(_exec("shipcmd jump close").ok)
	assert_eq([jump.stage, _order(), cap.jump_drive.is_ready(SimClock.now())], [Stage.SHUT, &"will", true], "the drive keeps its charge")
	assert_true(_exec("shipcmd jump open").ok)
	assert_eq(jump.stage, Stage.CALLED)
	assert_true(_exec("shipcmd jump open").ok)
	assert_eq(jump.stage, Stage.GOING, "asked again it opens at once")
	assert_true(await _fly(150.0, _reached(Stage.SHUT)))
	assert_eq(jump.came_along + jump.stayed, cap.hangar.out_count())
	assert_eq(_kills, [] as Array[StringName], "one too late stays, unhurt")


func test_a_free_ally_comes_along_and_back() -> void:
	await _start(&"ea_omega")
	var ally: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "ALLY", main.world.rest_velocity())
	var enemy_free: Transform3D = cap.global_transform * Transform3D(Basis.IDENTITY, Vector3(-1500.0, -150.0, 600.0))
	main.world.spawn(ally, main.world.to_universe(enemy_free.origin), enemy_free.basis)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _ticks(5)
	assert_true(_exec("shipcmd jump open").ok)
	assert_true(brains.calls.follows(ally), brains.calls.describe())
	assert_true(await _fly(90.0, _reached(Stage.HOLD)), "through")
	assert_true(await _fly(60.0, _reached(Stage.ARRIVING)), "out again")
	assert_eq(brains.gone, 1, "the ally was through before it: %s" % jump.stage)
	assert_true(FleetGroup.is_in_play(ally))
	assert_true(await _fly(60.0, _reached(Stage.SHUT)))
	assert_true(await _fly(60.0, func() -> bool: return jump._pool.open_count() == 0))
	await _fly(30.0, func() -> bool: return false)  # it stays beside the ship, and does not turn back for the way out it had
	assert_false(JumpCapability.is_destroyed(ally) or JumpCapability.is_destroyed(cap))
	assert_lt(ally.global_position.distance_to(cap.global_position), 4000.0, "it is out beside the ship")
	assert_false(bool(brains.brain_state(ally)["held"]) or brains.calls.follows(ally), "under its own brain again")
	assert_push_error_count(0)


func test_a_respawn_brings_the_ally_back_too() -> void:
	await _start(&"ea_omega")
	var ally: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "ALLY", main.world.rest_velocity())
	var place: Transform3D = cap.global_transform * Transform3D(Basis.IDENTITY, Vector3(-1500.0, -150.0, 600.0))
	main.world.spawn(ally, main.world.to_universe(place.origin), place.basis)
	await _ticks(5)
	assert_true(_exec("shipcmd jump open").ok)
	assert_true(await _fly(90.0, _reached(Stage.AWAY)))
	assert_false(FleetGroup.is_in_play(ally))
	main.respawn()
	await _ticks(5)
	assert_eq(jump.stage, Stage.SHUT)
	assert_true(FleetGroup.is_in_play(ally), "nobody stays hidden")
	assert_eq(jump.call.escort.away.size(), 0)
	assert_false(bool(CapitalBrains.of(main.world).brain_state(ally)["held"]), "and its brain has the helm again")


func test_a_carriers_fighters_follow_it_through_the_gate_under_any_order() -> void:
	await _start(&"ea_hyperion", Vector3(40.0, 0.0, -1500.0))
	var out: int = await _wing_out("will")
	assert_gt(out, 0)
	assert_true(main.ship.targeting.select_id(main.gates.gate().targetable.get_instance_id()))
	assert_eq(main.gates.start_jump(), "")
	assert_eq(_order(), &"form", "called up")
	assert_string_contains(main.capital_orders.last_line.to_lower(), "follow")
	var crew: GateCrewJump = main.gates.wing_jump.crew
	var most: Array[int] = [0]
	assert_true(await _fly(240.0, func() -> bool:
		most[0] = maxi(most[0], crew.wing.away.size())
		return not main.gates.jump.is_active()))
	assert_eq([main.gates.jump.completed, most[0]], [1, out], "they went along: %s" % main.gates.jump.ended_why)
	assert_eq([_order(), cap.hangar.out_count(), _kills], [&"will", out, [] as Array[StringName]])
	for entry: Dictionary in cap.hangar.craft_out():
		assert_true((entry["ship"] as Ship).visible)
		assert_false(Jumpgate.pilot_of(entry["ship"]).in_passage)


# The respawn cuts the jump off with an ally, or the first fighter, in the funnel: it is out here again, and flies.
func test_a_respawn_forgets_nobody_in_the_funnel(who: String = use_parameters(["ally", "fighter"])) -> void:
	await _start(&"ea_omega")
	var in_funnel: Array[RigidBody3D] = []
	if who == "ally":
		var place: Transform3D = cap.global_transform * Transform3D(Basis.IDENTITY, Vector3(-1500.0, -150.0, 600.0))
		in_funnel.append(CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "ALLY", main.world.rest_velocity()))
		main.world.spawn(in_funnel[0], main.world.to_universe(place.origin), place.basis)
		await _ticks(5)
	else:
		await _wing_out("will")
		in_funnel.assign(cap.hangar.craft_out().map(func(entry: Dictionary) -> Ship: return entry["ship"]))
	var said: ConsoleResult = _exec("shipcmd jump open")
	assert_true(said.ok, said.error)
	var transits: VortexTransits = VortexTransits.attach(main.world)
	assert_true(await _fly(120.0, func() -> bool: return in_funnel.any(transits.is_passing)), "one is in the funnel")
	main.respawn()
	await _fly(20.0, func() -> bool: return false)
	assert_eq(jump.stage, Stage.SHUT)
	for body: RigidBody3D in in_funnel:
		assert_true((body.visible or body.has_meta(TierDirector.TIER_META)) and body.collision_layer != 0, "%s is here" % body.name)
		var driver: AiPilotDriver = Jumpgate.pilot_of(body)
		assert_false(driver != null and driver.in_passage, "its pilot flies it")
	assert_push_error_count(0)
	assert_engine_error_count(0)


# The ship they followed is lost while they are away: they come back by themselves.
func test_allies_whose_leader_is_lost_come_back() -> void:
	await _start(&"ea_omega")
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var allies: Array[CapitalShip] = []
	for k: int in 2:
		var ally: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "ALLY %d" % k, main.world.rest_velocity())
		var place: Transform3D = cap.global_transform * Transform3D(Basis.IDENTITY, Vector3([-9000.0, 9000.0][k], 0.0, 0.0))
		main.world.spawn(ally, main.world.to_universe(place.origin), place.basis)
		allies.append(ally)
	await _ticks(5)
	assert_true(_exec("shipcmd jump open").ok)
	assert_true(await _fly(150.0, func() -> bool: return allies.all(func(ally: CapitalShip) -> bool: return not FleetGroup.is_in_play(ally))), "both are through")
	DebugConsole.flags.invulnerable = false
	assert_true(cap.damageable.kill())
	for ally: CapitalShip in allies:
		ally.jump_drive.charge()
	assert_true(await _fly(60.0, func() -> bool: return allies.all(FleetGroup.is_in_play)), "both are back")
	for ally: CapitalShip in allies:
		assert_false(JumpCapability.is_destroyed(ally))
		assert_false(brains.calls.follows(ally))


func test_an_ally_with_no_lane_goes_by_its_own_point_and_comes_out_behind_the_ship() -> void:
	await _start(&"ea_omega")
	var ally: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "ALLY", main.world.rest_velocity())
	var place: Transform3D = cap.global_transform * Transform3D(Basis.IDENTITY, Vector3(-9000.0, 0.0, 0.0))
	main.world.spawn(ally, main.world.to_universe(place.origin), place.basis)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _ticks(5)
	assert_true(_exec("shipcmd jump open").ok)
	assert_true(await _fly(90.0, func() -> bool: return brains.withdrawing_via(ally) == CapitalWithdraw.VIA_OWN_POINT), "it opens its own")
	assert_true(await _fly(90.0, func() -> bool: return not FleetGroup.is_in_play(ally)), "and is through")
	assert_true(await _fly(120.0, _reached(Stage.SHUT)), "the ship is out again: %s" % jump.stage)
	assert_true(await _fly(200.0, func() -> bool: return FleetGroup.is_in_play(ally)), "the ally follows once its drive is charged")
	await _fly(60.0, func() -> bool: return false)
	assert_false(JumpCapability.is_destroyed(ally) or JumpCapability.is_destroyed(cap))
	assert_lt(ally.global_position.distance_to(cap.global_position), 12000.0, "behind the ship")
	assert_false(bool(brains.brain_state(ally)["held"]) or brains.calls.follows(ally), "under its own brain again")
	assert_push_error_count(0)
