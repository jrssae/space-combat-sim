extends GutTest
## The rows a capital's pilot reads on the HUD (Q207): what each says in every state, that a hull without a system has no row for
## it, and where the layout puts them.

const FULL: PackedInt64Array = [20, 20, 12, 5, 8, 8]


func _states(counted: PackedInt64Array, order: TurretOrders.Order, has_target: bool) -> Array:
	return CapitalStatus.rows(counted, order, has_target).map(func(r: Dictionary) -> String: return r["state"])


func test_the_turrets_say_their_order_and_how_many_hold_a_target() -> void:
	assert_eq(_states(FULL, TurretOrders.Order.AT_WILL, true), ["AT WILL   12 OF 20 ENGAGED", "ON"])
	assert_eq(_states(FULL, TurretOrders.Order.MY_TARGET, true), ["ON MY TARGET   5 OF 20 BEARING", "ON"])
	assert_eq(_states(FULL, TurretOrders.Order.MY_TARGET, false), ["ON MY TARGET   NONE: AT WILL", "ON"])
	assert_eq(_states(FULL, TurretOrders.Order.CEASE_FIRE, true), ["CEASE FIRE", "ON"])


func test_a_cease_fire_and_an_order_with_no_target_are_amber() -> void:
	for case: Array in [[TurretOrders.Order.AT_WILL, false, HudLayout.LINE_COLOR], [TurretOrders.Order.MY_TARGET, true, HudLayout.LINE_COLOR],
			[TurretOrders.Order.MY_TARGET, false, HudLayout.AMBER], [TurretOrders.Order.CEASE_FIRE, true, HudLayout.AMBER]]:
		var rows: Array[Dictionary] = CapitalStatus.rows(FULL, case[0], case[1])
		assert_eq(rows[0]["state_color"], case[2], "%s, target %s" % [TurretOrders.NAMES[case[0]], case[1]])
		assert_eq(rows[1]["state_color"], HudLayout.LINE_COLOR, "the interceptors stay on")


func test_the_bars_are_what_still_works_and_the_count_is_of_those() -> void:
	var rows: Array[Dictionary] = CapitalStatus.rows([20, 15, 12, 5, 8, 4], TurretOrders.Order.AT_WILL, false)
	assert_eq([rows[0]["share"], rows[1]["share"]], [0.75, 0.5])
	assert_eq(rows[0]["state"], "AT WILL   12 OF 15 ENGAGED")
	assert_eq([rows[0]["bar"], rows[1]["bar"]], [HudLayout.LINE_COLOR, HudLayout.AMBER], "in the hull bar's colours")
	rows = CapitalStatus.rows([20, 0, 0, 0, 8, 0], TurretOrders.Order.CEASE_FIRE, false)
	for row: Dictionary in rows:
		assert_eq([row["state"], row["state_color"], row["down"]], [CapitalStatus.DOWN, HudLayout.RED, true], str(row["label"]))
	assert_eq(CapitalStatus.line(rows[0]), "TURRETS 0%: DOWN")


func test_a_hull_without_a_system_has_no_row_for_it() -> void:
	var labels: Callable = func(counted: PackedInt64Array) -> Array:
		return CapitalStatus.rows(counted, TurretOrders.Order.AT_WILL, false).map(func(r: Dictionary) -> String: return r["label"])
	assert_eq(labels.call(FULL), ["TURRETS", "INTERCEPTORS"])
	assert_eq(labels.call([6, 6, 0, 0, 0, 0] as PackedInt64Array), ["TURRETS"])
	assert_eq(labels.call([0, 0, 0, 0, 4, 4] as PackedInt64Array), ["INTERCEPTORS"])
	assert_eq(labels.call(CapitalStatus.NONE), [])
	assert_eq(CapitalStatus.counts(null), CapitalStatus.NONE)


func test_the_mines_row_shows_once_some_are_laid() -> void:
	for case: Array in [[[4, 4, 0, 12, 0], "MINES 8", "4 LIVE, 4 ARMING", HudLayout.LINE_COLOR], [[12, 0, 0, 12, 0], "MINES 12", "12 LIVE", HudLayout.LINE_COLOR],
			[[0, 0, 8, 12, 1], "MINES 8", "SAFE", HudLayout.AMBER], [[4, 0, 4, 12, 0], "MINES 8", "4 LIVE, 4 SAFE", HudLayout.AMBER]]:
		var rows: Array[Dictionary] = CapitalStatus.rows(FULL, TurretOrders.Order.AT_WILL, true, PackedInt64Array(case[0]))
		assert_eq(rows.size(), 3)
		assert_eq([rows[2]["label"], rows[2]["state"], rows[2]["state_color"], rows[2]["bar"]], [case[1], case[2], case[3], case[3]], str(case[0]))
		assert_almost_eq(float(rows[2]["share"]), CapitalStatus.mines_laid(PackedInt64Array(case[0])) / 12.0, 0.001)
	assert_eq(CapitalStatus.rows(FULL, TurretOrders.Order.AT_WILL, true, [0, 0, 0, 12, 1] as PackedInt64Array).size(), 2, "none laid, no row")


## `jump` as `OwnJumpPoint.state` gives it.
func test_the_jump_point_has_a_row_while_it_is_open_or_the_drive_charges() -> void:
	var shut: Dictionary = {"open_s": -1.0, "going": false, "crew": Vector2i.ZERO, "docking": false, "edge_m": INF, "near_edge": false, "hold_s": 120.0,
			"drive_s": 0.0, "drive": 1.0}
	assert_eq(CapitalStatus.rows(FULL, TurretOrders.Order.AT_WILL, true, MineLayers.NONE_LAID, [], shut).size(), 2, "ready: nothing to say")
	var open: Dictionary = shut.merged({"open_s": 89.2, "drive_s": 60.0, "drive": 0.3, "edge_m": 1400.0, "holding": true}, true)
	var line: Color = HudLayout.LINE_COLOR
	for case: Array in [[shut.merged({"drive_s": 41.5, "drive": 0.5}, true), "DRIVE 42 S", Color(line, CapitalStatus.QUIET), 0.5],
			[shut.merged({"drive_s": 170.0, "drive": 0.1, "holding": true}, true), "POINT STILL OPEN", Color(line, CapitalStatus.QUIET), 0.1],
			[shut.merged({"called": true}, true), "CALLED", line, 1.0],
			[shut.merged({"called": true, "crew": Vector2i(3, 16)}, true), "CALLED   3 OF 16 FORMED", line, 1.0],
			[open, "OPEN 90 S", line, 0.3],
			[open.merged({"crew": Vector2i(13, 16)}, true), "OPEN 90 S   13 OF 16 FORMED", line, 0.3],
			[open.merged({"crew": Vector2i(0, 4), "docking": true}, true), "OPEN 90 S   4 COMING HOME", line, 0.3],
			[open.merged({"near_edge": true, "edge_m": 240.0}, true), "COLLAPSES IN 240 M", HudLayout.AMBER, 0.3],
			[open.merged({"open_s": 9.0}, true), "OPEN 9 S", HudLayout.AMBER, 0.3],
			[open.merged({"going": true, "near_edge": true}, true), "GOING THROUGH", line, 0.3]]:
		var rows: Array[Dictionary] = CapitalStatus.rows(FULL, TurretOrders.Order.AT_WILL, true, MineLayers.NONE_LAID, [], case[0])
		assert_eq([rows.size(), rows[2]["label"], rows[2]["state"], rows[2]["state_color"]], [3, "JUMP POINT", case[1], case[2]])
		assert_almost_eq(float(rows[2]["share"]), float(case[3]), 0.001)


func test_the_fade_has_a_row_while_the_ship_leaves() -> void:
	var says: Callable = func(stage: OwnFade.Stage, crew: Vector2i) -> Array:
		return CapitalStatus.rows(CapitalStatus.NONE, TurretOrders.Order.AT_WILL, true, MineLayers.NONE_LAID, [] as Array[Dictionary], {}, true, {}, {}, "",
				{"stage": stage, "crew": crew, "phase": 0.5, "docking": false}).map(func(r: Dictionary) -> String: return CapitalStatus.line(r))
	assert_eq(says.call(OwnFade.Stage.HERE, Vector2i.ZERO), [])
	assert_eq(says.call(OwnFade.Stage.CALLED, Vector2i(2, 6)), ["FADE TO HYPERSPACE 50%: CALLED   2 OF 6 FORMED"])
	assert_eq(says.call(OwnFade.Stage.LEAVING, Vector2i.ZERO), ["FADE TO HYPERSPACE 50%: GETTING AWAY"])
	assert_eq(says.call(OwnFade.Stage.FADING, Vector2i.ZERO), ["FADE TO HYPERSPACE 50%: FADING TO HYPERSPACE"])


func test_the_hold_has_a_row_unless_it_is_shut_for_good() -> void:
	for case: Array in [[false, 0.0, false, &"", null], [true, 0.0, false, CapitalPoses.MOVING, "WAITS   STOP THE SHIP"],
			[true, 0.0, false, CapitalPoses.COMBAT, "WAITS   THE SHIP IS IN A FIGHT"], [true, 0.4, true, &"", "OPENING 40%"],
			[true, 1.0, true, &"", "OPEN   CANNOT FLY"], [false, 0.4, false, &"", "CLOSING 40%"]]:
		var rows: Array[Dictionary] = CapitalStatus.rows(CapitalStatus.NONE, TurretOrders.Order.AT_WILL, true, MineLayers.NONE_LAID, [] as Array[Dictionary], {}, true,
				{}, {}, "", {}, {"ordered": case[0], "open": case[1], "opens": case[2], "waits": case[3]})
		assert_eq(rows.map(func(r: Dictionary) -> String: return r["state"]), [case[4]] if case[4] != null else [], str(case))
		for row: Dictionary in rows:
			assert_eq([row["label"], row["share"], row["state_color"]], ["HOLD", case[1], HudLayout.AMBER])


func test_the_collapser_has_a_row_while_it_recharges() -> void:
	var none: Array[Dictionary] = []
	for case: Array in [[{}, 2], [{"left_s": 41.2, "level": 0.25}, 3]]:
		var rows: Array[Dictionary] = CapitalStatus.rows(FULL, TurretOrders.Order.AT_WILL, true, MineLayers.NONE_LAID, none, {}, true, {}, case[0])
		assert_eq(rows.size(), case[1])
		if case[1] == 3:
			assert_eq([rows[2]["label"], rows[2]["state"], rows[2]["share"], rows[2]["down"]], ["COLLAPSER", "RECHARGES 42 S", 0.25, false])


func test_the_collapsers_row_says_what_it_is_fired_at_or_why_it_is_not() -> void:
	var words: Dictionary[CollapserAim.Verdict, String] = {
		CollapserAim.Verdict.READY: "READY   JUMP POINT 6.2 KM", CollapserAim.Verdict.CHARGES: "CHARGES", CollapserAim.Verdict.RECHARGES: "RECHARGES 42 S",
		CollapserAim.Verdict.UNFIT: "CANNOT FIRE NOW", CollapserAim.Verdict.NO_TARGET: "NO TARGET",
		CollapserAim.Verdict.NO_OPENING: "TARGET USES NO JUMP POINT", CollapserAim.Verdict.NOT_OPEN: "JUMP POINT NOT OPEN",
		CollapserAim.Verdict.COLLAPSES: "JUMP POINT ALREADY HIT", CollapserAim.Verdict.TOO_FAR: "OUT OF REACH   6.2 OF 9 KM",
		CollapserAim.Verdict.TOO_LATE: "JUMP POINT CLOSES TOO SOON"}
	assert_eq(words.size(), CollapserAim.Verdict.size(), "each has its words")
	for verdict: CollapserAim.Verdict in words:
		var row: Dictionary = CapitalStatus.collapser_row({"verdict": verdict, "level": 0.5, "left_s": 41.2, "at_gate": false, "away_m": 6210.0})
		assert_eq(row["state"], words[verdict])
		var calm: bool = verdict in [CollapserAim.Verdict.READY, CollapserAim.Verdict.RECHARGES]
		assert_eq(row["state_color"] == HudLayout.AMBER, not calm, "amber: %s" % row["state"])
	assert_eq(CapitalStatus.collapser_row({"verdict": CollapserAim.Verdict.NOT_OPEN, "level": 1.0, "at_gate": true})["state"], "GATE NOT OPEN")


func test_the_rows_stand_in_the_rosters_place_and_a_wing_follows_under_them() -> void:
	var input := HudInput.new()
	input.viewport_size = Vector2(1920.0, 1080.0)
	input.ship_rows = CapitalStatus.rows(FULL, TurretOrders.Order.CEASE_FIRE, false)
	input.roster = [{"callsign": "DELTA 1", "hull": 1.0, "behaviour": "formation"}]
	var frame: HudFrame = HudLayout.compute(input)
	assert_eq(frame.roster_rows.map(func(r: HudLayout.RosterRow) -> String: return r.text), ["TURRETS", "INTERCEPTORS", "DELTA 1  FORM"])
	for i: int in 3:
		assert_almost_eq(frame.roster_rows[i].bar_rect.position,
				HudLayout.ROSTER_ORIGIN + Vector2(0.0, HudLayout.ROSTER_ROW_PX * float(i) + 6.0), Vector2(0.01, 0.01))
	assert_eq(frame.roster_rows[0].state, "CEASE FIRE")
	assert_eq(frame.roster_rows[2].state, "", "a wingman's row is as ever")
	input.overlay_bottom_px = 300.0
	assert_gt(HudLayout.compute(input).roster_rows[0].bar_rect.position.y, 300.0, "under the debug overlay's text")
