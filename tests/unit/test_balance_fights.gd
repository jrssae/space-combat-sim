extends GutTest
## The balance fights' data (`tests/balance/fights.json`) and how a fight's seeds are judged against its bar; nothing is flown.


func _seeds(winners: String, times: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k: int in winners.length():
		out.append({"winner": winners[k], "time_s": float(times[k])})
	return out


func test_every_fight_of_the_file_reads() -> void:
	var rows: Variant = BalanceFights.read()
	assert_true(rows is Array, str(rows))
	if rows is Array:
		for k: int in range(1, 17):
			assert_true((rows as Array).any(func(r: Dictionary) -> bool: return String(r["id"]).rstrip("abc") == "B%d" % k), "B%d is there" % k)


func test_a_fight_with_an_unknown_ship_side_or_measure_is_refused() -> void:
	var good := {"id": "X", "a": {"faction": "narn", "capitals": [{"type": "narn_gquan", "count": 1}]},
			"b": {"faction": "centauri", "wings": [{"type": "centauri_sentri", "count": 4}]}, "bar": {"most": {"time_s": [1, 2]}}}
	assert_eq(BalanceFights.problem(good), "")
	for change: Array in [["a", {"faction": "narn", "capitals": [{"type": "no_ship", "count": 1}]}],
			["a", {"faction": "narn", "wings": [{"type": "starfury_renegade", "count": 1}]}], ["a", {"faction": "nobody"}],
			["b", {"faction": "narn", "wings": [{"type": "narn_frazi", "count": 1}]}], ["bar", {"most": {"no_measure": [0, 1]}}], ["extra", 1]]:
		var bad: Dictionary = good.duplicate(true)
		bad[change[0]] = change[1]
		assert_ne(BalanceFights.problem(bad), "", str(change))


func test_a_bar_asks_for_a_share_of_wins_and_for_most_seeds_in_their_band() -> void:
	var bar := {"wins_a": [0.6, 1.0], "most": {"time_s": [240, 480]}}
	assert_true(BalanceFights.judge(bar, _seeds("aaabb", [250, 300, 480, 90, 600]))["met"])
	assert_false(BalanceFights.judge(bar, _seeds("aabbb", [250, 300, 480, 300, 300]))["met"], "too few wins")
	assert_false(BalanceFights.judge(bar, _seeds("aaaaa", [250, 300, 90, 90, 600]))["met"], "too few in time")
	assert_false(BalanceFights.judge(bar, [])["met"], "nothing flown")
