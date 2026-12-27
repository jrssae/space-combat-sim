extends TestSteps
## How the factions stand to the player himself, in the real free-flight scene: his hits on ships that are not his enemies bring
## calls and then the ship's side and its friends against him, and nobody else; Babylon 5 and the Earth Alliance make him a renegade; it
## lasts through a change and a loss of his ship; his own wing goes with him or leaves him. `StandingRule` has the counting.

const EA: StringName = Factions.EARTH_ALLIANCE
const SIDE: StringName = PlayerStanding.SIDE
const NARN_SHIP: StringName = &"narn_gquan"
const CENTAURI_SHIP: StringName = &"centauri_primus"
const EARTH_SHIP: StringName = &"ea_omega"

var main: Main
var standing: PlayerStanding
var _press: int = 0


func before_each() -> void:
	get_tree().paused = false
	await _main()


func after_each() -> void:
	if is_instance_valid(main):
		main.debug_fire = false
	DebugConsole.flags.invulnerable = false


func _main(path: String = ScenarioLoader.FREE_FLIGHT_PATH) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = path
	main.scenario_seed = 5
	main.encounters = false
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 6
	add_child_autofree(main)
	await _ticks(3)
	standing = main.services.standing


# A warship `ahead_m` ahead of the player, held still, its bow his way or toward him.
func _capital(type: StringName, ahead_m: float, side_m: float = 0.0, faces_him: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var faction: StringName = StringName(ShipCatalog.entry_text(type, "faction"))
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %d" % [type, int(ahead_m)], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var basis: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - basis.z * ahead_m + basis.x * side_m),
			basis.rotated(basis.y, PI) if faces_him else basis)
	cap.set_course(basis.z if faces_him else -basis.z, rest)
	await _ticks(2)
	return cap


# The player presses his trigger once, with `target` selected (null: nothing), and one bolt of it takes `share` of `hull`'s ship.
func _hit(hull: Damageable, share: float, target: Targetable = null) -> void:
	if target != null:
		assert_true(main.ship.targeting.select_id(target.get_instance_id()), "it can be selected")
	else:
		main.ship.targeting.clear_selection()
	_press += 1
	standing.shots.press = _press
	standing.shots.left(-_press, main.ship.targeting.selected_id(), standing._bout(), SimClock.now())
	var victim: Targetable = PlayerStanding.victim_of(hull)
	var info := HitInfo.new(hull.body().get_instance_id(), main.ship.flown_body().get_instance_id(), standing.own_side(),
			share * PlayerStanding._full_hull(victim, hull), hull.body().global_position, Vector3.ZERO, 900.0)
	info.shot = -_press
	hull.apply_hit(info)


# The sim clock moves on by `seconds` with nothing else.
func _wait(seconds: float) -> void:
	SimClock.advance(seconds)


func _pool_of(case: String) -> Array:
	return (standing.calls._cases[case] as Array).map(func(e: Dictionary) -> String: return e["text"])


# Whether the last call is one of `case`'s lines.
func _said(case: String) -> bool:
	for text: String in _pool_of(case):
		var pattern: String = text.replace("{you}", "Starfury").replace("{ship}", "*")
		pattern = pattern[0].to_upper() + pattern.substr(1)
		if standing.last_line.match(pattern) or standing.last_line.matchn(text.replace("{you}", "*").replace("{ship}", "*")):
			return true
	return false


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


func _with_wingman() -> Combatant:
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, main.world.to_universe(main.ship.global_position), 3)
	var mate: Combatant = main.ships.acquire("ALPHA 2", main.world.to_universe(main.ship.global_position + Vector3(120.0, 0.0, 60.0)),
			main.ship.global_basis, main.world.rest_velocity(), made["brain"] as PilotBrain, ShipPool.ALLY_TYPE)
	var wing: Wing = main.wings.player_wing()
	if wing == null:
		wing = main.wings.create_wing("Alpha", main.combatant)
	assert_gte(main.wings.add_member(wing, mate), 0, "it flies with him")
	return mate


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
	assert_eq(standing.queue._waiting[0].line.id, &"standing_hostile")


# --- his kin ---------------------------------------------------------------------------------------------------------------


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
