extends TestSteps
## A civilian ship that raiders have stopped, and the construction tender, in free flight: she drifts and lets the autopilot take hold,
## she can be welded whole whether her crew lives or not, and with her crew lost she is towed to Babylon 5.

const TENDER: StringName = &"ea_construction_tender"
const SPEED_UP: float = 8.0
const DRIFT := Vector3(20.0, 5.0, -50.0)

var main: Main = null
var source: FakeInputSource = null
var rule: StoppedShips = null
var grapple: TenderGrapple = null
var _engine: Array = []


func before_each() -> void:
	get_tree().paused = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	add_child_autofree(JoltPace.new())
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.player_ship = TENDER
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	rule = main.services.stopped_ships
	rule.set_physics_process(false)  # the tests say when it looks
	grapple = main.services.welder.grapple
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(int(_engine[2]), roundi(2.0 * SPEED_UP))


func after_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = false
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]
	Factions.reset()


# A civilian of `type` at `at` (World), under way by her own pilot, then hurt and with her engines shot out; `spin` is how she turns
# then. `lost`: raiders have held her too long.
func _stopped(type: StringName, lost: bool, at: Vector3, spin: Vector3 = Vector3.ZERO) -> RigidBody3D:
	var body: RigidBody3D = null
	var place: UniversePos = main.world.to_universe(at)
	main.ship.reset_to(Transform3D(Basis.IDENTITY, at + Vector3(0.0, 1500.0, 0.0)))  # near enough to have her in full
	await _ticks(5)  # and the origin comes with him
	at = main.world.universe_to_local(place)
	if ShipCatalog.is_capital(type):
		var cap: CapitalShip = CapitalShip.create(type, &"earth_alliance", "PREY", DRIFT)
		main.world.spawn(cap, main.world.to_universe(at))
		await _ticks(5)
		body = cap
		var aft: CapitalSection = cap.damage.sections[cap.damage.engines.values()[0].section]
		cap.damageable.hull.apply(cap.damage.hit_part(aft.name, 0.05 * aft.max_hp))
	else:
		main.ships.prepare(type, 1)
		var made: Dictionary = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), main.world.to_universe(at), 3)
		var c: Combatant = main.ships.acquire("PREY", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity() + DRIFT, made["brain"] as PilotBrain, type)
		body = c.ship
		await _ticks(10)
		c.damageable.hull.apply(0.2 * c.damageable.hull.max_hp)
	assert_false(StoppedShips.cannot_move(body))
	_shoot_out_engines(body)
	await _ticks(3)
	body.linear_velocity = main.world.rest_velocity() + DRIFT
	body.angular_velocity = spin
	rule.check(0.5)
	assert_eq(StoppedShips.word_of(body), "DISABLED")
	if lost:
		main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
		var raider: Combatant = main.ships.acquire("RAIDER", main.world.to_universe(at + Vector3(0.0, 3000.0, 0.0)), Basis.IDENTITY, body.linear_velocity)
		rule.check(float(rule.rules["lost_after_s"]) + 1.0)
		main.ships.release(raider)
		assert_true(StoppedShips.is_given_up(body))
		assert_eq(StoppedShips.word_of(body), "ADRIFT")
	return body


func _shoot_out_engines(body: RigidBody3D) -> void:
	if body is CapitalShip:
		for engine: String in (body as CapitalShip).damage.engines:
			(body as CapitalShip).damage.hit_part("engine:" + engine, 1.0e5)
	else:
		_parts(body).engine_hp = 0.0
		_parts(body).tell()


func _parts(body: RigidBody3D) -> CraftParts:
	return main.ships.combatant_of(body).parts


# The tender `gap_m` off her hull on the side `out` (her frame), its nose on her, going her way.
func _come_up(body: RigidBody3D, out: Vector3, gap_m: float) -> void:
	var away: Vector3 = body.global_basis * out
	var found: WeldWork = WeldWork.nearest_on(body, body.global_position + away * 2000.0)
	var on_hull: Vector3 = found.piece.global_transform * found.point
	var basis := Basis.looking_at(-away, body.global_basis.y if absf(out.y) < 0.9 else body.global_basis.z)
	main.ship.reset_to(Transform3D(basis, on_hull + away * gap_m - basis * (WeldWork.tool_of(TENDER) as Vector3)))
	main.ship.linear_velocity = body.linear_velocity
	await _ticks(20)


# Sets off for her by the autopilot; the seconds until it has hold.
func _take_hold(limit_s: float) -> float:
	assert_eq(grapple.offered(), AutopilotAbort.GRAPPLE)
	assert_eq(grapple.start(), "")
	var ticks: int = 0
	while grapple.state == TenderGrapple.State.APPROACH and ticks < limit_s * 60.0:
		await _ticks(1)
		ticks += 1
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	return ticks / 60.0


# Welds what the tool is at until nothing is left there; `held`: the tender holds on after it, as on a ship without a crew.
func _weld(body: RigidBody3D, held: bool = true) -> void:
	source.hold(InputAdapter.FIRE)
	for i: int in 600:
		await _ticks(30)
		if not main.services.welder.mending:
			break
	source.release(InputAdapter.FIRE)
	if held:
		assert_eq(grapple.state_text(), "grappled", "she holds still for it: %s" % grapple.notice)
	rule.check(0.5)
	await _ticks(20)


func _velocity(body: RigidBody3D) -> Vector3:
	return body.linear_velocity - main.world.rest_velocity()


func _ready_far(body: RigidBody3D) -> float:
	return body.global_position.distance_to(main.ship.global_position)


func _said() -> String:
	return main.mission.api.dialog.current.text if main.mission != null and main.mission.api != null and main.mission.api.dialog.current != null else ""


# The tender is built from a Starfury's parts: it flies as one with 30% less of everything.
func test_the_tender_has_seven_tenths_of_an_auroras_flight() -> void:
	main.ships.prepare(&"starfury_aurora", 1)
	var at: UniversePos = main.world.to_universe(main.ship.global_position + Vector3(0.0, 3000.0, 0.0))
	var aurora: Ship = main.ships.acquire("AURORA", at, Basis.IDENTITY, Vector3.ZERO, null, &"starfury_aurora").ship
	var ours: ShipCapability = main.ship.capability()
	var hers: ShipCapability = aurora.capability()
	var pairs: Dictionary = {"main": [ours.a_main, hers.a_main], "retro": [ours.a_retro, hers.a_retro], "side": [ours.a_rcs.x, hers.a_rcs.x],
			"up": [ours.a_rcs.y, hers.a_rcs.y], "top speed": [main.ship.spec.assist_speed_max_mps, aurora.spec.assist_speed_max_mps],
			"assist": [main.ship.spec.assist_gain_k, aurora.spec.assist_gain_k], "brake": [main.ship.spec.brake_gain_k, aurora.spec.brake_gain_k]}
	for axis: int in 3:
		pairs["rate %d" % axis] = [ours.rate_max_rad[axis], hers.rate_max_rad[axis]]
		pairs["turn %d" % axis] = [ours.alpha_max_rad[axis], hers.alpha_max_rad[axis]]
	for what: String in pairs:
		assert_almost_eq(float(pairs[what][0]) / float(pairs[what][1]), 0.7, 0.02, what)


# --- she cannot move ---------------------------------------------------------------------------------------------------


func test_a_stopped_ship_drifts_and_the_autopilot_takes_hold_of_her(type: StringName = use_parameters(
		[&"ea_shuttle", &"saturn_3_freighter", &"saturn_8_transport", &"ea_asimov"])) -> void:
	for lost: bool in [false, true]:
		var spin := Vector3(0.0, 0.03, 0.01) if type != &"ea_asimov" else Vector3.ZERO
		var body: RigidBody3D = await _stopped(type, lost, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0), spin)
		await _come_up(body, Vector3.RIGHT, 80.0)
		var took_s: float = await _take_hold(150.0)
		gut.p("%s, %s: held after %.0f s" % [type, "given up" if lost else "her crew aboard", took_s])
		assert_lt(_velocity(body).distance_to(DRIFT), 0.5, "%s drifts on as she was: %s" % [type, _velocity(body)])
		assert_lt(body.angular_velocity.distance_to(spin), 0.005, "and turns on: %s" % body.angular_velocity)
		grapple.end()
		await _ticks(30)
		assert_lt(_velocity(body).distance_to(DRIFT), 0.5, "let go, she still does")
		_remove(body)
		await _ticks(5)


# A shuttle may be turning as hard as she can when her drive goes, and a rammed ship faster yet.
func test_the_autopilot_takes_hold_of_a_ship_that_spins(type: StringName = use_parameters([&"ea_shuttle", &"saturn_3_freighter"])) -> void:
	for spin: Vector3 in [Vector3(0.0, 0.2, 0.0), Vector3(0.0, 0.5, 0.0), Vector3(0.4, 0.5, 0.5)]:
		var body: RigidBody3D = await _stopped(type, true, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0), spin)
		await _come_up(body, Vector3.RIGHT, 80.0)
		var hull_hp: float = main.services.combatant.damageable.hull.hp
		var took_s: float = await _take_hold(60.0)
		gut.p("%s, turning %.0f deg/s: held after %.0f s" % [type, rad_to_deg(spin.length()), took_s])
		assert_eq(main.services.combatant.damageable.hull.hp, hull_hp, "without a knock")
		grapple.end()
		_remove(body)
		await _ticks(5)


func _remove(body: RigidBody3D) -> void:
	if body is CapitalShip:
		FleetRelease.free_ship(body as CapitalShip)
	else:
		main.ships.release(main.ships.combatant_of(body))


# --- mended with her crew aboard ---------------------------------------------------------------------------------------


func test_with_her_crew_aboard_she_is_welded_never_towed_and_flies_on_once_whole(type: StringName = use_parameters(
		[&"ea_shuttle", &"saturn_3_freighter"])) -> void:
	var body: RigidBody3D = await _stopped(type, false, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0))
	await _come_up(body, Vector3.RIGHT, 30.0)
	await _take_hold(60.0)
	assert_false(grapple.is_towing())
	assert_null(grapple.lead(), "disabled, she takes no command of the tender's pilot")
	var push := FlightCommand.new()
	push.main_left = 1.0
	grapple.step_player(0.0, push)
	assert_eq(main.services.welder.prompt(), "NO TOW: HER CREW IS ABOARD")
	_parts(body).mend_engines(0.5)  # her crew gets the drive going meanwhile
	await _ticks(30)
	assert_eq([grapple.state, grapple.is_towing()], [TenderGrapple.State.GRAPPLED, false], "still held for the welder")
	await _weld(body, false)
	assert_true(_parts(body).is_whole())
	assert_eq(StoppedShips.word_of(body), "")
	await _ticks(3)
	assert_eq(grapple.state, TenderGrapple.State.NONE, "nothing is left to weld: the tender lets go by itself")
	assert_eq(grapple.notice, "GRAPPLE RELEASED: HER CREW FLIES HER")
	assert_eq(grapple.offered(), &"", "and is not offered her again")
	assert_has((rule.rules["mended_lines"] as Array).map(func(line: String) -> String: return line.format({"NAME": "PREY"})), rule.last_line)
	var route := Route.new()
	route.add(main.world.to_universe(body.global_position + Vector3(0.0, 0.0, -9000.0)))
	BehaviourFollowPath.attach(main.ships.combatant_of(body).driver.brain as AiPilot, route)
	await _ticks(1500)
	assert_gt(_ready_far(body), 100.0, "she goes on her way")
	assert_almost_eq(main.combatant.damageable.hull.fraction(), 1.0, 0.001, "past the tender, not through it")


# In tow, and then somebody is aboard again: the tender lets go of her at once.
func test_a_ship_in_tow_that_has_a_crew_again_is_let_go() -> void:
	var body: RigidBody3D = await _in_tow(&"saturn_3_freighter", Vector3(0.0, 6000.0, -9000.0))
	assert_true(grapple.is_towing())
	rule._set_crew_lost(body, false)
	await _ticks(3)
	assert_eq(grapple.state, TenderGrapple.State.NONE)
	assert_eq(grapple.notice, "GRAPPLE RELEASED: HER CREW FLIES HER")
	assert_false(StoppedShips.can_be_towed(body))
	assert_eq(StoppedShips.word_of(body), "")


# --- mended with her crew lost -----------------------------------------------------------------------------------------


func test_a_given_up_ship_is_mended_and_lies_there_for_the_tow() -> void:
	var told: Array[Targetable] = []
	rule.mended.connect(func(marker: Targetable) -> void: told.append(marker))
	var body: RigidBody3D = await _stopped(&"saturn_3_freighter", true, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0))
	await _come_up(body, Vector3.RIGHT, 30.0)
	await _take_hold(60.0)
	await _weld(body)
	assert_true(_parts(body).is_whole())
	assert_eq(told, [Targetable.of(body)] as Array[Targetable])
	assert_eq(StoppedShips.word_of(body), "IN TOW")
	assert_true(rule.is_lost(body), "a mission still counts her lost")
	grapple.end()
	await _ticks(10)
	assert_eq(StoppedShips.word_of(body), "REPAIRED")
	assert_eq(Targetable.of(body).to_target_info().condition, "REPAIRED")
	var before: Vector3 = _velocity(body)
	await _ticks(600)
	assert_lt(_velocity(body).distance_to(before), 0.1, "nobody flies her")
	rule.check(60.0)
	assert_eq(StoppedShips.word_of(body), "REPAIRED", "and nobody gets her going")
	await _come_up(body, Vector3.BACK, 40.0)
	assert_eq(main._build_hud_input().prompt_line, "GRAPPLE HER TO TOW HER HOME")
	await _take_hold(60.0)
	assert_true(grapple.is_towing(), "whole, she can still be grappled")


# A liner's engines come back with the section they hang on.
func test_a_liner_gets_her_engines_back_by_the_welder() -> void:
	var body: RigidBody3D = await _stopped(&"ea_asimov", true, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0))
	var cap := body as CapitalShip
	var engine: CapitalPart = cap.damage.engines.values()[0]
	var section: String = engine.section
	assert_true(EngineMending.mendable(cap, section))
	EngineMending.mend(cap, section, 0.5)
	assert_false(engine.alive)
	EngineMending.mend(cap, section, 0.6)
	assert_true(engine.alive)
	for other: CapitalPart in cap.damage.engines.values():
		EngineMending.mend(cap, other.section, 1.1)
	rule.check(0.5)
	assert_eq(StoppedShips.word_of(body), "REPAIRED")
	await _ticks(300)
	assert_lt(_velocity(body).distance_to(DRIFT), 0.1, "nobody flies her")
	await _come_up(body, Vector3.UP, 40.0)
	await _take_hold(200.0)
	assert_true(grapple.is_towing())
	source.hold(InputAdapter.STRAFE_UP)
	await _ticks(300)
	source.release(InputAdapter.STRAFE_UP)
	assert_gt((_velocity(body) - DRIFT).dot(main.ship.global_basis.y), 0.5, "but in tow she goes where she is told")


# From 60 m off her hull on any side there is a way to take hold, beside a turning drum and off an edge too.
func test_there_is_a_way_from_every_side(type: StringName = use_parameters([&"ea_asimov", &"saturn_8_transport"])) -> void:
	var body: RigidBody3D = await _stopped(type, false, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0))
	var parts: CraftParts = _parts(body) if body is Ship else null
	var tool: Vector3 = WeldWork.tool_of(TENDER)
	for i: int in 27:
		if i == 13:
			continue
		var out := Vector3(i % 3 - 1, i / 3 % 3 - 1, i / 9 - 1).normalized()
		var far: Vector3 = body.global_position + body.global_basis * out * 2000.0
		var on: WeldWork = WeldWork.nearest_on(body, far)
		var skin: Vector3 = on.piece.global_transform * on.point
		var away: Vector3 = (far - skin).normalized()
		var from := Transform3D(Basis.looking_at(-away, Vector3.UP if absf(away.y) < 0.9 else Vector3.RIGHT), skin + away * 60.0)
		assert_not_null(HullWay.find(body, WeldWork.nearest_on(body, from * tool), parts, from, tool, TenderGrapple.GAP_M), "%s from %s" % [type, out])


# Raiders shoot her reactor away while the tender has her: she explodes, and the tender is beside it.
func test_a_ship_whose_reactor_goes_explodes_in_the_tenders_grip(towed: bool = use_parameters([false, true])) -> void:
	var body: RigidBody3D = await _stopped(&"ea_asimov", towed, main.ship.global_position + Vector3(0.0, 6000.0, -9000.0))
	var cap := body as CapitalShip
	if towed:
		for section: String in cap.damage.sections:
			EngineMending.mend(cap, section, 1.1)
		rule.check(0.5)
	await _come_up(body, Vector3.UP, 40.0)
	await _take_hold(200.0)
	assert_eq(grapple.is_towing(), towed)
	var deaths: Array[Node] = []
	main.director.capital_destroyed.connect(func(lost: CapitalBody, _info: HitInfo) -> void: deaths.append(lost))
	var tender: HullHealth = main.services.combatant.damageable.hull
	var before: float = tender.hp
	DebugConsole.flags.invulnerable = false
	for section: CapitalSection in cap.damage.sections.values():
		if section.kind == CapitalSection.REACTOR:
			var info := HitInfo.new(cap.get_instance_id(), 0, &"raiders", section.max_hp, cap.global_transform * section.box.get_center())
			info.set_meta(CapitalShip.SECTION_META, section.name)
			info.set_meta(CapitalShip.REST_POINT_META, section.box.get_center())
			cap.damageable.apply_hit(info)
	assert_eq(deaths, [cap] as Array[Node], "never a wreck lying there")
	for i: int in 600:
		await _ticks(1)
		if tender.hp < before:
			break
	assert_lt(tender.hp, before, "the blast takes the tender like anything near")
	assert_eq(grapple.state, TenderGrapple.State.NONE, "and it has let go")


func test_a_warships_engines_stay_shot_off() -> void:
	var cap: CapitalShip = CapitalShip.create(&"ea_nova", &"earth_alliance", "NOVA", Vector3.ZERO)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(0.0, 6000.0, 0.0)))
	await _ticks(3)
	var engine: CapitalPart = cap.damage.engines.values()[0]
	cap.damage.hit_part("engine:" + engine.name, 1.0e5)
	EngineMending.mend(cap, engine.section, 1.5)
	assert_false(engine.alive)


# --- the tow -----------------------------------------------------------------------------------------------------------


# A mended ship of `type` with no crew, `off` from Babylon 5's middle, held at her stern.
func _in_tow(type: StringName, off: Vector3) -> RigidBody3D:
	var body: RigidBody3D = await _stopped(type, true, main.services.docking.station().global_position + off)
	body.linear_velocity = main.world.rest_velocity()
	_parts(body).restore()
	var hull: HullHealth = main.ships.combatant_of(body).damageable.hull
	hull.mend(hull.max_hp)
	rule.check(0.5)
	await _come_up(body, Vector3.BACK, 30.0)
	await _take_hold(60.0)
	await _ticks(3)
	assert_true(grapple.is_towing())
	return body


func test_in_tow_she_goes_where_the_tender_is_steered() -> void:
	var body: RigidBody3D = await _in_tow(&"saturn_3_freighter", Vector3(0.0, 20000.0, 0.0))
	var spec: ShipSpec = (body as Ship).spec
	var way: Vector3 = -main.ship.global_basis.z
	source.hold(InputAdapter.MAIN_LEFT)
	source.hold(InputAdapter.MAIN_RIGHT)
	await _ticks(600)
	source.release_all()
	var along: float = _velocity(body).dot(way)
	assert_almost_eq(along, 10.0 * 2.0 * spec.pod_main_thrust / spec.mass, 2.0, "pushed at the stern she goes on her main engines")
	assert_almost_eq(main.ship.linear_velocity.distance_to(body.linear_velocity), 0.0, 0.5, "the tender with her")
	source.hold(InputAdapter.YAW_RIGHT)
	await _ticks(300)
	source.release(InputAdapter.YAW_RIGHT)
	assert_gt(way.cross(-main.ship.global_basis.z).dot(-body.global_basis.y), 0.05, "yawed right, both turn right")
	source.hold(InputAdapter.BRAKE)
	await _ticks(3600)
	source.release(InputAdapter.BRAKE)
	assert_lt(_velocity(body).length(), 1.0, "and she stops on the brake")


func test_a_ship_in_tow_or_mended_is_not_taken_away() -> void:
	var body: RigidBody3D = await _in_tow(&"saturn_3_freighter", Vector3(0.0, 20000.0, 0.0))
	var c: Combatant = main.ships.combatant_of(body)
	rule.check(0.5)
	assert_eq(main.ships.combatant_of(body), c)
	grapple.end()
	main.ship.global_position = body.global_position + Vector3(0.0, 30000.0, 0.0)
	await _ticks(2)
	rule.check(0.5)
	assert_eq(main.ships.combatant_of(body), c, "he may come back for her")
	assert_not_null(c.driver.brain)
	main.ship.global_position = body.global_position + Vector3(0.0, StoppedShips.MENDED_FAR_M + 1000.0, 0.0)
	await _ticks(2)
	rule.check(0.5)
	assert_false(main.ships.alive().has(c), "but not from there")


func test_a_shuttle_towed_home_is_taken_into_the_bay() -> void:
	var station: Station = main.services.docking.station()
	var bow: Vector3 = station.docking_bay.global_position - station.global_position
	var body: RigidBody3D = await _in_tow(&"ea_shuttle", bow + bow.normalized() * 5000.0)
	var arrived: Array = []
	rule.brought_home.connect(func(marker: Targetable, takes_in: bool) -> void: arrived.append([marker, takes_in]))
	rule.check(0.5)
	assert_eq(arrived, [], "not yet")
	var near: Vector3 = station.global_position + bow + bow.normalized() * 2000.0
	body.global_position = near
	body.linear_velocity = main.world.rest_velocity() + Vector3(0.0, 0.0, 60.0)
	await _ticks(3)
	rule.check(0.5)
	assert_eq(arrived, [], "too fast")
	body.linear_velocity = main.world.rest_velocity()
	await _ticks(3)
	rule.check(0.5)
	assert_eq(arrived, [[Targetable.of(body), true]])
	assert_has(Array(main.pause_menu.tally_source.call()), "Ships towed home: 1")
	rule.check(0.5)
	assert_eq(arrived.size(), 1, "said once")
	grapple.end()
	await _ticks(3)
	rule.check(0.5)
	assert_eq(StoppedShips.word_of(body), "", "the station's people have her")
	assert_false(main.services.docking.passage.entry_named("PREY").is_empty(), "on her way into the bay")
	var c: Combatant = main.ships.combatant_of(body)
	for i: int in 400:
		await _ticks(60)
		if not main.ships.alive().has(c):
			break
	assert_false(main.ships.alive().has(c), "inside for good")


func test_a_freighter_towed_home_lies_beside_the_station() -> void:
	var station: Station = main.services.docking.station()
	var bow: Vector3 = station.docking_bay.global_position - station.global_position
	var arrived: Array = []
	rule.brought_home.connect(func(marker: Targetable, takes_in: bool) -> void: arrived.append([marker, takes_in]))
	var body: RigidBody3D = await _in_tow(&"saturn_3_freighter", bow + bow.normalized() * 2000.0)
	rule.check(0.5)
	assert_eq(arrived, [[Targetable.of(body), false]], "too big for the bay")
	grapple.end()
	await _ticks(300)
	rule.check(0.5)
	assert_eq(StoppedShips.word_of(body), "REPAIRED")
	assert_lt(_velocity(body).length(), 1.0, "at rest")
