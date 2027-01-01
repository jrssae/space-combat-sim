extends GutTest
## The comms menu's rings for a carrier's wings (Q207), without the game around them: which wings and orders each shows, what the
## lines under them say, the payloads, a ring of more wings than places, and every line readable in small windows. The HUD's
## row for a wing in every state is here too.

const Order = CarrierWing.Order
const SIZES: Array[Vector2] = [Vector2(1280.0, 720.0), Vector2(960.0, 540.0)]
const LONGEST: String = "Sovereign of the Seas"

var ship: CapitalShip = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	ship = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)


func after_each() -> void:
	ship.free()


# A wing of 8 as `WingPage.states` gives one: `out` of the `left` fighters out under `order`, `launching` on their way.
func _wing(index: int, order: StringName = &"", out: int = 0, more: Dictionary = {}) -> Dictionary:
	var state: Dictionary = {"index": index, "callsign": HangarRules.callsign(Factions.EARTH_ALLIANCE, index), "order": order, "target": "",
			"left": 8, "aboard": 8 - out, "launching": 0, "out": out, "lost": 0, "resting": 0, "ready": 8 - out, "full": 8}
	state.merge(more, true)
	return state


func _labels(page: Dictionary) -> Array:
	return (page["entries"] as Array).map(func(e: Dictionary) -> String: return e["label"])


func _subs(page: Dictionary) -> Array:
	return (page["entries"] as Array).map(func(e: Dictionary) -> String: return e["sub"])


func test_the_ring_has_every_wing_at_once_then_each_by_name() -> void:
	var wings: Array[Dictionary] = [_wing(0, &"will", 8), _wing(1, &"defend", 6, {"left": 6, "lost": 2, "ready": 0}), _wing(2), _wing(3, &"", 0, {"left": 0, "lost": 8})]
	var entry: Dictionary = WingPage.entry(ship, wings, "")
	assert_eq([entry["label"], entry["sub"]], ["WINGS", "2 of 3 out"], "a lost wing is not counted")
	assert_eq(_labels(entry["page"]), ["ALL LAUNCHED WINGS", "DELTA WING", "ECHO WING", "FOXTROT WING"], "nor on the ring")
	assert_eq(_subs(entry["page"]), ["2 of 3 out", "at will", "defend ship", "aboard"])
	assert_eq(WingPage.entry(ship, [_wing(0, &"", 0, {"left": 0, "lost": 8})] as Array[Dictionary], ""), {}, "none left, no entry")
	assert_eq(WingPage.entry(ship, [] as Array[Dictionary], ""), {})


func test_a_hull_with_one_wing_opens_its_orders_at_once() -> void:
	var entry: Dictionary = WingPage.entry(ship, [_wing(0, &"form", 8)] as Array[Dictionary], "")
	assert_eq([entry["sub"], entry["page"]["title"]], ["form up", "DELTA WING"])
	entry = WingPage.entry(ship, [_wing(0)] as Array[Dictionary], "")
	assert_eq([entry["sub"], entry["page"]["title"]], ["aboard", "LAUNCH DELTA WING"])


func test_a_wing_out_takes_five_orders_and_one_aboard_the_three_that_launch_it() -> void:
	var page: Dictionary = WingPage.orders(ship, 1, [_wing(1, &"defend", 8)] as Array[Dictionary], "Vorchan 2")
	assert_eq(_labels(page), ["ATTACK", "FORM UP", "AT WILL", "DEFEND SHIP", "RECALL"], "the wing keys' order")
	assert_eq(_subs(page), ["", "", "", "now", ""])
	assert_string_starts_with(page["entries"][0]["detail"], "Vorchan 2;")
	assert_eq(CapitalPage.read(page["entries"][4]["payload"]), {"ship": ship, "system": CapitalPage.WINGS, "order": Order.RECALL, "wing": 1})
	page = WingPage.orders(ship, 1, [_wing(1, &"attack", 8)] as Array[Dictionary], "")
	assert_eq(page["entries"][0]["sub"], "now: none selected")
	page = WingPage.orders(ship, 2, [_wing(2)] as Array[Dictionary], "")
	assert_eq([page["title"], _labels(page), _subs(page)], ["LAUNCH FOXTROT WING", ["DEFEND SHIP", "ATTACK", "AT WILL"], ["launch", "none selected", "launch"]])


func test_all_wings_orders_those_out_and_launches_those_aboard() -> void:
	var page: Dictionary = WingPage.orders(ship, WingPage.ALL, [_wing(0, &"will", 8), _wing(1, &"will", 8), _wing(2), _wing(3)] as Array[Dictionary], "")
	assert_eq([page["title"], _labels(page).back(), _subs(page)], ["ALL LAUNCHED WINGS", "LAUNCH", ["none selected", "", "now", "", "", "16 aboard"]])
	assert_eq(CapitalPage.read(page["entries"][5]["payload"]), {"ship": ship, "system": CapitalPage.WINGS, "order": WingPage.LAUNCH, "wing": WingPage.ALL})
	page = WingPage.orders(ship, WingPage.ALL, [_wing(0, &"will", 8), _wing(1, &"form", 8)] as Array[Dictionary], "")
	assert_eq([page["title"], _labels(page).size(), _subs(page).has("now")], ["ALL WINGS", 5, false], "all out under different orders")
	page = WingPage.orders(ship, WingPage.ALL, [_wing(0), _wing(1)] as Array[Dictionary], "")
	assert_eq([page["title"], _labels(page)], ["LAUNCH ALL WINGS", ["DEFEND SHIP", "ATTACK", "AT WILL"]])


func test_a_wing_partly_aboard_can_launch_the_rest_of_it() -> void:
	var recalled: Array[Dictionary] = [_wing(0, &"recall", 3)]
	var page: Dictionary = WingPage.orders(ship, 0, recalled, "")
	assert_eq([_labels(page).size(), _labels(page).back(), _subs(page).back()], [6, "LAUNCH", "5 aboard"], "its orders, and the five that docked")
	assert_eq(CapitalPage.read(page["entries"][5]["payload"])["wing"], 0)
	page = WingPage.orders(ship, WingPage.ALL, recalled + ([_wing(1, &"recall", 8)] as Array[Dictionary]), "")
	assert_eq([page["title"], _labels(page).back(), _subs(page).back()], ["ALL WINGS", "LAUNCH", "5 aboard"], "with every wing out in part")
	page = WingPage.orders(ship, 0, [_wing(0, &"will", 6, {"resting": 2, "ready": 0})] as Array[Dictionary], "")
	assert_does_not_have(_labels(page), "LAUNCH", "hurt fighters rest")


func test_more_wings_than_places_stand_behind_more() -> void:
	for count: int in [7, 8, 9, 16]:
		var wings: Array[Dictionary] = []
		for k: int in count:
			wings.append(_wing(k))
		var page: Dictionary = WingPage.entry(ship, wings, "")["page"]
		var seen: Array = []
		var rings: int = 0
		while not page.is_empty():
			rings += 1
			assert_lte(_labels(page).size(), CommsMenu.MAX_SLOTS)
			var last: Dictionary = page["entries"].back()
			seen.append_array(_labels(page).filter(func(l: String) -> bool: return l != "MORE"))
			page = last["page"] if last["label"] == "MORE" else {}
		assert_eq([seen.size(), rings], [count + 1, 1 if count == 7 else 2 if count < 15 else 3], "%d wings and ALL" % count)


func test_every_line_fits_in_small_windows() -> void:
	var out: Array[Dictionary] = []
	var aboard: Array[Dictionary] = []
	for k: int in 4:
		out.append(_wing(k, &"attack", 12, {"left": 12}))
		aboard.append(_wing(k, &"", 0, {"left": 12}))
	for size: Vector2 in SIZES:
		for wings: Array[Dictionary] in [out, aboard, out.slice(0, 1) + aboard.slice(1)] as Array[Array]:
			for target: String in ["", LONGEST]:
				_check_page(WingPage.entry(ship, wings, target)["page"], size)
		# On the first ring at its fullest.
		var lines: Array[Dictionary] = [WingPage.entry(ship, out, ""), WingPage.entry(ship, [_wing(0, &"defend", 8)] as Array[Dictionary], "")]
		_check_ring(lines, 5, size)


func test_eight_wings_fit_in_small_windows() -> void:
	var wings: Array[Dictionary] = []
	for k: int in 8:
		wings.append(_wing(k, &"attack" if k % 2 == 0 else &"", 5 if k % 2 == 0 else 0,
				{"callsign": HangarRules.callsign(&"drakh", k), "left": 5, "ready": 5 * (k % 2), "full": 5}))
	for size: Vector2 in SIZES:
		_check_page(WingPage.entry(ship, wings, LONGEST)["page"], size)
	var names: Array = wings.map(func(w: Dictionary) -> String: return w["callsign"])
	assert_eq(names.filter(func(n: String) -> bool: return names.count(n) > 1), [], "eight names of their own")


func _check_page(page: Dictionary, size: Vector2) -> void:
	var entries: Array[Dictionary] = []
	entries.assign(page["entries"])
	_check_ring(entries, entries.size(), size)
	for entry: Dictionary in entries:
		if entry.has("page"):
			_check_page(entry["page"], size)


func _check_ring(entries: Array[Dictionary], places: int, size: Vector2) -> void:
	var font: Font = HudPainter.font()
	var s: float = RadialLayout.outer_radius(size) / RadialLayout.OUTER_PX
	var room: float = RadialMenuView.label_room(size, places)
	for entry: Dictionary in entries:
		for line: Array in [["label", RadialMenuView.LABEL_PX, room], ["sub", RadialMenuView.SUB_PX, room], ["detail", RadialMenuView.SUB_PX, size.x * 0.5]]:
			var text: String = entry[line[0]]
			var fitted: Array = RadialMenuView.fit_lines(font, text, line[1] * s, RadialMenuView.LEAST_PX * s, line[2])
			for part: String in fitted[0]:
				assert_lte(font.get_string_size(part, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fitted[1]).x, line[2], "'%s' at %s" % [part, size])


func test_a_wings_row_says_its_strength_and_what_it_does() -> void:
	var line: Color = HudLayout.LINE_COLOR
	for case: Array in [
		[_wing(0), "ABOARD", Color(line, CapitalStatus.QUIET)],
		[_wing(0, &"defend", 8), "DEFEND SHIP", line],
		[_wing(0, &"will", 8), "AT WILL", line],
		[_wing(0, &"attack", 8, {"target": "Vorchan 2"}), "ATTACK VORCHAN 2", line],
		[_wing(0, &"attack", 8), "ATTACK   NONE: DEFENDS SHIP", HudLayout.AMBER],
		[_wing(0, &"attack", 8, {"target": "Vorchan 2", "waiting": true}), "WAITS FOR VORCHAN 2", HudLayout.AMBER],
		[_wing(0, &"form", 8, {"formed": 5}), "FORMING UP 5 OF 8", line],
		[_wing(0, &"form", 8, {"formed": 8}), "FORMED UP", line],
		[_wing(0, &"recall", 8), "RECALLED", line],
		[_wing(0, &"defend", 3, {"launching": 5}), "LAUNCHING 3 OF 8", line],
		[_wing(0, &"defend", 3, {"canceled": true}), "LAUNCH CANCELED: JUMPING", HudLayout.AMBER],
	]:
		var row: Dictionary = CapitalStatus.wing_rows([case[0]] as Array[Dictionary])[0]
		assert_eq([row["label"], row["state"], row["state_color"], row["share"], row["down"]], ["DELTA WING", case[1], case[2], 1.0, false])
	var hurt: Array[Dictionary] = CapitalStatus.wing_rows([_wing(0, &"will", 2, {"left": 2, "lost": 6}), _wing(1, &"", 0, {"left": 0, "lost": 8})] as Array[Dictionary])
	assert_eq([hurt[0]["label"], hurt[0]["share"], hurt[0]["bar"]], ["DELTA WING", 0.25, Factions.FRIENDLY_COLOR])
	assert_eq([hurt[1]["label"], hurt[1]["state"], hurt[1]["bar"], hurt[1]["down"]], ["ECHO WING", "LOST", HudLayout.RED, true])
	var rows: Array[Dictionary] = CapitalStatus.rows([20, 20, 0, 0, 8, 8], TurretOrders.Order.AT_WILL, false, [4, 0, 0, 12, 0] as PackedInt64Array, [_wing(0)] as Array[Dictionary])
	assert_eq(rows.map(func(r: Dictionary) -> String: return r["label"]), ["TURRETS", "INTERCEPTORS", "DELTA WING", "MINES 4"])
