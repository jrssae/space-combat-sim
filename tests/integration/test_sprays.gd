extends TestSteps
## Every kind of explosion in play throws the glowing streaks of a battle blast and none of the old long sparks and embers: a
## fighter, a shuttle, the player, a buoy, a mine, a missile's and a torpedo's warhead, a ram that destroys, a capital's break-up,
## one that goes in a single blast, and the station. A capital that data or a mission picks out throws the full spray and scraps.
## The real main scene, in free flight.

const BURSTS: Array[int] = [FxSpecs.BURST_SMALL, FxSpecs.BURST_MEDIUM, FxSpecs.BURST_LARGE]
const SPRAYS: Array[int] = [FxSpecs.SPRAY_SMALL, FxSpecs.SPRAY_MEDIUM, FxSpecs.SPRAY_LARGE, FxSpecs.SPRAY_SCRAPS]
const OLD: Array[int] = [FxSpecs.EXPLOSION_SPARKS, FxSpecs.EXPLOSION_FRAGMENTS]

var main: Main


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await _ticks(2)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


# Lets every burst burn out, so what is busy next is the next blast's.
func _clear() -> void:
	main.fx._process(60.0)
	main.fx._process(60.0)
	assert_eq(_busy(BURSTS) + _busy(SPRAYS) + _busy(OLD), 0, "(nothing left burning)")


func _busy(effects: Array[int]) -> int:
	var n: int = 0
	for effect: int in effects:
		n += main.fx.busy_count(effect)
	return n


# The blast just set off threw a battle's streaks and nothing else of the kind.
func _check_battle(what: String) -> void:
	assert_gt(_busy(BURSTS), 0, "%s: its streaks" % what)
	assert_eq(_busy(SPRAYS), 0, "%s: not a cutscene's spray" % what)
	assert_eq(_busy(OLD), 0, "%s: no long sparks, no embers" % what)


func _ahead(distance_m: float) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * distance_m


func _place(type: StringName) -> Combatant:
	return main.ships.acquire("TEST %s" % type, main.world.to_universe(_ahead(80.0)), main.ship.global_basis, main.world.rest_velocity(), null, type)


func _capital(type: StringName, ahead_m: float, faction: StringName = Factions.RAIDERS) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "TEST %s" % type, rest)
	main.world.spawn(cap, main.world.to_universe(_ahead(ahead_m)), main.ship.global_basis)
	return cap


func test_fighters_shuttles_buoys_rams_and_the_player_throw_streaks() -> void:
	for type: StringName in [ShipPool.DEFAULT_TYPE, &"ea_shuttle", &"centauri_shuttle"]:
		main.ships.reserve(type, 1)
		var ship: Combatant = _place(type)
		_clear()
		ship.damageable.kill()
		_check_battle(String(type))
	var rammed: Combatant = _place(ShipPool.DEFAULT_TYPE)
	_clear()
	rammed.damageable.apply_hit(HitInfo.new(rammed.ship.get_instance_id(), 0, Factions.EARTH_ALLIANCE, 1.0e6, rammed.ship.global_position,
			Vector3.UP, 200.0, HitInfo.CAUSE_RAM))
	_check_battle("a ram that destroys")
	_clear()
	assert_false(main.buoys.is_empty())
	main.buoys[0].global_position = _ahead(60.0)
	main.buoys[0].damageable.kill()
	await _ticks(1)
	_check_battle("a buoy")
	_clear()
	assert_true(main.combatant.damageable.kill())
	_check_battle("the player")


func test_mines_and_warheads_throw_streaks() -> void:
	for kind: int in MineKinds.NAMES.size():
		_clear()
		main.director.draw_mine_blast(_ahead(300.0), kind, Vector3.ZERO)
		_check_battle("mine kind %d" % kind)
	for warhead: StringName in [&"missile", &"torpedo"]:
		assert_not_null(BlastTable.spec(warhead), "%s has a blast" % warhead)
		_clear()
		main.director.draw_blast(BlastTable.spec(warhead), _ahead(200.0))
		_check_battle(warhead)
	# A real missile, on a real hull: its blast's streaks, and no bolt's spray beside them.
	var target: Combatant = _place(ShipPool.DEFAULT_TYPE)
	target.damageable.invulnerable = true
	await _ticks(1)
	_clear()
	var missile := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	main.get_node(^"World/Projectiles").add_child(missile)
	missile.configure(WeaponSpec.new())
	missile.set_kind(Projectile.KIND_MISSILE)
	missile.faction = Factions.EARTH_ALLIANCE
	missile.launch(target.ship.global_position + main.ship.global_basis.y * 40.0, target.ship.linear_velocity - main.ship.global_basis.y * 300.0,
			SimClock.now())
	for _i: int in 20:
		await _ticks(1)
		if _busy(BURSTS) > 0:
			break
	_check_battle("a missile's hit")
	assert_eq(_busy([FxSpecs.STRIKE_LIGHT, FxSpecs.STRIKE_HEAVY]), 0, "its warhead throws its own")


func test_a_capital_throws_streaks_in_battle_and_the_full_spray_when_a_mission_asks() -> void:
	DebugConsole.flags.invulnerable = true
	for cutscene: bool in [false, true]:
		var cap: CapitalShip = _capital(&"ea_hyperion", 1500.0)
		if cutscene:
			var api := MissionApi.new()
			api.stage = MissionStage.new()
			api.stage.setup(main.services, null)
			assert_false(api.set_cutscene_death("NOBODY"))
			assert_true(api.set_cutscene_death("TEST ea_hyperion"), "asked for by name")
			api.stage.teardown()
		await _ticks(2)
		_clear()
		cap.damageable.kill()
		if cutscene:
			assert_gt(_busy([FxSpecs.SPRAY_MEDIUM, FxSpecs.SPRAY_LARGE]), 0, "the full spray")
			assert_eq(main.fx.busy_count(FxSpecs.SPRAY_SCRAPS), 1, "and the scraps")
			assert_eq(_busy(BURSTS), 0, "in place of a battle's streaks")
		else:
			_check_battle("a cruiser's first section")
		CapitalWrecks.of(main.world).clear()
		CapitalWrecks.of(main.world).playing().clear()


func test_a_hull_that_goes_in_one_blast_and_the_station_throw_streaks() -> void:
	DebugConsole.flags.invulnerable = true
	var vorlon: CapitalShip = _capital(&"ea_omega", 2500.0, &"vorlons")
	await _ticks(2)
	_clear()
	assert_true(vorlon.scuttle())
	for _i: int in 10:
		await _ticks(1)
		if _busy(BURSTS) > 0:
			break
	_check_battle("a ship blown to nothing")
	var station: Station = main.get_tree().get_first_node_in_group(TargetCategories.LAUNCH_BASES) as Station
	assert_not_null(station)
	var reactor: int = station.sections.index_of("reactor")
	_clear()
	station.damage_section(reactor, station.sections.max_health[reactor])
	await _ticks(1)
	assert_true(station.damage.is_destroyed)
	_check_battle("the station")


func test_a_deaths_spray_is_the_dense_one_with_scraps_and_none_is_drawn_from_afar() -> void:
	var director: DestructionDirector = main.services.director
	director.draw_spray(_ahead(900.0), Vector3.UP, main.world.rest_velocity())
	assert_eq(main.fx.busy_count(FxSpecs.spray_for(DestructionDirector.SPRAY_M)), 1, "one dense spray")
	assert_eq(main.fx.busy_count(FxSpecs.SPRAY_SCRAPS), 1, "with its torn scraps")
	assert_eq(_busy(OLD) + _busy(BURSTS), 0, "none of the old sparks or embers")
	_clear()
	director.draw_spray(_ahead(400000.0), Vector3.UP, main.world.rest_velocity())
	assert_eq(_busy(SPRAYS), 0, "none where no one could see it")
