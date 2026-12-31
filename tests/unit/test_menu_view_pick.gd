extends GutTest
## Which view the main menu shows: bays and flybys equally likely by a roll, the one the command line names, and a draw that leaves the
## game's own random numbers alone.


func test_bays_and_flybys_open_the_menu_equally_often() -> void:
	var counts: Dictionary = {}
	for k: int in 1000:
		var picked: StringName = MenuViewPick.of_roll((k + 0.5) / 1000.0)
		counts[picked] = int(counts.get(picked, 0)) + 1
	for id: StringName in MenuViewPick.BAYS:
		assert_eq(int(counts.get(id, 0)), 125, "%s" % id)
	for id: StringName in MenuViewPick.FLYBYS:
		assert_eq(int(counts.get(id, 0)), 250, "%s" % id)
	assert_eq(MenuViewPick.of_roll(0.0), MenuViewPick.HALL_ALPHA)
	assert_eq(MenuViewPick.of_roll(1.0), MenuViewPick.SEASON_4, "a roll of 1 is still a view")


func test_launches_draw_more_than_one_view() -> void:
	var seen: Dictionary = {}
	for k: int in 400:  # a bay is left out by chance once in 10^22
		seen[MenuViewTurns.at_launch([]).current()] = true
	assert_eq(seen.size(), MenuViewPick.IDS.size())


func test_the_command_line_names_the_view() -> void:
	for id: StringName in MenuViewPick.IDS:
		for k: int in 8:
			assert_eq(MenuViewTurns.at_launch(["--front-end", "--menu-view=%s" % id]).current(), id)
	assert_true(MenuViewTurns.at_launch(["--menu-view=season4"]).kept)
	assert_has(MenuViewPick.IDS, MenuViewTurns.at_launch(["--menu-view=season9"]).current(), "an unknown name draws one")
	assert_eq(MenuViewPick.asked(["--menu-view=hall"]), MenuViewPick.HALL_ALPHA, "the short name")


func test_only_a_known_name_counts_as_asked_for() -> void:
	assert_eq(MenuViewPick.asked(["--front-end"]), &"")
	assert_eq(MenuViewPick.asked(["--menu-view=season9"]), &"")
	assert_eq(MenuViewPick.asked(["--menu-view=season4"]), MenuViewPick.SEASON_4)


func test_the_draw_leaves_the_games_random_numbers_alone() -> void:
	seed(339)
	var expected: int = randi()
	seed(339)
	MenuViewTurns.at_launch([])
	assert_eq(randi(), expected)
	randomize()
