extends GutTest
## A section that holds nearly all of a ship's main guns takes several times its share of the hull, by one rule for every hull
## (`GunSection`, `section_damage.main_guns` in `data/capitals/capitals.json`).

## The built hulls the rule makes tougher, and where. A bridge, a magazine or a reactor that holds the guns is tough by its kind.
const TOUGHER: Dictionary[String, String] = {
	"centauri_primus": "core", "centauri_primus_driver": "core", "drakh_raider": "nose", "ea_aegis": "gun", "ea_warlock": "cannons", "isa_victory": "bow", "isa_whitestar": "bow",
	"vree_xill": "battery",
}
const HULL: float = 10000.0
## Out of reach of any mount (they stand at the origin here).
const CLEAR := Vector3(0.0, 0.0, 500.0)


func _gun(section: String, weapon: String) -> Dictionary:
	return {"name": "%s_%s" % [section, weapon], "section": section, "weapon": weapon}


func _held(guns: Array) -> String:
	return GunSection.of({"asset_id": "", "weapons": guns})


func test_the_strongest_gun_against_big_ships_says_where_the_main_guns_are() -> void:
	assert_eq(_held([_gun("bow", "ea_sweep_beam"), _gun("aft", "ea_pulse_medium"), _gun("aft", "ea_pulse_medium")]), "bow",
			"the beam outweighs the two medium guns aft")
	assert_eq(_held([_gun("bow", "ea_sweep_beam"), _gun("aft", "ea_sweep_beam")]), "", "shared out: no section holds them")
	assert_eq(_held([_gun("bow", "ea_pulse_light"), _gun("bow", "ea_interceptor")]), "", "guns against fighters are no main guns")
	assert_eq(_held([]), "", "a hull with no guns")


func test_nearly_all_is_enough() -> void:
	var guns: Array = []
	for i: int in 9:
		guns.append(_gun("battery", "vree_antimatter"))
	guns.append(_gun("rim", "vree_antimatter"))
	assert_eq(_held(guns), "battery", "nine of ten")
	guns.append(_gun("rim", "vree_antimatter"))
	assert_eq(_held(guns), "", "nine of eleven are not nearly all")


func test_it_holds_more_and_the_rest_of_the_ship_the_same() -> void:
	var sections := CapitalSections.new()
	for row: Array in [["bow", "structure", 0.1], ["aft", "structure", 0.5], ["bridge", "bridge", 0.1]]:
		sections.by_name[row[0]] = {"name": row[0], "kind": row[1], "hull_share": row[2]}
	var times: float = GunSection.toughness()
	assert_gt(times, 1.0)
	var m: CapitalDamage = CapitalDamage.build(sections, {"weapons": [_gun("bow", "ea_sweep_beam")]}, HULL)
	assert_almost_eq(m.sections["bow"].max_hp, 0.1 * HULL * times, 1e-6, "the gun section")
	assert_almost_eq(m.sections["aft"].max_hp, 0.5 * HULL, 1e-6, "any other its share")
	assert_eq(m.hull_max, HULL, "the ship's total does not change")
	assert_almost_eq(m.hit("bow", CLEAR, 0.1 * HULL), 0.1 * HULL, 1e-6, "a hit there still costs the ship as much")
	assert_false(m.sections["bow"].lost(), "its bare share does not break it")
	assert_almost_eq(m.sections["bow"].fraction(), 1.0 - 1.0 / times, 1e-6, "and what is left reads as a share of its own points")
	m = CapitalDamage.build(sections, {"weapons": [_gun("bridge", "ea_sweep_beam")]}, HULL)
	assert_almost_eq(m.sections["bridge"].max_hp, 0.1 * HULL * float(CapitalData.section_toughness()["bridge"]), 1e-6,
			"a bridge with the guns is as tough as any bridge, not both")


func test_the_hulls_it_touches() -> void:
	var found: Dictionary[String, String] = {}
	var hulls: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(CapitalData.LOADOUTS_PATH)) as Dictionary)["hulls"]
	for id: String in hulls:
		var dir: String = "res://assets/generated/%s/" % id
		if CapitalData.hull_class(id) == "fighter" or not FileAccess.file_exists(dir + "hardpoints.json"):
			continue
		var hardpoints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "hardpoints.json"))
		var sections: CapitalSections = CapitalSections.from_manifest(JSON.parse_string(FileAccess.get_file_as_string(dir + "manifest.json")))
		var m: CapitalDamage = CapitalDamage.build(sections, hardpoints, HULL)
		for name: String in m.sections:
			var s: CapitalSection = m.sections[name]
			var plain: float = HULL * float(sections.by_name[name]["hull_share"]) * float(CapitalData.section_toughness().get(s.kind, 1.0))
			if s.max_hp > plain + 0.5:
				found[id] = name
	assert_eq(found, TOUGHER)
