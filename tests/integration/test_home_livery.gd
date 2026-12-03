extends TestSteps
## The crew shuttle's home livery (M10-T97, Q125): a shuttle wears its home's band colour and its own number from a seed, as a
## Starfury wears its wing's; one with no home, the player's included, wears the approved green and 03, through a swap and a respawn.

const SHUTTLE: StringName = &"ea_shuttle"
const DEFAULT_NUMBER: int = 3

var main: Main = null
var _saved: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)


func _section() -> Dictionary:
	return MeshAssets.livery_section(String(SHUTTLE))


func _main(ship: StringName = &"") -> Main:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	return main


func _row_colour(key: String, field: String) -> Color:
	var row: Dictionary = (_section()["liveries"] as Dictionary)[key] if key != "plain" else _section()["plain"]
	var c: Array = row[field]
	return Color(float(c[0]), float(c[1]), float(c[2]))


func _same_colour(a: Color, b: Color, what: String = "") -> void:
	assert_almost_eq(Vector3(a.r, a.g, a.b), Vector3(b.r, b.g, b.b), Vector3.ONE * 0.001, what)


func _assert_default(livery: Livery, what: String) -> void:
	assert_not_null(livery, what)
	assert_eq(livery.number, DEFAULT_NUMBER, "%s: numbered 03" % what)
	assert_eq(livery.pattern, "band", "%s: the nose band" % what)
	_same_colour(livery.primary, _row_colour("babylon5", "primary"), "%s: in the approved green" % what)


func test_the_shuttle_is_painted_by_home_and_a_starfury_by_wing() -> void:
	assert_true(HomeLivery.by_home(_section()), "the shuttle's table is by home")
	assert_false(HomeLivery.by_home(MeshAssets.livery_section("starfury_aurora")), "a Starfury keeps its wing's")


func test_the_home_gives_the_colour() -> void:
	var b5: Livery = HomeLivery.livery_for("babylon5", "B5 shuttle", 0, _section())
	var asimov: Livery = HomeLivery.livery_for("ea_asimov", "EAS Asimov ea_shuttle", 0, _section())
	_same_colour(b5.primary, _row_colour("babylon5", "primary"))
	_same_colour(asimov.primary, _row_colour("ea_asimov", "primary"))
	assert_ne(b5.primary, asimov.primary, "Babylon 5's and the Asimov's differ")
	assert_ne(asimov.number_colour, _row_colour("plain", "number_colour"), "its number in its own colour")
	var other: Livery = HomeLivery.livery_for("ea_omega", "EAS Agamemnon ea_shuttle", 0, _section())
	assert_eq(other.pattern, "band", "an unnamed home still wears a band")
	assert_between(other.number, 1, 99)


func test_two_shuttles_of_one_home_get_different_numbers() -> void:
	var seed_text: String = "EAS_Hyperion ea_shuttle"
	var first: Livery = HomeLivery.livery_for("ea_hyperion", seed_text, 0, _section())
	var second: Livery = HomeLivery.livery_for("ea_hyperion", seed_text, 1, _section())
	assert_ne(first.number, second.number, "two cradles, two numbers")
	assert_eq(first.primary, second.primary, "one colour")
	for slot: int in 6:
		assert_between(HomeLivery.number_for(seed_text, slot), 1, 99)
	assert_eq(HomeLivery.number_for(seed_text, 1), second.number, "the same every run")


func test_no_home_gives_the_default() -> void:
	_assert_default(HomeLivery.livery_for("", "x", 0, _section()), "no home")
	_assert_default(HomeLivery.livery_for(HomeLivery.NO_HOME, "x", 0, _section()), "home none")
	_assert_default(Livery.for_wing("", 0, _section()), "a pooled shuttle")
	_assert_default(Livery.player(_section()), "the pilot's")


func test_the_player_wears_the_default_through_a_swap_and_a_respawn() -> void:
	Settings.set_value(FreeFlightShips.SETTING, String(ShipCatalog.PLAYER_TYPE))
	await _main(SHUTTLE)
	_assert_default(main.ship.livery, "free flight in the shuttle")
	assert_eq(main.ship.livery.describe(), "plain 03 (band)")
	main.respawn()
	await _ticks(2)
	_assert_default(main.ship.livery, "after a respawn")
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(1)
	assert_eq(main.ship.livery.wing, Livery.PLAYER_WING, "the Starfury is Alpha again")
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	await _ticks(1)
	_assert_default(main.ship.livery, "after a swap back")


func test_a_painted_shuttle_keeps_its_home_and_a_reused_one_loses_it() -> void:
	await _main()
	var pool: ShipPool = main.ships
	if pool.free_count(SHUTTLE) <= 0:
		pool.prepare(SHUTTLE, 1)
	var at: UniversePos = main.world.to_universe(main.ship.global_position + Vector3(0, 0, -300))
	var c: Combatant = pool.acquire("SHUTTLE 1", at, Basis.IDENTITY, Vector3.ZERO, null, SHUTTLE)
	_assert_default(c.ship.livery, "a shuttle with no home")
	HomeLivery.paint(c, "ea_asimov", "EAS_Asimov ea_shuttle", 0)
	_same_colour(c.ship.livery.primary, _row_colour("ea_asimov", "primary"), "the liner's blue")
	await _ticks(2)
	assert_eq(c.ship.livery.wing, "ea_asimov", "kept while it flies")
	pool.release(c)
	var again: Combatant = pool.acquire("SHUTTLE 2", at, Basis.IDENTITY, Vector3.ZERO, null, SHUTTLE)
	_assert_default(again.ship.livery, "the same hull on a new flight with no home")
	pool.release(again)


func test_a_liner_s_shuttle_wears_its_liner_s_colours_and_keeps_its_number_by_cradle() -> void:
	await _main()
	if main.far_props.station == null or main.gates.gate() == null or not main.traffic.lanes_ready():
		pending("the station or the jumpgate is not generated")
		return
	assert_true(DebugConsole.registry.execute("traffic liner near 600")[0].ok)
	var liner: CapitalShip = main.traffic.liners.visits[0].ship
	var hangar: CapitalHangar = liner.hangar
	var cradle: int = -1
	for i: int in hangar.cradles.count():
		if cradle < 0 and hangar.cradles.takes(i, SHUTTLE):
			cradle = i
	assert_gt(cradle, -1, "a cradle takes the crew shuttle")
	if main.ships.free_count(SHUTTLE) <= 0:
		main.ships.prepare(SHUTTLE, 1)
	var c: Combatant = hangar._acquire(SHUTTLE, cradle)
	assert_not_null(c)
	_same_colour(c.ship.livery.primary, _row_colour("ea_asimov", "primary"), "the Asimov's blue")
	var number: int = c.ship.livery.number
	assert_eq(number, HomeLivery.number_for("%s %s" % [String(liner.name), SHUTTLE], cradle), "numbered by its liner and cradle")
	main.ships.release(c)
	var again: Combatant = hangar._acquire(SHUTTLE, cradle)
	assert_eq(again.ship.livery.number, number, "the next trip from that cradle wears the same number")
	main.ships.release(again)
