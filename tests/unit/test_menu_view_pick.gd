extends GutTest
## Which view the main menu shows: every view equally likely by a roll, the one the command line names, and a draw that leaves the
## game's own random numbers alone.


func test_every_view_gets_an_equal_share_of_the_rolls() -> void:
	var counts: Dictionary = {}
	for k: int in 1000:
		var picked: StringName = MenuViewPick.of_roll((k + 0.5) / 1000.0)
		counts[picked] = int(counts.get(picked, 0)) + 1
	assert_eq(counts.size(), MenuViewPick.IDS.size(), "each view comes up")
	for id: StringName in MenuViewPick.IDS:
		assert_almost_eq(int(counts.get(id, 0)), floori(1000.0 / MenuViewPick.IDS.size()), 1, "%s" % id)
	assert_eq(MenuViewPick.of_roll(0.0), MenuViewPick.IDS[0])
	assert_eq(MenuViewPick.of_roll(1.0), MenuViewPick.IDS[-1], "a roll of 1 is still a view")


func test_launches_draw_more_than_one_view() -> void:
	var seen: Dictionary = {}
	for k: int in 64:  # all alike by chance once in 2^63
		seen[MenuViewPick.at_launch([])] = true
	assert_eq(seen.size(), MenuViewPick.IDS.size())


func test_the_command_line_names_the_view() -> void:
	for id: StringName in MenuViewPick.IDS:
		for k: int in 8:
			assert_eq(MenuViewPick.at_launch(["--front-end", "--menu-view=%s" % id]), id)
	assert_has(MenuViewPick.IDS, MenuViewPick.at_launch(["--menu-view=season9"]), "an unknown name draws one")


func test_the_views_take_turns() -> void:
	var id: StringName = MenuViewPick.IDS[0]
	for k: int in MenuViewPick.IDS.size():
		assert_eq(id, MenuViewPick.IDS[k])
		id = MenuViewPick.after(id)
	assert_eq(id, MenuViewPick.IDS[0], "the first follows the last")


func test_only_a_known_name_counts_as_asked_for() -> void:
	assert_eq(MenuViewPick.asked(["--front-end"]), &"")
	assert_eq(MenuViewPick.asked(["--menu-view=season9"]), &"")
	assert_eq(MenuViewPick.asked(["--menu-view=season4"]), MenuViewPick.SEASON_4)


func test_the_draw_leaves_the_games_random_numbers_alone() -> void:
	seed(339)
	var expected: int = randi()
	seed(339)
	MenuViewPick.at_launch([])
	assert_eq(randi(), expected)
	randomize()
