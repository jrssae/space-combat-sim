extends TestSteps
## The wings of the carrier the player flies, ordered from the comms menu, the wing keys and the console, on the real main scene (Q207):
## the design's presses, what the fighters then do, the HUD's rows, which hulls have the entry; a fighter's wing keys are as ever.

const SPEED_UP: float = 8.0
const Order = CarrierWing.Order

var main: Main = null
var source: FakeInputSource = null
var cap: CapitalShip = null
var wings: CarrierWings = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	cap = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null
	wings = cap.hangar.wings if cap != null and cap.hangar != null else null


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


# The menu by its key, then each entry by its place from 1.
func _keys(places: Array[int]) -> void:
	await _press(InputAdapter.COMMS_MENU)
	for place: int in places:
		await _press(InputAdapter.RADIAL_ENTRIES[place - 1])


func _entries() -> PackedStringArray:
	return main.comms._console_entries()


func _fly(seconds: float, done: Callable) -> void:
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


func _launched() -> bool:
	return not cap.hangar.is_launching()


func _orders() -> Array:
	return wings.list.map(func(w: CarrierWing) -> StringName: return wings.state(w.index)["order"])


func _rows() -> Dictionary:
	var out: Dictionary = {}
	for row: Dictionary in main._build_hud_input().ship_rows:
		out[row["label"]] = row["state"]
	return out


func test_the_menu_launches_a_wing_straight_into_its_order_by_keys_and_pad() -> void:
	await _start(&"ea_omega")
	assert_eq(_rows().get("DELTA WING"), "ABOARD")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(_entries(), PackedStringArray(["turrets", "wings", "jump point", "babylon 5"]))
	assert_eq(main.comms.menu.radial.slots()[1]["sub"], "0 of 4 out")
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(_entries(), PackedStringArray(["all wings", "delta wing", "echo wing", "foxtrot wing", "gamma wing"]))
	await _press(InputAdapter.RADIAL_ENTRIES[2])
	assert_eq(main.comms.menu.page_title(), "LAUNCH ECHO WING")
	await _press(InputAdapter.RADIAL_SELECT)  # the pad's A on the lit entry, the first
	assert_false(main.comms.is_open(), "four presses")
	assert_eq(_orders(), [&"", &"defend", &"", &""])
	assert_eq(main._build_hud_input().ack_line, "ECHO: DEFENDING THE SHIP")
	assert_string_starts_with(_rows()["ECHO WING"], "LAUNCHING ")
	await _keys([2, 2, 3])
	assert_eq(_orders(), [&"will", &"defend", &"", &""], "F, 2, 2, 3: Delta out at will")
	await _fly(60.0, _launched)
	assert_eq([_rows()["DELTA WING"], _rows()["ECHO WING"], _rows()["GAMMA WING"]], ["AT WILL", "DEFEND SHIP", "ABOARD"])
	# Every wing at once: the order goes to those out, LAUNCH to those aboard.
	await _keys([2, 1, 2])
	assert_eq(_orders(), [&"form", &"form", &"", &""])
	assert_eq(main._build_hud_input().ack_line, "ALL LAUNCHED WINGS: FORMING UP")
	assert_string_starts_with(_rows()["DELTA WING"], "FORM")
	await _keys([2])
	assert_eq(_entries()[0], "all launched wings")
	await _press(InputAdapter.RADIAL_ENTRIES[0])
	assert_eq(main.comms.menu.page_title(), "ALL LAUNCHED WINGS")
	assert_eq(_entries(), PackedStringArray(["attack", "form up", "at will", "defend ship", "recall", "launch"]))
	await _press(InputAdapter.RADIAL_ENTRIES[5])
	assert_eq(_orders(), [&"form", &"form", &"defend", &"defend"], "the others defend, those out keep their order")
	assert_eq(main._build_hud_input().ack_line, "ALL WINGS: LAUNCHING")
	await _keys([2])
	assert_eq(_entries()[0], "all wings", "every wing is out")
	assert_push_error_count(0)


func test_the_wing_keys_order_all_that_are_out_and_only_those() -> void:
	await _start(&"ea_nova")
	await _press(InputAdapter.WING_ENGAGE)
	assert_eq(cap.hangar.queued_count(), 0, "a key launches nobody")
	assert_eq(main._build_hud_input().ack_line, "WINGS: NONE IS OUT")
	assert_true(_exec("shipcmd wings launch delta").ok)
	for case: Array in [[InputAdapter.WING_ATTACK, &"attack"], [InputAdapter.WING_FORM, &"form"], [InputAdapter.WING_ENGAGE, &"will"],
			[InputAdapter.WING_COVER, &"defend"]]:
		await _press(case[0])
		assert_eq(_orders(), [case[1], &""], "Echo stays aboard")
	await _press(InputAdapter.WING_ATTACK)
	assert_eq(_rows()["DELTA WING"], "ATTACK   NONE: DEFENDS SHIP")
	assert_eq(main._build_hud_input().ack_line, "ALL LAUNCHED WINGS: NO TARGET, DEFENDING THE SHIP")
	for unused: StringName in [InputAdapter.WING_FORM_HOLD, InputAdapter.WING_HOLD]:
		await _press(unused)
	assert_eq(_orders(), [&"attack", &""], "7 and 8 do nothing here")
	await _fly(40.0, func() -> bool: return int(wings.state(0)["out"]) >= 4)
	await _press(InputAdapter.WING_DOCK)
	assert_eq(_orders()[0], &"recall", "6 calls them home")
	var called: int = cap.hangar.out_count()
	assert_eq(_rows()["DELTA WING"], "RECALLED 0 OF %d" % called)
	(wings.list[0].crew.values()[0]["combatant"] as Combatant).damageable.kill()
	await _ticks(20)
	assert_eq(_rows()["DELTA WING"], "RECALLED 0 OF %d" % (called - 1), "one lost on the way is not waited for")
	await _fly(120.0, func() -> bool: return cap.hangar.recoveries > 0)
	await _ticks(20)
	assert_eq(_rows()["DELTA WING"], "RECALLED %d OF %d" % [called - 1 - cap.hangar.out_count(), called - 1], "it counts up as they dock")
	await _fly(120.0, func() -> bool: return cap.hangar.out_count() == 0)
	await _ticks(20)
	assert_eq(_rows()["DELTA WING"], "RECALLED %d OF %d" % [called - 1, called - 1])
	await _fly(RecallCount.SHOWN_S + 2.0, func() -> bool: return false)
	await _ticks(20)
	assert_eq(_rows()["DELTA WING"], "ABOARD")


func test_an_attack_goes_for_the_selected_hostile_and_one_wing_needs_no_ring() -> void:
	await _start(&"ea_hyperion")
	assert_true(_exec("spawn raider ai 2500").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.damageable.invulnerable = true
	assert_true(main.ship.targeting.select_by_name(raider.targetable.display_name))
	await _press(InputAdapter.COMMS_MENU)
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(main.comms.menu.page_title(), "LAUNCH DELTA WING")
	assert_string_starts_with(main.comms.menu.radial.slots()[1]["detail"], raider.targetable.display_name)
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_false(main.comms.is_open(), "three presses")
	var named: String = raider.targetable.display_name.to_upper()
	assert_eq(main._build_hud_input().ack_line, "DELTA: ATTACKING %s" % named)
	await _fly(60.0, _launched)
	assert_string_contains(_rows()["DELTA WING"], named)
	main.ship.targeting.clear_selection()
	await _ticks(20)
	assert_eq(_rows()["DELTA WING"], "ATTACK   NONE: DEFENDS SHIP")


func test_a_lost_wing_leaves_the_ring_and_a_respawn_brings_it_back() -> void:
	await _start(&"ea_nova")
	assert_true(_exec("shipcmd wings launch 1").ok)
	await _fly(90.0, _launched)
	for c: Combatant in wings.list[0].flying():
		c.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _ticks(20)
	assert_eq(_rows().get("DELTA WING"), "LOST")
	assert_true(_exec("commsmenu open").ok)
	assert_true(_exec("commsmenu pick wings").ok)
	assert_eq(_entries(), PackedStringArray(["all wings", "echo wing"]))
	main.comms.close()
	assert_false(_exec("shipcmd wings will delta").ok)
	DebugConsole.flags.invulnerable = false
	main.combatant.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _fly(30.0, func() -> bool: return main.player_alive)
	await _ticks(20)
	assert_eq([_rows().get("DELTA WING"), _rows().get("ECHO WING")], ["ABOARD", "ABOARD"])
	await _fly(3.0, func() -> bool: return false)
	assert_eq(cap.damage.hull_hp, cap.damage.hull_max, "it was not put back into its own wreck, which would ram it")


# Both wings of the Warlock out and called home.
func _recall_both() -> void:
	wings.launch(-1)
	await _fly(70.0, _launched)
	assert_true(bool(wings.give(-1, Order.RECALL)["ok"]))


func _recalled() -> Array:
	return wings.list.map(func(w: CarrierWing) -> Vector2i: return wings.state(w.index)["recalled"])


func test_those_lost_before_or_during_a_recall_leave_its_total_at_once_and_it_ends() -> void:
	await _start(&"ea_warlock")
	wings.launch(-1)
	await _fly(70.0, _launched)
	for c: Combatant in wings.list[0].flying().slice(0, 3):
		c.damageable.kill(HitInfo.CAUSE_CONSOLE)
	assert_true(bool(wings.give(-1, Order.RECALL)["ok"]))
	assert_eq(_recalled(), [Vector2i(0, 3), Vector2i(0, 6)], "three were lost before it")
	assert_eq(WingPage.all_recalled_text(WingPage.states(cap)), "RECALLED 0 OF 9", "all wings together")
	for c: Combatant in wings.list[1].flying().slice(0, 2):
		c.damageable.kill(HitInfo.CAUSE_CONSOLE)
	assert_eq(_recalled(), [Vector2i(0, 3), Vector2i(0, 4)], "and two during it")
	assert_eq(WingPage.all_recalled_text(WingPage.states(cap)), "RECALLED 0 OF 7")
	var read: Dictionary[Vector2i, bool] = {}
	await _fly(170.0, func() -> bool:
		read[_recalled()[1]] = true
		return cap.hangar.out_count() == 0)
	assert_eq(cap.hangar.recoveries, 7, "every one of the others is home")
	assert_true(read.has(Vector2i(4, 4)), "4 of 4: %s" % [read.keys()])
	await _fly(RecallCount.SHOWN_S + 1.0, func() -> bool: return false)
	assert_eq([_rows()["DELTA WING"], _rows()["ECHO WING"]], ["ABOARD", "ABOARD"])


# A ship shot up in the battle has no bay for those still outside: nobody waits for them, they guard it, and its bay mended they come home.
func test_a_recall_ends_when_no_bay_is_left_for_those_outside() -> void:
	await _start(&"ea_warlock")
	await _recall_both()
	await _fly(170.0, func() -> bool: return cap.hangar.recoveries >= 3)
	for bay: String in cap.hangar.cradles.bays:
		cap.damage.hit_part("bay:" + bay, 1.0e6)
	await _fly(3.0, func() -> bool: return false)
	var out: int = cap.hangar.out_count()
	assert_gt(out, 0, "some are still outside")
	assert_eq(_recalled(), [Vector2i.ZERO, Vector2i.ZERO], "nobody is waited for")
	for k: int in 2:
		if not wings.list[k].crew.is_empty():
			assert_eq(wings.list[k].order, Order.DEFEND, "they guard the ship")
			assert_eq(CapitalStatus.wing_rows([wings.state(k).merged({"full": 6})])[0]["state"], "%d OUT, NO BAY LEFT" % wings.list[k].crew.size())
			assert_eq(str(wings.give(k, Order.RECALL)["line"]), "%s: NO BAY LEFT" % wings.list[k].wing.name.to_upper())
	cap.damageable.restore()
	await _ticks(40)
	assert_true(bool(wings.give(-1, Order.RECALL)["ok"]), "whole again, it takes them home")
	await _fly(170.0, func() -> bool: return cap.hangar.out_count() == 0)
	assert_eq(cap.hangar.out_count(), 0)


func test_only_hulls_with_wings_show_them() -> void:
	await _start(ShipCatalog.PLAYER_TYPE)
	var with_wings: Dictionary[StringName, int] = {&"ea_omega": 4, &"ea_nova": 2, &"ea_hyperion": 1, &"ea_warlock": 2, &"minbari_sharlin": 3, &"isa_whitestar": 1,
			&"narn_gquan": 4, &"ea_explorer": 2, &"drazi_stormfalcon": 2, &"isa_victory": 2, &"vorlon_heavy_cruiser": 1,
			&"shadow_battlecrab": 1, &"shadow_battlecrab_1500": 2, &"shadow_battlecrab_2000": 3, &"drakh_carrier": 8,
			&"raider_strike_carrier": 2, &"varn_exile": 1}
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_capital(type):
			continue
		assert_eq(main.ship_swap.swap_to(type), "", str(type))
		await _ticks(3)
		var own: CapitalShip = (main.ship as FlownCapital).capital
		var ring: Array = main.own_ship.page({}).get("entries", [])
		assert_eq(ring.any(func(e: Dictionary) -> bool: return e["label"] in ["WINGS", WingPage.PART]), with_wings.has(type), str(type))
		assert_eq(CapitalStatus.wing_rows(WingPage.states(own)).size(), with_wings.get(type, 0), "%s: a row a wing" % type)
		assert_eq(_exec("shipcmd wings form").ok, false, "none out, or none at all")
	assert_push_error_count(0)


## Only a fighter in the ship's own hands may touch it: once let go it flies into its hull as into any other.
func test_a_launched_fighter_passes_through_no_carrier() -> void:
	await _start(ShipCatalog.PLAYER_TYPE)
	var looked: int = 0
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_capital(type):
			continue
		main.ship_swap.swap_to(type)
		await _ticks(3)
		cap = (main.ship as FlownCapital).capital
		wings = cap.hangar.wings if cap.hangar != null else null
		if wings == null or wings.launch(0) == 0:
			continue
		await _fly(90.0, func() -> bool: return int(wings.state(0)["out"]) > 0 and _launched())
		await _fly(20.0, func() -> bool: return false)
		var flown: Array = main.ships.alive().filter(wings.flies)
		assert_gt(flown.size(), 0, "%s: some are out" % type)
		for c: Combatant in flown:
			assert_does_not_have(c.ship.get_collision_exceptions(), cap, "%s: %s" % [type, c.ship.name])
			looked += 1
	gut.p("%d fighters looked at" % looked)


func test_in_a_fighter_the_keys_and_the_ring_are_its_own_wings() -> void:
	await _start(ShipCatalog.PLAYER_TYPE)
	assert_false(main.own_ship.wing_keys(UiCommand.new()))
	assert_not_null(main.wings.player_wing())
	var given: int = main.wings.orders_given
	await _press(InputAdapter.WING_COVER)
	assert_eq([main.wings.player_wing().order, main.wings.orders_given], [AiContext.Order.COVER_ME, given + 1])
	await _press(InputAdapter.COMMS_MENU)
	assert_eq([main.comms.menu.page_title(), _entries()[0]], [CommsMenuDirector.CALL_TITLE, "launch alpha"])
	await _press(InputAdapter.RADIAL_BACK)
	assert_false(_exec("shipcmd wings will").ok)


func test_the_console_orders_wings_and_the_provider_tells() -> void:
	await _start(&"ea_nova")
	assert_string_contains(_exec("state own_ship").text(), "DELTA WING: ABOARD; ECHO WING: ABOARD")
	assert_eq(_exec("shipcmd wings defend").lines[0], "all wings: defending the ship", "all aboard: all launch")
	assert_eq(_orders(), [&"defend", &"defend"])
	assert_eq(_exec("shipcmd wings will echo").lines[0], "echo: engaging at will")
	assert_eq(_orders(), [&"defend", &"will"])
	assert_string_contains(_exec("shipcmd status").text(), "DELTA WING 100%: LAUNCHING")
	for bad: String in ["shipcmd wings dance", "shipcmd wings will foxtrot", "shipcmd wings"]:
		assert_false(_exec(bad).ok, bad)
