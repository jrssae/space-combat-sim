extends TestSteps
## A flown capital's orders on the real main scene (Q207): the comms menu opens on "Your ship" with the selected station or ally as
## one entry; the turrets take on my target, cease fire and at will, their interceptors and the trigger's weapons none of them; an
## order ends with a respawn or a change of ship; the console gives the same.

const OMEGA: StringName = &"ea_omega"

var main: Main = null
var source: FakeInputSource = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false  # the capitals met here are alone


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false
	Factions.reset()
	if main != null:
		main.debug_fire = false


func _start(ship: StringName) -> FlownCapital:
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
	return main.ship as FlownCapital


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


# A hostile or allied capital at `at` in the flown one's frame, holding its fire.
func _capital(type: StringName, faction: StringName, label: String, at: Vector3) -> CapitalShip:
	var seat := main.ship as FlownCapital
	var cap: CapitalShip = CapitalShip.create(type, faction, label, main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(seat.capital.transform * at), seat.capital.basis)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity())
	cap.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	await _ticks(2)
	return cap


# A raider that stands still at `at` in the flown capital's frame.
func _raider(at: Vector3) -> Combatant:
	assert_true(_exec("spawn raider ai 2500").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.reset_to(main.world.global_transform.affine_inverse() * (main.ship as FlownCapital).capital.global_transform * Transform3D(Basis.IDENTITY, at))
	raider.ship.set_physics_process(false)
	return raider


# The targets of the flown capital's own turrets (those off the trigger), one a mount.
func _turret_targets() -> Array[int]:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var out: Array[int] = []
	for k: int in guns.mounts_of((main.ship as FlownCapital).capital):
		if FlownWeapons.mode_of_gun(guns.state(k)["mount"]) == FlownWeapons.Mode.OWN:
			out.append(int(guns.state(k)["target"]))
	return out


func _turret_shots() -> int:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var n: int = 0
	for k: int in guns.mounts_of((main.ship as FlownCapital).capital):
		if FlownWeapons.mode_of_gun(guns.state(k)["mount"]) == FlownWeapons.Mode.OWN:
			n += int(guns.state(k)["shots"])
	return n


func _entries() -> PackedStringArray:
	return main.comms._console_entries()


func test_the_menu_opens_on_your_ship_and_three_presses_order_the_turrets() -> void:
	var seat: FlownCapital = await _start(OMEGA)
	await _press(InputAdapter.COMMS_MENU)
	assert_true(main.comms.is_open())
	assert_eq(main.comms.menu.page_title(), "YOUR SHIP   %s" % seat.ship_name)
	assert_string_starts_with(seat.ship_name, "EAS ")
	assert_eq(_entries(), PackedStringArray(["turrets", "jump point", "babylon 5"]), "no wings and no mines")
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "at will")
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq(main.comms.menu.page_title(), "TURRETS")
	assert_eq(_entries(), PackedStringArray(["on my target", "cease fire", "at will"]))
	await _press(InputAdapter.RADIAL_SELECT)
	assert_false(main.comms.is_open(), "sent")
	assert_false(get_tree().paused)
	assert_eq(main.own_ship.turrets.order_of(seat.capital), TurretOrders.Order.MY_TARGET, "the first entry was lit")
	# By the keys: the menu, 1, then 2.
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "on my target", "the ring says what they are under")
	await _press(InputAdapter.RADIAL_ENTRIES[0])
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "now: none selected")
	await _press(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(main.own_ship.turrets.order_of(seat.capital), TurretOrders.Order.CEASE_FIRE)
	assert_push_error_count(0)


func test_the_selected_station_and_an_ally_are_one_entry_of_your_ship() -> void:
	await _start(OMEGA)
	if main.far_props.station != null:
		assert_true(main.ship.targeting.select_by_name(Station.DISPLAY_NAME))
		await _ticks(1)
		await _press(InputAdapter.COMMS_MENU)
		assert_eq(_entries(), PackedStringArray(["turrets", "jump point", "babylon 5"]))
		await _press(InputAdapter.RADIAL_ENTRIES[2])
		assert_eq(main.comms.menu.page_title(), CommsMenuDirector.STATION_TITLE)
		assert_eq(_entries(), PackedStringArray(["launch wing", "recall", "defense grid", "fire support", "fighter support", "shelter", "sitrep", "repairs"]), "its page as ever")
		await _press(InputAdapter.RADIAL_BACK)
		assert_string_starts_with(main.comms.menu.page_title(), "YOUR SHIP")
		await _press(InputAdapter.RADIAL_BACK)
	await _capital(OMEGA, Factions.EARTH_ALLIANCE, "ACHILLES", Vector3(6000.0, 0.0, 0.0))
	assert_true(main.ship.targeting.select_by_name("ACHILLES"))
	await _ticks(2)
	assert_true(_exec("commsmenu open").ok)
	assert_eq(_entries(), PackedStringArray(["turrets", "jump point", "achilles"]))
	assert_true(_exec("commsmenu pick achilles").ok)
	assert_eq(main.comms.menu.page_title(), "ACHILLES")
	assert_true(_exec("commsmenu pick sitrep").ok)
	assert_eq(main.capital_orders.given, 1, "its captain answered")


func test_a_hull_with_nothing_to_order_opens_babylon_5s_the_selected_page_or_says_so() -> void:
	await _start(&"ea_asimov")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), CommsMenuDirector.STATION_TITLE)
	await _press(InputAdapter.RADIAL_BACK)
	main.far_props.station.targetable.faction = &"narn"
	Factions.table().set_relation(Factions.EARTH_ALLIANCE, &"narn", Factions.Relation.NEUTRAL)
	await _press(InputAdapter.COMMS_MENU)
	assert_false(main.comms.is_open(), "no friend to call")
	assert_false(get_tree().paused)
	assert_eq(main._build_hud_input().ack_line, OwnShipOrders.NOTHING.to_upper())
	assert_false(_exec("shipcmd turrets cease").ok, "it has none")
	await _capital(OMEGA, Factions.EARTH_ALLIANCE, "ACHILLES", Vector3(6000.0, 0.0, 0.0))
	assert_true(main.ship.targeting.select_by_name("ACHILLES"))
	await _ticks(2)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "ACHILLES", "the ally's page at once")
	await _press(InputAdapter.RADIAL_BACK)
	await _ticks(int(OwnShipOrders.NOTICE_S * 60.0))
	assert_eq(main.own_ship.notice_text(), "")


func test_a_fighters_menu_is_the_wings_still() -> void:
	await _start(ShipCatalog.PLAYER_TYPE)
	assert_null(main.own_ship.flown())
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), CommsMenuDirector.CALL_TITLE, "a wing to call, nobody to order yet")
	await _press(InputAdapter.RADIAL_BACK)
	assert_false(_exec("shipcmd turrets cease").ok)


func test_under_a_cease_fire_the_turrets_track_and_the_trigger_still_fires() -> void:
	var seat: FlownCapital = await _start(OMEGA)
	assert_true(_exec("shipcmd turrets cease").ok)
	assert_string_contains(_exec("state own_ship").text(), "cease fire")
	var raider: Combatant = await _raider(Vector3(0.0, 900.0, -900.0))
	await _ticks(300)
	assert_true(_turret_targets().has(raider.ship.get_instance_id()), "they follow it")
	assert_eq(_turret_shots(), 0, "and hold")
	assert_false(CapitalGuns.of(main.world).interceptors_held(seat.capital), "the interceptors are never held")
	var before: int = CapitalGuns.of(main.world).shots
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	assert_gt(CapitalGuns.of(main.world).shots, before, "the guns on the trigger are the pilot's")
	assert_true(_exec("shipcmd turrets will").ok)
	await _ticks(30)
	assert_gt(_turret_shots(), 0, "released, they fire at once")


func test_on_my_target_follows_the_selection_and_fires_at_will_with_none() -> void:
	await _start(&"centauri_vorchan")  # its turrets look ahead and are anti-fighter guns: a warship is theirs only when the pilot says so
	Factions.table().set_relation(Factions.EARTH_ALLIANCE, Factions.RAIDERS, Factions.Relation.HOSTILE)
	var near: CapitalShip = await _capital(OMEGA, Factions.RAIDERS, "SCAVENGER", Vector3(500.0, 0.0, -1900.0))
	var far: CapitalShip = await _capital(OMEGA, Factions.RAIDERS, "MARAUDER", Vector3(-500.0, 0.0, -2300.0))
	assert_true(_exec("shipcmd turrets target").ok)
	for picked: CapitalShip in [near, far, near]:
		assert_true(main.ship.targeting.select_by_name(picked.targetable.display_name))
		await _ticks(60)
		var held: Array[int] = _turret_targets()
		assert_gt(held.count(picked.get_instance_id()), 0, "%s is taken" % picked.name)
		assert_eq(held.count((far if picked == near else near).get_instance_id()), 0, "by all that bear: none stays on the other")
	assert_true(main.ship.targeting.select_subsystem("engines"))
	await _ticks(60)
	var raw: Array = SimCore.for_tree(get_tree()).core.capital_brain_state((main.ship as FlownCapital).capital.get_instance_id())
	assert_eq([int(raw[11]), int(raw[12])], [near.get_instance_id(), CapitalOrders.PARTS["engines"]], "and the part picked on it")
	assert_string_contains(_exec("state own_ship").text(), "SCAVENGER ENGINES")
	main.ship.targeting.clear_selection()
	await _ticks(60)
	raw = SimCore.for_tree(get_tree()).core.capital_brain_state((main.ship as FlownCapital).capital.get_instance_id())
	assert_eq([int(raw[11]), bool(raw[14])], [0, false], "none selected: each picks its own")
	assert_gt(_turret_targets().filter(func(id: int) -> bool: return id != 0).size(), 0, "at will")


func test_the_omegas_aft_beams_obey_and_one_that_is_on_stops_at_once() -> void:
	var seat: FlownCapital = await _start(OMEGA)
	await _capital(OMEGA, Factions.RAIDERS, "SCAVENGER", Vector3(0.0, 0.0, 3500.0))
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	for _i: int in 900:
		await _ticks(1)
		if beams.lines_last > 0 and _firing(seat) > 0:
			break
	assert_gt(_firing(seat), 0, "an aft beam is on")
	assert_true(_exec("shipcmd turrets cease").ok)
	await _ticks(2)
	assert_eq(_firing(seat), 0, "off")
	assert_eq(beams.lines_last, 0, "nothing drawn")
	beams.ready_now(seat.capital)
	await _ticks(300)
	assert_eq(_firing(seat), 0, "nor on again, though ready")
	assert_true(_exec("shipcmd turrets will").ok)
	await _ticks(200)
	assert_gt(_firing(seat), 0)


func _firing(seat: FlownCapital) -> int:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var n: int = 0
	for k: int in beams.beams_of(seat.capital):
		n += 1 if int(beams.state(k)["phase"]) == CapitalBeams.PHASE_FIRING else 0
	return n


func test_an_order_outlasts_a_jump_and_ends_with_a_respawn_or_another_ship() -> void:
	var seat: FlownCapital = await _start(OMEGA)
	var raider: Combatant = await _raider(Vector3(0.0, 900.0, -900.0))
	assert_true(_exec("shipcmd turrets cease").ok)
	await _ticks(60)
	seat.set_away(true)
	await _ticks(3)
	seat.set_away(false)
	var before: int = _turret_shots()
	await _ticks(240)
	assert_eq(_turret_shots(), before, "back from a jump they still hold")
	assert_true(raider.damageable.hull.fraction() > 0.0)
	main.respawn()
	await _ticks(2)
	assert_eq(main.own_ship.turrets.order_of(seat.capital), TurretOrders.Order.AT_WILL, "a respawn")
	assert_true(_exec("shipcmd turrets cease").ok)
	assert_eq(main.ship_swap.swap_to(&"ea_nova"), "")
	await _ticks(3)
	assert_eq(main.own_ship.turrets.order_of((main.ship as FlownCapital).capital), TurretOrders.Order.AT_WILL, "another ship")
	assert_eq(main.own_ship.turrets._orders.size(), 0, "and the old one's is forgotten")
	assert_push_error_count(0)
