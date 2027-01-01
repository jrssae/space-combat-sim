extends TestSteps
## The sight of a flown capital stands where its shot goes on the screen, with a target and without: the Victory's big gun, fired for real.

var main: Main = null
var _sight := Vector2.ZERO  # where it stood in the last moment before the shot


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0


func _seat(ship: StringName) -> FlownCapital:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	return main.ship as FlownCapital


func _mode(seat: FlownCapital, mode: FlownWeapons.Mode) -> void:
	var source := main.input_source as FakeInputSource
	for _i: int in 8:
		if seat.weapons.mode == mode:
			return
		source.hold(InputAdapter.WEAPON_NEXT)
		await _ticks(2)
		source.release(InputAdapter.WEAPON_NEXT)
		await _ticks(2)


# The shot it fires: from and to, in the ship's frame.
func _shot(seat: FlownCapital) -> PackedVector3Array:
	var gun: MainGun = MainGun.of(seat.capital)
	(main.input_source as FakeInputSource).hold(InputAdapter.FIRE)
	for _i: int in 1500:
		await _ticks(1)
		if gun.out:
			break
		_sight = HudLayout.compute(_hud_input()).boresight_pos
	(main.input_source as FakeInputSource).release(InputAdapter.FIRE)
	assert_true(gun.out, "it fired")
	var at: PackedVector3Array = gun._shot.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return PackedVector3Array([at[0], at[at.size() - 1]])


# The HUD's input on a full screen, whatever the test's own window is.
func _hud_input() -> HudInput:
	var input: HudInput = main._build_hud_input()
	input.viewport_size = Vector2(1920.0, 1080.0)
	return input


func _px(at: Vector3, seat: FlownCapital) -> Vector2:
	var input: HudInput = _hud_input()
	return HudLayout.project(input, seat.capital.global_transform * at)["pos"]


func test_the_sight_stands_where_the_big_gun_hits(range_m: float = use_parameters([0.0, 4000.0, 9000.0])) -> void:
	var seat: FlownCapital = await _seat(&"isa_victory")
	await _mode(seat, FlownWeapons.Mode.MAIN_GUN)
	assert_eq(seat.weapons.mode, FlownWeapons.Mode.MAIN_GUN)
	if range_m > 0.0:
		var c: Combatant = main.ships.acquire("mark", main.world.to_universe(seat.global_transform * Vector3(0.0, 0.0, -range_m)),
				seat.global_basis, seat.linear_velocity, null, &"raider_fighter")
		assert_not_null(c, "a target")
		if c != null:
			c.ship.linear_velocity = seat.linear_velocity
			c.damageable.invulnerable = true  # it stays selected
			seat.targeting.select_id(c.targetable.get_instance_id())
	await _ticks(60)
	var line: PackedVector3Array = await _shot(seat)
	assert_eq(seat.targeting.selected_id() != 0, range_m > 0.0, "the target is still the one selected")
	var input: HudInput = _hud_input()
	var sight: Vector2 = _sight
	gut.p("range %.0f: shot %s, selected %d, crossing %s, sight_point %s, sight px %s, view %s" % [range_m, line, seat.targeting.selected_id(),
			seat.weapons.crossing(), seat.capital.global_transform.affine_inverse() * seat.weapons.sight_point(), sight, input.viewport_size])
	gut.p("  1 km ahead of her middle at px %s" % _px(Vector3(0.0, 0.0, -1000.0), seat))
	var way: Vector3 = (line[1] - line[0]).normalized()
	for d: float in [1000.0, 3000.0, 5000.0, 10000.0, 20000.0]:
		gut.p("  the beam %.0f m out at px %s" % [d, _px(line[0] + way * d, seat)])
	var ends_m: float = range_m if range_m > 0.0 else gun_reach_m(seat)
	var there: Vector3 = line[0] + way * ((-ends_m - line[0].z) / way.z)
	assert_almost_eq(sight, _px(there, seat), Vector2.ONE * 6.0, "%.0f m out the shot is where the sight stands" % ends_m)


static func gun_reach_m(seat: FlownCapital) -> float:
	return MainGun.of(seat.capital).spec.beam_range_m
