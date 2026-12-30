extends TestSteps
## The jump point of the capital the player flies, on the real main scene: opened from the menu and the console, the autopilot's
## target at once, flown through by it and by hand with the carrier's fighters behind, out again at the same place, closed, waited out and lost; no fighter
## dies of it, and the wings have their orders back.

const SPEED_UP: float = 8.0
const Stage = OwnJumpPoint.Stage

var main: Main = null
var source: FakeInputSource = null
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


# Free flight in `type`, 30 km off the station and its traffic.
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
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0))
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


# `n` of the carrier's wings out under `order`, their deaths noted.
func _wings_out(n: int, order: String) -> void:
	for k: int in n:
		assert_true(_exec("shipcmd wings %s %d" % [order, k + 1]).ok)
	assert_true(await _fly(150.0, func() -> bool: return not cap.hangar.is_launching()), "all launched")
	for entry: Dictionary in cap.hangar.craft_out():
		(entry["combatant"] as Combatant).damageable.destroyed.connect(func(info: HitInfo) -> void: _kills.append(info.cause))


# A hostile that holds still near the ship and cannot die, so that the fighters form up instead of docking.
func _hostile_near() -> void:
	assert_true(_exec("spawn raider idle 6000").ok)
	await _ticks(2)
	main.ships.alive(ShipPool.DEFAULT_TYPE)[0].damageable.invulnerable = true
	await _fly(5.0, func() -> bool: return CarrierLeave.hostiles_near(cap))
	assert_true(CarrierLeave.hostiles_near(cap))


# The wings out form up beside the ship before it opens its point: its drive holds that too briefly to wait for them.
func _formed() -> void:
	assert_true(_exec("shipcmd wings form").ok)
	assert_true(await _fly(90.0, func() -> bool:
		var close: Vector2i = cap.hangar.wings.formed_up(CarrierLeave.CLOSE_M)
		return close.y > 0 and close.x == close.y), "formed up")


# The point open and the helm back in the pilot's hands. With fighters out of their places the first order only calls them; the second opens it.
func _open_and_stay() -> void:
	assert_true(_exec("shipcmd jump open").ok)
	if jump.stage == Stage.CALLED:
		assert_true(_exec("shipcmd jump open").ok)
	assert_eq(jump.stage, Stage.GOING, "the autopilot has it at once")
	assert_true(_exec("autopilot abort").ok)
	assert_eq([jump.stage, main.controls_locked()], [Stage.OPEN, false])


func _orders() -> Array:
	return cap.hangar.wings.list.map(func(w: CarrierWing) -> StringName: return cap.hangar.wings.state(w.index)["order"])


func _row() -> Dictionary:
	for row: Dictionary in main._build_hud_input().ship_rows:
		if row["label"] == "JUMP POINT":
			return row
	return {}


func _reached(stage: OwnJumpPoint.Stage) -> Callable:
	return func() -> bool: return jump.stage == stage


func test_the_wings_go_through_behind_the_ship_and_come_out_with_it() -> void:
	await _start(&"ea_omega")
	await _wings_out(2, "will")
	await _hostile_near()
	var out: int = cap.hangar.out_count()
	assert_eq(out, 16)
	await _formed()
	_open_and_stay()
	assert_eq(_orders().slice(0, 2), [&"form", &"form"], "a hostile near: they form up")
	var mouth: UniversePos = main.world.to_universe(jump.point.true_frame().origin)
	assert_almost_eq(jump.point.true_frame().origin.distance_to(cap.global_position), JumpRun.mouth_m(cap), 5.0)
	assert_true(await _fly(5.0, func() -> bool: return jump.state()["crew"] == Vector2i(16, 16)), "they stay: %s" % [jump.state()])
	assert_string_starts_with(_row()["state"], "OPEN ")
	assert_string_ends_with(_row()["state"], " OF 16 FORMED")
	assert_true(_exec("shipcmd jump go").ok)
	assert_true(main.controls_locked())
	assert_eq(main.autopilot_abort.offered(), AutopilotAbort.JUMP_POINT)
	assert_true(await _fly(30.0, _reached(Stage.PASSING)), "at the mouth")
	assert_eq(main.autopilot_abort.offered(), &"", "nothing turns it back now")
	watch_signals(jump)
	assert_true(await _fly(20.0, _reached(Stage.HOLD)), "through")
	assert_signal_emitted(jump, "went_through")
	assert_false(cap.visible)
	assert_true(await _fly(40.0, _reached(Stage.ARRIVING)), "out again")
	assert_true(cap.visible)
	assert_eq([jump.came_along, jump.stayed], [16, 0], "every fighter came along")
	assert_lt(main.world.universe_to_local(mouth).distance_to(jump.point.true_frame().origin), 50.0, "where it went in")
	assert_true(await _fly(40.0, _reached(Stage.SHUT)), "the controls are back")
	assert_signal_emitted(jump, "came_back")
	assert_false(main.controls_locked())
	assert_eq(jump.jumps, 1)
	assert_gt(cap.jump_drive.left_s(SimClock.now()), 0.0, "coming out emptied the drive")
	assert_eq(_orders().slice(0, 2), [&"form", &"form"], "their orders are back")
	var behind: JumpVortex = jump._shots._veil._behind
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(behind.is_active() and behind.visible, "the vortex it came out of still stands and is drawn")
	assert_true(await _fly(40.0, func() -> bool: return jump._pool.open_count() == 0))
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(behind.veil, 0.0, "solid again at its next opening")
	assert_eq(cap.hangar.out_count(), 16)
	assert_eq(_kills, [] as Array[StringName], "nobody died of it")
	for entry: Dictionary in cap.hangar.craft_out():
		var craft: Ship = entry["ship"]
		assert_true(craft.visible and craft.collision_layer != 0 and not craft.has_meta(TierDirector.TIER_META))
		assert_false(Jumpgate.pilot_of(craft).in_passage)
	assert_push_error_count(0)


func test_flown_in_by_hand_the_fighters_follow_too() -> void:
	await _start(&"ea_hyperion")
	await _wings_out(1, "defend")
	await _hostile_near()
	await _formed()
	_open_and_stay()
	assert_true(await _fly(5.0, func() -> bool: return jump.state()["crew"] == Vector2i(6, 6)), "they stay")
	var into: Vector3 = jump.point.true_frame().basis.z
	# Heading past the rim it is not on its way in, and nobody is sent.
	main.ship.linear_velocity = main.world.rest_velocity() + (into + cap.global_basis.x).normalized() * 150.0
	await _fly(4.0, func() -> bool: return false)
	assert_eq([jump.stage, main.controls_locked()], [Stage.OPEN, false])
	main.ship.reset_to(Transform3D(cap.global_basis, jump.point.true_frame() * Vector3(60.0, 0.0, -1800.0)))
	main.ship.linear_velocity = main.world.rest_velocity() + into * 150.0
	assert_true(await _fly(40.0, _reached(Stage.PASSING)), "into the mouth: %s" % jump.stage)
	assert_true(main.controls_locked(), "nothing turns it back")
	assert_true(await _fly(60.0, _reached(Stage.ARRIVING)))
	assert_gt(jump.came_along, 0)
	assert_eq(jump.came_along + jump.stayed, 6)
	assert_true(await _fly(60.0, func() -> bool: return jump.stage == Stage.SHUT and jump._pool.open_count() == 0))
	assert_eq(cap.hangar.out_count(), 6)
	assert_eq(_orders(), [&"form"])
	assert_eq(_kills, [] as Array[StringName])


func test_with_nobody_near_they_form_up_and_closing_gives_the_orders_back() -> void:
	await _start(&"ea_omega")
	await _wings_out(1, "will")
	_open_and_stay()
	assert_eq(_orders()[0], &"form", "nothing hostile near: they wait beside the ship, not in the bay")
	assert_string_ends_with(_row()["state"], " OF 8 FORMED")
	assert_true(_exec("shipcmd jump close").ok)
	assert_eq(main._build_hud_input().ack_line, "JUMP POINT: CLOSING")
	assert_eq([jump.stage, _orders()[0]], [Stage.SHUT, &"will"])
	assert_eq(_row()["state"], "POINT STILL OPEN", "it folds first")
	assert_false(_exec("shipcmd jump open").ok)
	assert_string_starts_with(main._build_hud_input().ack_line, "JUMP POINT: THE DRIVE NEEDS")
	assert_true(await _fly(20.0, func() -> bool: return jump._pool.open_count() == 0))
	assert_string_starts_with(_row()["state"], "DRIVE ", "then the drive recharges what it lost")
	assert_eq(_kills, [] as Array[StringName])
	assert_eq(cap.hangar.out_count(), 8)
	# An order given while it is open is the one that stays.
	cap.jump_drive.charge()
	_open_and_stay()
	assert_true(_exec("shipcmd wings defend 1").ok)
	assert_true(_exec("shipcmd jump close").ok)
	assert_eq(_orders()[0], &"defend")


func test_it_stays_open_as_long_as_the_drive_holds_it() -> void:
	await _start(&"ea_omega")
	await _wings_out(1, "will")
	_open_and_stay()
	var t0: float = SimClock.now()
	await _fly(20.0, func() -> bool: return false)
	assert_eq(jump.stage, Stage.OPEN)
	assert_true(jump.point.is_open_for(JumpVortex.Direction.DEPARTURE))
	assert_true(await _fly(40.0, _reached(Stage.SHUT)))
	assert_almost_eq(SimClock.now() - t0, JumpRun.hold_most_s(cap) + VortexTiming.point_forming_s(), 1.0)
	assert_string_contains(main._build_hud_input().ack_line, "HELD IT 30 S")
	assert_eq(_kills, [] as Array[StringName])
	assert_eq(_orders()[0], &"will", "its orders are back")


func test_the_hud_warns_before_the_ship_leaves_its_range_and_the_point_collapses_past_it() -> void:
	await _start(&"centauri_vorchan_ii")
	_open_and_stay()
	await _fly(5.0, func() -> bool: return false)
	assert_eq(_row()["state_color"], HudLayout.LINE_COLOR, "at rest nothing to warn of")
	var point: JumpVortex = jump.point
	main.ship.linear_velocity = main.world.rest_velocity() + cap.global_basis.z * 60.0
	assert_true(await _fly(30.0, func() -> bool: return bool(jump.state().get("near_edge", false))))
	var warned_at: float = SimClock.now()
	await _ticks(20)
	assert_eq(_row()["state_color"], HudLayout.AMBER)
	assert_string_starts_with(_row()["state"], "COLLAPSES IN ")
	assert_true(await _fly(30.0, _reached(Stage.SHUT)))
	assert_gt(SimClock.now() - warned_at, 5.0, "time to turn back")
	assert_eq(point.collapse_reason, JumpCapability.OUT_OF_RANGE)
	assert_eq(main._build_hud_input().ack_line, "JUMP POINT: LOST, TOO FAR AWAY")


func test_the_way_in_can_be_called_off_or_skipped() -> void:
	await _start(&"ea_omega")
	await _wings_out(1, "will")
	await _hostile_near()
	await _formed()
	_open_and_stay()
	assert_true(await _fly(5.0, func() -> bool: return jump.state()["crew"] == Vector2i(8, 8)))
	assert_true(_exec("shipcmd jump go").ok)
	await _fly(3.0, func() -> bool: return false)
	assert_true(_exec("autopilot abort").ok)
	assert_eq([jump.stage, main.controls_locked()], [Stage.OPEN, false])
	assert_eq(_orders()[0], &"form")
	assert_true(_exec("shipcmd jump go").ok)
	await _ticks(3)
	assert_true(jump.skip_offered())
	jump.skip()
	await _ticks(2)
	assert_eq([jump.stage, main.gates.cover, cap.visible], [Stage.AWAY, 1.0, false])
	assert_true(await _fly(5.0, _reached(Stage.ARRIVING)))
	assert_eq([jump.came_along, jump.stayed, main.gates.cover], [8, 0, 0.0])
	assert_true(await _fly(60.0, _reached(Stage.SHUT)))
	assert_eq(_orders()[0], &"form")
	assert_eq(_kills, [] as Array[StringName])


func test_a_respawn_ends_it_at_any_stage() -> void:
	await _start(&"ea_hyperion")
	await _wings_out(1, "will")
	await _hostile_near()
	for stage: OwnJumpPoint.Stage in [Stage.OPEN, Stage.AWAY, Stage.ARRIVING]:
		cap.jump_drive.charge()
		await _fly(30.0, func() -> bool: return jump._pool.open_count() == 0)
		_open_and_stay()
		await _fly(8.0, func() -> bool: return false)
		if stage != Stage.OPEN:
			assert_true(_exec("shipcmd jump go").ok)
			await _ticks(2)
			jump.skip()
		assert_true(await _fly(5.0, _reached(stage)))
		main.respawn()
		await _ticks(5)
		assert_eq([jump.stage, main.controls_locked(), main.gates.cover, cap.visible, cap.is_tier_parked()], [Stage.SHUT, false, 0.0, true, false], "%d" % stage)
		for entry: Dictionary in cap.hangar.craft_out():
			assert_true((entry["ship"] as Ship).visible, "%d: nobody stays hidden" % stage)
	assert_eq(_kills, [] as Array[StringName])
	assert_push_error_count(0)


func test_it_is_the_selected_target_and_flown_to_at_once_until_x_is_held() -> void:
	await _start(&"ea_omega")
	assert_true(_exec("shipcmd jump open").ok)
	assert_eq(main.ship.targeting.selected_id(), jump.mark.targetable.get_instance_id())
	assert_eq(main.ship.targeting.selected_name(), OwnJumpMark.TITLE)
	assert_true(main.controls_locked())
	await _ticks(3)
	assert_eq(main.autopilot_abort.prompt_line(), "HOLD X: ABORT", "as on the way to a jumpgate")
	assert_true(await _fly(20.0, func() -> bool: return main.ship.speed_against_rest() > 5.0), "it flies in by itself")
	for keyboard: bool in [false, true]:
		var velocity: Vector3 = main.ship.linear_velocity
		await _hold_x(1.2, keyboard)
		assert_eq([jump.stage, main.controls_locked()], [Stage.OPEN, false], "the helm is free, the point still open")
		var pushed_mps: float = (JumpRun.accel_mps2(cap) + GateDepartureOrder.capability_of(cap).a_main) * 1.5
		assert_lt(main.ship.linear_velocity.distance_to(velocity), pushed_mps, "no jolt: at most what the run adds meanwhile")
		assert_eq(main.ship.targeting.selected_name(), OwnJumpMark.TITLE, "and still selected")
		assert_string_starts_with(main.interactions.prompt_line(), "HOLD %s: JUMP" % ("TAB / MOUSE 4" if keyboard else "X"))
		main.ship.targeting.clear_selection()
		await _ticks(2)
		assert_eq(main.interactions.offer(), null)
		assert_true(main.ship.targeting.select_by_name(OwnJumpMark.TITLE), "it can be chosen again")
		await _hold_x(main.interactions.hold_s() + 0.2, keyboard)
		assert_eq([jump.stage, main.controls_locked()], [Stage.GOING, true], "a hold of X flies in after all")
	assert_true(await _fly(90.0, _reached(Stage.PASSING)))
	await _ticks(20)
	assert_eq(main.ship.targeting.selected_id(), 0, "nothing left to fly to")
	assert_true(await _fly(60.0, _reached(Stage.SHUT)))
	assert_eq(jump.jumps, 1)
	assert_push_error_count(0)


func test_a_point_that_closes_is_no_target_any_more() -> void:
	await _start(&"ea_hyperion")
	_open_and_stay()
	assert_true(_exec("shipcmd jump close").ok)
	await _ticks(20)
	assert_eq([jump.mark, main.ship.targeting.selected_id()], [null, 0])
	assert_false(main.ship.targeting.select_by_name(OwnJumpMark.TITLE))


# Every hull that opens a point is through it on its own autopilot while the point still waits: from rest, still turning, under way,
# and drifting off to the side faster than it could stop.
func test_the_autopilot_has_every_opener_through_in_time() -> void:
	await _start(&"ea_omega")
	var tried: int = 0
	for type: StringName in FreeFlightShips.types():
		if main.own_ship.flown() == null or main.own_ship.flown().type_id != type:
			assert_eq(main.ship_swap.swap_to(type), "", type)
			await _ticks(5)
		var own: CapitalShip = main.own_ship.flown()
		if own == null or not own.can_open_jump_point():
			continue
		tried += 1
		for moves: String in ["at rest", "turning", "ahead", "aside"]:
			assert_true(await _through_from(own, moves), "%s %s" % [type, moves])
	assert_gte(tried, 6, "the hulls are generated (scripts/gen_assets.sh)")


# The point that spared the old hull folds behind the change of ship, and its opener is gone by then.
func test_a_ship_changed_at_a_missed_point_lives_through_its_close_and_opens_the_next() -> void:
	await _start(&"vorlon_destroyer")
	_open_and_stay()
	await _fly(8.0, func() -> bool: return false)
	var point: JumpVortex = jump.point
	main.ship.reset_to(Transform3D(main.ship.global_basis, point.true_frame() * Vector3(0.0, 0.0, -0.25 * cap.length_m())))
	assert_true(_exec("shipcmd jump close").ok)
	assert_true(point.is_active(), "it still folds")
	assert_eq(main.ship_swap.swap_to(&"vorlon_heavy_cruiser"), "")
	DebugConsole.flags.invulnerable = false
	await _fly(20.0, func() -> bool: return not point.is_active())
	assert_eq([point.is_active(), point.close_kills, main.player_alive], [false, 0, true])
	main.own_ship.flown().jump_drive.charge()
	assert_true(_exec("shipcmd jump open").ok, main._build_hud_input().ack_line)
	assert_eq(jump.stage, Stage.GOING)
	assert_push_error_count(0)


# Opens `own`'s point while it `moves`, and flies in; whether it was at the mouth in time.
func _through_from(own: CapitalShip, moves: String) -> bool:
	DebugConsole.flags.invulnerable = true
	main.ship.reset_to(main.ship.global_transform)
	main.ship.linear_velocity = main.world.rest_velocity()
	own.jump_drive.charge()
	match moves:
		"turning": main.ship.angular_velocity = Vector3(0.0, 0.5 * GateDepartureOrder.capability_of(own).rate_max_rad.y, 0.0)
		"ahead": main.ship.linear_velocity += -main.ship.global_basis.z * 100.0
		"aside": main.ship.linear_velocity += main.ship.global_basis.x * 30.0
	var began: float = SimClock.now()
	assert_true(_exec("shipcmd jump open").ok, main._build_hud_input().ack_line)
	var there: bool = await _fly(130.0, func() -> bool: return jump.stage != Stage.GOING) and jump.stage == Stage.PASSING and jump.open_left_s() > 0.0
	gut.p("%s %s: at the mouth %.1f s after the order, %.1f s of the point's time left, %.0f m off its middle %s" % [own.type_id, moves,
			SimClock.now() - began, jump.open_left_s(), Vector2(jump._local().x, jump._local().y).length() if there else INF, main._build_hud_input().ack_line])
	jump.cancel()
	await _ticks(3)
	return there


func test_the_menu_opens_it_in_two_presses_and_only_on_hulls_that_can() -> void:
	await _start(&"centauri_vorchan_ii")
	for action: StringName in [InputAdapter.COMMS_MENU, InputAdapter.RADIAL_ENTRIES[1]]:
		await _press(action)
	assert_eq(main._build_hud_input().ack_line, "JUMP POINT: OPENING, GOING IN")
	assert_eq(jump.stage, Stage.GOING)
	assert_true(_exec("autopilot abort").ok)
	await _press(InputAdapter.COMMS_MENU)
	assert_string_starts_with(main.comms.menu.radial.slots()[1]["sub"], "open ")
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(main.comms._console_entries(), PackedStringArray(["go through", "close it"]))
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(jump.stage, Stage.SHUT)
	for type: StringName in [&"ea_nova", &"centauri_vorchan", &"ea_asimov", &"ea_mining_transport", &"ea_earthforce_one"]:
		assert_eq(main.ship_swap.swap_to(type), "")
		await _ticks(3)
		var ring: Array = main.own_ship.page({}).get("entries", [])
		assert_false(ring.any(func(e: Dictionary) -> bool: return e["label"] == "JUMP POINT"), str(type))
		assert_eq(_row(), {})
		assert_false(_exec("shipcmd jump open").ok)
		assert_eq(main._build_hud_input().ack_line, "JUMP POINT: THIS SHIP OPENS NONE")


func test_a_change_of_ship_shuts_it() -> void:
	await _start(&"ea_hyperion")
	_open_and_stay()
	await _ticks(5)
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await _ticks(5)
	assert_eq(jump.stage, Stage.SHUT)
	assert_eq(jump._pool.open_count(), 0)
	assert_push_error_count(0)


# Holds X for `seconds` as the pad, or as Tab, then lets go.
func _hold_x(seconds: float, keyboard: bool) -> void:
	source.hold(InputAdapter.AUTOTRACK, 1.0, keyboard)
	await _ticks(roundi(seconds * 60.0))
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)
