extends GutTest
## What a carrier loses with the section that holds a bay: which section that is comes from each hull's own data, and the craft aboard are lost
## by the share of the room that is gone.

const FURY: StringName = &"starfury_ally"


static func _raw(type: StringName, file: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(ShipSpec.ASSET_ROOT.path_join("%s/%s.json" % [ShipCatalog.entry_text(type, "asset"), file])))


static func _cradles(type: StringName) -> CarrierCradles:
	return BayBerths.of(_raw(type, "hardpoints"), HangarRules.options(type))


func test_every_bay_and_pad_stands_on_a_section_its_hull_has() -> void:
	var said := PackedStringArray()
	for type: StringName in DockCase.bay_hulls() + DockCase.pad_hulls() + DockCase.rack_hulls():
		var raw: Array = _raw(type, "hardpoints").get("cradles", [])
		var names: Array = (_raw(type, "manifest")["sections"] as Array).map(func(s: Dictionary) -> String: return s["name"])
		var pads: CarrierCradles = CarrierCradles.from_hardpoints(raw)
		var found: Dictionary[String, int] = {}
		if raw.any(func(c: Dictionary) -> bool: return c.get("joined", false)):  # a ship of several: each piece is sections, and stands on none
			for piece: Dictionary in raw:
				assert_gt((piece["sections"] as Array).size(), 0, "%s" % type)
				for section: String in piece["sections"]:
					assert_has(names, section, "%s" % type)
					found[section] = int(found.get(section, 0)) + 1
			assert_eq(found.values().max(), 1, "%s: no section is in two pieces" % type)
			continue
		for cradles: CarrierCradles in [_cradles(type), pads]:
			assert_eq(cradles.sections.size(), cradles.count(), "%s: one for each" % type)
			for section: String in cradles.sections:
				assert_has(names, section, "%s" % type)
				found[section] = int(found.get(section, 0)) + 1
		said.append("%s %s" % [type, found])
	gut.p("\n".join(said))


func test_a_lost_cradle_neither_launches_nor_recovers() -> void:
	var cradles: CarrierCradles = _cradles(&"ea_hyperion")
	var gone: PackedInt32Array = cradles.on_section("hangar_r")
	assert_eq(gone.size(), 3)
	cradles.lose(gone[0])
	assert_false(cradles.launches(gone[0], FURY) or cradles.recovers(gone[0], FURY))
	assert_true(cradles.launches(gone[1], FURY) and cradles.recovers(gone[1], FURY))
	assert_ne(cradles.nearest_taking(cradles.approach_point(gone[0]), FURY), gone[0], "nobody is sent home to it")
	cradles.mend()
	assert_true(cradles.launches(gone[0], FURY))


func test_the_craft_aboard_are_lost_by_the_room_that_is_gone() -> void:
	var hyperion: CarrierCradles = _cradles(&"ea_hyperion")
	assert_almost_eq(BayLoss.room(hyperion, FURY), 6.0, 1e-4)
	assert_eq(BayLoss.lost_of(hyperion, FURY, hyperion.on_section("hangar_r"), 6), 3, "those on that side")
	assert_eq(BayLoss.lost_of(hyperion, FURY, hyperion.on_section("hangar_r"), 0), 0, "none aboard, none lost")
	for i: int in hyperion.on_section("hangar_r"):
		hyperion.lose(i)
	assert_eq(BayLoss.lost_of(hyperion, FURY, hyperion.on_section("hangar_l"), 3), 3, "with the last bay go all that are left")
	assert_almost_eq(BayLoss.room(hyperion, FURY), 3.0, 1e-4)
	var sharlin: CarrierCradles = _cradles(&"minbari_sharlin")
	assert_eq(BayLoss.lost_of(sharlin, &"minbari_nial", sharlin.on_section("bay"), 15), 15, "its one hall holds them all")
	assert_almost_eq(BayLoss.room(sharlin, &"minbari_nial"), 15.0, 1e-4)
	var warlock: CarrierCradles = _cradles(&"ea_warlock")
	assert_eq([BayLoss.lost_of(warlock, FURY, warlock.on_section("hangar"), 12), BayLoss.lost_of(warlock, &"ea_shuttle", warlock.on_section("hangar"), 2)], [12, 2])
