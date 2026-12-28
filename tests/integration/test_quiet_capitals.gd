extends TestSteps
## An enemy warship keeps its transponder off, in the main scene: past the sensors it is not there, nearer it is an unknown contact on the
## radar, the target box, the menu and the far marks, and from 7.5 km, half as far again as a raider, it is known, and stays so while
## it is selected. An ally's, a civilian's and a neutral's are heard as ever, and so is an enemy's that its mission keeps on.

const OMEGA: StringName = &"ea_omega"
const CARRIER: StringName = &"raider_strike_carrier"
const KM: float = 1000.0

var main: Main
var core: Object
var _tier_backup: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 200.0 * KM)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	DebugConsole.flags.invulnerable = true
	core = SimCore.for_tree(get_tree()).core


func after_each() -> void:
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	Factions.apply_overrides([] as Array[Dictionary])
	ContactScan.invalidate()


func _at(ahead_m: float) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * ahead_m


func _capital(faction: StringName, ahead_m: float, type: StringName = CARRIER) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "PIRATE QUEEN", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(_at(ahead_m)), main.ship.global_basis)
	cap.damageable.invulnerable = true
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	return cap


func _put(cap: CapitalShip, ahead_m: float) -> void:
	cap.global_position = _at(ahead_m)
	await _ticks(3)


func _mark(cap: CapitalShip) -> Dictionary:
	for c: Dictionary in CapitalContacts.gather(get_tree(), main.ship, 50.0 * KM):
		if int(c["id"]) == cap.targetable.get_instance_id():
			return c
	return {}


# The category the radar gives `cap`, -1 when it is not on it.
func _on_radar(cap: CapitalShip) -> int:
	var plot: RadarPlot = RadarModel.plot(RadarContacts.gather(get_tree(), main.ship, 25.0 * KM), 0, main.ship.global_position, main.ship.global_basis,
			Factions.EARTH_ALLIANCE)
	var k: int = plot.ids.find(cap.targetable.get_instance_id())
	return plot.categories[k] if k >= 0 else -1


func _hears(cap: CapitalShip) -> bool:
	return bool(core.hears(main.ship.get_instance_id(), cap.targetable.get_instance_id()))


func test_an_enemy_warship_is_unknown_until_seven_and_a_half_kilometers() -> void:
	assert_eq(TargetCategories.CAPITAL_IDENT_M, 7500.0)
	var cap: CapitalShip = _capital(Factions.RAIDERS, 30.0 * KM)
	var id: int = cap.targetable.get_instance_id()
	await _ticks(3)
	assert_gt(cap.targetable.broadcast_range_m, 40.0 * KM, "its broadcast would reach")
	assert_eq([_on_radar(cap), _mark(cap), _hears(cap)], [-1, {}, false], "past the sensors it is not there")
	assert_false(main.ship.targeting.select_id(id))
	await _put(cap, 9.0 * KM)
	assert_eq(_on_radar(cap), TargetCategories.Category.UNKNOWN)
	assert_eq(_mark(cap)["label"], TargetMenu.UNKNOWN_LABEL)
	assert_true(main.ship.targeting.select_id(id))
	await _ticks(2)
	var input: HudInput = main._build_hud_input()
	assert_true(input.target_unknown)
	assert_eq(HudLayout.compute(input).target_name, TargetMenu.UNKNOWN_LABEL)
	assert_eq(main.target_menu._subsystems_of(id).size(), 0, "no parts to pick")
	assert_eq(Array(Stealth.lock_state(main.ship.get_instance_id(), id)), Stealth.FREE, "but the guns need no lock on it")
	await _put(cap, 7.4 * KM)
	assert_eq(_on_radar(cap), TargetCategories.Category.ENEMIES)
	assert_false(bool(_mark(cap)["unknown"]))
	assert_eq(float(_mark(cap)["told_m"]), TargetCategories.CAPITAL_IDENT_M)
	assert_gt(main.target_menu._subsystems_of(id).size(), 0)
	assert_eq(HudLayout.compute(main._build_hud_input()).target_name, "PIRATE QUEEN")
	await _put(cap, 12.0 * KM)
	assert_true(main.ship.targeting.selection_identified, "known while it is selected")
	assert_false(main._build_hud_input().target_unknown)
	main.ship.targeting.clear_selection()
	assert_true(main.ship.targeting.select_id(id))
	await _ticks(2)
	assert_false(main.ship.targeting.selection_identified, "let go and picked again it is unknown again, as a raider")


func test_a_raiders_own_distance_stays_five_kilometers() -> void:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var raider: Combatant = main.ships.acquire("RAIDER 1", main.world.to_universe(_at(6.0 * KM)), Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new())
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(raider.targetable.get_instance_id()))
	await _ticks(1)
	assert_true(main._build_hud_input().target_unknown)


func test_a_far_row_goes_by_the_same_rule() -> void:
	var cap: CapitalShip = _capital(Factions.RAIDERS, 9.0 * KM)
	Settings.set_value(&"tier_radius_m", 3.0 * KM)
	await _ticks(20)
	assert_true(cap.is_tier_parked())
	assert_eq(_on_radar(cap), TargetCategories.Category.UNKNOWN)
	var rows: TierTargets = TierTargets.gather(get_tree(), main.ship.global_position, main.ship.get_instance_id(), 25.0 * KM)
	assert_eq(rows.reach[rows.ids.find(cap.targetable.get_instance_id())], 0.0)


func test_friends_neutrals_and_what_a_mission_keeps_on_are_heard_as_ever() -> void:
	var ally: CapitalShip = _capital(Factions.EARTH_ALLIANCE, 30.0 * KM, OMEGA)
	var neutral: CapitalShip = _capital(&"narn", 23.0 * KM, &"narn_gquan")
	var told: CapitalShip = _capital(Factions.RAIDERS, 32.0 * KM)
	told.targetable.transponder_on = true
	var liner: CapitalShip = _capital(Factions.RAIDERS, 20.0 * KM, &"ea_asimov")
	await _ticks(3)
	for cap: CapitalShip in [ally, neutral, told, liner]:
		assert_true(_hears(cap), String(cap.type_id))
		assert_false(bool(_mark(cap).get("unknown", true)), String(cap.type_id))
	await _put(neutral, 31.0 * KM)
	await _put(liner, 34.0 * KM)
	assert_false(_hears(neutral), "a stranger's warship past the sensors")
	assert_false(_hears(liner), "a civilian hull past them")
	await _put(neutral, 23.0 * KM)
	told.targetable.transponder_on = false
	Factions.apply_overrides([{"a": &"narn", "b": Factions.EARTH_ALLIANCE, "relation": Factions.Relation.HOSTILE}] as Array[Dictionary])
	await _ticks(3)
	assert_false(_hears(told), "off again")
	assert_false(_hears(neutral), "at war it falls silent")
	assert_true(bool(core.hears(told.get_instance_id(), ally.targetable.get_instance_id())) == false, "and our own to them")


## A pilot sent at a named warship knows where it is, however quiet it keeps.
func test_an_ordered_pilot_still_hears_the_ship_it_was_sent_at() -> void:
	var cap: CapitalShip = _capital(Factions.RAIDERS, 30.0 * KM)
	await _ticks(3)
	ContactScan.invalidate()
	var heard: Array = ContactScan.shared_broadcasts().broadcasts_for(main.ship.get_instance_id(), main.ship.global_position,
			Factions.EARTH_ALLIANCE).map(func(c: Contact) -> int: return c.id)
	assert_has(heard, cap.targetable.get_instance_id())
