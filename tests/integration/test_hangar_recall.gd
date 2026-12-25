extends HangarRecallCase
## Fighters recalled all at once dock one after another through the bays their ship has, at rest, under thrust and through hard
## turns, and go out again: the White Star with its one door, the Hyperion with a bay each, the Asimov's shuttles.


func test_the_white_star_takes_its_fighters_in_at_rest() -> void:
	await _start(&"isa_whitestar")
	await _rounds(3, 0.0, false, 120.0)


func test_the_white_star_takes_its_fighters_in_on_its_mains() -> void:
	await _start(&"isa_whitestar")
	await _rounds(3, 1.0, false, 150.0)


func test_the_white_star_takes_its_fighters_in_through_hard_turns() -> void:
	await _start(&"isa_whitestar")
	await _rounds(3, 0.5, true, 300.0)


func test_the_hyperion_takes_its_fighters_in_at_rest() -> void:
	await _start(&"ea_hyperion")
	await _rounds(3, 0.0, false, 120.0)


func test_the_hyperion_takes_its_fighters_in_through_hard_turns() -> void:
	await _start(&"ea_hyperion")
	await _rounds(3, 1.0, true, 300.0)


func test_the_asimov_takes_both_shuttles_in_three_times_over() -> void:
	await _start(&"ea_asimov")
	for throttle: float in [0.0, 1.0, 1.0]:
		var before: int = cap.hangar.recoveries
		main.debug_throttle = 0.0
		assert_eq(cap.hangar.launch(&"ea_shuttle", 1) + cap.hangar.launch(&"ea_atmo_shuttle", 1), 2)
		await _fly(8.0, func() -> bool: return cap.hangar.sent == before + 2)
		cap.hangar.recall_all()  # they are still in the bay's hands
		main.debug_throttle = throttle
		await _fly(300.0, func() -> bool: return cap.hangar.recoveries == before + 2)
		assert_eq([cap.hangar.recoveries, cap.hangar.out_count()], [before + 2, 0], "both home")


func test_a_craft_that_cannot_come_in_lets_the_next_one_by() -> void:
	await _start(&"isa_whitestar")
	wings.launch()
	await _all_out()
	wings.give(-1, Order.RECALL)
	var cleared: Array[Ship] = []
	await _fly(60.0, func() -> bool:
		for entry: Dictionary in cap.hangar.held_entries():
			if bool(entry.get("cleared", false)):
				cleared.append(entry["ship"] as Ship)
		return not cleared.is_empty())
	assert_false(cleared.is_empty(), "one is cleared in")
	if cleared.is_empty():
		return
	cleared[0].freeze = true
	await _fly(150.0, func() -> bool: return cap.hangar.recoveries == 1)
	assert_eq([cap.hangar.recoveries, cap.hangar.rules.broke_off > 0], [1, true], "it broke off, and the other came in")
	assert_true(cap.hangar.is_handling(cleared[0]), "it is still in the line")
	cleared[0].freeze = false
	await _fly(150.0, func() -> bool: return cap.hangar.out_count() == 0)
	assert_eq(cap.hangar.fighters_aboard(), 2, "and docks once it can")
