extends GutTest
## Whose turn it is behind the main menu: from any beginning, bays and flybys alternate, all are seen before a bay repeats, and that
## holds past a view that cannot be built and over a mission.


func _walk(turns: MenuViewTurns, count: int, broken: Array[StringName] = []) -> Array[StringName]:
	var out: Array[StringName] = []
	for _k: int in count:
		for id: StringName in turns.following():
			if not broken.has(id):
				turns.show(id)
				out.append(id)
				break
	return out


func test_two_bays_never_follow_each_other_and_all_are_seen() -> void:
	for first: StringName in MenuViewPick.IDS:
		for roll: float in [0.0, 0.3, 0.6, 1.0]:
			var turns := MenuViewTurns.new(first, false, roll)
			assert_eq(turns.opening()[0], first)
			turns.show(first)
			var seen: Array[StringName] = [first]
			seen.append_array(_walk(turns, 24))
			for k: int in range(1, seen.size()):
				assert_ne(MenuViewPick.is_bay(seen[k]), MenuViewPick.is_bay(seen[k - 1]), "%s then %s" % [seen[k - 1], seen[k]])
			for from: int in seen.size() - 8:
				var round_of: Dictionary = {}
				for id: StringName in seen.slice(from, from + 8):
					round_of[id] = int(round_of.get(id, 0)) + 1
				for id: StringName in MenuViewPick.IDS:
					assert_eq(int(round_of.get(id, 0)), 1 if MenuViewPick.is_bay(id) else 2, "%s, from %s" % [id, first])


func test_the_bays_come_in_their_order() -> void:
	var turns := MenuViewTurns.new(MenuViewPick.HALL_DELTA)
	turns.show(MenuViewPick.HALL_DELTA)
	assert_eq(_walk(turns, 6), [MenuViewPick.SEASON_3, MenuViewPick.HALL_ZETA, MenuViewPick.SEASON_4, MenuViewPick.HALL_ALPHA,
			MenuViewPick.SEASON_3, MenuViewPick.HALL_BETA] as Array[StringName])


func test_a_view_that_cannot_be_built_leaves_the_bays_apart() -> void:
	for broken: StringName in MenuViewPick.IDS:
		var turns := MenuViewTurns.new(MenuViewPick.HALL_ALPHA)
		turns.show(MenuViewPick.HALL_ALPHA)
		var seen: Array[StringName] = _walk(turns, 12, [broken])
		var bay_before: bool = true
		for id: StringName in seen:
			assert_ne(MenuViewPick.is_bay(id), bay_before, "without %s: %s" % [broken, seen])
			bay_before = MenuViewPick.is_bay(id)


func test_a_player_who_comes_back_sees_the_next_one() -> void:
	var turns := MenuViewTurns.new(MenuViewPick.HALL_ALPHA)
	turns.show(MenuViewPick.HALL_ALPHA)
	assert_eq(turns.opening()[0], MenuViewPick.SEASON_3, "not a second bay")
	turns.show(MenuViewPick.SEASON_3)
	assert_eq(turns.opening()[0], MenuViewPick.HALL_BETA)


func test_a_view_asked_for_stays() -> void:
	var turns := MenuViewTurns.new(MenuViewPick.HALL_ZETA, true)
	assert_eq(turns.opening(), [MenuViewPick.HALL_ZETA] as Array[StringName])
	turns.show(MenuViewPick.HALL_ZETA)
	assert_eq(turns.opening(), [MenuViewPick.HALL_ZETA] as Array[StringName])
	assert_eq(turns.following(), [MenuViewPick.HALL_ZETA] as Array[StringName])
