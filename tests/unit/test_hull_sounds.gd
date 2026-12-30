extends GutTest
## Every hull's sounds as data (M10-T123, `HullSounds`): each catalogue hull names a sound for every part it has, each name is
## a sound that exists, and the hulls play the sounds picked for them. The check itself fails on a missing sound, a part without one, a jump slot and a sound on a part no event plays.

const OMEGA: StringName = &"ea_omega"
const STARFURY: StringName = &"starfury_aurora"
const SATURN: StringName = &"saturn_3_freighter"
## Weapons and the shot they play on every hull that has them; the picks that differ by hull are in `HULL_GUNS`.
const GUNS: Dictionary[String, StringName] = {
	"raider_plasma": &"raider_fighter_gun", "nial_fusion": &"minbari_fighter_gun", "minbari_flyer_plasma": &"minbari_fighter_gun",
	"frazi_gun": &"frazi_gun", "sky_serpent_gun": &"sky_serpent_gun", "vorlon_fighter_lance": &"vorlon_fighter_gun",
	"shadow_fighter_ball": &"shadow_fighter_gun", "sentri_gun": &"raider_fire", "falkosi_bolt": &"raider_fire",
	"ea_sweep_beam": &"earth_beam", "ea_particle_cannon": &"earth_beam", "ea_particle_cannon_heavy": &"warlock_beam",
	"ea_railgun": &"warlock_railgun", "ea_pulse_cannon_swivel": &"nova_pulse_gun", "ea_torpedo": &"missile_launch",
	"narn_heavy_laser": &"narn_heavy_laser", "narn_twin_particle": &"narn_particle_gun", "narn_energy_mine": &"",
	"isa_neutron_laser": &"whitestar_neutron_laser", "isa_fusion_cannon": &"whitestar_pulse_gun",
	"isa_fusion_beam": &"victory_fusion_beam", "isa_main_gun": &"victory_main_gun_fire", "minbari_neutron_cannon": &"sharlin_beam",
	"drakh_beam": &"drakh_beam", "drakh_pulse": &"drakh_pulse_gun", "drazi_solar_cannon": &"drazi_beam",
	"drazi_plasma_medium": &"gun_medium", "brakiri_pulse_laser": &"gun_medium", "vree_antimatter": &"xill_gun",
	"ancient_slicer": &"shadow_slicer_beam", "ancient_lance": &"vorlon_lightning_beam", "shadow_scout_bolt": &"shadow_scout_gun",
	"exile_plasma": &"exile_heavy_plasma_gun", "exile_light_gun": &"exile_light_gun"}
const HULL_GUNS: Dictionary[StringName, Dictionary] = {
	&"starfury_aurora": {"pulse_cannon_ef": &"pulse_fire"}, &"starfury_renegade": {"pulse_cannon_ef": &"raider_fighter_gun"},
	&"ea_thunderbolt": {"ea_missile": &"missile_launch"},
	&"ea_omega": {"ea_plasma_heavy": &"omega_heavy_gun"}, &"ea_hyperion": {"ea_plasma_heavy": &"hyperion_heavy_plasma_gun"},
	&"centauri_vorchan": {"centauri_light_particle": &"vorchan_gun"}, &"centauri_primus": {"centauri_light_particle": &"primus_gun"}}
const ENGINES: Dictionary[StringName, StringName] = {
	&"starfury_aurora": &"engine_starfury", &"raider_fighter": &"engine_raider_fighter", &"saturn_4_tanker": &"engine_freighter",
	&"saturn_4_bait": &"engine_freighter", &"narn_frazi": &"engine_frazi", &"centauri_sentri": &"engine_sentri",
	&"minbari_nial": &"engine_minbari_fighter", &"ea_shuttle": &"engine_shuttle", &"brakiri_falkosi": &"engine_falkosi",
	&"vorlon_fighter": &"engine_sky_serpent_vorlon_fighter", &"shadow_fighter": &"engine_shadow_fighter",
	&"ea_omega": &"engine_capital_burning", &"narn_gquan": &"engine_capital_burning", &"drazi_sunhawk": &"engine_gravitic_small",
	&"centauri_primus": &"engine_gravitic_medium", &"minbari_sharlin": &"engine_gravitic_large", &"isa_whitestar": &"engine_whitestar",
	&"isa_victory": &"engine_victory", &"shadow_battlecrab": &"engine_shadow_battlecrab", &"vorlon_heavy_cruiser": &"engine_gravitic_large",
	&"vorlon_destroyer": &"engine_gravitic_large", &"ea_explorer": &"engine_capital_burning", &"drazi_stormfalcon": &"engine_gravitic_small",
	&"ea_earthforce_one": &"engine_capital_burning", &"ea_asimov": &"engine_freighter", &"ea_mining_transport": &"engine_freighter",
	&"raider_strike_carrier": &"engine_freighter", &"shadow_scout": &"engine_shadow_battlecrab", &"varn_exile": &"engine_gravitic_medium",
	&"varn_exile_corner": &"engine_gravitic_small", &"varn_exile_bridge": &"engine_gravitic_small", &"capital_test_cruiser": &""}


func after_each() -> void:
	ShipCatalog.reset()


# The sound names that exist as files the director can load.
func _known() -> Array[StringName]:
	var out: Array[StringName] = []
	for path: String in [AudioDirector.SOUND_DIR, AudioDirector.PICK_DIR]:
		var dir := DirAccess.open(path)
		assert_not_null(dir, "the generated sounds are built")
		if dir == null:
			return out
		for file: String in dir.get_files():
			if file.get_extension() == "wav":
				out.append(StringName(file.get_basename()))
	return out


# `hull`'s block, writable.
func _block(hull: StringName) -> Dictionary:
	return ShipCatalog.data().sounds(hull).duplicate(true)


func _has_line(lines: PackedStringArray, part: String) -> bool:
	for line: String in lines:
		if line.contains(part):
			return true
	return false


func test_every_catalogue_hull_names_a_sound_for_every_part_it_has() -> void:
	var known: Array[StringName] = _known()
	for hull: StringName in ShipCatalog.types():
		var lines: PackedStringArray = HullSounds.problems(ShipCatalog.data().sounds(hull), HullSounds.parts_of(hull), known)
		assert_eq(lines, PackedStringArray(), "%s: %s" % [hull, "; ".join(lines)])


func test_a_hull_that_names_a_missing_sound_fails() -> void:
	var block: Dictionary = _block(STARFURY)
	block["guns"]["pulse_cannon_ef"] = "no_such_shot"
	var lines: PackedStringArray = HullSounds.problems(block, HullSounds.parts_of(STARFURY), _known())
	assert_true(_has_line(lines, "missing sound no_such_shot"), "; ".join(lines))


func test_a_part_without_a_sound_fails() -> void:
	var known: Array[StringName] = _known()
	var no_engine: Dictionary = _block(STARFURY)
	no_engine.erase("engine")
	assert_true(_has_line(HullSounds.problems(no_engine, HullSounds.parts_of(STARFURY), known), "no sound for engine"))
	var no_gun: Dictionary = _block(STARFURY)
	no_gun["guns"].erase("pulse_cannon_ef")
	assert_true(_has_line(HullSounds.problems(no_gun, HullSounds.parts_of(STARFURY), known), "no sound for guns.pulse_cannon_ef"))
	var no_turrets: Dictionary = _block(SATURN)
	no_turrets.erase("turrets")
	assert_true(_has_line(HullSounds.problems(no_turrets, HullSounds.parts_of(SATURN), known), "no sound for turrets"))
	var no_battery: Dictionary = _block(OMEGA)
	no_battery["interceptors"].erase("ea_interceptor")
	assert_true(_has_line(HullSounds.problems(no_battery, HullSounds.parts_of(OMEGA), known),
			"no sound for interceptors.ea_interceptor"))
	var no_bay: Dictionary = _block(OMEGA)
	no_bay.erase("bay_doors")
	assert_true(_has_line(HullSounds.problems(no_bay, HullSounds.parts_of(OMEGA), known), "no sound for bay_doors"))
	assert_true(_has_line(HullSounds.problems({}, HullSounds.parts_of(OMEGA), known), "no sounds block"))


func test_a_hull_names_no_part_it_lacks_and_no_jump() -> void:
	var known: Array[StringName] = _known()
	var block: Dictionary = _block(STARFURY)
	block["turrets"] = "turret_fire"
	block["guns"]["ea_railgun"] = "gun_railgun"
	block["jump"] = "jump_in"
	var lines: PackedStringArray = HullSounds.problems(block, HullSounds.parts_of(STARFURY), known)
	assert_true(_has_line(lines, "turrets: the hull has none"), "; ".join(lines))
	assert_true(_has_line(lines, "guns.ea_railgun: the hull has no such weapon"), "; ".join(lines))
	assert_true(_has_line(lines, "jump is no hull's slot"), "; ".join(lines))


func test_a_part_no_event_plays_stays_none_until_its_hook_is_written() -> void:
	var known: Array[StringName] = _known()
	for slot: String in ["launch", "bay_doors", "breakup"]:
		var block: Dictionary = _block(OMEGA)
		block[slot] = "explosion"
		assert_eq(HullSounds.problems(block, HullSounds.parts_of(OMEGA), known), PackedStringArray(), "%s has its hook" % slot)
		block[slot] = "no_such_sound"
		assert_true(_has_line(HullSounds.problems(block, HullSounds.parts_of(OMEGA), known), "missing sound no_such_sound"), slot)
	var engine: Dictionary = _block(OMEGA)
	engine["engine"]["main"] = "main_burst"
	assert_eq(HullSounds.problems(engine, HullSounds.parts_of(OMEGA), known), PackedStringArray(), "its drive has its hook")
	engine["engine"]["rcs"] = "rcs_burst"
	assert_true(_has_line(HullSounds.problems(engine, HullSounds.parts_of(OMEGA), known), "engine.rcs: no event plays it yet"))
	for hull: StringName in ShipCatalog.data().ids():  # every weapon a capital has can name a sound: beams, launchers, mines
		if ShipCatalog.data().role(hull) != &"capital":
			continue
		var armed: Dictionary = _block(hull)
		for weapon: String in armed["guns"]:
			armed["guns"][weapon] = "gun_heavy"
		assert_eq(HullSounds.problems(armed, HullSounds.parts_of(hull), known), PackedStringArray(), "%s's weapons have their hooks" % hull)
	var unknown: Dictionary = HullSounds.parts_of(OMEGA)
	unknown["guns"]["ea_sweep_beam"] = false
	var beam: Dictionary = _block(OMEGA)
	beam["guns"]["ea_sweep_beam"] = "gun_heavy"
	assert_true(_has_line(HullSounds.problems(beam, unknown, known), "guns.ea_sweep_beam: no event plays"))
	var death: Dictionary = _block(OMEGA)
	death["death"] = "explosion"
	assert_eq(HullSounds.problems(death, HullSounds.parts_of(OMEGA), known), PackedStringArray(), "a capital's death is heard")


# The sound chosen for each weapon, engine and event; the parts left silent on purpose stay silent.
func test_the_hulls_play_the_sounds_picked_for_them() -> void:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var seen: Dictionary[String, bool] = {}
	for hull: StringName in catalog.ids():
		var parts: Dictionary = HullSounds.parts_of(hull)
		var capital: bool = parts["role"] == "capital"
		for weapon: String in parts["guns"]:
			var want: Variant = (HULL_GUNS.get(hull, {}) as Dictionary).get(weapon, GUNS.get(weapon))
			if want != null:
				seen[weapon] = true
				assert_eq(HullSounds.gun(hull, weapon), want, "%s guns.%s" % [hull, weapon])
		for weapon: String in parts["interceptors"]:
			assert_eq(HullSounds.interceptor(hull, weapon, &""), &"interceptor_fire", "%s interceptors.%s" % [hull, weapon])
		if parts["turrets"]:
			assert_eq(HullSounds.sound(hull, "turrets", &""), &"freighter_turret_gun", "%s turrets" % hull)
		if ENGINES.has(hull):
			assert_eq(HullSounds.engine(hull, "main", &"?"), ENGINES[hull], "%s engine.main" % hull)
		assert_eq(HullSounds.engine(hull, "rcs", &"?"), &"" if capital else &"engine_maneuvering_jets", "%s engine.rcs" % hull)
		assert_eq(HullSounds.sound(hull, "death", &"?"), &"explosion_capital" if capital else &"explosion", "%s death" % hull)
		if capital:
			assert_eq(HullSounds.sound(hull, "launch", &"?"), &"hangar_fighter_launch", "%s launch" % hull)
			assert_eq(HullSounds.sound(hull, "bay_doors", &"?"), &"hangar_bay_doors", "%s bay_doors" % hull)
			assert_eq(HullSounds.sound(hull, "breakup", &"?"), &"", "%s breakup" % hull)
	for weapon: String in GUNS:
		assert_true(seen.has(weapon), "%s is on a hull" % weapon)
	assert_eq(HullSounds.driver(&"centauri_primus_driver", "charge"), &"mass_driver_charge")
	assert_eq([HullSounds.driver(&"centauri_primus_driver", "shot"), HullSounds.driver(&"centauri_primus_driver", "load")], [&"", &""])


func test_only_a_hull_whose_gun_takes_all_power_names_its_charge() -> void:
	assert_eq(HullSounds.sound(&"isa_victory", HullSounds.MAIN_GUN_SLOT, &"?"), &"victory_main_gun_charge")
	var without: Dictionary = _block(&"isa_victory")
	without.erase(HullSounds.MAIN_GUN_SLOT)
	assert_true(_has_line(HullSounds.problems(without, HullSounds.parts_of(&"isa_victory"), _known()), "no sound for main_gun_charge"))
	var other: Dictionary = _block(OMEGA)
	other[HullSounds.MAIN_GUN_SLOT] = "victory_main_gun_charge"
	assert_true(_has_line(HullSounds.problems(other, HullSounds.parts_of(OMEGA), _known()), "unknown slot main_gun_charge"))


func test_a_hull_without_a_block_plays_the_library() -> void:
	assert_true(ShipCatalog.data().sounds(&"no_such_hull").is_empty(), "an unknown hull has no block")
	assert_eq(HullSounds.gun(&"no_such_hull", "ea_plasma_medium"), &"gun_medium")
	assert_eq(HullSounds.gun(&"", "ea_railgun"), &"gun_railgun")
	assert_eq(HullSounds.interceptor(&"", "ea_interceptor", &"interceptor_fire"), &"interceptor_fire")
	assert_eq(HullSounds.engine(&"", "main", &"main_burst"), &"main_burst")
	assert_eq(HullSounds.sound(&"", "death", &"explosion"), &"explosion")


func test_a_ship_knows_its_hull_by_its_spec() -> void:
	for hull: StringName in ShipCatalog.types():
		assert_eq(ShipCatalog.data().id_for_spec(ShipCatalog.data().spec_path(hull)), hull)
	assert_eq(ShipCatalog.data().id_for_spec("res://no/such.tres"), &"")
	assert_eq(HullSounds.hull_of(null), &"")


func test_the_director_loads_every_sound_a_hull_names() -> void:
	var names: Array[StringName] = HullSounds.named_sounds()
	assert_true(names.has(&"pulse_fire") and names.has(&"interceptor_fire"), str(names))
	assert_false(names.has(&"none"))
