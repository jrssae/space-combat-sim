extends TestSteps
## The tender's autopilot and grapple (`TenderGrapple`): a hold of X within 100 m of a damaged hull flies it to within the welder's reach,
## the hold aborts on the way and lets go once it holds, it goes with a ship that moves and turns and pushes and hurts nobody, and it ends
## by itself when either is gone.

const TENDER: StringName = &"ea_construction_tender"

var main: Main = null
var source: FakeInputSource = null
var welder: TenderWelder = null
var grapple: TenderGrapple = null
var tool: Vector3 = Vector3.ZERO


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.player_ship = TENDER
	add_child_autofree(main)
	await _ticks(3)
	welder = main.services.welder
	grapple = welder.grapple
	tool = WeldWork.tool_of(TENDER)


func after_each() -> void:
	get_tree().paused = false
	Factions.reset()


# A damaged ship at rest whose hull is `gap_m` ahead of the tool.
func _patient(type: StringName, gap_m: float, share: float = 0.5, brain: PilotBrain = null) -> Combatant:
	if main.ships.free_count(type) == 0:
		main.ships.prepare(type, 1)
	var at: Vector3 = main.ship.global_transform * Vector3(0.0, 0.0, -1000.0)
	var c: Combatant = main.ships.acquire("PATIENT", main.world.to_universe(at), main.ship.global_basis, main.ship.linear_velocity, brain, type)
	c.damageable.hull.apply((1.0 - share) * c.damageable.hull.max_hp)
	await _ticks(1)
	_put_tool(c.ship, c.ship.global_basis.z, gap_m)
	await _ticks(20)
	return c


func _nova(gap_m: float, out: Vector3) -> CapitalShip:
	assert_true(_exec("capital spawn ea_nova 4000").ok)
	await _ticks(3)
	var cap: CapitalShip = CapitalFlight.of(main.world).ships()[0]
	_put_tool(cap, cap.global_basis * out, gap_m)
	await _ticks(20)
	return cap


# The tender `gap_m` off the hull of `body` on the side `out` (World) of it, its nose on the hull, at rest with it.
func _put_tool(body: RigidBody3D, out: Vector3, gap_m: float) -> void:
	var from: Vector3 = body.global_position + out * 2000.0
	var found: WeldWork = WeldWork.nearest_on(body, from)
	var on_hull: Vector3 = found.piece.global_transform * found.point
	var basis := Basis.looking_at(-out, body.global_basis.y if absf(out.dot(body.global_basis.y)) < 0.9 else body.global_basis.z)
	main.ship.reset_to(Transform3D(basis, on_hull + out * gap_m - basis * tool))
	main.ship.linear_velocity = body.linear_velocity
	main.camera_rig.reset_physics_interpolation()


func _hold_x(for_s: float = AutopilotAbort.hold_s()) -> void:
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(ceili((for_s + 0.1) * Engine.physics_ticks_per_second))
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)


# Flies until it holds on; the fastest it was within 5 m of the hull, m/s, and the seconds it took.
func _until_held(body: RigidBody3D, limit_s: float) -> Array:
	var fastest: float = 0.0
	var ticks: int = 0
	while grapple.state == TenderGrapple.State.APPROACH and ticks < limit_s * 60.0:
		await _ticks(1)
		ticks += 1
		if welder.work != null and welder.work.distance_m < 5.0:
			fastest = maxf(fastest, (main.ship.linear_velocity - body.linear_velocity).length())
	return [fastest, ticks / 60.0]


func _abort() -> AutopilotAbort:
	return main.autopilot_abort


func test_the_hold_flies_it_there_and_holds_on_and_lets_go() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 95.0)
	assert_eq(_abort().offered(), AutopilotAbort.GRAPPLE)
	assert_string_ends_with(_abort().prompt_line(), ": AUTOPILOT TO THE HULL")
	await _hold_x()
	assert_eq([grapple.state_text(), _abort().offered()], ["approach", AutopilotAbort.APPROACH])
	assert_string_ends_with(_abort().prompt_line(), ": ABORT")
	assert_true(main.services.autopilot_notice.flies())
	var flown: Array = await _until_held(c.ship, 60.0)
	gut.p("from 95 m: %.1f s, %.1f m/s at the hull" % [flown[1], flown[0]])
	assert_eq(grapple.state_text(), "grappled")
	assert_eq([main.audio.times_played(TenderGrapple.GRIP_SOUND), main.audio.times_played(TenderGrapple.RELEASE_SOUND)], [1, 0])
	assert_lt(float(flown[0]), 4.0)
	assert_true(welder.in_reach())
	assert_eq(_abort().offered(), AutopilotAbort.RELEASE)
	await _ticks(2)
	assert_string_ends_with(_abort().prompt_line(), ": RELEASE")
	var before: float = c.damageable.hull.hp
	source.hold(InputAdapter.FIRE)
	await _ticks(60)
	source.release(InputAdapter.FIRE)
	assert_gt(c.damageable.hull.hp, before, "the trigger welds")
	assert_eq(main.services.combatant.damageable.hull.hp, main.services.combatant.damageable.hull.max_hp)
	await _hold_x()
	assert_eq(grapple.state_text(), "none")
	assert_eq([main.audio.times_played(TenderGrapple.GRIP_SOUND), main.audio.times_played(TenderGrapple.RELEASE_SOUND)], [1, 1])
	assert_eq(main.ship.get_collision_exceptions().size(), 0)


# A fighter in a fight, under way: from the start of the autopilot until the tender lets go it lies still, then it fights on.
func test_a_ship_in_a_fight_lies_still_for_the_grapple() -> void:
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, main.world.to_universe(Vector3.ZERO), 7)
	var c: Combatant = await _patient(ShipPool.ALLY_TYPE, 60.0, 0.5, made["brain"] as PilotBrain)
	if main.ships.free_count(ShipPool.DEFAULT_TYPE) == 0:
		main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var enemy_at: Vector3 = c.ship.global_position + Vector3(0.0, 3000.0, 0.0)
	assert_not_null(main.ships.acquire("RAIDER", main.world.to_universe(enemy_at), Basis.IDENTITY, main.world.rest_velocity()))
	await _ticks(20)
	assert_false(c.driver.in_passage, "it does not wait in a fight")
	_put_tool(c.ship, c.ship.global_basis.z, 60.0)
	await _ticks(20)
	assert_eq(grapple.start(), "")
	await _ticks(10)
	assert_true(c.driver.in_passage, "it lies still")
	await _until_held(c.ship, 60.0)
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	assert_lt((c.ship.linear_velocity - main.world.rest_velocity()).length(), 1.0, "at rest")
	c.damageable.restore()
	await _ticks(20)
	assert_true(c.driver.in_passage, "whole, it waits until the tender lets go")
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	grapple.end()
	await _ticks(5)
	assert_false(c.driver.in_passage, "it fights on")


func test_the_hold_aborts_on_the_way() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 95.0)
	await _hold_x()
	await _ticks(120)
	assert_eq(grapple.state_text(), "approach")
	var going: Vector3 = main.ship.linear_velocity - c.ship.linear_velocity
	assert_gt(going.length(), 1.0)
	await _hold_x()
	assert_eq(grapple.state_text(), "none")
	assert_eq(_abort().last, AutopilotAbort.APPROACH)
	assert_eq(main.audio.times_played(TenderGrapple.RELEASE_SOUND), 0, "it held nothing")
	assert_null(grapple.step_player(0.016), "the pilot flies again")


func test_nothing_is_offered_far_off_or_at_a_whole_ship_or_in_another_hull() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 110.0)
	assert_eq(_abort().offered(), &"")
	_put_tool(c.ship, c.ship.global_basis.z, 80.0)
	await _ticks(20)
	assert_eq(_abort().offered(), AutopilotAbort.GRAPPLE)
	c.damageable.restore()
	await _ticks(20)
	assert_eq(_abort().offered(), &"")
	c.damageable.hull.apply(50.0)
	await _ticks(20)
	assert_eq(main.ship_swap.swap_to(&"ea_shuttle"), "")
	await _ticks(20)
	assert_eq(_abort().offered(), &"")


# The whole ship or a plain part of it targeted, the hold grapples; its docking port targeted, the hold docks.
func test_the_hold_docks_when_the_docking_port_is_targeted() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 8.0)
	var part: NavPoint = NavPoint.make("PART", null, 0.0)
	var docked: Array[int] = [0]
	var act := TargetInteraction.new(NavPoint.KIND_DOCK, ShipDock.LABEL_DOCK, func() -> String: docked[0] += 1; return "", Callable(), 200.0)
	var port: NavPoint = NavPoint.make("PORT", act, 200.0)
	for point: NavPoint in [part, port]:
		c.ship.add_child(point)
	var targeting: TargetingController = main.ship.targeting
	for target: Targetable in [Targetable.of(c.ship), part.targetable]:
		assert_true(targeting.select_id(target.get_instance_id()))
		await _ticks(20)
		assert_eq(targeting.selected_id(), target.get_instance_id())
		assert_eq(_abort().offered(), AutopilotAbort.GRAPPLE, target.display_name)
		assert_null(main.services.interactions.offer(), target.display_name)
	assert_true(targeting.select_id(port.targetable.get_instance_id()))
	await _ticks(20)
	assert_eq(_abort().offered(), &"")
	assert_eq(main.services.interactions.offer(), act)
	await _hold_x(main.services.interactions.hold_s())
	assert_eq(docked[0], 1)
	assert_eq(grapple.state_text(), "none")


# `c` thrown sideways and turning for three seconds; `[its velocity, its spin]` then, from its own frame at the start.
func _throw(c: Combatant) -> Array:
	c.ship.assist_on = false
	c.ship.angular_velocity = Vector3.ZERO
	var frame: Basis = c.ship.global_basis
	var velocity: Vector3 = c.ship.linear_velocity
	c.ship.linear_velocity += frame.x * 60.0
	c.ship.angular_velocity = frame * Vector3(0.1, 0.2, 0.05)
	await _ticks(180)
	assert_gt(frame.get_rotation_quaternion().angle_to(c.ship.global_basis.get_rotation_quaternion()), 0.2, "it turned")
	return [frame.transposed() * (c.ship.linear_velocity - velocity), frame.transposed() * c.ship.angular_velocity]


func test_it_goes_with_a_hull_that_moves_and_turns() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 500.0)
	var free: Array = await _throw(c)
	c.ship.angular_velocity = Vector3.ZERO
	_put_tool(c.ship, c.ship.global_basis.z, 8.0)
	await _ticks(20)
	await _hold_x()
	await _until_held(c.ship, 40.0)
	assert_eq(grapple.state_text(), "grappled")
	var own: HullHealth = main.services.combatant.damageable.hull
	var hull: float = c.damageable.hull.hp
	var gap: float = welder.work.distance_m
	var place: Vector3 = c.ship.global_transform.affine_inverse() * main.ship.global_position
	var held: Array = await _throw(c)
	assert_almost_eq((c.ship.global_transform.affine_inverse() * main.ship.global_position).distance_to(place), 0.0, 0.1)
	assert_almost_eq(welder.work.distance_m, gap, 0.1)
	assert_almost_eq((held[0] as Vector3).distance_to(free[0]), 0.0, 0.5, "the hull flies as it does without the tender")
	assert_almost_eq((held[1] as Vector3).distance_to(free[1]), 0.0, 0.01, "and turns so: %s, free %s" % [held[1], free[1]])
	assert_eq([own.hp, c.damageable.hull.hp], [own.max_hp, hull], "no damage")


func test_it_lets_go_by_itself() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 8.0)
	await _hold_x()
	await _until_held(c.ship, 40.0)
	assert_eq(grapple.state_text(), "grappled")
	main.ships.release(c)
	await _ticks(2)
	assert_eq(grapple.state_text(), "none", "taken away")
	assert_string_starts_with(grapple.notice, "GRAPPLE RELEASED")
	assert_eq(main._build_hud_input().prompt_line, grapple.notice)
	c = await _patient(&"saturn_3_freighter", 8.0)
	await _hold_x()
	await _until_held(c.ship, 40.0)
	assert_eq(grapple.state_text(), "grappled")
	c.damageable.hull.apply(1e9)
	await _ticks(3)
	assert_eq(grapple.state_text(), "none", "destroyed")
	c = await _patient(&"saturn_3_freighter", 8.0)
	await _hold_x()
	await _until_held(c.ship, 40.0)
	assert_eq(grapple.state_text(), "grappled")
	assert_eq(main.ship_swap.swap_to(&"ea_shuttle"), "")
	await _ticks(3)
	assert_eq(grapple.state_text(), "none", "another ship")


func test_a_respawn_ends_it() -> void:
	main.start_by_hull = false  # back in space, with nobody at the controls but the pilot
	main.ship.assist_on = false
	var c: Combatant = await _patient(&"saturn_3_freighter", 60.0)
	await _hold_x()
	await _until_held(c.ship, 60.0)
	assert_eq(grapple.state_text(), "grappled")
	main.respawn()
	assert_eq(grapple.state_text(), "none")
	assert_false(main.ship.assist_on, "as the pilot had it")
	await _ticks(10)
	assert_eq(grapple.state_text(), "none")
	assert_gt(main.ship.global_position.distance_to(c.ship.global_position), 500.0, "it stays at the start")
	await _patient(&"saturn_3_freighter", 90.0)
	await _hold_x()
	assert_eq(grapple.state_text(), "approach")
	main.respawn()
	assert_eq(grapple.state_text(), "none")


func test_it_goes_round_a_capital_to_the_damage() -> void:
	var cap: CapitalShip = await _nova(60.0, Vector3.UP)
	assert_eq(_abort().offered(), &"", "whole")
	var hurt: String = ""
	var lowest: float = INF
	for s: CapitalSection in cap.damage.sections.values():
		if s.piece == CapitalSections.HULL and s.kind == "structure" and s.box.position.y < lowest:
			lowest = s.box.position.y
			hurt = s.name
	cap.damageable.hull.apply(cap.damage.hit_part(hurt, 0.5 * cap.damage.sections[hurt].max_hp))
	await _ticks(20)
	assert_eq(_abort().offered(), AutopilotAbort.GRAPPLE)
	var before_us: int = Time.get_ticks_usec()
	assert_eq(grapple.start(), "")
	gut.p("the way: %.0f m, %d points, found in %.1f ms" % [grapple._way.length_m, grapple._way.points.size(), (Time.get_ticks_usec() - before_us) / 1000.0])
	var flown: Array = await _until_held(cap, 240.0)
	gut.p("round it: %.1f s, %.1f m/s at the hull" % [flown[1], flown[0]])
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	assert_true(welder.in_reach())
	assert_true(welder.work.is_open(null), "at a place that wants work: %s, hurt %s" % [welder.work.section, hurt])
	assert_lt(float(flown[0]), 4.0)
	assert_eq(main.services.combatant.damageable.hull.hp, main.services.combatant.damageable.hull.max_hp)


func test_it_keeps_out_of_a_turning_section() -> void:
	assert_true(_exec("capital spawn ea_omega 4000").ok)
	await _ticks(3)
	var cap: CapitalShip = CapitalFlight.of(main.world).ships()[0]
	var rotor: CapitalRotor = cap.rotors[0]
	for section: CapitalSection in cap.damage.sections.values():
		if section.piece == rotor.piece_name:
			cap.damageable.hull.apply(cap.damage.hit_part(section.name, 0.2 * section.max_hp))
	_put_tool(cap, cap.global_basis.y, 60.0)
	await _ticks(20)
	var fore: CapitalSection = null
	for section: CapitalSection in cap.damage.sections.values():
		if section.piece == CapitalSections.HULL and (fore == null or section.box.position.z < fore.box.position.z):
			fore = section
	assert_true(cap.damage.mendable(fore.name) or _abort().offered() == &"", "only the drum is hurt: nothing to fly to")
	cap.damageable.hull.apply(cap.damage.hit_part(fore.name, 0.3 * fore.max_hp))
	var out: Vector3 = cap.global_basis.y
	var bow: Vector3 = cap.global_transform * Vector3(fore.box.get_center().x, fore.box.end.y + 60.0, fore.box.get_center().z)
	main.ship.reset_to(Transform3D(Basis.looking_at(-out, cap.global_basis.z), bow))
	main.ship.linear_velocity = cap.linear_velocity
	await _ticks(20)
	assert_eq(grapple.start(), "")
	assert_eq(grapple.on, cap)
	await _until_held(cap, 60.0)
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	var r: float = rotor.hull.ram_bounds.get_longest_axis_size() * 0.45
	var beside: Vector3 = cap.global_transform * (rotor.pivot + Vector3(r * 0.7, r * 0.7, 0.0))
	assert_true(HullWay.blocked(cap, beside + cap.global_basis.z * 500.0, beside - cap.global_basis.z * 500.0, 5.0), "wherever the drum is just now")


func test_a_station_part_is_reached() -> void:
	var station: Station = main.far_props.station
	var spine: int = station.sections.index_of("spine")
	var mount: int = -1
	for i: int in station.damage.mounts.count():
		if station.damage.mounts.bodies[i] == StationHardpoints.FRAME:
			mount = i
			break
	station.grid.damage_mount(mount, 10.0)
	var out: Vector3 = station.bots.crew.areas.target(station.sections.count() + mount)["out"]
	var at: Vector3 = station.damage.mounts.positions[mount] + out * 70.0 + out.cross(Vector3.RIGHT if absf(out.x) < 0.9 else Vector3.UP).normalized() * 20.0
	main.ship.reset_to(Transform3D(main.ship.global_basis, station.global_transform * at))
	main.ship.linear_velocity = main.world.rest_velocity()
	await _ticks(20)
	assert_gt(spine, -1)
	assert_eq(_abort().offered(), AutopilotAbort.GRAPPLE)
	var far: Vector3 = (station.sections.sections[station.sections.index_of("reactor")]["aabb"] as AABB).get_center()
	var before_us: int = Time.get_ticks_usec()
	var nose: WeldWork = WeldWork.nearest_on(station, station.global_transform * Vector3(0.0, 0.0, -station.half_extent.z))
	nose.area = StationMend.NONE  # as if nothing there wanted work
	HullWay.find(station, nose, null, Transform3D(Basis.IDENTITY, station.global_transform * Vector3(0.0, 0.0, -station.half_extent.z - 60.0)), tool, TenderGrapple.GAP_M)
	gut.p("from the far end, %.0f m off: looked for %.1f ms" % [far.length(), (Time.get_ticks_usec() - before_us) / 1000.0])
	before_us = Time.get_ticks_usec()
	assert_eq(grapple.start(), "")
	gut.p("the way: %.0f m, found in %.1f ms" % [grapple._way.length_m, (Time.get_ticks_usec() - before_us) / 1000.0])
	var ticks: int = 0
	while grapple.state == TenderGrapple.State.APPROACH and ticks < 7200:
		await _ticks(1)
		ticks += 1
	gut.p("%.1f s, %s" % [ticks / 60.0, StationMend.name_of(station, welder.work.area)])
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	assert_true(welder.in_reach())
	assert_true(StationMend.is_open(station, welder.work.area))


func test_the_name_and_bar_show_below_the_crosshair_up_close() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 8.0)
	await _hold_x()
	await _until_held(c.ship, 40.0)
	for mode: CameraRig.Mode in [CameraRig.Mode.CHASE, CameraRig.Mode.COCKPIT]:
		main.camera_rig.set_mode(mode)
		await _ticks(5)
		var input: HudInput = main._build_hud_input()
		assert_eq(String(input.at_hand["name"]), "PATIENT")
		assert_almost_eq(float(input.at_hand["share"]), ShipLife.of(c.ship).share, 1e-6)
		var f: HudFrame = HudLayout.compute(input)
		assert_eq((1 if f.at_hand != null else 0) + f.repair_marks.size(), 1, "one bar")
	await _hold_x()
	c.damageable.restore()
	await _ticks(20)
	assert_eq(main._build_hud_input().at_hand, {}, "a whole ship passed by has none")
