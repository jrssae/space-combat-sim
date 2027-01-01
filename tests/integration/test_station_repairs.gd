extends RepairsCase
## Babylon 5 repairs a capital ship alongside: the whole of it, for a badly damaged Warlock.


func test_a_badly_damaged_warlock_leaves_whole_and_full() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var full_rounds: PackedInt32Array = CapitalGuns.of(cap.get_parent()).tubes.rounds(cap)
	var fighters: int = cap.hangar.fighters_aboard()
	_wreck()
	_lose_fighters(7)
	assert_eq(main.station_commands.current_page()[-1]["label"], "REPAIRS")
	assert_eq(repairs.ask(), &"repairs_come")
	assert_string_contains(main._build_hud_input().status_line, "STOP THERE")
	await _put_alongside()
	await _fly(3.0, _working)
	assert_true(_working())
	var seen: Array = [[], []]
	await _fly(140.0, _over, func() -> void:
		if _working():
			seen[0].append(repairs.work.progress())
			seen[1].append(cap.damageable.hull.hp))
	assert_eq(repairs.ended, &"repairs_done")
	assert_between(repairs.worked_s, 60.0, 121.0, "up to two minutes for a badly damaged ship")
	for list: Array in seen:
		var sorted: Array = list.duplicate()
		sorted.sort()
		assert_eq(list, sorted, "it only ever rises")
		assert_gt(float(list[list.size() / 2]), float(list[0]), "bit by bit")
		assert_lt(float(list[list.size() / 2]), float(list[-1]), "bit by bit")
	for s: CapitalSection in cap.damage.sections.values():
		assert_eq([s.hp, s.state], [s.max_hp, CapitalSection.State.INTACT], s.name)
	assert_eq(cap.damage.live_mounts().size(), cap.damage.mounts.size())
	assert_eq(cap.damage.live_engines().size(), cap.damage.engines.size())
	assert_eq(cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	assert_eq(CapitalGuns.of(cap.get_parent()).tubes.rounds(cap), full_rounds)
	assert_eq(cap.hangar.fighters_aboard(), fighters)
	assert_false(main._build_hud_input().status_line.contains("REPAIR"))
