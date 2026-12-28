extends TestSteps
## A flown capital's rows on the HUD, on the real main scene (Q207): what they count is what the native rows hold, mount by mount;
## they follow orders, losses and the selection; they are read a few times a second and not each frame; a fighter and a hull with
## neither turrets nor interceptors have none; a line confirms each order.

const OMEGA: StringName = &"ea_omega"

var main: Main = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false
	Factions.reset()


func _start(ship: StringName) -> CapitalShip:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	return (main.ship as FlownCapital).capital if main.ship is FlownCapital else null


# An enemy Omega at `at` in the flown capital's frame, holding its fire.
func _enemy(own: CapitalShip, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(OMEGA, Factions.RAIDERS, "SCAVENGER", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(own.transform * at), own.basis)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity())
	cap.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	await _ticks(60)
	return cap


# The counts made the slow way, from each mount's own state.
func _by_hand(own: CapitalShip, order: int) -> PackedInt64Array:
	var out: PackedInt64Array = CapitalStatus.NONE.duplicate()
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var states: Array[Dictionary] = []
	for k: int in guns.mounts_of(own):
		if FlownWeapons.mode_of_gun(guns.state(k)["mount"]) == FlownWeapons.Mode.OWN:
			states.append(guns.state(k))
	for k: int in beams.beams_of(own):
		if FlownWeapons.mode_of_beam(beams.state(k)["mount"]) == FlownWeapons.Mode.OWN:
			states.append(beams.state(k))
	for s: Dictionary in states:
		out[CapitalStatus.Count.TURRETS] += 1
		if bool(s["works"]):
			out[CapitalStatus.Count.WORKING] += 1
			out[CapitalStatus.Count.ENGAGED] += 1 if int(s["target"]) != 0 else 0
			out[CapitalStatus.Count.BEARING] += 1 if order != 0 and int(s["target"]) == order else 0
	for k: int in guns.interceptors_of(own):
		out[CapitalStatus.Count.INTERCEPTORS] += 1
		out[CapitalStatus.Count.INTERCEPTORS_WORKING] += 1 if bool(guns.state(k)["works"]) else 0
	return out


func _states() -> Array:
	return main._build_hud_input().ship_rows.map(func(r: Dictionary) -> String: return r["state"])


func test_the_counts_are_the_native_rows_own() -> void:
	var own: CapitalShip = await _start(OMEGA)
	assert_eq(CapitalStatus.counts(own), _by_hand(own, 0), "with nobody about")
	assert_eq(CapitalStatus.counts(own)[CapitalStatus.Count.TURRETS], TurretOrders.weapons_of(own), "the weapons that take the orders")
	var enemy: CapitalShip = await _enemy(own, Vector3(900.0, 0.0, 2500.0))
	assert_true(main.ship.targeting.select_by_name("SCAVENGER"))
	assert_true(_exec("shipcmd turrets target").ok)
	await _ticks(60)
	var counted: PackedInt64Array = CapitalStatus.counts(own)
	assert_eq(counted, _by_hand(own, enemy.get_instance_id()))
	assert_gt(counted[CapitalStatus.Count.BEARING], 0, "some bear on it")
	assert_eq(_states()[0], "ON MY TARGET   %d OF 20 BEARING" % counted[CapitalStatus.Count.BEARING])
	assert_eq(CapitalStatus.counts(enemy)[CapitalStatus.Count.WORKING], 0, "one that holds its fire has none working")


func test_a_lost_turret_and_interceptor_shorten_their_bars() -> void:
	var own: CapitalShip = await _start(OMEGA)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var turret: int = -1
	for k: int in guns.mounts_of(own):
		if FlownWeapons.mode_of_gun(guns.state(k)["mount"]) == FlownWeapons.Mode.OWN:
			turret = k
	var all: int = guns.interceptors_of(own).size()
	for k: int in [turret, guns.interceptors_of(own)[0]]:
		var name_of: String = str(guns.state(k)["mount"]["name"])
		own.damage.mounts[name_of].hp = 1.0  # one point left, so the hit takes the mount and spares its section
		own.damage.hit_mount(name_of, 1.0)
	await _ticks(20)
	var rows: Array[Dictionary] = main._build_hud_input().ship_rows
	assert_almost_eq(float(rows[0]["share"]), 0.95, 0.001)
	assert_almost_eq(float(rows[1]["share"]), float(all - 1) / float(all), 0.001)
	assert_string_ends_with(rows[0]["state"], "OF 19 ENGAGED")
	assert_eq(CapitalStatus.counts(own), _by_hand(own, 0))
	assert_string_contains(_exec("state own_ship.status").text() + _exec("shipcmd status").text(), "TURRETS 95%: AT WILL")


func test_an_order_shows_at_once_and_a_line_confirms_it() -> void:
	var own: CapitalShip = await _start(OMEGA)
	for case: Array in [["cease", "CEASE FIRE", "TURRETS: HOLDING FIRE"], ["target", "ON MY TARGET   NONE: AT WILL", "TURRETS: NO HOSTILE SELECTED, FIRING AT WILL"],
			["will", "AT WILL   0 OF 20 ENGAGED", "TURRETS: FIRING AT WILL"]]:
		main._build_hud_input()
		assert_true(_exec("shipcmd turrets %s" % case[0]).ok)
		assert_eq(_states(), [case[1], "ON"], "the very next frame")
		assert_eq(main._build_hud_input().ack_line, case[2])
	await _ticks(int(OwnShipOrders.NOTICE_S * 60.0) + 1)
	assert_eq(main._build_hud_input().ack_line, "", "for a few seconds")
	await _enemy(own, Vector3(900.0, 0.0, 2500.0))
	assert_true(main.ship.targeting.select_by_name("SCAVENGER"))
	assert_true(main.ship.targeting.select_subsystem("engines"))
	main.own_ship.run_payload(CapitalPage.turret_ring(own, TurretOrders.Order.AT_WILL, "")[0]["payload"])
	assert_eq(main._build_hud_input().ack_line, "TURRETS: ON SCAVENGER ENGINES", "from the menu too")
	assert_true(_exec("shipcmd turrets cease").ok)
	main.respawn()
	assert_string_starts_with(str(_states()[0]), "AT WILL", "a respawn ends the order, and the row says so")


func test_the_collapsers_recharge_counts_down_and_a_second_shot_is_refused() -> void:
	var own: CapitalShip = await _start(&"shadow_battlecrab")
	var last: Callable = func() -> Dictionary: return main._build_hud_input().ship_rows[-1]
	assert_ne(str(last.call()["label"]), "COLLAPSER", "ready: nothing to say")
	assert_true(_exec("vortex open departure").ok)
	assert_true(_exec("collapser fire").ok)
	var collapser: JumpCollapser = JumpCollapser.of(main.world)
	for _i: int in 60 * 20:
		if collapser.fired_count > 0:
			break
		await _ticks(1)
	assert_eq(collapser.fired_count, 1)
	await _ticks(90)
	assert_eq([last.call()["label"], last.call()["state"]], ["COLLAPSER", "RECHARGES 59 S"])
	assert_almost_eq(float(last.call()["share"]), 1.5 / 60.0, 0.01)
	assert_string_contains(_exec("collapser fire").text(), "the vortex collapser recharges, 59 s")
	main.respawn()
	assert_eq(collapser.recharge_left_s(own), 0.0, "as new")
	assert_ne(str(last.call()["label"]), "COLLAPSER")


func test_the_rows_are_read_a_few_times_a_second_not_each_frame() -> void:
	await _start(OMEGA)
	var before: int = main.own_ship.status_reads
	for _i: int in 60:
		await _ticks(1)
		for _frame: int in 3:
			main._build_hud_input()
	assert_between(main.own_ship.status_reads - before, 4, 6, "in a second of 180 frames")


func test_only_a_hull_with_turrets_or_interceptors_has_rows() -> void:
	await _start(ShipCatalog.PLAYER_TYPE)
	assert_eq(main._build_hud_input().ship_rows, [] as Array[Dictionary], "a fighter")
	assert_false(_exec("shipcmd status").ok)
	assert_eq(_exec("state own_ship.status").ok, true)
	# Each hull in turn, in the same seat.
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_capital(type):
			continue
		assert_eq(main.ship_swap.swap_to(type), "", str(type))
		await _ticks(3)
		var own: CapitalShip = (main.ship as FlownCapital).capital
		var labels: Array = main._build_hud_input().ship_rows.map(func(r: Dictionary) -> String: return r["label"])
		var expected: Array = []
		if TurretOrders.weapons_of(own) > 0:
			expected.append("MAIN WEAPON" if type == &"vree_xill" else "TURRETS")
		if not CapitalGunMounts.interceptors_of(own.hardpoints(), type).is_empty():
			expected.append("INTERCEPTORS")
		# This session has no fighters, but the pieces a hull is joined of are always there.
		if WarshipRacks.of(own) is JoinedPieces:
			expected.append("LOWER SHIPS 2")
		if MainGun.of(own) != null:
			expected.append("BIG GUN")
		if not MassDriver.block_of(own.hardpoints()).is_empty():
			expected.append("MASS DRIVER")
		assert_eq(labels, expected, str(type))
