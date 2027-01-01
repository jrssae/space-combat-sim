extends RepairsCase
## Babylon 5's repairs alongside end early: an enemy comes, the ship flies off, or its captain calls them off. What is done stays.


func test_an_enemy_aborts_it_and_what_is_done_stays() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	_wreck()
	await _ask_and_come()
	await _fly(45.0)
	var hull: float = cap.damageable.hull.hp
	assert_gt(hull, 0.41 * cap.damageable.hull.max_hp)
	_enemy()
	await _fly(4.0, _over)
	assert_eq(repairs.ended, &"repairs_aborted")
	assert_string_contains(main.station_commands.last_line, "Repairs aborted")
	assert_gte(cap.damageable.hull.hp, hull)
	assert_lt(cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	assert_eq(repairs.ask(), &"repairs_threat", "not while the threat lasts")
	await _fly(3.0)
	assert_false(repairs.is_on(), "it does not go on by itself")


func test_flying_off_and_calling_off_end_it() -> void:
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
