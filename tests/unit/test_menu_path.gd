extends GutTest
## The names of menu entries in instructions (`MenuPath`): the way `TargetMenu.path_to` and `CommsMenu.path_to` give leads to the thing it
## names, MORE included, whichever section holds it; a text's tokens become that way, or the entry's own name where no menu is known.

const OWN: StringName = Factions.EARTH_ALLIANCE

var menu: TargetMenu


func before_each() -> void:
	menu = TargetMenu.new()


func after_all() -> void:
	Factions.reset()


func _info(id: int, what: String, faction: StringName, role: int, range_m: float) -> TargetInfo:
	var info := TargetInfo.new(id, what, faction, Vector3(0.0, 0.0, -range_m))
	info.role = role
	info.broadcast_range_m = 1.0e6
	return info


func _objective(id: int, what: String) -> Dictionary:
	return {"text": "Fly to %s" % what, "label": what, "target_id": id, "point": null, "position": Vector3.ZERO}


# Goes the way `path` through the open menu by the names it shows, and returns the pick.
func _walk(path: PackedStringArray) -> Dictionary:
	var picked: Dictionary = {}
	for level: String in path:
		var slots: Array[Dictionary] = menu.list.entries() if menu.is_listing() else menu.radial.slots()
		var at: int = slots.find_custom(func(slot: Dictionary) -> bool:
			var source: Variant = slot.get("source")
			var called: String = source["label"] if source is Dictionary else str(slot.get("label", ""))
			return called.to_upper() == level)
		assert_gte(at, 0, "%s of %s" % [level, path])
		if at < 0:
			return {}
		if menu.is_listing():
			menu.list.set_highlight(at)
		else:
			menu.radial.set_highlight(at)
		picked = menu.select()
	return picked


func test_the_way_to_every_contact_leads_to_it() -> void:
	var around: Array[TargetInfo] = []
	for i: int in 11:
		around.append(_info(10 + i, "Raider %d" % i, Factions.RAIDERS, Targetable.Role.SHIP, 1000.0 + 100.0 * i))
	around.append(_info(40, "Instructor", OWN, Targetable.Role.SHIP, 300.0))
	around.append(_info(50, "Jumpgate", Factions.NEUTRAL, Targetable.Role.BEACON, 50000.0))
	menu.read(around, Vector3.ZERO, OWN, [_objective(40, "Instructor")], 0)
	assert_eq(menu.path_to("Raider 0"), PackedStringArray(["ENEMIES", "RAIDER 0"]))
	assert_eq(menu.path_to("Raider 10"), PackedStringArray(["ENEMIES", "MORE", "RAIDER 10"]), "past the ring's room")
	assert_eq(menu.path_to("JUMPGATE"), PackedStringArray(["NAVIGATION", "JUMPGATE"]))
	assert_eq(menu.path_to("INSTRUCTOR"), PackedStringArray(["ALLIES", "INSTRUCTOR"]))
	assert_eq(menu.path_to("INSTRUCTOR", true), PackedStringArray(["OBJECTIVES", "INSTRUCTOR"]))
	assert_eq(menu.path_to("NOBODY"), PackedStringArray())
	for info: TargetInfo in around:
		menu.open(around, Vector3.ZERO, OWN, [_objective(40, "Instructor")])
		assert_eq(int(_walk(menu.path_to(info.display_name)).get("id", 0)), info.id, info.display_name)


func test_a_pick_names_the_section_it_was_made_in() -> void:
	var around: Array[TargetInfo] = [_info(40, "Instructor", OWN, Targetable.Role.SHIP, 300.0)]
	for among_objectives: bool in [true, false]:
		menu.open(around, Vector3.ZERO, OWN, [_objective(40, "Instructor")])
		var picked: Dictionary = _walk(menu.path_to("Instructor", among_objectives))
		assert_eq(int(picked["id"]), 40)
		assert_eq(int(picked["section"]), TargetCategories.Category.OBJECTIVES if among_objectives else TargetCategories.Category.ALLIES)


func test_the_way_to_an_order_goes_through_the_pages_it_is_on() -> void:
	var comms := CommsMenu.new()
	comms.set_root_page("WING ORDERS", CommsMenu.wing_orders())
	assert_eq(comms.path_to(AiContext.Order.FORM_ON_ME), PackedStringArray(["FORM ON ME"]))
	var inner: Dictionary = {"title": "BABYLON 5", "entries": StationCommands.page(false, false, false)}
	comms.set_root_page("CALL", [{"label": "BABYLON 5", "page": inner}] as Array[Dictionary])
	assert_eq(comms.path_to("station:grid"), PackedStringArray(["BABYLON 5", "DEFENSE GRID"]))
	assert_eq(comms.path_to(AiContext.Order.FORM_ON_ME), PackedStringArray(), "not on this ring")


func test_a_texts_entries_are_named_with_every_level() -> void:
	var way := func(kind: String, entry: String) -> PackedStringArray:
		return PackedStringArray(["NAVIGATION", "MORE", entry]) if kind == MenuPath.TARGET else PackedStringArray()
	assert_eq(MenuPath.resolve("Choose {target:JUMPGATE}.", MenuPath.SAID, way), "Choose NAVIGATION, then MORE, then JUMPGATE.")
	assert_eq(MenuPath.resolve("TARGET MENU: {target:JUMPGATE}", MenuPath.LABEL, way), "TARGET MENU: NAVIGATION > MORE > JUMPGATE")
	assert_eq(MenuPath.resolve("Choose {order:form}.", MenuPath.SAID, way), "Choose FORM ON ME.", "its own name, from the menu's own table")
	assert_eq(MenuPath.resolve("Choose {command:grid}.", MenuPath.SAID), "Choose DEFENSE GRID.")
	assert_eq(MenuPath.resolve("Press {action:autotrack}.", MenuPath.SAID, way), "Press {action:autotrack}.", "a control is not its business")


# No text writes a menu's section or entry by hand: it would not follow a change of the menu.
func test_no_line_or_label_of_a_mission_writes_a_menus_words_itself() -> void:
	var words: PackedStringArray = ["OBJECTIVES", "NAVIGATION", "ALLIES", "ENEMIES", "CIVILIAN", "DEFENSE GRID", "ATTACK MY TARGET", "FORM ON ME", "COVER ME"]
	for folder: String in ["res://data/dialog", "res://data/checks"]:
		for file: String in DirAccess.get_files_at(folder):
			var text: String = FileAccess.get_file_as_string(folder.path_join(file))
			for word: String in words:
				assert_false(RegEx.create_from_string("\"(?:text|label)\"\\s*:\\s*\"[^\"]*\\b%s\\b" % word).search(text) != null, "%s in %s" % [word, file])
