extends StandingCase
## How the factions stand to the player himself, in the real free-flight scene: his hits on ships that are not his enemies bring
## calls and then the ship's side and its friends against him, and nobody else; Babylon 5 and the Earth Alliance make him a renegade; it
## lasts through a change and a loss of his ship; his own wing goes with him or leaves him. `StandingRule` has the counting.

# --- what counts -------------------------------------------------------------------------------------------------------


func test_it_counts_in_free_flight_from_the_start_and_nobody_has_turned() -> void:
	assert_true(standing.is_on())
	assert_eq(main.services.player_faction, EA, "he flies for his people until somebody turns on him")
	assert_eq(standing.hud_line(), "")
	assert_eq(Factions.table().side_apart(), &"")


func test_friendly_fire_is_on_unless_the_pilot_turns_it_off() -> void:
	assert_true(bool(SettingsSchema.ENTRIES[&"friendly_fire"]["default"]))
	assert_true(bool(Settings.get_value(&"friendly_fire")), "nothing in a free flight turns it off")


func test_an_attack_of_four_percent_brings_a_warning_and_a_second_makes_them_hostile() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	_hit(narn.damageable, 0.04, narn.targetable)
	assert_true(_said("attack_warning"), standing.last_line)
	assert_eq(standing.standing_of(&"narn"), &"warned")
	assert_false(Factions.is_hostile(standing.own_side(), &"narn"))
	_wait(6.0)
	_hit(narn.damageable, 0.001, narn.targetable)
	assert_true(_said("hostile"), standing.last_line)
	assert_eq(standing.standing_of(&"narn"), &"hostile")
	assert_false(standing.is_renegade())


func test_an_attack_of_six_percent_makes_them_hostile_at_once() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	_hit(narn.damageable, 0.06, narn.targetable)
	assert_eq(standing.standing_of(&"narn"), &"hostile")
	assert_true(_said("hostile"), standing.last_line)
	assert_eq(main.combatant.faction, SIDE)
	assert_eq(main.ship.targeting.system.own_faction, SIDE)
	assert_eq(main.cannon.faction, SIDE)
	assert_eq(standing.hud_line(), "HOSTILE: %s" % Factions.table().display_name(&"narn").to_upper())


func test_a_hit_on_a_ship_he_has_not_selected_is_an_accident() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	_hit(narn.damageable, 0.06)
	assert_true(_said("watch_fire"), standing.last_line)
	assert_eq(standing.standing_of(&"narn"), &"neutral", "however much it took")
	for i: int in 2:
		_wait(10.0)
		_hit(narn.damageable, 0.001)
	assert_true(_said("last_chance"), standing.last_line)
	_wait(10.0)
	_hit(narn.damageable, 0.001)
	assert_eq(standing.standing_of(&"narn"), &"hostile")


func test_friends_of_the_ship_turn_too_and_nobody_else_does() -> void:
	Factions.table().set_relation(&"narn", &"drazi", Factions.Relation.FRIENDLY)
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	_hit(narn.damageable, 0.06, narn.targetable)
	assert_eq(standing.standing_of(&"drazi"), &"hostile")
	assert_eq(standing.standing_of(&"centauri"), &"neutral")
	assert_eq(Factions.relation(EA, &"narn"), Factions.Relation.NEUTRAL, "his people are left alone")


func test_attacking_both_sides_of_a_fight_makes_it_three_sided() -> void:
	Factions.table().set_relation(&"narn", &"centauri", Factions.Relation.HOSTILE)
	var narn: CapitalShip = await _capital(NARN_SHIP, 2000.0, -1000.0)
	var centauri: CapitalShip = await _capital(CENTAURI_SHIP, 2000.0, 1500.0)
	_hit(narn.damageable, 0.06, narn.targetable)
	_hit(centauri.damageable, 0.06, centauri.targetable)
	assert_true(Factions.is_hostile(SIDE, &"narn") and Factions.is_hostile(SIDE, &"centauri") and Factions.is_hostile(&"narn", &"centauri"))


func test_who_is_hostile_from_the_start_brings_no_call() -> void:
	var raider: Combatant = main.ships.acquire("RAIDER 1", main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -900.0)),
			Basis.IDENTITY, main.world.rest_velocity(), null)
	await _ticks(2)
	_hit(raider.damageable, 0.3, raider.targetable)
	assert_eq(standing.given, 0)
	assert_eq(standing.attacks, 0)


func test_a_turret_that_fires_by_itself_does_not_count() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	narn.damageable.apply_hit(HitInfo.new(narn.get_instance_id(), main.ship.get_instance_id(), EA, 500.0, narn.global_position))
	assert_eq(standing.given, 0)


func test_a_ram_is_no_attack() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	narn.damageable.apply_hit(HitInfo.new(narn.get_instance_id(), main.ship.get_instance_id(), EA, 500.0, narn.global_position,
			Vector3.ZERO, 50.0, HitInfo.CAUSE_RAM))
	assert_eq(standing.given, 0)


# --- real shots ----------------------------------------------------------------------------------------------------------


func test_his_own_bolts_are_told_apart_by_what_he_had_selected() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 900.0)
	main.debug_fire = true
	await _ticks(150)
	main.debug_fire = false
	assert_eq(standing.accidents, 1, "one held trigger is one accident")
	assert_eq(standing.attacks, 0)
	assert_true(main.ship.targeting.select_id(narn.targetable.get_instance_id()))
	await _ticks(90)
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	await _ticks(90)
	assert_gt(standing.attacks, 0, "now it is the ship he aims at")


func test_the_guns_of_a_capital_he_flies_count_as_his() -> void:
	assert_eq(main.ship_swap.swap_to(EARTH_SHIP), "")
	await _ticks(3)
	var narn: CapitalShip = await _capital(NARN_SHIP, 2500.0)
	assert_true(main.ship.targeting.select_id(narn.targetable.get_instance_id()))
	main.debug_fire = true
	await _ticks(240)
	main.debug_fire = false
	assert_gt(standing.attacks, 0)
	assert_true(standing.standing_of(&"narn") != &"neutral")
	assert_push_error_count(0)


func test_a_warhead_and_its_blast_are_one_hit() -> void:
	assert_eq(main.ship_swap.swap_to(&"ea_thunderbolt"), "")
	await _ticks(3)
	var narn: CapitalShip = await _capital(NARN_SHIP, 900.0)
	var rack := main.ship.get_node(NodePath(MissileRack.NODE_NAME)) as MissileRack
	CapitalGuns.of(main.world).racks.pull(main.ship.get_instance_id(), null)
	await _ticks(400)
	assert_lt(rack.left, rack.stations.size(), "a round left")
	assert_eq(standing.accidents, 1)
	assert_eq(standing.attacks, 0)
	assert_not_null(narn)


# --- what follows ---------------------------------------------------------------------------------------------------------


func test_a_neutral_warship_opens_fire_on_him_once_its_side_has_turned() -> void:
	DebugConsole.flags.invulnerable = true
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0, 0.0, true)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	await _ticks(180)
	assert_eq(_aiming_at_him(narn), 0, "it leaves a neutral alone")
	assert_eq(guns.shots, 0)
	standing.turn(&"narn", narn.targetable)
	for i: int in 90:
		if guns.shots > 0:
			break
		await _ticks(10)
	assert_gt(_aiming_at_him(narn), 0, "its guns turn to him")
	assert_gt(guns.shots, 0, "and fire")


# How many guns of `cap` have the player for their target.
func _aiming_at_him(cap: CapitalShip) -> int:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var out: int = 0
	for i: int in int(guns.native().count()):
		if guns._owners[i] == cap and int((guns.native().state(i) as Array)[0]) == main.ship.get_instance_id():
			out += 1
	return out


func test_an_attack_on_babylon_five_makes_him_a_renegade() -> void:
	var station: Station = main.services.far_props.station
	_hit(Damageable.of(station), 0.06, station.targetable)
	assert_true(standing.is_renegade())
	assert_true(standing.station_hostile())
	assert_true(_said("renegade"), standing.last_line)
	assert_eq(standing.hud_line(), "RENEGADE")
	assert_ne(main.services.docking.player_refusal(), "")
	main.services.docking.start_player()
	assert_true(_said("dock_refused"), standing.last_line)


func test_babylon_five_lets_five_accidents_pass() -> void:
	var station: Station = main.services.far_props.station
	for i: int in 5:
		_hit(Damageable.of(station), 0.0001)
		_wait(10.0)
	assert_false(standing.station_hostile())
	assert_true(_said("last_chance"), standing.last_line)
	_hit(Damageable.of(station), 0.0001)
	assert_true(standing.station_hostile())


func test_babylon_fives_drum_and_grid_answer_for_the_station() -> void:
	var station: Station = main.services.far_props.station
	assert_eq(PlayerStanding.victim_of(Damageable.of(station.drum_body)), station.targetable)


func test_earth_capitals_take_no_orders_from_a_renegade() -> void:
	var omega: CapitalShip = await _capital(EARTH_SHIP, 2500.0)
	var orders := CapitalOrderRule.new()
	assert_true(orders.takes_orders(standing.own_side(), omega.faction))
	_hit(omega.damageable, 0.06, omega.targetable)
	assert_true(standing.is_renegade())
	assert_false(orders.takes_orders(standing.own_side(), omega.faction))


func test_a_civilian_runs_from_him_and_its_people_turn() -> void:
	main.ensure_pool(&"narn_transport", 1)
	var made: Dictionary = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(&"narn_transport"),
			main.world.to_universe(main.ship.global_position), 3)
	var trader: Combatant = main.ships.acquire("TRADER", main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -1500.0)),
			main.ship.global_basis, main.world.rest_velocity(), made["brain"] as PilotBrain, &"narn_transport")
	await _ticks(60)
	assert_ne(_behaviour(trader), "retreat", "it pays a neutral no heed")
	_hit(trader.damageable, 0.06, trader.targetable)
	assert_true(_said("hostile"), standing.last_line)
	assert_true(Factions.is_hostile(standing.own_side(), trader.faction), "its people's warships turn with it")
	await _ticks(120)
	assert_eq(_behaviour(trader), "retreat", "it runs")


func _behaviour(c: Combatant) -> String:
	return String((c.driver.brain as AiPilot).describe().get("behaviour", ""))


func test_his_wing_fights_beside_him_against_another_people() -> void:
	var mate: Combatant = await _with_wingman()
	standing.turn(&"narn")
	assert_eq(mate.faction, SIDE)
	assert_eq(mate.targetable.faction, SIDE)
	main.ships.release(mate)
	await _ticks(70)
	assert_eq(mate.faction, EA, "a ship that left him flies for its own people again")


func test_his_wing_leaves_a_renegade() -> void:
	var mate: Combatant = await _with_wingman()
	standing.turn(EA)
	var line: String = standing.last_line
	assert_true(_pool_of("renegade").any(func(t: String) -> bool: return line.matchn(t.replace("{you}", "*").replace("{ship}", "*"))), line)
	assert_eq(mate.faction, EA)
	assert_true(Factions.is_hostile(main.combatant.faction, mate.faction))
	assert_ne(main.wings.hull_refusal(_led_by_player(), mate), "", "and does not come back")


func _led_by_player() -> Wing:
	var wing := Wing.new()
	wing.leader = main.combatant
	return wing


func test_it_lasts_through_a_change_and_a_loss_of_his_ship_and_ends_with_the_flight() -> void:
	standing.turn(&"narn")
	assert_eq(main.ship_swap.swap_to(&"ea_thunderbolt"), "")
	await _ticks(3)
	assert_eq(main.combatant.faction, SIDE)
	assert_eq(standing.standing_of(&"narn"), &"hostile")
	main.respawn()
	await _ticks(3)
	assert_eq(standing.standing_of(&"narn"), &"hostile")
	main.free()
	assert_eq(Factions.table().side_apart(), &"")
	await _main()
	assert_eq(standing.standing_of(&"narn"), &"neutral")


func test_a_renegade_starts_again_out_of_babylon_fives_reach() -> void:
	main.start_by_hull = true
	standing.turn(EA)
	main.respawn()
	await _ticks(3)
	var station: Station = main.services.far_props.station
	assert_gt(main.ship.global_position.distance_to(station.global_position), station.grid.alert.threat_radius_m)


func test_one_call_from_each_side_when_he_comes_near_their_fight() -> void:
	Factions.table().set_relation(&"narn", &"centauri", Factions.Relation.HOSTILE)
	await _capital(NARN_SHIP, 2000.0, -500.0)
	await _capital(CENTAURI_SHIP, 5000.0, 1500.0)
	await _ticks(130)
	assert_eq(standing.given, 2)
	assert_true(_said("stay_out"), standing.last_line)
	await _ticks(130)
	assert_eq(standing.given, 2)


func test_a_warning_gives_way_to_what_overtakes_it_and_others_keep_the_radio() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	var orders: StationCommands = main.services.station_commands
	assert_eq(standing.queue, orders.queue, "one radio: no two lines stand on each other")
	orders._say(&"station_call", &"control", "Control speaks.")
	_hit(narn.damageable, 0.01, narn.targetable)
	assert_eq(standing.queue.waiting_with(PlayerStanding.CALL_PREFIX), 1)
	_wait(6.0)
	_hit(narn.damageable, 0.01, narn.targetable)
	assert_eq(standing.queue.current.id, &"station_call", "Control finishes")
	assert_eq(standing.queue.waiting_with(PlayerStanding.CALL_PREFIX), 1, "the warning is overtaken")
	assert_eq(standing.calls._warned, {} as Dictionary[String, bool], "so nobody may say that he was warned")


func test_a_warning_he_heard_may_be_spoken_of() -> void:
	var narn: CapitalShip = await _capital(NARN_SHIP, 1500.0)
	_hit(narn.damageable, 0.01, narn.targetable)
	assert_true(standing.calls._warned.has("narn"), standing.last_line)
	_wait(6.0)
	_hit(narn.damageable, 0.01, narn.targetable)
	assert_eq(standing.queue.current.id, &"standing_hostile")
	assert_true(standing.calls._warned.has("narn"), "the warning he heard still counts")
	standing.clear()
	assert_false(standing.calls._warned.has("narn"))


# --- console, missions ------------------------------------------------------------------------------------------------


func test_the_console_shows_and_sets_it() -> void:
	assert_true(_console("standing warn narn").ok)
	assert_string_contains(_console("standing").text(), "warned: narn")
	assert_true(_console("standing hostile earth_alliance").ok)
	assert_string_contains(_console("standing").text(), "renegade")
	assert_true(_console("standing clear").ok)
	assert_eq(main.combatant.faction, EA)
	assert_eq(standing.hud_line(), "")
	assert_true(_console("standing off").ok)
	assert_false(standing.is_on())


func test_a_body_out_of_the_pool_is_a_new_ship_to_him() -> void:
	var at: UniversePos = main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -900.0))
	var c: Combatant = main.ships.acquire("FIRST", at, Basis.IDENTITY, main.world.rest_velocity(), null, ShipPool.ALLY_TYPE)
	var id: int = c.targetable.get_instance_id()
	await _ticks(2)
	for i: int in 3:
		_wait(10.0)
		_hit(c.damageable, 0.001)
	assert_true(_said("last_chance"), standing.last_line)
	_hit(c.damageable, 0.04, c.targetable)
	assert_true(_said("attack_warning"), standing.last_line)
	standing._done_with[id] = true
	standing.maydays._called_s[id] = SimClock.now()
	main.ships.release(c)
	var again: Combatant = null
	var others: Array[Combatant] = []
	while again != c:  # the free ones before it stay out
		again = main.ships.acquire("SECOND", at, Basis.IDENTITY, main.world.rest_velocity(), null, ShipPool.ALLY_TYPE)
		assert_not_null(again)
		if again == null:
			return
		others.append(again)
	assert_eq(standing.rule.accidents_of(id, SimClock.now()), 0)
	assert_eq([standing._done_with.has(id), standing._struck_s.has(id), standing.maydays._called_s.has(id)], [false, false, false])
	PlayerSide.give(c, &"narn")
	await _ticks(2)
	_hit(c.damageable, 0.02, c.targetable)
	assert_true(_said("attack_warning"), "2 % of the new ship, not 6: " + standing.last_line)
	assert_eq(standing.standing_of(&"narn"), &"warned")


func test_a_raids_carrier_out_of_its_pool_is_a_new_ship_to_him() -> void:
	var pool: CarrierPool = CarrierJumps.attach(main.world).fleet
	var place := Transform3D(Basis.IDENTITY, main.ship.global_position + Vector3(0.0, 0.0, -3000.0))
	pool.ensure_free(CarrierPool.STRIKE_CARRIER)
	var cap: CapitalBody = pool.take(CarrierPool.STRIKE_CARRIER)
	pool.unpark(cap, &"narn", place, main.world.rest_velocity())
	var id: int = cap.targetable.get_instance_id()
	await _ticks(2)
	for i: int in 3:
		_wait(10.0)
		_hit(cap.damageable, 0.001)
	assert_true(_said("last_chance"), standing.last_line)
	_hit(cap.damageable, 0.04, cap.targetable)
	assert_true(_said("attack_warning"), standing.last_line)
	standing._done_with[id] = true
	standing.maydays._called_s[id] = SimClock.now()
	standing._with_him[cap] = true
	pool.give_back(cap)
	var others: Array[CapitalBody] = []
	while not others.has(cap):  # the free ones before it stay out
		others.append(pool.take(CarrierPool.STRIKE_CARRIER))
		if others[-1] == null:
			fail_test("it is not in the pool")
			return
	pool.unpark(cap, &"centauri", place, main.world.rest_velocity())
	assert_eq(standing.rule.accidents_of(id, SimClock.now()), 0)
	assert_eq([standing._done_with.has(id), standing._struck_s.has(id), standing.maydays._called_s.has(id), standing._with_him.has(cap)],
			[false, false, false, false])
	await _ticks(2)
	_hit(cap.damageable, 0.02, cap.targetable)
	assert_true(_said("attack_warning"), "2 % of the new ship, not 6: " + standing.last_line)
	assert_eq(standing.standing_of(&"centauri"), &"warned")
	pool.give_back(cap)
