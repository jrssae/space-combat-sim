extends TestSteps
## The construction tender's welder from the pilot's trigger to the other ship's hull (`TenderWelder`): fire within reach mends it at the
## data's pace, an enemy, a lost section and a ship out of reach get nothing, a ship the computer flies waits for it, a nudge at docking
## speed hurts nobody, and only the tender's pilot sees the bars.

const NO_TURN := Basis.IDENTITY

var main: Main = null
var source: FakeInputSource = null
var welder: TenderWelder = null
var tool: Vector3 = Vector3.ZERO


func before_each() -> void:
	get_tree().paused = false
	await _open(&"ea_construction_tender")


func _open(hull: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = hull
	add_child_autofree(main)
	await _ticks(3)
	welder = main.services.welder
	if hull == &"ea_construction_tender":
		tool = WeldWork.tool_of(hull)


func after_each() -> void:
	get_tree().paused = false
	Factions.reset()


# A ship at rest whose hull is `gap_m` ahead of the tool, with `share` of its hull.
func _patient(type: StringName, gap_m: float, share: float, brain: PilotBrain = null) -> Combatant:
	if main.ships.free_count(type) == 0:
		main.ships.prepare(type, 1)
	var at: Vector3 = main.ship.global_transform * Vector3(0.0, 0.0, -1000.0)
	var c: Combatant = main.ships.acquire("PATIENT", main.world.to_universe(at), main.ship.global_basis, main.ship.linear_velocity, brain, type)
	assert_not_null(c, str(type))
	c.damageable.hull.apply((1.0 - share) * c.damageable.hull.max_hp)
	await _ticks(1)
	_put_tool(c.ship, gap_m)
	await _ticks(1)
	return c


# The player's tender to where its tool is `gap_m` behind the hull of `body`, on its center line.
func _put_tool(body: Node3D, gap_m: float) -> void:
	var from: Vector3 = body.global_transform * Vector3(0.0, 0.0, 2000.0)
	var found: WeldWork = WeldWork.nearest_on(body, from)
	var on_hull: Vector3 = found.piece.global_transform * found.point
	var basis: Basis = body.global_basis
	main.ship.reset_to(Transform3D(basis, on_hull + basis.z * gap_m - basis * tool))
	main.ship.linear_velocity = (body as RigidBody3D).linear_velocity
	main.camera_rig.reset_physics_interpolation()


func _hold_fire(ticks: int) -> void:
	source.hold(InputAdapter.FIRE)
	await _ticks(ticks)


func test_the_trigger_mends_a_fighter_at_the_datas_pace() -> void:
	var c: Combatant = await _patient(ShipPool.ALLY_TYPE, 3.0, 0.5)
	var hull: HullHealth = c.damageable.hull
	var before: float = hull.hp
	await _ticks(30)
	assert_eq(hull.hp, before, "nothing without the trigger")
	assert_eq(main._build_hud_input().prompt_line, "HOLD %s: WELD" % main.services.control_mark(InputAdapter.FIRE))
	await _hold_fire(120)
	assert_almost_eq(hull.hp - before, hull.max_hp * 2.0 / WeldWork.rule("small_s"), hull.max_hp * 0.006)
	assert_eq(welder.state_text(), "mending")
	assert_string_starts_with(main._build_hud_input().tool_text, "WELDING")
	var arc := main.ship.get_node("WeldArc") as WeldArc
	assert_true(arc.is_burning())
	assert_lt((arc.strikes_at() as Vector3).distance_to(main.ship.global_transform * tool), WeldWork.rule("reach_m"))
	source.release(InputAdapter.FIRE)
	await _ticks(3)
	assert_eq(welder.state_text(), "off")
	assert_false(arc.is_burning())


func test_it_ends_whole_with_its_drive_going() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 2.0, 0.995)
	c.parts.engine_hp = 0.0
	c.parts._tell()
	assert_true(c.ship.adrift)
	assert_gt(c.damageable.bounding_radius, WeldWork.rule("small_radius_m"), "a freighter takes the longer time")
	await _hold_fire(60)
	assert_eq(c.damageable.hull.hp, c.damageable.hull.max_hp)
	assert_true(c.parts.is_whole())
	assert_false(c.ship.adrift)
	assert_eq(welder.state_text(), "burning", "the flame alone: there is nothing left to do")
	assert_eq(main._build_hud_input().prompt_line, "NOTHING TO WELD. NO TOW: HER CREW FLIES HER")


func test_five_meters_is_the_reach() -> void:
	var c: Combatant = await _patient(ShipPool.ALLY_TYPE, 6.0, 0.5)
	var before: float = c.damageable.hull.hp
	await _hold_fire(20)
	assert_eq(c.damageable.hull.hp, before)
	assert_eq(welder.state_text(), "burning")
	assert_string_contains(main._build_hud_input().tool_text, "6 M TO THE HULL")
	_put_tool(c.ship, 4.5)
	await _ticks(20)
	assert_gt(c.damageable.hull.hp, before)


func test_an_enemy_gets_nothing() -> void:
	var c: Combatant = await _patient(ShipPool.DEFAULT_TYPE, 2.0, 0.5)
	assert_true(Factions.is_hostile(main.services.combatant.faction, c.faction))
	var before: float = c.damageable.hull.hp
	await _hold_fire(30)
	assert_eq(c.damageable.hull.hp, before)
	var need: TenderWelder.Need = welder.needs[0]
	assert_eq([need.body, need.open], [c.ship, false], "its bar is gray")


func test_a_capitals_section_is_mended_where_the_tool_is() -> void:
	assert_true(_exec("capital spawn ea_nova 4000").ok)
	await _ticks(3)
	var cap: CapitalShip = CapitalFlight.of(main.world).ships()[0]
	_put_tool(cap, 2.0)
	await _ticks(15)
	var section: String = welder.work.section
	assert_ne(section, "")
	var other: String = ""
	for s: CapitalSection in cap.damage.sections.values():
		if s.kind == "structure" and s.name != section:
			other = s.name
	for name: String in [section, other]:
		cap.damageable.hull.apply(cap.damage.hit_part(name, 0.5 * cap.damage.sections[name].max_hp))
	var hull: float = cap.damage.hull_hp
	await _ticks(15)
	assert_true(welder.needs.any(func(n: TenderWelder.Need) -> bool: return n.body == cap and n.sections.size() == 2), "both are marked")
	await _hold_fire(60)
	assert_almost_eq(cap.damage.sections[section].fraction(), 0.5 + 1.0 / WeldWork.rule("section_s"), 0.001)
	assert_eq(cap.damage.sections[other].fraction(), 0.5)
	assert_gt(cap.damage.hull_hp, hull)
	assert_eq(cap.damageable.hull.hp, cap.damage.hull_hp)
	cap.damageable.hull.apply(cap.damage.hit_part(section, cap.damage.sections[section].max_hp))
	hull = cap.damage.hull_hp
	await _ticks(30)
	assert_true(cap.damage.sections[section].lost())
	assert_eq(cap.damage.hull_hp, hull, "a lost section stays lost")


func test_a_ship_the_computer_flies_waits_and_goes_on() -> void:
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, main.world.to_universe(Vector3.ZERO), 7)
	var c: Combatant = await _patient(ShipPool.ALLY_TYPE, 30.0, 0.5, made["brain"] as PilotBrain)
	c.ship.linear_velocity = main.world.rest_velocity() - c.ship.global_basis.z * 20.0
	await _ticks(20)
	assert_true(c.driver.in_passage, "it waits")
	await _ticks(180)
	assert_lt((c.ship.linear_velocity - main.world.rest_velocity()).length(), 1.0, "at rest")
	c.damageable.restore()
	await _ticks(20)
	assert_false(c.driver.in_passage, "whole, it goes on")
	c.damageable.hull.apply(10.0)
	await _ticks(20)
	assert_true(c.driver.in_passage)
	var at: Vector3 = c.ship.global_position + Vector3(0.0, 3000.0, 0.0)
	main.ships.acquire("RAIDER", main.world.to_universe(at), NO_TURN, main.world.rest_velocity())
	await _ticks(20)
	assert_false(c.driver.in_passage, "nor with an enemy near")


func test_a_nudge_at_docking_speed_hurts_neither() -> void:
	for type: StringName in [ShipPool.ALLY_TYPE, &"saturn_3_freighter"]:
		var c: Combatant = await _patient(type, 3.0, 1.0)
		var own: HullHealth = main.services.combatant.damageable.hull
		assert_eq(own.hp, own.max_hp)
		main.ship.linear_velocity = c.ship.linear_velocity - main.ship.global_basis.z * 3.0
		main.ship.assist_on = false
		await _ticks(240)
		assert_eq(own.hp, own.max_hp, "the tender, against %s" % type)
		assert_eq(c.damageable.hull.hp, c.damageable.hull.max_hp, str(type))
		main.ships.release(c)


func test_the_brake_stops_it_within_reach() -> void:
	var c: Combatant = await _patient(&"saturn_3_freighter", 12.0, 0.5)
	main.ship.linear_velocity = c.ship.linear_velocity - main.ship.global_basis.z * 3.0
	while welder.work == null or welder.work.distance_m > 4.0:
		await _ticks(1)
	source.hold(InputAdapter.BRAKE)
	await _ticks(180)
	assert_true(welder.in_reach())
	assert_lt((main.ship.linear_velocity - c.ship.linear_velocity).length(), 0.2)
	assert_gt(welder.work.distance_m, 0.0)


func test_only_the_tenders_pilot_sees_the_bars() -> void:
	var c: Combatant = await _patient(ShipPool.ALLY_TYPE, 800.0, 0.5)
	await _ticks(15)
	var input: HudInput = main._build_hud_input()
	assert_eq(input.repairs.size(), 1)
	assert_almost_eq(float(input.repairs[0]["share"]), ShipLife.of(c.ship).share, 1e-6)
	assert_eq(input.tool_text, "WELDER")
	c.damageable.restore()
	await _ticks(15)
	assert_eq(main._build_hud_input().repairs, [] as Array[Dictionary], "a whole ship has none")
	c.damageable.hull.apply(20.0)
	assert_eq(main.ship_swap.swap_to(&"ea_shuttle"), "")
	await _ticks(15)
	input = main._build_hud_input()
	assert_eq([input.repairs.size(), input.tool_text, welder.state_text()], [0, "", "none"])
