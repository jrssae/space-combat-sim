extends GutTest
## RecallCount: how many of a recalled wing are home, for a carrier's wings and Babylon 5's alike, and where it is read.


func test_it_counts_up_and_one_lost_on_the_way_is_neither_home_nor_awaited() -> void:
	var count := RecallCount.new()
	assert_eq(count.reading(5), Vector2i.ZERO, "nobody is recalled")
	count.came_in()
	count.start()
	assert_eq(RecallCount.text(count.reading(5)), "RECALLED 0 OF 5", "what docked before the recall is not counted")
	count.came_in()
	count.came_in()
	assert_eq(RecallCount.text(count.reading(3)), "RECALLED 2 OF 5")
	assert_eq(RecallCount.text(count.reading(2)), "RECALLED 2 OF 4", "one was shot down")
	count.came_in()
	count.came_in()
	assert_eq(RecallCount.text(count.reading(0)), "RECALLED 4 OF 4", "and the count still ends")


func test_a_second_recall_goes_on_with_the_count_and_a_new_one_starts_again() -> void:
	var count := RecallCount.new()
	count.start()
	count.came_in()
	count.start(2)
	assert_eq(count.reading(5), Vector2i(1, 6), "three more were called home while two were still out")
	count.start(0)
	assert_eq(count.reading(3), Vector2i(0, 3))
	count.call_off()
	assert_eq(count.reading(3), Vector2i.ZERO, "they have other orders")
	count.start()
	assert_eq(count.reading(0), Vector2i.ZERO, "every one was lost")


func test_the_hud_and_the_menus_read_it_in_the_launchs_words() -> void:
	var wing: Dictionary = {"callsign": "Delta", "order": &"recall", "target": "", "left": 12, "aboard": 3, "launching": 0, "out": 8, "lost": 0,
			"resting": 0, "ready": 3, "full": 12, "index": 0, "recalled": Vector2i(3, 11)}
	var other: Dictionary = wing.merged({"callsign": "Echo", "recalled": Vector2i(1, 5)}, true)
	assert_eq(CapitalStatus.wing_rows([wing])[0]["state"], "RECALLED 3 OF 11")
	assert_eq(CapitalStatus.wing_rows([wing.merged({"launching": 2, "out": 2}, true)])[0]["state"], "RECALLED 3 OF 11, LAUNCHING 2 OF 4")
	assert_eq(CapitalStatus.wing_rows([wing.merged({"joined": true}, true)])[0]["state"], "JOINED 3 OF 11", "a ship's own pieces")
	assert_eq(CapitalStatus.called_rows({"Babylon 5": [wing]}, false)[0]["state"], "RECALLED 3 OF 11", "a fighter pilot reads it as a carrier's own")
	assert_eq(CapitalStatus.called_rows({"Babylon 5": [wing]}, true)[0]["state"], "BABYLON 5: RECALLED 3 OF 11", "beside the flown ship's own wings")
	assert_eq(CapitalStatus.called_rows({"Nova": [other], "Babylon 5": [wing]}, false)[0]["state"], "NOVA: RECALLED 1 OF 5", "or another ship's")
	assert_eq(WingPage.all_recalled_text([wing, other]), "RECALLED 4 OF 16")
	var entries: Array[Dictionary] = StationCommands.page(true, false, false, "", 0, [wing.merged({"callsign": "beta"}, true)])
	assert_eq(entries[1]["sub"], "recalled 3 of 11")
	assert_eq((entries[0]["page"]["entries"] as Array).map(func(e: Dictionary) -> String: return e["sub"]), ["", "recalled 3 of 11", "", "", "every wing"])
	var orders: Array[Dictionary] = CapitalOrders.page([&"launch", &"recall"], [wing, other], "")
	assert_eq(orders[1]["sub"], "recalled 4 of 16")
	assert_eq(orders[0]["page"]["entries"][1]["sub"], "recalled 1 of 5")
