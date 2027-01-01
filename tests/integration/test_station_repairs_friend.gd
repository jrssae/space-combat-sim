extends RepairsCase
## Babylon 5 repairs an allied capital near it: asked for in her own menu, she comes alongside by herself, lies still and goes on as before.

const TEXT: String = "the babylon5_station_ref asset is not generated"


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_an_allied_ship_comes_and_is_made_whole() -> void:
	if not await _start(&"starfury_aurora"):
		pending(TEXT)
		return
	await _ally(&"ea_omega", Vector3(-6000.0, 900.0, -3000.0))
	assert_false(_offered(), "a whole ship is not sent")
	_wreck(true)
	assert_true(_offered())
	assert_true(bool(main.services.capital_orders.run(&"repairs")["ok"]))
	assert_eq(repairs.ship, cap)
	assert_ne(main.ship.targeting.selected_id(), repairs.mark.targetable.get_instance_id(), "the pilot's target stays")
	await _fly(240.0, func() -> bool: return _working() or _over(), _watch_way)
	assert_true(_working(), "she came: %s, %.0f m left" % [repairs.ended, repairs.distance_m()])
	assert_gt(_least_clear_m, 400.0, "clear of the station")
	await _fly(130.0, _over, _watch_craft)
	assert_eq(repairs.ended, &"repairs_done")
	assert_string_contains(main.station_commands.last_line, cap.targetable.display_name)
	assert_eq(cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	assert_false(CapitalRepair.make(cap).is_needed())
	assert_eq(cap.helm_orders, [], "her brain has the helm again")
	_assert_nothing_touched()


func test_another_order_and_an_enemy_end_it() -> void:
	if not await _start(&"starfury_aurora"):
		pending(TEXT)
		return
	await _ally(&"ea_hyperion", Vector3(7000.0, 0.0, 9000.0))
	var orders: CapitalOrders = main.services.capital_orders
	cap.damage.hit_mount(cap.damage.mounts.keys()[0], 1e6)
	assert_true(bool(orders.run(&"repairs")["ok"]))
	assert_gt(main.far_props.station.global_transform.basis.x.dot(main.far_props.station.global_basis * repairs.berth), 0.0, "on her own side of the station")
	await _fly(20.0)
	assert_gt((cap.linear_velocity - main.world.rest_velocity()).length(), 5.0)
	orders.run(&"hold")
	await _fly(1.0, _over)
	assert_eq(repairs.ended, &"repairs_off")
	assert_eq(cap.helm_orders[1], main.world.rest_velocity(), "she holds, as told")
	assert_true(bool(orders.run(&"repairs")["ok"]))
	assert_true(bool(orders.run(&"repairs")["ok"]), "asked again: called off")
	assert_true(_over())
	assert_true(bool(orders.run(&"repairs")["ok"]))
	_enemy()
	await _fly(2.0, _over)
	assert_eq(repairs.ended, &"repairs_aborted")
	assert_false(bool(orders.run(&"repairs")["ok"]), "not while the threat lasts")


func test_one_with_no_engine_left_is_repaired_where_she_lies() -> void:
	if not await _start(&"starfury_aurora"):
		pending(TEXT)
		return
	await _ally(&"ea_hyperion", Vector3(4500.0, 500.0, -9000.0))
	_wreck(true)
	assert_true(cap.damage.live_engines().is_empty())
	var at: Vector3 = repairs._place_of(cap)
	assert_true(bool(main.services.capital_orders.run(&"repairs")["ok"]))
	assert_string_contains(main.services.capital_orders.last_line, "engines are out")
	await _fly(2.0, _working)
	assert_true(_working())
	await _fly(130.0, _over, _watch_craft)
	assert_eq(repairs.ended, &"repairs_done")
	assert_false(cap.damage.live_engines().is_empty())
	assert_lt(repairs._place_of(cap).distance_to(at), 200.0)
	_assert_nothing_touched()


var _least_clear_m: float = INF


# An allied capital under her own brain, at `at` in the station's frame, as the pilot's target.
func _ally(type: StringName, at: Vector3) -> void:
	var s: Station = main.far_props.station
	cap = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "EAS Test", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(s.global_transform * at), s.global_basis)
	await _ticks(5)
	main.ship.targeting.select_id(cap.targetable.get_instance_id())


func _offered() -> bool:
	return main.services.capital_orders.current_page().any(func(e: Dictionary) -> bool: return e["label"] == "REPAIRS")


func _watch_way() -> void:
	if Engine.get_physics_frames() % 20 == 0:
		var near: Vector3 = main.far_props.station.nearest_hull(cap.global_position)
		var out: Vector3 = cap.global_transform.basis.inverse() * (near - cap.global_position)
		_least_clear_m = minf(_least_clear_m, (out - out.clamp(-cap.half_extents(), cap.half_extents())).length())
