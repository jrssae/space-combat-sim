extends GutTest
## A neutral people's warships and fighters have a section of their own in the target menu ("NARN MILITARY"), beside ENEMIES,
## ALLIES and CIVILIAN, on the first ring and in the list; hostile ones stay enemies, friends allies, civilian hulls civilian.
## A first ring never has more than eight slices: the military sections that do not fit are behind MORE. The radar, the
## target box, the far capitals' marks and the preview's title give such a ship the same color as the menu.

const C := TargetCategories.Category
const EA: StringName = Factions.EARTH_ALLIANCE
const NARN: StringName = &"narn"
const CENTAURI: StringName = &"centauri"
const MINBARI: StringName = &"minbari"
const DRAZI: StringName = &"drazi"

var menu: TargetMenu


func before_each() -> void:
	menu = TargetMenu.new()


func after_each() -> void:
	Factions.reset()


func _info(id: int, range_m: float, faction: StringName, display_name: String, role: int = Targetable.Role.SHIP,
		broadcast_m: float = 0.0) -> TargetInfo:
	var info := TargetInfo.new(id, display_name, faction, Vector3(0.0, 0.0, -range_m))
	info.role = role
	info.broadcast_range_m = broadcast_m
	return info


# Narn and Centauri warships and freighters, a Narn station, a neutral of no people, an ally, a raider and a renegade.
func _fleet() -> Array[TargetInfo]:
	var station: TargetInfo = _info(9, 3000.0, NARN, "Narn outpost", Targetable.Role.SHIP, 1.0e6)
	station.station = true
	return [
		_info(1, 1500.0, NARN, "G'Quan"),
		_info(2, 900.0, NARN, "Frazi 1"),
		_info(3, 2000.0, CENTAURI, "Primus"),
		_info(4, 1200.0, CENTAURI, "Brezebel", Targetable.Role.CIVILIAN, 15000.0),
		_info(5, 800.0, EA, "Alpha 2"),
		_info(6, 1000.0, Factions.RAIDERS, "Raider 1"),
		_info(7, 1300.0, &"renegades", "Traitor"),
		_info(8, 1100.0, Factions.NEUTRAL, "Drifter"),
		station,
		_info(10, 700.0, NARN, "Narn transport", Targetable.Role.CIVILIAN, 15000.0),
	] as Array[TargetInfo]


func _slot(label: String) -> Dictionary:
	for slot: Dictionary in menu.radial.slots():
		if str(slot["label"]) == label:
			return slot
	return {}


func _labels() -> Array[String]:
	var out: Array[String] = []
	for slot: Dictionary in menu.radial.slots():
		out.append(str(slot["label"]))
	return out


func _open(label: String) -> void:
	menu.radial.set_highlight(_labels().find(label))
	assert_true(menu.select().is_empty(), "%s opens" % label)


# The names on the ring showing, without NONE.
func _ring_of(label: String) -> Array[String]:
	_open(label)
	var out: Array[String] = _labels()
	out.erase(TargetMenu.NONE_LABEL)
	menu.back()
	return out


func _headers() -> Array[String]:
	var out: Array[String] = []
	for row: Dictionary in menu.list.rows:
		if row.get("header", false):
			out.append("%s %d" % [row["label"], row["count"]])
	return out


func test_each_neutral_people_has_its_own_section_beside_the_others() -> void:
	menu.open(_fleet(), Vector3.ZERO, EA)
	assert_eq(_labels(), ["ENEMIES", "ALLIES", "NARN MILITARY", "CENTAURI MILITARY", "CIVILIAN", "UNKNOWN", "NAVIGATION",
			"OBJECTIVES"] as Array[String], "eight sections fit the ring: no MORE, and no one MILITARY entry in front")
	assert_eq(_slot("NARN MILITARY")["sub"], "2")
	assert_eq(_slot("CENTAURI MILITARY")["sub"], "1")
	for label: String in ["NARN MILITARY", "CENTAURI MILITARY"]:
		assert_eq(_slot(label)["color"], Factions.MILITARY_COLOR, label)
	assert_eq(_ring_of("NARN MILITARY"), ["FRAZI 1", "G'QUAN"] as Array[String], "its warship and fighter, nearest first")
	assert_eq(_ring_of("CENTAURI MILITARY"), ["PRIMUS"] as Array[String])
	assert_eq(_ring_of("CIVILIAN"), ["NARN TRANSPORT", "DRIFTER", "BREZEBEL", "NARN OUTPOST"] as Array[String],
			"freighters of any people, a neutral of none, and a station")
	assert_eq(_ring_of("ENEMIES"), ["RAIDER 1", "TRAITOR"] as Array[String])
	assert_eq(_ring_of("ALLIES"), ["ALPHA 2"] as Array[String])
	_open("NARN MILITARY")
	assert_eq(menu.page_name(), "narn military")
	assert_eq(menu.radial.title(), "TACTICAL PAUSE · NARN MILITARY")
	assert_eq(menu.radial.slots()[0]["color"], Factions.MILITARY_COLOR)
	var picked: Dictionary = menu.select()
	assert_eq(picked["action"], TargetMenu.ACTION_TARGET)
	assert_eq(int(picked["id"]), 2)


func test_the_military_color_is_its_own() -> void:
	for category: int in TargetCategories.COLORS:
		if category != C.MILITARY:
			assert_ne(TargetCategories.COLORS[category], Factions.MILITARY_COLOR, TargetCategories.NAMES[category])
	assert_ne(Factions.MILITARY_COLOR, Factions.HUD_LINE_COLOR)


func test_only_a_people_with_an_identified_warship_in_contact_has_a_section() -> void:
	menu.open([_info(1, 9000.0, MINBARI, "Sharlin"), _info(2, 700.0, NARN, "Narn transport", Targetable.Role.CIVILIAN)]
			as Array[TargetInfo], Vector3.ZERO, EA)
	assert_eq(_labels(), ["ENEMIES", "ALLIES", "CIVILIAN", "UNKNOWN", "NAVIGATION", "OBJECTIVES"] as Array[String],
			"a silent Minbari 9 km off is unknown, and a freighter alone gives the Narn no military section")
	assert_eq(_slot("UNKNOWN")["sub"], "1")


func test_a_side_that_turns_on_a_people_takes_its_section_away() -> void:
	Factions.table().set_relation(EA, NARN, Factions.Relation.HOSTILE)
	Factions.table().set_relation(EA, CENTAURI, Factions.Relation.FRIENDLY)
	menu.open(_fleet(), Vector3.ZERO, EA)
	assert_eq(_labels(), ["ENEMIES", "ALLIES", "CIVILIAN", "UNKNOWN", "NAVIGATION", "OBJECTIVES"] as Array[String])
	assert_eq(_ring_of("ALLIES"), ["ALPHA 2", "PRIMUS"] as Array[String])


func test_the_list_has_each_section_under_its_own_header() -> void:
	var fleet: Array[TargetInfo] = _fleet()
	for i: int in 8:
		fleet.append(_info(20 + i, 400.0 + 10.0 * float(i), Factions.RAIDERS, "Delta %d" % i))
	menu.open(fleet, Vector3.ZERO, EA)
	_open("ENEMIES")
	menu.radial.set_highlight(_labels().find(TargetMenu.MORE_LABEL))
	menu.select()
	assert_true(menu.is_listing())
	assert_eq(_headers(), ["ENEMIES 10", "ALLIES 1", "NARN MILITARY 2", "CENTAURI MILITARY 1", "CIVILIAN 4"] as Array[String])
	menu.list.set_highlight(0)
	menu.list.jump_group(1)
	menu.list.jump_group(1)
	assert_eq(menu.list.highlighted()["label"], "FRAZI 1")
	assert_eq(menu.list.highlighted()["color"], Factions.MILITARY_COLOR)
	menu.list.jump_group(1)
	assert_eq(menu.list.highlighted()["label"], "PRIMUS", "the two military groups are two groups")


func test_sections_past_eight_slices_are_behind_more_and_none_is_dropped() -> void:
	var fleet: Array[TargetInfo] = _fleet()
	fleet.append(_info(30, 2500.0, MINBARI, "Sharlin"))
	menu.open(fleet, Vector3.ZERO, EA)
	assert_eq(_labels(), ["ENEMIES", "ALLIES", "NARN MILITARY", "CIVILIAN", "UNKNOWN", "NAVIGATION", "OBJECTIVES",
			TargetMenu.MORE_LABEL] as Array[String], "three peoples: nine sections, so seven and MORE")
	assert_eq(_slot(TargetMenu.MORE_LABEL)["sub"], "2 more")
	menu.close()
	fleet.append(_info(31, 2600.0, DRAZI, "Sunhawk"))
	menu.open(fleet, Vector3.ZERO, EA)
	assert_eq(menu.radial.slice_count(), TargetMenu.RING_SLICES)
	assert_eq(_slot(TargetMenu.MORE_LABEL)["sub"], "3 more")
	_open(TargetMenu.MORE_LABEL)
	assert_true(menu.is_listing(), "the menu's own MORE: the list")
	assert_eq(menu.list.highlighted()["label"], "PRIMUS", "opened at the first section the ring left out")
	assert_eq(_headers(), ["ENEMIES 2", "ALLIES 1", "NARN MILITARY 2", "CENTAURI MILITARY 1", "MINBARI MILITARY 1",
			"DRAZI MILITARY 1", "CIVILIAN 4"] as Array[String], "every section with a contact")
	menu.list.jump_group(1)
	menu.list.jump_group(1)
	assert_eq(menu.list.highlighted()["label"], "SUNHAWK")
	assert_true(menu.back(), "back from the list")
	assert_eq(menu.page_name(), "categories", "to the first ring")
	assert_eq(menu.radial.highlighted()["label"], TargetMenu.MORE_LABEL)
	menu.select()
	var picked: Dictionary = menu.select()
	assert_eq(picked["action"], TargetMenu.ACTION_TARGET)
	assert_eq(int(picked["id"]), 3)


func test_a_capital_behind_more_still_opens_its_subsystems() -> void:
	menu.subsystems_of = func(id: int) -> Array[Dictionary]:
		var none: Array[Dictionary] = []
		if id != 3:
			return none
		var found: Array[Dictionary] = [{"key": CapitalSubsystems.ENGINES, "name": "ENGINES", "live": 3, "total": 4, "works": true}]
		return found
	var fleet: Array[TargetInfo] = _fleet()
	fleet.append(_info(30, 2500.0, MINBARI, "Sharlin"))
	menu.open(fleet, Vector3.ZERO, EA)
	_open(TargetMenu.MORE_LABEL)
	assert_true(menu.select().is_empty(), "a capital opens its subsystem ring")
	assert_eq(menu.page_name(), "subsystems")
	assert_eq(menu.subsystem_level(), 1)
	assert_eq(menu.radial.slots()[0]["color"], Factions.MILITARY_COLOR)
	assert_true(menu.back())
	assert_true(menu.is_listing(), "back to the list")
	assert_eq(menu.list.highlighted()["label"], "PRIMUS")
	assert_true(menu.back())
	assert_eq(menu.page_name(), "categories")
	assert_eq(menu.subsystem_level(), 0)
	_open("NARN MILITARY")
	assert_eq(menu.subsystem_level(), 0, "a section's ring is not a subsystem ring")
	assert_eq(menu.page_name(), "narn military")
	menu.back()
	_open(TargetMenu.MORE_LABEL)
	menu.select()
	menu.radial.set_highlight(1)
	var picked: Dictionary = menu.select()
	assert_eq(int(picked["id"]), 3)
	assert_eq(picked["subsystem"], CapitalSubsystems.ENGINES)


func test_the_radar_files_and_colors_each_contact_as_the_menu_does() -> void:
	var fleet: Array[TargetInfo] = _fleet()
	var dots: Dictionary = {}
	for dot: RadarModel.Dot in RadarModel.plot(RadarContacts.from_infos(fleet), 0, Vector3.ZERO, Basis.IDENTITY, EA).to_dots():
		dots[dot.id] = dot
	for info: TargetInfo in fleet:
		var dot: RadarModel.Dot = dots[info.id]
		var category: TargetCategories.Category = TargetCategories.category_of(info, Vector3.ZERO, EA)
		assert_eq(dot.category, category, info.display_name)
		assert_eq(dot.color, TargetCategories.COLORS[category], info.display_name)
	assert_eq((dots[1] as RadarModel.Dot).color, Factions.MILITARY_COLOR)
	assert_eq((dots[1] as RadarModel.Dot).shape, RadarMarks.of_category(C.MILITARY))
	assert_eq((dots[9] as RadarModel.Dot).category, C.CIVILIAN, "a neutral station is no military vessel")


func test_the_target_box_and_the_preview_title_wear_the_menus_color() -> void:
	var fleet: Array[TargetInfo] = _fleet()
	var wanted: Dictionary = {1: Factions.MILITARY_COLOR, 4: Factions.CIVILIAN_COLOR, 9: Factions.CIVILIAN_COLOR,
			8: Factions.CIVILIAN_COLOR, 6: Factions.HOSTILE_COLOR, 5: Factions.FRIENDLY_COLOR}
	for info: TargetInfo in fleet:
		if not wanted.has(info.id):
			continue
		var input := HudInput.new()
		input.camera_transform = Transform3D.IDENTITY
		input.projection = Projection.create_perspective(70.0, 16.0 / 9.0, 0.05, 100000.0)
		input.viewport_size = Vector2(1920.0, 1080.0)
		input.faction = EA
		input.target = TargetingSystem.compute_readout(info, Vector3.ZERO, Vector3.ZERO)
		assert_eq(HudLayout.compute(input).target_color, wanted[info.id], "the target box: %s" % info.display_name)
		assert_eq(TargetPreviewModel.contact(info, Vector3.ZERO, Vector3.ZERO, EA, {}).title_color, wanted[info.id],
				"the preview's title: %s" % info.display_name)
