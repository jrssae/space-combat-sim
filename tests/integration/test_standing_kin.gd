extends StandingCase
## The people of the ship he flies in the real free-flight scene: they ask him into their fight, his shot at their enemy makes him
## their ally until it is over, raiders chase him off, and Vorlons, Shadows and Drakh see through him. And the civilians under fire that call
## for his help.


# The player far from Babylon 5, whose own fight with any raider about would bring a call.
func _in_open_space() -> void:
	DebugConsole.flags.invulnerable = true
	main.ship.reset_to(Transform3D(Basis.IDENTITY, main.services.far_props.station.global_position + Vector3(0.0, 0.0, 80000.0)))
	await _ticks(3)


# He flies `type` and comes on a fight of Narns and Centauri: [the Narn, the Centauri].
func _narn_fight(type: StringName) -> Array[CapitalShip]:
	DebugConsole.flags.invulnerable = true
	Factions.table().set_relation(&"narn", &"centauri", Factions.Relation.HOSTILE)
	assert_eq(main.ship_swap.swap_to(type), "")
	await _ticks(3)
	var out: Array[CapitalShip] = [await _capital(NARN_SHIP, 2000.0, -900.0), await _capital(CENTAURI_SHIP, 2000.0, 1500.0)]
	await _ticks(70)
	return out


# The cases of the calls on the radio, said or waiting.
func _on_radio() -> Array[String]:
	var out: Array[String] = []
	if standing.queue.current != null:
		out.append(String(standing.queue.current.id))
	for entry: DialogQueue.Entry in standing.queue._waiting:
		out.append(String(entry.line.id))
	return out


func test_the_people_of_his_ship_ask_him_in_and_their_enemy_tells_him_to_stay_out() -> void:
	await _narn_fight(&"narn_frazi")
	assert_eq(standing.kin(), &"narn")
	assert_eq(_on_radio(), ["standing_join_in", "standing_stay_out"])
	assert_eq(standing.standing_of(&"narn"), &"neutral", "no ally before he fires")
	assert_eq(main.services.player_faction, EA)


func test_a_shot_at_their_enemy_makes_him_their_ally_and_that_enemy_hostile_at_once() -> void:
	var ships: Array[CapitalShip] = await _narn_fight(&"narn_frazi")
	_hit(ships[1].damageable, 0.001, ships[1].targetable)
	assert_eq(standing.standing_of(&"centauri"), &"hostile", "with no first warning")
	assert_true(_said("hostile"), standing.last_line)
	assert_eq(standing.standing_of(&"narn"), &"friendly")
	assert_eq(standing.ally, &"narn")
	assert_eq(Factions.relation(EA, &"narn"), Factions.Relation.NEUTRAL, "his own people are nobody's ally by it")
	assert_eq(Factions.relation(EA, &"centauri"), Factions.Relation.NEUTRAL)
	assert_false(CapitalOrderRule.new().takes_orders(standing.own_side(), &"narn"), "in all else he is of the Earth Alliance")
	assert_true(CapitalOrderRule.new().takes_orders(standing.own_side(), EA))
	assert_string_contains(_console("standing").text(), "ally: narn")
	await _ticks(130)
	assert_eq(standing.ally, &"narn", "as long as they fight")


func test_the_alliance_ends_with_the_fight_and_the_enemy_stays_one() -> void:
	var ships: Array[CapitalShip] = await _narn_fight(&"narn_frazi")
	_hit(ships[1].damageable, 0.001, ships[1].targetable)
	ships[1].queue_free()
	await _ticks(2)
	_wait(standing.rule.number("fight_over_s") + 2.0)
	await _ticks(70)
	assert_eq(standing.ally, &"")
	assert_eq(standing.standing_of(&"narn"), &"neutral")
	assert_eq(standing.standing_of(&"centauri"), &"hostile")


func test_the_alliance_ends_when_he_flies_another_peoples_ship() -> void:
	var ships: Array[CapitalShip] = await _narn_fight(&"narn_frazi")
	_hit(ships[1].damageable, 0.001, ships[1].targetable)
	assert_eq(main.ship_swap.swap_to(&"starfury_aurora"), "")
	await _ticks(130)
	assert_eq(standing.ally, &"")
	assert_eq(standing.standing_of(&"narn"), &"neutral")


func test_against_an_enemy_he_shares_he_is_an_ally_and_then_one_of_his_own_people_again() -> void:
	assert_eq(main.ship_swap.swap_to(&"narn_frazi"), "")
	await _ticks(3)
	await _capital(NARN_SHIP, 2000.0, -900.0)
	var raider: CapitalShip = await _capital(&"raider_strike_carrier", 2500.0, 1500.0)
	await _ticks(70)
	assert_true(_on_radio().has("standing_join_in"))
	assert_false(_on_radio().has("standing_stay_out"))
	_hit(raider.damageable, 0.001, raider.targetable)
	assert_eq(standing.ally, &"narn")
	assert_eq(standing.hud_line(), "", "nobody has turned on him")
	assert_eq(main.ship_swap.swap_to(&"starfury_aurora"), "")
	await _ticks(130)
	assert_eq(main.services.player_faction, EA)
	assert_eq(main.combatant.faction, EA)
	assert_eq(Factions.table().side_apart(), &"")


func test_an_attack_on_his_ally_is_still_an_attack() -> void:
	var ships: Array[CapitalShip] = await _narn_fight(&"narn_frazi")
	_hit(ships[1].damageable, 0.001, ships[1].targetable)
	_hit(ships[0].damageable, 0.06, ships[0].targetable)
	assert_eq(standing.standing_of(&"narn"), &"hostile")
	assert_eq(standing.ally, &"")


func test_an_accident_in_the_fight_takes_no_side() -> void:
	var ships: Array[CapitalShip] = await _narn_fight(&"narn_frazi")
	_hit(ships[1].damageable, 0.001)
	assert_eq(standing.standing_of(&"centauri"), &"neutral")
	assert_eq(standing.ally, &"")


func test_out_of_a_fight_their_enemy_warns_him_as_anybody_does() -> void:
	assert_eq(main.ship_swap.swap_to(&"narn_frazi"), "")
	await _ticks(3)
	var centauri: CapitalShip = await _capital(CENTAURI_SHIP, 2000.0)
	await _ticks(70)
	_hit(centauri.damageable, 0.001, centauri.targetable)
	assert_eq(standing.standing_of(&"centauri"), &"warned")


func test_nobody_asks_him_in_from_a_ship_that_sees_through_him() -> void:
	for type: StringName in [&"vorlon_fighter", &"shadow_fighter", &"drakh_raider"]:
		assert_eq(main.ship_swap.swap_to(type), "", type)
		await _ticks(3)
		assert_eq(standing.kin(), &"", type)
	Factions.table().set_relation(&"vorlons", &"centauri", Factions.Relation.HOSTILE)
	assert_eq(main.ship_swap.swap_to(&"vorlon_fighter"), "")
	await _capital(&"vorlon_destroyer", 2000.0, -900.0)
	var centauri: CapitalShip = await _capital(CENTAURI_SHIP, 2000.0, 1500.0)
	await _ticks(70)
	assert_eq(_on_radio(), ["standing_stay_out", "standing_stay_out"], "as in a Starfury")
	_hit(centauri.damageable, 0.001, centauri.targetable)
	assert_eq(standing.standing_of(&"centauri"), &"warned")
	assert_eq(standing.standing_of(&"vorlons"), &"neutral")


func test_raiders_chase_him_off_and_are_nobodys_ally() -> void:
	DebugConsole.flags.invulnerable = true
	assert_eq(main.ship_swap.swap_to(&"raider_fighter"), "")
	await _ticks(3)
	await _capital(&"raider_strike_carrier", 2500.0, 1500.0)
	var narn: CapitalShip = await _capital(NARN_SHIP, 2000.0, -900.0)
	await _ticks(70)
	assert_true(_said("chased_off"), standing.last_line)
	assert_eq(_on_radio(), ["standing_chased_off"])
	_hit(narn.damageable, 0.001, narn.targetable)
	assert_eq(standing.standing_of(&"narn"), &"warned", "a Narn is attacked as from any ship")
	assert_eq(standing.ally, &"")
	assert_eq(standing.standing_of(Factions.RAIDERS), &"hostile")


func test_earth_ships_in_a_fight_ask_a_starfury_in_once_and_his_own_wing_does_not() -> void:
	await _in_open_space()
	await _with_wingman()
	var raider: CapitalShip = await _capital(&"raider_strike_carrier", 2500.0)
	await _ticks(70)
	assert_eq(_on_radio(), [], "his wing goes where he goes")
	await _capital(EARTH_SHIP, 2000.0, -1500.0)
	await _ticks(70)
	assert_true(_said("join_in"), standing.last_line)
	assert_eq(standing.given, 1)
	_hit(raider.damageable, 0.001, raider.targetable)
	await _ticks(70)
	assert_eq(standing.given, 1)
	assert_eq(main.services.player_faction, EA, "they are his friends already")


func test_babylon_control_asks_him_to_the_stations_defense() -> void:
	DebugConsole.flags.invulnerable = true
	var station: Station = main.services.far_props.station
	main.ship.reset_to(Transform3D(Basis.IDENTITY, station.global_position + Vector3(0.0, 0.0, station.targetable.get_bounding_radius() + 1500.0)))
	await _ticks(2)
	await _capital(&"raider_strike_carrier", 2500.0, 2500.0)
	await _ticks(70)
	assert_eq(standing.last_line, "", "raiders near it are no raid on it")
	assert_true(_console("traffic raid 3").ok)
	await _ticks(70)
	assert_true(_said("join_in"), standing.last_line)
	assert_string_contains(standing.last_line, "Babylon Control")


# --- civilians --------------------------------------------------------------------------------------------------------------


func _trader(ahead_m: float) -> Combatant:
	main.ensure_pool(&"narn_transport", 1)
	var made: Dictionary = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(&"narn_transport"),
			main.world.to_universe(main.ship.global_position), 3)
	var trader: Combatant = main.ships.acquire("TRADER", main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -ahead_m)),
			main.ship.global_basis, main.world.rest_velocity(), made["brain"] as PilotBrain, &"narn_transport")
	await _ticks(70)
	return trader


func test_a_civilian_under_fire_asks_him_for_help_from_afar() -> void:
	await _in_open_space()
	var trader: Combatant = await _trader(12000.0)
	var raider: Combatant = main.ships.acquire("RAIDER 1", main.world.to_universe(trader.ship.global_position + Vector3(0.0, 3000.0, 0.0)),
			Basis.IDENTITY, main.world.rest_velocity(), null)
	await _ticks(70)
	assert_eq(standing.given, 0, "nobody has fired")
	var hit := HitInfo.new(trader.ship.get_instance_id(), raider.ship.get_instance_id(), Factions.RAIDERS,
			0.05 * trader.damageable.hull.max_hp, trader.ship.global_position)
	trader.damageable.apply_hit(hit)
	await _ticks(70)
	assert_true(_said("under_fire"), standing.last_line)
	assert_eq(standing.given, 1)
	trader.damageable.apply_hit(hit)
	await _ticks(70)
	assert_eq(standing.given, 1, "not for each hit")


func test_a_civilian_he_hits_himself_does_not_ask_him_for_help() -> void:
	await _in_open_space()
	var trader: Combatant = await _trader(1500.0)
	main.ships.acquire("RAIDER 1", main.world.to_universe(trader.ship.global_position + Vector3(0.0, 9000.0, 0.0)),
			Basis.IDENTITY, main.world.rest_velocity(), null)
	await _ticks(70)
	_hit(trader.damageable, 0.01)
	assert_true(_said("watch_fire"), standing.last_line)
	await _ticks(130)
	assert_eq(standing.given, 1)
