extends TestSteps
## The mark that says a shot reaches the target, for every ship the player may fly and every weapon its trigger goes through, in the real
## game: an enemy dead ahead within the weapon's range has it, one beyond it has none. A gun's stands on the lead, a beam's and a missile's on the target.

## The share of its reach an enemy stands at, in range and out of it.
const NEAR: float = 0.9
const FAR: float = 1.1
## Weapons that are not shot at a ship: a mine is laid, the collapser shoots at a jump point, the mass driver at a planet.
const NO_MARK: Array[FlownWeapons.Mode] = [FlownWeapons.Mode.MINES, FlownWeapons.Mode.COLLAPSER, FlownWeapons.Mode.DRIVER]
var _tier_m: Variant = null
var main: Main
var prey: Combatant


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	if _tier_m != null:
		Settings.set_value(&"tier_radius_m", _tier_m)
	get_tree().paused = false


# Every weapon the trigger can be on, as `[name, its reach or 0 for one without a mark, choose it]`.
func _weapons() -> Array[Array]:
	var out: Array[Array] = []
	if main.ship is FlownCapital:
		var weapons: FlownWeapons = (main.ship as FlownCapital).weapons
		for mode: FlownWeapons.Mode in weapons.modes:
			weapons.mode = mode
			var reach_m: float = weapons.mark_reach_m() if mode != FlownWeapons.Mode.GUNS else weapons._shots_reach_m()
			out.append([FlownWeapons.NAMES[mode], 0.0 if NO_MARK.has(mode) else reach_m, func() -> void: weapons.mode = mode])
		return out
	if not main.ship.get_muzzles().is_empty():
		out.append(["guns", main.cannon.weapon.aim_reach_m(), func() -> void: pass])
	if main.combatant.missiles != null:
		out.append(["missiles", main.combatant.missiles.weapon.turret_range_m, func() -> void: main.combatant.missiles.selected = true])
	return out


# Whether the mark shows with the prey held still `ahead_m` in front of the gun that reaches farthest ahead.
func _marked_at(ahead_m: float) -> bool:
	for tick: int in 6:
		var ship: Ship = main.ship
		var from: Vector3 = main._build_hud_input().muzzle_position
		if ship is FlownCapital and not (ship as FlownCapital).weapons._reaches.get((ship as FlownCapital).weapons.mode, []).is_empty():
			from = _farthest_reaching(ship as FlownCapital, ship.global_position - ship.global_basis.z * 1.0e5)
		from = ship.global_basis.inverse() * (from - ship.global_position)
		prey.ship.reset_to(Transform3D(Basis.IDENTITY, ship.global_position + ship.global_basis * Vector3(0.0, 0.0, from.z - ahead_m)))
		prey.ship.linear_velocity = ship.linear_velocity
		ship.targeting.select_id(prey.targetable.get_instance_id())
		await get_tree().physics_frame
		await get_tree().process_frame
	return HudLayout.compute(main._build_hud_input()).lead_visible


func _farthest_reaching(seat: FlownCapital, at: Vector3) -> Vector3:
	return seat.weapons.nearest_mount(at)["at"]


func test_every_weapon_marks_an_enemy_in_its_range() -> void:
	await _start()
	var with_a_mark: int = 0
	for entry: Dictionary in FreeFlightShips.SHIPS:
		var type: StringName = entry["type"]
		_pick_ship(main, type)
		await _ticks(2)
		if _weapons().is_empty():
			continue
		_exec("spawn raider idle 1000")
		await _ticks(2)
		prey = main.services.ships.alive(ShipPool.DEFAULT_TYPE)[0]
		for w: Array in _weapons():
			(w[2] as Callable).call()
			var reach_m: float = w[1]
			if reach_m <= 0.0:
				assert_has(["mines", "collapser", "mass driver"], w[0], "%s: %s has a reach" % [type, w[0]])
				assert_false(await _marked_at(1000.0), "%s: none for its %s" % [type, w[0]])
				continue
			with_a_mark += 1
			assert_true(await _marked_at(NEAR * reach_m), "%s: its %s reach %d m" % [type, w[0], int(NEAR * reach_m)])
			assert_false(await _marked_at(FAR * reach_m), "%s: its %s do not reach %d m" % [type, w[0], int(FAR * reach_m)])
		_exec("despawn all")
		await _ticks(1)
	assert_gt(with_a_mark, 45, "the ships were armed")


## A shot that strikes a big ship's skin counts, though it would never come to her middle.
func test_guns_reach_a_big_ships_skin() -> void:
	await _start()
	_pick_ship(main, &"drazi_sunhawk")
	await _ticks(5)
	assert_true(_exec("capital spawn raider_strike_carrier 4550").ok)
	await _ticks(5)
	var carrier: CapitalShip = get_tree().get_nodes_in_group(CapitalShip.GROUP).filter(func(n: Node) -> bool: return (n as CapitalShip).type_id == &"raider_strike_carrier")[0]
	var at: Targetable = Targetable.of(carrier)
	main.ship.targeting.select_id(at.get_instance_id())
	await _ticks(2)
	var input: HudInput = main._build_hud_input()
	var reach_m: float = (main.ship as FlownCapital).weapons._shots_reach_m()
	assert_gt(input.muzzle_position.distance_to(carrier.global_position), reach_m, "her middle is out of reach")
	assert_true(HudLayout.compute(input).lead_visible, "her skin is not")


## Range counts from where each gun sits on a big ship, not from their middle, and a gun that is shot off no longer counts.
func test_the_foremost_gun_that_stands_says_the_range() -> void:
	await _start()
	_pick_ship(main, &"ea_nova")
	await _ticks(2)
	_exec("spawn raider idle 1000")
	await _ticks(2)
	prey = main.services.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	var seat := main.ship as FlownCapital
	var reach_m: float = seat.weapons._shots_reach_m()
	assert_true(await _marked_at(reach_m - 40.0), "the bow guns reach it, the wing guns 130 m behind them do not")
	for name: String in ["pulse_bow_r", "pulse_bow_l"]:
		seat.capital.damage.mounts[name].alive = false
	assert_false(HudLayout.compute(main._build_hud_input()).lead_visible, "without the bow guns it is out of range")
	assert_true(await _marked_at(reach_m - 40.0), "and in range again that much nearer")


func _start() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.encounters = false
	main.raider_pool_size = 1
	add_child_autofree(main)
	await _ticks(5)
	_exec("god on")
	_tier_m = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 0.0)  # an enemy far off stays where it is put
