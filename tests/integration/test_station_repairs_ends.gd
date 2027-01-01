extends RepairsCase
## Babylon 5's repairs alongside end early: an enemy comes, the ship flies off, or its captain calls them off. What is done stays.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_an_enemy_aborts_it_and_what_is_done_stays() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	_wreck()
	await _ask_and_come()
	await _fly(75.0, func() -> bool: return repairs.work.progress() > 0.3)
	var hull: float = cap.damageable.hull.hp
	assert_gt(hull, 0.41 * cap.damageable.hull.max_hp)
	_enemy()
	await _fly(4.0, _over)
	assert_eq(repairs.ended, &"repairs_aborted")
	assert_string_contains(main.station_commands.last_line, "Repairs aborted")
	assert_gte(cap.damageable.hull.hp, hull)
	assert_lt(cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	assert_eq(repairs.ask(), &"repairs_threat", "not while the threat lasts")
	assert_gt(repairs.craft_out().size(), 3)
	await _fly(90.0, func() -> bool: return repairs.craft_out().is_empty(), _watch_craft)
	assert_eq(repairs.craft_out().size(), 0, "all went home")
	_assert_nothing_touched()
	assert_false(repairs.is_on(), "it does not go on by itself")


func test_flying_off_while_they_work_ends_it() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	_wreck()
	await _ask_and_come()
	await _fly(75.0, func() -> bool: return repairs.work.progress() > 0.1)
	var was: float = cap.damageable.hull.hp
	main.ship.linear_velocity = main.world.rest_velocity() + cap.global_basis.z * 25.0
	await _fly(6.0, _over)
	assert_eq(repairs.ended, &"repairs_left")
	assert_gte(cap.damageable.hull.hp, was)
	await _fly(90.0, func() -> bool: return repairs.craft_out().is_empty(), _watch_craft)
	assert_eq(repairs.craft_out().size(), 0, "all went home")
	_assert_nothing_touched()


func test_leaving_the_place_and_calling_off_end_it() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	_wreck()
	await _ask_and_come()
	await _put_alongside(Vector3(0.0, 0.0, -600.0))
	await _fly(5.0, _over)
	assert_eq(repairs.ended, &"repairs_left")
	await _ask_and_come()
	assert_eq(repairs.ask(), &"repairs_off")
	assert_true(_over())
	assert_null(repairs.mark)
