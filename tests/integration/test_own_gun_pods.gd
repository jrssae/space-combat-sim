extends TestSteps
## The player in EAS Jack-in-the-Box on the real main scene (`OwnGunPods`): the comms menu's "Your ship" opens and shuts the pods in one
## press each, the turrets take the warships' three orders, the HUD and the console show both, and a respawn or a change of ship ends them.

const BAIT: StringName = &"saturn_4_bait"

var main: Main = null
var source: FakeInputSource = null
var pods: GunPods = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false
	Factions.reset()


func _start(ship: StringName = BAIT) -> void:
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
	pods = main.combatant.gun_pods


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func _entries() -> PackedStringArray:
	return main.comms._console_entries()


func _hud() -> Dictionary:
	var out: Dictionary = {}
	for row: Dictionary in main._build_hud_input().ship_rows:
		out[row["label"]] = row["state"]
	return out


func test_the_menu_opens_the_pods_in_two_presses_and_shuts_them_the_same_way() -> void:
	await _start()
	assert_not_null(pods)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "YOUR SHIP   EAS Jack-in-the-Box")
	assert_eq(_entries(), PackedStringArray(["open pods", "turrets", "babylon 5"]))
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "now shut")
	await _press(InputAdapter.RADIAL_SELECT)
	assert_false(main.comms.is_open(), "sent")
	assert_true(pods.ordered_open)
	assert_eq(main._build_hud_input().ack_line, "PODS: OPENING")
	assert_eq(_hud()["PODS"], "OPENING")
	await _ticks(480)
	assert_eq(_hud()["PODS"], "OPEN")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(_entries()[0], "shut pods")
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "now open")
	await _press(InputAdapter.RADIAL_SELECT)
	assert_false(pods.ordered_open)
	assert_push_error_count(0)


func test_the_turrets_take_a_warships_orders() -> void:
	await _start()
	var body: int = main.ship.get_instance_id()
	var core: Object = SimCore.current().core
	assert_true(_exec("spawn raider ai 1500").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.set_physics_process(false)
	assert_true(main.ship.targeting.select_nearest_hostile())
	await _ticks(1)
	await _press(InputAdapter.COMMS_MENU)
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(_entries(), PackedStringArray(["on my target", "cease fire", "at will"]))
	await _press(InputAdapter.RADIAL_ENTRIES[0])
	assert_eq(main.own_ship.pods.order(), TurretOrders.Order.MY_TARGET)
	assert_eq(int(core.turret_focus(body)), raider.ship.get_instance_id(), "with the trigger let go")
	assert_true(_exec("shipcmd turrets cease").ok)
	await _ticks(2)
	assert_eq(int(core.turret_focus(body)), 0)
	assert_eq(int(core.ship_turret_orders(body)), 3, "every gun holds its fire")
	assert_true(_exec("shipcmd turrets will").ok)
	assert_eq(int(core.ship_turret_orders(body)), 2, "and goes for any hostile again")


func test_the_console_orders_the_pods_and_the_provider_tells_how_they_stand() -> void:
	await _start()
	assert_true(_exec("shipcmd pods open").ok)
	assert_string_contains(_exec("state own_ship.pods").text(), "4 of 4 left")
	assert_eq(int(SimCore.current().core.ship_turret_orders(main.ship.get_instance_id())), 2, "every gun hunts")
	assert_true(_exec("shipcmd pods shut").ok)
	assert_false(_exec("shipcmd pods ajar").ok)
	assert_string_contains(_exec("shipcmd status").text(), "PODS 100%")
	for pod: String in pods.hp.keys():
		pods.hurt(pod, 1.0e6)
	await _ticks(2)
	assert_false(_exec("shipcmd pods open").ok, "none is left to open")
	assert_eq(main.own_ship.page({})["entries"].size(), 1, "the turrets alone")


func test_a_respawn_gives_a_whole_ship_with_its_pods_shut_and_its_guns_at_will() -> void:
	await _start()
	_exec("shipcmd pods open")
	_exec("shipcmd turrets cease")
	pods.hurt("pod_1l", 1.0e6)
	await _ticks(3)
	assert_eq(pods.left(), 3)
	main.respawn()
	await _ticks(3)
	assert_eq(pods.left(), 4)
	assert_eq(pods.state(), GunPods.State.SHUT)
	assert_eq(main.own_ship.pods.order(), TurretOrders.Order.AT_WILL)
	assert_eq(int(SimCore.current().core.ship_turret_orders(main.ship.get_instance_id())), 2)


func test_an_ordinary_freighter_has_no_such_orders() -> void:
	await _start(&"saturn_4_transport")
	assert_null(pods)
	assert_false(main.own_ship.has_orders())
	assert_eq(main._build_hud_input().ship_rows.size(), 0)
	assert_false(_exec("shipcmd pods open").ok)


# The bait ship's turrets, in the pods and out, are in play in the core and its pods open at the menu's order.
func _assert_pods_work(from: String) -> void:
	pods = main.combatant.gun_pods
	assert_not_null(pods, from)
	assert_eq(pods.state(), GunPods.State.SHUT, from)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(_entries()[0], "open pods", from)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq(_hud()["PODS"], "OPENING", from)
	await _ticks(480)
	assert_eq(_hud()["PODS"], "OPEN", from)
	var core: Object = SimCore.current().core
	for mount: TurretMount in main.combatant.turrets:
		assert_true(bool(core.turret_state(mount.slot())["live"]), "%s: %s is in play" % [from, mount.mount_name])


func test_the_pods_open_and_the_guns_fire_after_a_change_of_ship() -> void:
	await _start(&"starfury_aurora")
	for from: StringName in [&"starfury_aurora", &"saturn_4_transport", &"ea_omega"]:
		if main.services.player_type() != from:
			_pick_ship(main, from)
			await _ticks(3)
		_pick_ship(main, BAIT)
		await _ticks(3)
		await _assert_pods_work("from %s" % from)
	main.respawn()
	await _ticks(480)  # the open pods shut
	await _assert_pods_work("after a respawn")
	assert_true(_exec("spawn raider ai 900").ok)
	var shot: Callable = func(inside: bool) -> int:
		var n: int = 0
		for mount: TurretMount in main.combatant.turrets:
			n += mount.shots if mount.pod.is_empty() != inside else 0
		return n
	for i: int in 40:
		if shot.call(true) > 0 and shot.call(false) > 0:
			break
		await _ticks(30)
	assert_gt(shot.call(true), 0, "the guns in the pods fire at a raider")
	assert_gt(shot.call(false), 0, "and so do those outside")


func test_every_hulls_turrets_are_in_play_after_a_change_of_ship() -> void:
	await _start(&"starfury_aurora")
	var core: Object = SimCore.current().core
	for type: StringName in [&"saturn_4_transport", &"saturn_8_transport", &"starfury_aurora", BAIT]:
		_pick_ship(main, type)
		await _ticks(3)
		assert_eq(main.combatant.turrets.is_empty(), type == &"starfury_aurora", "%s has turrets" % type)
		for mount: TurretMount in main.combatant.turrets:
			assert_true(bool(core.turret_state(mount.slot())["live"]), "%s: %s" % [type, mount.mount_name])
