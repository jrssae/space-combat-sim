extends GutTest
## Whoever has the pool build a craft, it dies like the scenario's own: one a hangar, a carrier's complement or a ship that builds its own
## fighters had made, or the console's dock visitor, breaks up, leaves play and is counted, once; its guns sound once.

var main: Main
var _lost: Array[Combatant] = []


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	_lost.clear()
	main.director.ship_destroyed.connect(func(c: Combatant, _info: HitInfo) -> void: _lost.append(c))


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	CapitalHangar.stocked_on_spawn = true


func _spawn(type: StringName, faction: StringName) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "Carrier", rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 2500.0), main.ship.global_basis)
		cap.set_course(Vector3.ZERO, rest)
		await wait_physics_frames(3)
	return cap


# Kills `c` and looks at what is left of it.
func _check(c: Combatant, what: String) -> void:
	assert_not_null(c, "%s: there is a craft" % what)
	if c == null:
		return
	var type: StringName = main.ships.type_of(c)
	assert_eq(c.damageable.destroyed.get_connections().filter(func(at: Dictionary) -> bool:
		return (at["callable"] as Callable).get_object() == main.director).size(), 1, "%s: one director's eye on it" % what)
	if c.ship.spec.weapon != null:
		assert_eq(c.cannon.shot_fired.get_connections().filter(func(at: Dictionary) -> bool:
			return (at["callable"] as Callable).get_object() == main.audio).size(), 1, "%s: its shots sound once" % what)
	assert_gt(main.debris.set_count(StringName(c.ship.spec.asset_id)), 0, "%s: its pieces are ready" % what)
	var parked: int = main.ships.parked_count(type)
	_lost.clear()
	c.damageable.kill()
	assert_eq(_lost, [c] as Array[Combatant], "%s: its loss is told once" % what)
	assert_eq(main.ships.parked_count(type), parked + 1, "%s: back in the pool" % what)
	assert_false(c.ship.visible, "%s: and out of sight" % what)


# A craft of `type` out of the pool and in play, one of `holder`'s when there is one.
func _taken(type: StringName, holder: Object = null) -> Combatant:
	return main.ships.acquire("NEW 1", main.world.to_universe(main.ship.global_position + Vector3(900.0, 0.0, 0.0)), Basis.IDENTITY,
			main.world.rest_velocity(), null, type, holder)


func test_a_hangars_craft() -> void:
	var type: StringName = &"narn_frazi"
	assert_eq(main.ships.pool_size(type), 0, "the scenario has none")
	var hangar := PoolHolder.new({type: 1})
	main.ships.hold_for(hangar)
	assert_eq(main.ships.ready_for_holders(), 1)
	_check(_taken(type, hangar), "a hangar's")


func test_a_carriers_complement() -> void:
	CapitalHangar.stocked_on_spawn = true
	var cap: CapitalShip = await _spawn(&"raider_strike_carrier", Factions.EARTH_ALLIANCE)
	if cap == null:
		return
	await wait_physics_frames(5)
	var crew: Array[Combatant] = main.ships.alive().filter(func(c: Combatant) -> bool: return c.ship.has_meta(CarrierDock.DOCKED_META))
	assert_gt(crew.size(), 1, "fighters on its cradles")
	_check(crew.back() if not crew.is_empty() else null, "a complement's")


func test_a_ships_own_growth() -> void:
	var cap: CapitalShip = await _spawn(&"shadow_battlecrab", &"shadows")
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	h.auto = false
	h.growth.stocked()
	h.options["regrow_s"] = 0.05
	var type: StringName = h.growth.type
	var had: int = main.ships.pool_size(type)
	while main.ships.free_count(type) > 0:
		_taken(type)
	h.stock[type] = 0
	h.set_physics_process(true)
	await wait_physics_frames(60)
	assert_gt(main.ships.pool_size(type), had, "it grew one the pool had not")
	_check(_taken(type, h), "a grown")


func test_a_dock_visitor() -> void:
	var cap: CapitalShip = await _spawn(DockCase.collar_hulls()[0], Factions.EARTH_ALLIANCE)
	if cap == null:
		return
	var type: StringName = ShipDocks.SEND_TYPE
	var had: int = main.ships.pool_size(type)
	while main.ships.free_count(type) > 0:
		_taken(type)
	var why: Array[String] = []
	var c: Combatant = ShipDocks.of(get_tree()).send_craft(cap.dock, type, -1, why)
	assert_eq(why, [] as Array[String])
	assert_eq(main.ships.pool_size(type), had + 1, "one more is built")
	_check(c, "a visitor")
