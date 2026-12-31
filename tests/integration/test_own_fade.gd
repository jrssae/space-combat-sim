extends TestSteps
## The capital the player flies fades out and comes back, on the real main scene: from the menu by pad and by keys, waiting
## for none of its fighters, getting away from an enemy before it fades, called off in time, and over with a respawn or another
## ship. A hull that fades has no jump point, and any other hull no fade.

const SPEED_UP: float = 4.0
const Stage = OwnFade.Stage
const CRAB: StringName = &"shadow_battlecrab"

var main: Main = null
var source: FakeInputSource = null
var cap: CapitalShip = null
var fade: OwnFade = null


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


# Free flight in `type`, 40 km off the station and its traffic.
func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 0
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 40000.0))
	await _ticks(3)
	cap = (main.ship as FlownCapital).capital
	fade = main.own_ship.fade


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


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func _row(label: String) -> String:
	for row: Dictionary in main.own_ship.hud_rows():
		if row["label"] == label:
			return row["state"]
	return ""


# The place of `label` in the ship's ring.
func _place(label: String) -> int:
	var entries: Array = main.own_ship.page({}).get("entries", [])
	return entries.map(func(e: Dictionary) -> String: return e["label"]).find(label)


# A hostile warship at `at` in the ship's frame that lies still and neither shoots nor dies.
func _enemy(at: Vector3) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var enemy: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "ENEMY", rest)
	main.world.spawn(enemy, main.world.to_universe(cap.global_transform * at), cap.global_basis)
	enemy.set_course(Vector3.ZERO, rest)
	enemy.damageable.invulnerable = true
	enemy.hangar.empty()
	CapitalGuns.of(main.world).hold(enemy, true)
	CapitalBeams.of(main.world).hold(enemy, true)
	return enemy


func _is_whole() -> void:
	assert_eq([PhaseTransit.of(main.world).stage_of(cap), cap.collision_layer > 0, cap.visible, main.services.gates.cover, main.services.controls_locked()],
			[-1, true, true, 0.0, false], "whole, in sight, and the pilot's")


func test_from_the_menu_it_fades_and_is_back_the_other_way_round() -> void:
	await _start(&"shadow_scout")
	assert_eq(_place("JUMP POINT"), -1)
	var said: Array[bool] = [false, false]
	fade.went_through.connect(func(_s: CapitalShip) -> void: said[0] = true)
	fade.came_back.connect(func(_s: CapitalShip) -> void: said[1] = true)
	await _press(InputAdapter.COMMS_MENU)
	await _press(InputAdapter.RADIAL_ENTRIES[_place("FADE TO HYPERSPACE")])
	assert_eq(main._build_hud_input().ack_line, "FADING TO HYPERSPACE", "with no enemy near and no fighters it goes at once")
	assert_eq(fade.stage, Stage.FADING)
	assert_eq(_row("FADE TO HYPERSPACE"), "FADING TO HYPERSPACE")
	assert_true(main.services.controls_locked(), "nobody flies it")
	assert_ne(main.own_ship.fade.stay(), "", "and nothing stops it")
	var bow: Vector3 = -cap.global_basis.z
	var t0: float = SimClock.now()
	var phases: Dictionary = {}
	await _fly(6.0, func() -> bool:
		phases[snappedf(PhaseTransit.of(main.world).phase_of(cap), 0.1)] = true
		return fade.stage == Stage.AWAY)
	assert_almost_eq(SimClock.now() - t0, 3.0, 0.3, "as long as any ship's")
	assert_gt(phases.size(), 5)
	assert_true(cap.is_tier_parked(), "out of play")
	assert_eq(main.services.gates.cover, 1.0, "black")
	var at: UniversePos = main.world.to_universe(cap.global_position)
	assert_true(await _fly(2.0, func() -> bool: return fade.stage == Stage.ARRIVING))
	assert_eq(main.services.gates.cover, 0.0)
	assert_lt(main.world.universe_to_local(at).distance_to(cap.global_position), 100.0, "where it went")
	assert_almost_eq(-cap.global_basis.z, -bow, Vector3.ONE * 0.05, "facing the other way")
	assert_true(await _fly(5.0, func() -> bool: return fade.stage == Stage.HERE))
	_is_whole()
	assert_eq([said, fade.fades], [[true, true] as Array[bool], 1])
	assert_gt((cap.linear_velocity - main.world.rest_velocity()).dot(-cap.global_basis.z), 10.0, "under way")


func test_it_waits_for_none_of_its_fighters_and_those_near_are_aboard_when_it_is_back() -> void:
	await _start(CRAB)
	_enemy(Vector3(0.0, 0.0, -9000.0))
	assert_true(_exec("shipcmd wings launch").ok)
	assert_true(await _fly(70.0, func() -> bool: return cap.hangar.out_count() == 6 and not cap.hangar.is_launching()), "all six are out")
	var wing: CarrierWing = cap.hangar.wings.list[0]
	var order: CarrierWing.Order = wing.order
	var far: Array[Combatant] = wing.flying().slice(0, 2)
	assert_true(_exec("shipcmd fade out").ok)
	assert_eq([fade.stage, main._build_hud_input().ack_line], [Stage.LEAVING, "FADE TO HYPERSPACE: GETTING AWAY FIRST"], "one press, and it goes")
	assert_eq([wing.order, cap.hangar.recalling, cap.hangar.wings.formed_up().y], [order, false, 6], "nobody is called")
	assert_eq(_row("FADE TO HYPERSPACE"), "GETTING AWAY")
	assert_true(_exec("shipcmd fade stay").ok, "called off")
	assert_eq([fade.stage, wing.order, cap.hangar.jumping], [Stage.HERE, order, false])
	assert_true(_exec("shipcmd fade out").ok)
	for c: Combatant in far:
		c.ship.reset_to(Transform3D(Basis.IDENTITY, cap.global_position + Vector3(0.0, 0.0, 12000.0)))
	assert_true(await _fly(31.0, func() -> bool: return fade.stage == Stage.AWAY), "once it is away from the enemy")
	assert_between(fade.came_along, 1, 4, "those beside it are aboard")
	assert_eq(int(cap.hangar.stock.get(&"shadow_fighter", 0)), fade.came_along)
	assert_eq([PhaseTransit.of(main.world).fighters.alone().size(), CapitalBrains.of(main.world).craft_left], [0, 0], "one left outside is still its own")
	assert_true(await _fly(6.0, func() -> bool: return fade.stage == Stage.HERE))
	_is_whole()
	assert_eq([cap.hangar.out_count() + int(cap.hangar.stock[&"shadow_fighter"]), cap.hangar.jumping], [6, false], "all its fighters, and its hangar works")
	assert_true(_exec("shipcmd wings launch").ok)
	assert_true(await _fly(70.0, func() -> bool: return cap.hangar.out_count() == 6), "they launch again")


func test_it_gets_away_from_an_enemy_first_and_may_stay_until_it_fades() -> void:
	await _start(&"shadow_scout")
	_enemy(Vector3(0.0, 0.0, -5000.0))
	await _ticks(5)
	assert_not_null(PhaseTransit.nearest_hostile(cap))
	await _press(InputAdapter.COMMS_MENU)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq([fade.stage, main._build_hud_input().ack_line], [Stage.LEAVING, "FADE TO HYPERSPACE: GETTING AWAY FIRST"])
	assert_eq(_row("FADE TO HYPERSPACE"), "GETTING AWAY")
	assert_false(main.services.controls_locked(), "the pilot gets it away")
	await _fly(5.0, func() -> bool: return false)
	assert_eq(fade.stage, Stage.LEAVING, "it does not move away yet")
	await _press(InputAdapter.COMMS_MENU)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq([fade.stage, main._build_hud_input().ack_line], [Stage.HERE, "FADE TO HYPERSPACE: CALLED OFF"], "the same press keeps it")
	assert_eq(PhaseTransit.of(main.world).stage_of(cap), -1)
	assert_true(_exec("shipcmd fade out").ok)
	cap.linear_velocity = main.world.rest_velocity() + cap.global_basis.z * 60.0
	assert_true(await _fly(1.0, func() -> bool: return fade.stage == Stage.FADING), "on its way it fades")
	await _fly(9.0, func() -> bool: return fade.stage == Stage.HERE)
	assert_true(_exec("shipcmd fade out").ok)
	var t0: float = SimClock.now()
	cap.linear_velocity = main.world.rest_velocity()
	assert_true(await _fly(30.0, func() -> bool: return fade.stage == Stage.FADING), "at the latest after a while")
	gut.p("faded %.1f s after the order, not getting away" % (SimClock.now() - t0))


func test_a_respawn_or_another_ship_ends_it_at_any_moment() -> void:
	await _start(&"shadow_scout")
	for stage: Stage in [Stage.FADING, Stage.AWAY, Stage.ARRIVING] as Array[Stage]:
		assert_true(_exec("shipcmd fade out").ok)
		assert_true(await _fly(8.0, func() -> bool: return fade.stage == stage), OwnFade.STAGE_NAMES[stage])
		main.respawn()
		await _ticks(3)
		assert_eq(fade.stage, Stage.HERE)
		_is_whole()
	assert_true(_exec("shipcmd fade out").ok)
	assert_true(await _fly(2.0, func() -> bool: return fade.stage == Stage.FADING))
	assert_ne(main.ship_swap.swap_to(&"ea_omega"), "", "no other ship while it fades")
	main.respawn()
	await _ticks(3)
	_enemy(Vector3(0.0, 0.0, -5000.0))
	await _ticks(5)
	assert_true(_exec("shipcmd fade out").ok)
	assert_eq(fade.stage, Stage.LEAVING)
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await _ticks(3)
	assert_eq([fade.stage, main.services.controls_locked(), _place("FADE TO HYPERSPACE")], [Stage.HERE, false, -1], "an Omega opens a jump point")
	assert_false(_exec("shipcmd fade out").ok)
	assert_eq(main._build_hud_input().ack_line, "FADE TO HYPERSPACE: THIS SHIP DOES NOT FADE")
