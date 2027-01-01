extends TestSteps
## A capital the player flies tells what a silent contact is from twice as far as a fighter, and a hostile warship from farther still: the
## radar, the selection, the target button, the target menu, the far capitals' marks and the parts to pick all go by it, and a change of ship
## changes it.

const KM: float = 1000.0
const CARRIER: StringName = &"raider_strike_carrier"

var main: Main = null


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _at(ahead_m: float) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * ahead_m


func _raider(ahead_m: float) -> Combatant:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var raider: Combatant = main.ships.acquire("RAIDER 1", main.world.to_universe(_at(ahead_m)), Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new())
	await _ticks(3)
	return raider


# What the HUD makes of the target with marker `id`: on the radar, selected, and in the menu.
func _told(id: int) -> Array[bool]:
	main.ship.targeting.clear_selection()  # what is selected stays known
	await _ticks(2)
	var input: HudInput = main._build_hud_input()
	var plot: RadarPlot = HudLayout.compute(input).radar_plot
	var at: int = plot.ids.find(id)
	var ship: Ship = main.ship
	assert_true(ship.targeting.select_id(id))
	await _ticks(2)
	var out: Array[bool] = [at >= 0 and plot.categories[at] != TargetCategories.Category.UNKNOWN, ship.targeting.selection_identified]
	var path: PackedStringArray = main.target_menu.path_to((instance_from_id(id) as Targetable).display_name)
	out.append(not path.is_empty() and path[0] == TargetCategories.section_name(TargetCategories.Category.ENEMIES))
	return out


func test_each_class_of_ship_has_its_distance() -> void:
	for type: StringName in FreeFlightShips.types().filter(ShipCatalog.is_capital):
		assert_eq(CapitalData.ident_range_m(type), 10.0 * KM, str(type))
		assert_eq(CapitalData.big_ident_range_m(type), 15.0 * KM, str(type))
	assert_eq(CapitalData.ident_range_m(ShipCatalog.PLAYER_TYPE), TargetCategories.IDENT_RANGE_M)
	assert_eq(CapitalData.big_ident_range_m(ShipCatalog.PLAYER_TYPE), TargetCategories.CAPITAL_IDENT_M)


func test_a_flown_capital_tells_a_raider_at_ten_kilometers_and_a_fighter_at_five() -> void:
	await _start(&"ea_hyperion")
	var raider: Combatant = await _raider(9.0 * KM)
	var id: int = raider.targetable.get_instance_id()
	assert_eq(await _told(id), [true, true, true] as Array[bool], "within ten")
	raider.ship.reset_to(Transform3D(Basis.IDENTITY, _at(11.0 * KM)))
	await _ticks(3)
	assert_eq(await _told(id), [false, false, false] as Array[bool], "not past it")
	raider.ship.reset_to(Transform3D(Basis.IDENTITY, _at(9.0 * KM)))
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(5)
	raider.ship.reset_to(Transform3D(Basis.IDENTITY, _at(9.0 * KM)))
	await _ticks(3)
	assert_eq(await _told(id), [false, false, false] as Array[bool], "in a fighter it is unknown from there")


func _carrier(called: String, ahead_m: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(CARRIER, Factions.RAIDERS, called, main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(_at(ahead_m)), main.ship.global_basis)
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	return cap


func test_a_flown_capital_tells_a_hostile_warship_at_fifteen_kilometers() -> void:
	await _start(&"ea_warlock")
	var near: int = _carrier("PIRATE QUEEN", 14.0 * KM).targetable.get_instance_id()
	var past: int = _carrier("PIRATE KING", 16.5 * KM).targetable.get_instance_id()
	await _ticks(5)
	var system: TargetingSystem = main.ship.targeting.system
	var marks: Dictionary = {}
	for mark: Dictionary in CapitalContacts.gather(get_tree(), main.ship.flown_body(), 40.0 * KM, system.sensor_range_m, system.ident_range_m):
		marks[int(mark["id"])] = mark
	assert_eq(await _told(near), [true, true, true] as Array[bool])
	assert_eq(await _told(past), [false, false, false] as Array[bool])
	assert_eq([bool(marks[near]["unknown"]), bool(marks[past]["unknown"])], [false, true])
	assert_eq(float(marks[near]["told_m"]), 15.0 * KM)
	assert_gt(main.target_menu._subsystems_of(near).size(), 0, "its parts can be picked")
	assert_eq(main.target_menu._subsystems_of(past).size(), 0)
