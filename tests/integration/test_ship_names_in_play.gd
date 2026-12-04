extends TestSteps
## Ship names in play (M10-T109): the real main scene gives an unnamed civilian a free name from its faction's list, never
## one already flying, while a raider keeps its numbered callsign; the console selects a name with an apostrophe and a space.
## Skips, saying why, without the generated assets.

const ROW: String = "res://tests/fixtures/ship_names_row.json"
const TYPES: Array[StringName] = [&"saturn_3_freighter", &"skylark_transport", &"narn_transport", &"centauri_brezebel"]


func before_each() -> void:
	get_tree().paused = false


func _skipped() -> bool:
	for type: StringName in TYPES:
		if not Hardpoints.load_file(ShipCatalog.spec_for(type).hardpoints_path()).valid:
			pending("%s is not generated (scripts/gen_assets.sh)" % type)
			return true
	return false


func _row() -> Main:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ROW
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	return main


func test_an_unnamed_civilian_flies_under_a_free_name_from_its_list() -> void:
	if _skipped():
		return
	var main: Main = await _row()
	assert_eq(main.scenario_ships.size(), 6)
	var seen: Dictionary = {}
	for c: Combatant in main.scenario_ships:
		var type: StringName = main.ships.type_of(c)
		var pool: StringName = ShipNames.pool_of(type)
		if type == &"raider_fighter":
			assert_eq(c.display_name, "RAIDER 1", "a raider keeps its callsign")
			continue
		assert_true(ShipNames.pool_names(pool).has(c.display_name), "%s flies as %s, from %s" % [type, c.display_name, pool])
		assert_false(seen.has(c.display_name), "%s is not flown twice" % c.display_name)
		seen[c.display_name] = true
	# One more Saturn names itself around the ones in play, whatever its seed.
	for seed_value: int in 40:
		var named: String = main.ships.name_for(&"saturn_3_freighter", seed_value)
		assert_false(seen.has(named), "seed %d gives %s, not one in play" % [seed_value, named])


func test_the_console_selects_a_name_with_an_apostrophe() -> void:
	if _skipped():
		return
	var main: Main = await _row()
	var skylark: Combatant = null
	for c: Combatant in main.scenario_ships:
		skylark = c if main.ships.type_of(c) == &"skylark_transport" else skylark
	main.ships.release(skylark)
	var again: Combatant = main.ships.acquire("Andromeda's Reach", main.world.to_universe(Vector3(0.0, 0.0, -1500.0)),
			Basis.IDENTITY, Vector3.ZERO, null, &"skylark_transport")
	await _ticks(2)
	var result: ConsoleResult = _console("set targeting.selected \"Andromeda's Reach\"")
	assert_true(result.ok, "the console takes the quoted name: %s" % result.error)
	assert_eq(_console("get targeting.selected").lines, PackedStringArray(["targeting.selected = Andromeda's Reach"]),
			"and the target box reads it")
	assert_eq(again.targetable.display_name, "Andromeda's Reach")
