extends GutTest
## The target menu's "more" list (Q176), pure: MORE opens every contact grouped by category in the first ring's order, nearest
## first in each, at the first contact the ring left out; moves wrap (Q177) and pages stop at the end first; group jumps go
## round; a pick closes, a capital's opens its subsystem ring and back from there returns to the list; back from the list returns
## to the ring. Also `ListWrap` and `ListDriver`, which every list menu shares.

const C := TargetCategories.Category
const OWN: StringName = Factions.EARTH_ALLIANCE

var menu: TargetMenu


func before_each() -> void:
	menu = TargetMenu.new()


func after_all() -> void:
	Factions.reset()


func _info(id: int, range_m: float, faction: StringName = Factions.RAIDERS, role: int = Targetable.Role.SHIP, broadcast_m: float = 0.0,
		display_name: String = "") -> TargetInfo:
	var info := TargetInfo.new(id, display_name if not display_name.is_empty() else "Raider %d" % id, faction, Vector3(0.0, 0.0, -range_m))
	info.role = role
	info.broadcast_range_m = broadcast_m
	return info


# Twelve raiders in no order, three allies, two unknowns, a buoy; two objectives, the farther first in the mission's order.
func _crowd() -> Array[TargetInfo]:
	var out: Array[TargetInfo] = []
	for i: int in 12:
		out.append(_info(100 + i, 400.0 + 300.0 * float((i * 5) % 12)))
	out.append(_info(200, 2500.0, OWN, Targetable.Role.SHIP, 1.0e5, "Alpha 3"))
	out.append(_info(201, 600.0, OWN, Targetable.Role.SHIP, 1.0e5, "Alpha 2"))
	out.append(_info(202, 9000.0, OWN, Targetable.Role.SHIP, 1.0e5, "Alpha 4"))
	out.append(_info(300, 14000.0))
	out.append(_info(301, 11000.0))
	out.append(_info(400, 6000.0, Factions.NEUTRAL, Targetable.Role.BEACON, 1.0e6, "Nav Alpha"))
	return out


func _objectives() -> Array[Dictionary]:
	return [
		{"text": "Reach the jumpgate", "label": "gate", "target_id": 0, "point": UniversePos.new(0.0, 0.0, -9000.0),
				"position": Vector3(0.0, 0.0, -9000.0)},
		{"text": "Protect the convoy", "label": "Convoy", "target_id": 0, "point": null, "position": Vector3(0.0, 0.0, -800.0)},
	]


func _open_list(category: C = C.ENEMIES) -> void:
	menu.class_of = func(id: int) -> String: return "Starfury" if id >= 200 and id < 300 else "Raider fighter"
	menu.open(_crowd(), Vector3.ZERO, OWN, _objectives())
	menu.radial.set_highlight(TargetCategories.ORDER.find(category))
	menu.select()
	assert_eq(menu.radial.highlighted().is_empty(), false)
	menu.radial.set_highlight(menu.radial.slice_count() - 1)
	assert_eq(menu.radial.highlighted()["label"], TargetMenu.MORE_LABEL, "MORE is the ring's last entry")
	assert_true(menu.select().is_empty(), "MORE picks nothing")
	assert_true(menu.is_listing())


func _labels() -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in menu.list.entries():
		out.append(str(entry["label"]))
	return out


func _headers() -> Array[String]:
	var out: Array[String] = []
	for row: Dictionary in menu.list.rows:
		if row.get("header", false):
			out.append("%s %d" % [row["label"], row["count"]])
	return out


func test_more_opens_every_contact_grouped_and_nearest_first() -> void:
	_open_list()
	assert_eq(menu.page_name(), "list")
	assert_eq(_headers(), ["ENEMIES 12", "ALLIES 3", "UNKNOWN 2", "NAVIGATION 1", "OBJECTIVES 2"] as Array[String],
			"the first ring's order, empty groups left out")
	var labels: Array[String] = _labels()
	var raiders: Array[String] = []
	for i: int in 12:
		raiders.append("RAIDER %d" % (100 + [0, 5, 10, 3, 8, 1, 6, 11, 4, 9, 2, 7].find(i)))
	assert_eq(labels.slice(0, 12), raiders, "enemies nearest first")
	assert_eq(labels.slice(12, 15), ["ALPHA 2", "ALPHA 3", "ALPHA 4"] as Array[String])
	assert_eq(labels.slice(15, 17), ["UNKNOWN", "UNKNOWN"] as Array[String])
	assert_eq(labels.slice(18), ["PROTECT THE CONVOY", "REACH THE JUMPGATE"] as Array[String], "objectives last, nearest first, whole")
	var ally: Dictionary = menu.list.entries()[12]
	assert_eq(ally["class"], "STARFURY")
	assert_eq(ally["sub"], "600 m")
	assert_eq(menu.list.entries()[15]["class"], "", "an unknown contact's class is never read")
	assert_eq(menu.list.entries()[18]["class"], "CONVOY", "an objective's actor")


func test_the_list_opens_at_the_first_contact_the_ring_left_out() -> void:
	_open_list()
	assert_eq(menu.list.highlight(), 6, "the ring showed the nearest six")
	assert_eq(menu.list.highlighted()["label"], "RAIDER 106")
	menu.back()
	assert_false(menu.is_listing(), "back returns to the ring")
	assert_eq(menu.page_name(), "enemies")
	assert_eq(menu.radial.highlighted()["label"], TargetMenu.MORE_LABEL, "on MORE, where it was")


func test_the_launch_base_pin_stays_on_the_ring_and_the_list_goes_by_range() -> void:
	var candidates: Array[TargetInfo] = []
	for i: int in 9:
		candidates.append(_info(500 + i, 300.0 + 50.0 * float(i), OWN, Targetable.Role.SHIP, 1.0e5, "Alpha %d" % i))
	candidates.append(_info(77, 9000.0, OWN, Targetable.Role.SHIP, 1.0e6, "Babylon 5"))
	menu.open(candidates, Vector3.ZERO, OWN, [] as Array[Dictionary], 77)
	menu.radial.set_highlight(TargetCategories.ORDER.find(C.ALLIES))
	menu.select()
	assert_eq(menu.radial.slots()[0]["label"], "BABYLON 5", "pinned on the ring")
	menu.radial.set_highlight(7)
	menu.select()
	assert_eq(_labels().back(), "BABYLON 5", "the list goes by range alone: the farthest last")
	assert_eq(menu.list.highlighted()["label"], "ALPHA 5", "the first ally the ring (the base and five) left out")


func test_rows_wrap_and_pages_stop_at_the_end_first() -> void:
	_open_list()
	var count: int = menu.list.entry_count()
	assert_eq(count, 20)
	menu.list.set_highlight(count - 1)
	menu.list.step(1)
	assert_eq(menu.list.highlight(), 0, "down from the bottom returns to the top")
	menu.list.step(-1)
	assert_eq(menu.list.highlight(), count - 1, "up from the top goes to the bottom")
	menu.list.window = 8
	menu.list.set_highlight(0)
	menu.list.page(1)
	assert_eq(menu.list.highlight(), 6, "a page is the window less two")
	menu.list.set_highlight(count - 3)
	menu.list.page(1)
	assert_eq(menu.list.highlight(), count - 1, "a page stops at the end")
	menu.list.page(1)
	assert_eq(menu.list.highlight(), 0, "and wraps on the next")
	menu.list.page(-1)
	assert_eq(menu.list.highlight(), count - 1)


func test_the_window_keeps_the_highlight_and_its_header_in_view() -> void:
	_open_list()
	menu.list.window = 6
	menu.list.set_highlight(0)
	assert_eq(menu.list.first, 0, "the group's first entry shows its header")
	menu.list.set_highlight(12)
	var row: int = menu.list.highlighted_row()
	assert_true(menu.list.rows[row - 1].get("header", false), "ALPHA 2 is ALLIES' first entry")
	assert_eq(menu.list.first, row - 5, "scrolled down just far enough")
	menu.list.set_highlight(11)
	menu.list.set_highlight(12)
	assert_between(row, menu.list.first, menu.list.first + 5)
	menu.list.step(-12)
	assert_eq(menu.list.first, 0, "back at the top with ENEMIES' header")


func test_group_jumps_go_round() -> void:
	_open_list()
	menu.list.jump_group(1)
	assert_eq(menu.list.highlighted()["label"], "ALPHA 2", "the next group's first")
	menu.list.jump_group(1)
	menu.list.jump_group(1)
	menu.list.jump_group(1)
	assert_eq(menu.list.highlighted()["label"], "PROTECT THE CONVOY")
	menu.list.jump_group(1)
	assert_eq(menu.list.highlighted()["label"], "RAIDER 100", "past the last group, round to the first")
	menu.list.jump_group(-1)
	assert_eq(menu.list.highlighted()["label"], "PROTECT THE CONVOY", "and back round")


func test_a_pick_from_the_list_closes_with_the_pick() -> void:
	_open_list()
	var picked: Dictionary = menu.select()
	assert_false(menu.is_open())
	assert_eq(menu.radial.closed_by, &"pick")
	assert_eq(picked["action"], TargetMenu.ACTION_TARGET)
	assert_eq(picked["id"], 106)
	_open_list()
	menu.list.jump_group(-1)
	assert_eq(menu.select()["action"], TargetMenu.ACTION_WAYPOINT, "an objective becomes the waypoint")


func test_a_capitals_pick_opens_its_subsystems_and_back_returns_to_the_list() -> void:
	menu.subsystems_of = func(id: int) -> Array[Dictionary]:
		var none: Array[Dictionary] = []
		if id != 106:
			return none
		var found: Array[Dictionary] = [{"key": CapitalSubsystems.ENGINES, "name": "ENGINES", "live": 3, "total": 4, "works": true}]
		return found
	_open_list()
	assert_true(menu.select().is_empty(), "a capital opens its subsystem ring")
	assert_false(menu.is_listing())
	assert_eq(menu.page_name(), "subsystems")
	assert_true(menu.back())
	assert_true(menu.is_listing(), "back from the subsystems returns to the list")
	assert_eq(menu.list.highlighted()["label"], "RAIDER 106")
	assert_true(menu.back())
	assert_eq(menu.page_name(), "enemies", "then to the ring")
	assert_true(menu.back())
	assert_false(menu.back(), "and out")


func test_grouped_sorts_by_range_and_cuts_each_group() -> void:
	var candidates: Array[TargetInfo] = _crowd()
	var groups: Dictionary = TargetCategories.grouped(candidates, Vector3.ZERO, OWN, 5)
	var ids: Array[int] = []
	for info: TargetInfo in groups[C.ENEMIES]:
		ids.append(info.id)
	assert_eq(ids, [100, 105, 110, 103, 108] as Array[int], "the nearest five raiders, nearest first")
	assert_eq((groups[C.ALLIES] as Array).size(), 3)
	assert_eq((groups[C.CIVILIAN] as Array).size(), 0)
	var tie: Array[TargetInfo] = [_info(9, 500.0), _info(3, 500.0)]
	var tied: Array = TargetCategories.grouped(tie, Vector3.ZERO, OWN)[C.ENEMIES]
	assert_eq((tied[0] as TargetInfo).id, 3, "a tie goes by id")


# --- the shared list helpers ------------------------------------------------------------------------------------------


func test_list_wrap_moves() -> void:
	assert_eq(ListWrap.move(4, 1, 5), 0)
	assert_eq(ListWrap.move(0, -1, 5), 4)
	assert_eq(ListWrap.move(2, 1, 5), 3)
	assert_eq(ListWrap.move(1, 10, 5), 4, "a long move stops at the end")
	assert_eq(ListWrap.move(4, 10, 5), 0, "and wraps from it")
	assert_eq(ListWrap.move(3, -10, 5), 0)
	assert_eq(ListWrap.move(0, -10, 5), 4)
	assert_eq(ListWrap.move(0, 1, 1), 0, "a list of one stays")
	assert_eq(ListWrap.move(0, 1, 0), -1, "an empty list has nothing")
	assert_eq(ListWrap.scroll_to(0, 9, 10, 5, 30), 6)
	assert_eq(ListWrap.scroll_to(6, 2, 3, 5, 30), 2)
	assert_eq(ListWrap.scroll_to(0, 28, 29, 5, 30), 25)


func test_list_driver_steps_repeats_and_waits_for_a_held_lean() -> void:
	var driver := ListDriver.new()
	var dt: float = 1.0 / 60.0
	assert_eq(driver.steps(Vector2(0.0, -1.0), Vector2.ZERO, 0, dt), Vector2i(0, 1), "down steps one row at once")
	var rows: int = 0
	for i: int in 60:
		rows += driver.steps(Vector2(0.0, -1.0), Vector2.ZERO, 0, dt).y
	# The first repeat after 0.4 s, then every 0.08 s: (1.0 - 0.4) / 0.08 -> 7 or 8 more in the second held.
	assert_between(rows, 7, 8, "held, it repeats")
	assert_eq(driver.steps(Vector2.ZERO, Vector2.ZERO, 0, dt), Vector2i.ZERO)
	assert_eq(driver.steps(Vector2(0.0, 1.0), Vector2.ZERO, 0, dt), Vector2i(0, -1), "up steps up")
	assert_eq(driver.steps(Vector2(1.0, 0.2), Vector2.ZERO, 0, dt), Vector2i(1, 0), "right steps a group")
	assert_eq(driver.steps(Vector2(0.3, 0.0), Vector2.ZERO, 0, dt), Vector2i.ZERO, "a small lean does nothing")
	driver.begin()
	assert_eq(driver.steps(Vector2(-0.7, 0.7), Vector2.ZERO, 0, dt), Vector2i.ZERO, "a lean held from before waits")
	assert_eq(driver.steps(Vector2(0.0, 1.0), Vector2.ZERO, 0, dt), Vector2i.ZERO, "until it is let go")
	assert_eq(driver.steps(Vector2.ZERO, Vector2.ZERO, 0, dt), Vector2i.ZERO)
	assert_eq(driver.steps(Vector2(0.0, 1.0), Vector2.ZERO, 0, dt), Vector2i(0, -1))


func test_list_driver_reads_the_mouse_and_the_wheel() -> void:
	var driver := ListDriver.new()
	var dt: float = 1.0 / 60.0
	assert_eq(driver.steps(Vector2.ZERO, Vector2(5.0, 30.0), 0, dt).y, 0, "under a row's travel")
	assert_eq(driver.steps(Vector2.ZERO, Vector2(0.0, 30.0), 0, dt).y, 1, "60 px down: one row, 20 px kept")
	assert_eq(driver.steps(Vector2.ZERO, Vector2(0.0, -100.0), 0, dt).y, -2, "80 px up: two rows up")
	assert_eq(driver.steps(Vector2.ZERO, Vector2.ZERO, 3, dt).y, 3, "a notch a row")
	assert_eq(driver.steps(Vector2.ZERO, Vector2.ZERO, -1, dt).y, -1)
