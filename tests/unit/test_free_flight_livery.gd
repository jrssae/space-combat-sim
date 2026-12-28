extends GutTest
## FreeFlightLivery: which free-flight ships have a choice of livery, read from their manifests; the default, the kept choice of
## each hull and what an unknown one falls back to; the names the ship list shows; and the wing a fighter's livery names.

const STARFURY: StringName = &"starfury_aurora"
const THUNDERBOLT: StringName = &"ea_thunderbolt"
const SHUTTLE: StringName = &"ea_shuttle"

var _saved: Variant = null


func before_each() -> void:
	_saved = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	Settings.set_value(FreeFlightLivery.SETTING, _saved)


func test_the_fighters_have_their_wings_and_the_crew_shuttle_its_homes() -> void:
	var wings := PackedStringArray(["alpha", "beta", "delta", "zeta"])
	for type: StringName in [STARFURY, THUNDERBOLT]:
		assert_eq(FreeFlightLivery.choices(type), wings + PackedStringArray(["unaffiliated"]), "%s" % type)
		assert_eq(FreeFlightLivery.display_name(type, "unaffiliated"), "Unaffiliated")
		for key: String in FreeFlightLivery.choices(type):
			assert_false(["Default", "Standard"].has(FreeFlightLivery.display_name(type, key)), "%s %s" % [type, key])
	assert_eq(FreeFlightLivery.choices(SHUTTLE), PackedStringArray(["standard", "babylon5", "ea_asimov", "ea_hyperion"]))


## The list comes from the manifests: a hull has a choice exactly when its own table names more than one livery.
func test_every_hull_with_several_liveries_in_its_manifest_has_the_choice() -> void:
	var with_choice: int = 0
	for type: StringName in FreeFlightShips.types():
		var section: Dictionary = MeshAssets.livery_section(ShipCatalog.hull_spec(type).asset_id)
		# A fighter has its wings and none; a hull painted by home has them and its standard paint.
		var by_wing: bool = ShipCatalog.is_wing_hull(type) and not HomeLivery.by_home(section)
		var named: int = (section.get("liveries", {}) as Dictionary).size()
		named += 1 if named > 0 and (by_wing or section.has("player")) else 0
		assert_eq(FreeFlightLivery.choices(type).size(), named if named > 1 else 0, "%s" % type)
		with_choice += 1 if named > 1 else 0
	assert_gte(with_choice, 3)


func test_a_ship_with_one_livery_has_no_choice() -> void:
	assert_eq(FreeFlightLivery.choices(&"ea_omega"), PackedStringArray())
	assert_eq(FreeFlightLivery.chosen(&"ea_omega"), "")
	assert_eq(FreeFlightLivery.step(&"ea_omega", "", 1), "")
	assert_eq(FreeFlightLivery.wing_name(&"ea_omega"), "")
	assert_null(FreeFlightLivery.paint(&"ea_omega", ""))
	assert_eq(FreeFlightLivery.choices(&"no_such_ship"), PackedStringArray(), "nor has an unknown one")


func test_the_default_is_what_the_player_wore_before_there_was_a_choice() -> void:
	assert_eq(FreeFlightLivery.chosen(STARFURY), "alpha")
	assert_eq(FreeFlightLivery.chosen(THUNDERBOLT), "alpha", "the usual wing's, as the Starfury's")
	assert_eq(FreeFlightLivery.wing_name(THUNDERBOLT), "ALPHA")
	assert_eq(FreeFlightLivery.chosen(SHUTTLE), "standard")
	for type: StringName in [STARFURY, THUNDERBOLT, SHUTTLE]:
		var before: Livery = Livery.player(MeshAssets.livery_section(ShipCatalog.hull_spec(type).asset_id))
		assert_eq(FreeFlightLivery.paint(type, FreeFlightLivery.chosen(type)).describe(), before.describe(), "%s" % type)


func test_each_hull_keeps_its_own() -> void:
	FreeFlightLivery.store(STARFURY, "beta")
	FreeFlightLivery.store(THUNDERBOLT, "delta")
	FreeFlightLivery.store(SHUTTLE, "ea_asimov")
	FreeFlightLivery.store(STARFURY, "zeta")
	assert_eq(FreeFlightLivery.chosen(STARFURY), "zeta")
	assert_eq(FreeFlightLivery.chosen(THUNDERBOLT), "delta", "each fighter remembers its own wing")
	assert_eq(FreeFlightLivery.chosen(SHUTTLE), "ea_asimov")
	assert_eq(Settings.get_value(FreeFlightLivery.SETTING), "starfury_aurora=zeta,ea_thunderbolt=delta,ea_shuttle=ea_asimov")


func test_an_unknown_livery_falls_back_and_is_not_kept() -> void:
	assert_eq(Settings.set_value(FreeFlightLivery.SETTING, "starfury_aurora=gone,retired_hull=beta"), OK)
	assert_eq(FreeFlightLivery.chosen(STARFURY), "alpha", "a saved livery the hull no longer has")
	FreeFlightLivery.store(STARFURY, "gone")
	FreeFlightLivery.store(&"ea_omega", "beta")
	assert_eq(Settings.get_value(FreeFlightLivery.SETTING), "starfury_aurora=gone,retired_hull=beta", "nothing changed")


func test_the_setting_is_empty_by_default_and_refuses_anything_but_pairs() -> void:
	assert_eq(SettingsSchema.new().get_default(FreeFlightLivery.SETTING), "")
	assert_ne(Settings.set_value(FreeFlightLivery.SETTING, "starfury_aurora"), OK)


func test_steps_go_round_both_ways() -> void:
	assert_eq(FreeFlightLivery.step(STARFURY, "alpha", 1), "beta")
	assert_eq(FreeFlightLivery.step(STARFURY, "alpha", -1), "unaffiliated")
	assert_eq(FreeFlightLivery.step(STARFURY, "zeta", 1), "unaffiliated")
	assert_eq(FreeFlightLivery.step(STARFURY, "unaffiliated", 1), "alpha")


func test_the_names_the_list_shows() -> void:
	assert_eq(FreeFlightLivery.display_name(STARFURY, "beta"), "Beta wing")
	var names := PackedStringArray()
	for key: String in FreeFlightLivery.choices(SHUTTLE):
		names.append(FreeFlightLivery.display_name(SHUTTLE, key))
	assert_eq(names, PackedStringArray(["Standard", "Babylon 5", "Asimov", "Hyperion"]))


func test_the_player_wears_number_one_and_the_standard_shuttle_its_own() -> void:
	assert_eq(FreeFlightLivery.paint(THUNDERBOLT, "delta").describe(), "delta 01 (stripe)")
	assert_eq(FreeFlightLivery.paint(SHUTTLE, "ea_hyperion").number, 1)
	assert_eq(FreeFlightLivery.paint(SHUTTLE, "standard").number, 3)


func test_only_a_fighters_livery_names_a_wing() -> void:
	FreeFlightLivery.store(STARFURY, "beta")
	FreeFlightLivery.store(SHUTTLE, "babylon5")
	assert_eq(FreeFlightLivery.wing_name(STARFURY), "BETA")
	assert_eq(FreeFlightLivery.wing_name(SHUTTLE), "")


func test_unaffiliated_is_the_plain_paint_in_no_wing() -> void:
	for type: StringName in [STARFURY, THUNDERBOLT]:
		var plain: Livery = FreeFlightLivery.paint(type, "unaffiliated")
		assert_eq([plain.wing, plain.pattern], ["", "plain"], "%s" % type)
		FreeFlightLivery.store(type, "unaffiliated")
		assert_true(FreeFlightLivery.unaffiliated(type))
		assert_eq(FreeFlightLivery.wing_name(type), "")
		FreeFlightLivery.store(type, "zeta")
		assert_false(FreeFlightLivery.unaffiliated(type))
		assert_eq(FreeFlightLivery.chosen(type), "zeta")
	assert_eq(FreeFlightLivery.paint(THUNDERBOLT, "unaffiliated").number, 1, "the red still wears number 1")
	assert_false(FreeFlightLivery.unaffiliated(SHUTTLE))


func test_a_stored_standard_reads_as_unaffiliated_on_a_fighter() -> void:
	assert_eq(Settings.set_value(FreeFlightLivery.SETTING, "starfury_aurora=standard,ea_thunderbolt=standard,ea_shuttle=standard"), OK)
	assert_eq(FreeFlightLivery.chosen(STARFURY), "unaffiliated")
	assert_eq(FreeFlightLivery.chosen(THUNDERBOLT), "unaffiliated")
	assert_eq(FreeFlightLivery.chosen(SHUTTLE), "standard", "the shuttle keeps its own")


func test_both_fighters_wear_the_same_color_for_each_wing() -> void:
	for wing: String in ["alpha", "beta", "delta", "zeta"]:
		assert_eq(FreeFlightLivery.paint(THUNDERBOLT, wing).primary, FreeFlightLivery.paint(STARFURY, wing).primary, wing)
