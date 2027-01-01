extends RepairsCase
## Babylon 5's repairs alongside for a ship with next to nothing wrong, and for those who get none.


func test_a_whole_ship_and_a_fighter_get_none() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(repairs.ask(), &"repairs_whole")
	_pick_ship(main, &"starfury_aurora")
	await _ticks(3)
	assert_eq(repairs.entry(), {})
	assert_eq(repairs.ask(), &"repairs_refused")


func test_a_light_scratch_takes_less_time() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var s: CapitalSection = cap.damage.sections.values()[0]
	cap.damage.hit(s.name, s.box.get_center(), 0.1 * s.max_hp)
	await _ask_and_come()
	await _fly(70.0, _over)
	assert_eq(repairs.ended, &"repairs_done")
	assert_lt(repairs.worked_s, 60.0)
