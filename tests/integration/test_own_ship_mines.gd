extends TestSteps
## A flown capital's mines on the real main scene (Q207): the MINES entry makes all of them safe in one press and live in the next,
## also those laid later and however far off; the HUD's row counts them; a safe one still goes off when touched; the console gives
## the same; a respawn leaves the mines as they are.

const GQUAN: StringName = &"narn_gquan"

var main: Main = null
var source: FakeInputSource = null
var own: CapitalShip = null
var field: MineField = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false
	if main != null:
		main.debug_fire = false


func _start(ship: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	own = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null
	field = MineField.battle(main.world)


# Arms in `seconds`, so a mine is live once its ship is clear of it.
func _arms_after(seconds: float) -> void:
	var numbers: PackedFloat64Array = MineKinds.numbers(MineKinds.ENERGY)
	numbers[2] = seconds
	field.rows.set_spec(MineKinds.ENERGY, numbers)


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


# One drop on the trigger, its cycle waited out first.
func _drop() -> void:
	(main.ship as FlownCapital).weapons.mode = FlownWeapons.Mode.MINES
	var before: int = field.mines_laid
	main.debug_fire = true
	for _i: int in 1900:
		await _ticks(1)
		if field.mines_laid > before:
			break
	main.debug_fire = false
	assert_eq(field.mines_laid - before, 2, "one from each tail")
	await _ticks(int(OwnShipOrders.STATUS_EVERY_S * 60.0) + 1)  # the HUD has read them


func _row() -> Dictionary:
	for row: Dictionary in main._build_hud_input().ship_rows:
		if str(row["label"]).begins_with("MINES"):
			return row
	return {}


func _entry() -> Dictionary:
	return CapitalPage.systems(own, TurretOrders.Order.AT_WILL, "", MineLayers.standing(own)).back()


# A raider at rest `metres` from mine `slot` along the World's x.
func _raider_by(slot: int, metres: float) -> Combatant:
	assert_true(_exec("spawn raider ai 2500").ok)
	await _ticks(1)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE).back()
	raider.ship.set_physics_process(false)
	raider.damageable.hull.max_hp = 1.0e6
	raider.damageable.hull.hp = 1.0e6
	_put(raider, slot, metres)
	return raider


func _put(raider: Combatant, slot: int, metres: float) -> void:
	var info: Array = field.rows.info(slot)
	raider.ship.global_transform = Transform3D(Basis.IDENTITY, field.to_global(info[4]) + Vector3(metres, 0.0, 0.0))
	raider.ship.linear_velocity = main.world.rest_velocity() + (info[5] as Vector3)
	SimCore.for_tree(get_tree()).sync_now()


func test_a_ship_in_shock_lays_no_mines() -> void:
	await _start(GQUAN)
	(main.ship as FlownCapital).weapons.mode = FlownWeapons.Mode.MINES
	CapitalRecovery.of(main.world).shock(own, 1.0)
	main.debug_fire = true
	await _ticks(50)
	assert_eq(field.mines_laid, 0, "nothing in shock")
	await _ticks(60)
	main.debug_fire = false
	assert_eq(field.mines_laid, 2, "its first drop once it is over")


func test_one_press_makes_every_mine_safe_and_the_next_makes_them_live() -> void:
	await _start(GQUAN)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms._console_entries(), PackedStringArray(["jump point", "mines", "babylon 5"]))
	assert_eq(main.comms.menu.radial.slots()[1]["sub"], "none laid")
	await _press(InputAdapter.RADIAL_BACK)
	assert_eq(_row(), {}, "no row before the first is laid")
	await _drop()
	assert_eq([_row()["label"], _row()["state"]], ["MINES 2", "2 ARMING"])
	assert_almost_eq(float(_row()["share"]), 2.0 / 6.0, 0.001, "of the six it may have out")
	assert_eq(_row()["state_color"], HudLayout.LINE_COLOR)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.radial.slots()[1]["sub"], "make 2 safe")
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_false(main.comms.is_open(), "sent with the second press")
	assert_eq(main._build_hud_input().ack_line, "MINES: 2 MADE SAFE")
	assert_eq([_row()["state"], _row()["bar"], _row()["state_color"]], ["SAFE", HudLayout.AMBER, HudLayout.AMBER])
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.radial.slots()[1]["sub"], "make 2 live")
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(main._build_hud_input().ack_line, "MINES: 2 MADE LIVE")
	assert_eq(_row()["state"], "2 ARMING", "their time is not over yet")
	assert_push_error_count(0)


func test_a_safe_mine_lets_a_raider_by_and_a_touch_sets_it_off() -> void:
	await _start(GQUAN)
	_arms_after(1.0)
	assert_true(_exec("shipcmd mines safe").ok)
	assert_string_contains(_exec("state own_ship").text(), "lays them safe")
	assert_eq(main._build_hud_input().ack_line, "MINES: THOSE YOU LAY WILL BE SAFE")
	await _drop()
	assert_eq(_row()["state"], "SAFE", "laid after the order")
	await _ticks(60 * 20)
	assert_eq(MineLayers.standing(own), PackedInt64Array([0, 0, 2, 6, 1]))
	var slot: int = 0
	var raider: Combatant = await _raider_by(slot, 25.0)
	await _ticks(60)
	assert_eq([field.total_set_off(), field.alive_count()], [0, 2], "20 m off: not set off")
	_put(raider, slot, 0.0)
	await _ticks(3)
	assert_eq(field.by_touch, 1, "flown into, it goes off")
	assert_eq([field.by_blast, field.alive_count()], [1, 0], "and its blast sets off the one beside it")
	main.ships.release(raider)
	# Another drop, made live again from far off.
	await _drop()
	await _ticks(60 * 10)
	main.ship.reset_to(Transform3D(own.basis, own.position + Vector3(0.0, 60000.0, 0.0)))
	await _ticks(3)
	assert_true(_exec("shipcmd mines live").ok)
	assert_eq(MineLayers.standing(own).slice(0, 3), PackedInt64Array([2, 0, 0]), "60 km away")
	assert_eq(_row()["state"], "2 LIVE")


func test_a_live_mine_goes_off_on_a_raider_near_it() -> void:
	await _start(GQUAN)
	_arms_after(1.0)
	await _drop()
	assert_eq(MineLayers.standing(own)[MineLayers.Standing.LIVE], 0, "its ship is beside them")
	main.ship.reset_to(Transform3D(own.basis, own.position + Vector3(0.0, 5000.0, 0.0)))
	await _ticks(70)
	assert_eq(MineLayers.standing(own)[MineLayers.Standing.LIVE], 2, "a second over and clear of the ship")
	await _raider_by(0, 25.0)
	await _ticks(60)
	assert_gt(field.by_trigger, 0)


func test_a_respawn_leaves_the_mines_as_they_are_and_lays_live_ones() -> void:
	await _start(GQUAN)
	assert_true(_exec("shipcmd mines safe").ok)
	await _drop()
	main.respawn()
	await _ticks(2)
	assert_eq(MineLayers.standing(own), PackedInt64Array([0, 0, 2, 6, 0]), "its mines are still safe, those to come are live")
	assert_eq(_entry()["sub"], "make 2 live")
	await _drop()
	assert_eq(_row()["state"], "2 ARMING, 2 SAFE")
	assert_eq(_row()["state_color"], HudLayout.AMBER)
	assert_eq(_entry()["sub"], "make 4 safe")


func test_only_a_hull_that_lays_mines_takes_the_order() -> void:
	await _start(&"ea_omega")
	assert_eq(MineLayers.standing(own), MineLayers.NONE_LAID)
	var said: ConsoleResult = _exec("shipcmd mines safe")
	assert_false(said.ok)
	assert_string_contains(said.text(), "lays no mines")
	assert_string_contains(_exec("state own_ship.mines").text(), "none")
	assert_eq(main.ship_swap.swap_to(GQUAN), "")
	await _ticks(3)
	own = (main.ship as FlownCapital).capital
	assert_false(_exec("shipcmd mines often").ok)
	assert_true(_exec("shipcmd mines safe").ok)
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(3)
	assert_false(_exec("shipcmd mines live").ok, "a fighter")
