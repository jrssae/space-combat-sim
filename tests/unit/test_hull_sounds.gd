extends GutTest
## Every hull's sounds as data (M10-T123, `HullSounds`): each catalogue hull names a sound for every part it has, each name is
## a sound that exists, and the recorded choices are the rules every hull played before the blocks, so nothing sounds
## different. The check itself fails on a missing sound, a part without one, a jump slot and a sound on a part no event plays.

const OMEGA: StringName = &"ea_omega"
const STARFURY: StringName = &"starfury_aurora"
const SATURN: StringName = &"saturn_3_freighter"
## The capitals whose death is heard, each with its sound.
const CAPITAL_DEATHS: Dictionary[StringName, StringName] = {&"raider_strike_carrier": &"explosion_capital",
		&"centauri_vorchan": &"explosion_capital", &"centauri_vorchan_ii": &"explosion_capital",
		&"centauri_primus": &"explosion_capital", &"centauri_primus_driver": &"explosion_capital", &"minbari_sharlin": &"explosion_capital", &"isa_whitestar": &"explosion_capital",
		&"isa_victory": &"explosion_capital", &"brakiri_avioki": &"explosion_capital",
		&"narn_gquan": &"explosion_capital", &"narn_jadul": &"explosion_capital", &"narn_jastat": &"explosion_capital", &"ea_asteroid_base": &"explosion_capital", &"ea_asteroid_colony": &"explosion_capital",
		&"io_transfer_station": &"explosion_capital", &"drakh_raider": &"explosion_capital", &"drazi_sunhawk": &"explosion_capital",
		&"ea_explorer": &"explosion_capital",
		&"drazi_stormfalcon": &"explosion_capital", &"drazi_warbird": &"explosion_capital", &"vree_xill": &"explosion_capital",
		&"shadow_battlecrab": &"explosion_capital", &"shadow_battlecrab_1500": &"explosion_capital",
		&"shadow_battlecrab_2000": &"explosion_capital", &"shadow_scout": &"explosion_capital", &"drakh_carrier": &"explosion_capital",
		&"vorlon_destroyer": &"explosion_capital", &"vorlon_heavy_cruiser": &"explosion_capital",
		&"varn_exile": &"explosion_capital", &"varn_exile_corner": &"explosion_capital", &"varn_exile_bridge": &"explosion_capital"}
		&"centauri_blockade_platform": &"explosion_capital", &"ea_aegis": &"explosion_capital", &"narn_defense_platform": &"explosion_capital"}


func after_each() -> void:
	ShipCatalog.reset()


# The sound names that exist as files the director can load.
func _known() -> Array[StringName]:
	var out: Array[StringName] = []
	var dir := DirAccess.open(AudioDirector.SOUND_DIR)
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


# The rules every hull played by before its block (M10-T87 and earlier): a ship's fixed gun by its faction, its turrets,
# its engine voices and its explosion; a capital's bolt guns by weapon (`GunSounds`), its batteries' pulse, and silence for
# its death, engines and every other part (its launches, bay doors and break-up have hooks and no sound yet). A capital given its death sound since is in `CAPITAL_DEATHS`.
func test_every_hull_sounds_as_it_did_before_its_block() -> void:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var compared: int = 0
	for hull: StringName in catalog.ids():
		var parts: Dictionary = HullSounds.parts_of(hull)
		var capital: bool = parts["role"] == "capital"
		var fixed: StringName = &"pulse_fire" if catalog.faction(hull) == Factions.EARTH_ALLIANCE else &"raider_fire"
		var spec: ShipSpec = null if capital else ShipCatalog.spec_for(hull)
		var fixed_gun: String = ""
		if spec != null and spec.weapon != null:
			fixed_gun = spec.weapon.resource_path.get_file().get_basename()
		for weapon: String in parts["guns"]:
			var old: StringName = GunSounds.of_weapon(weapon) if capital else (fixed if weapon == fixed_gun else &"")
			assert_eq(HullSounds.gun(hull, weapon), old, "%s guns.%s" % [hull, weapon])
			compared += 1
		for weapon: String in parts["interceptors"]:
			assert_eq(HullSounds.interceptor(hull, weapon, &""), &"interceptor_fire", "%s interceptors.%s" % [hull, weapon])
		if parts["turrets"]:
			assert_eq(HullSounds.sound(hull, "turrets", &""), &"turret_fire", "%s turrets" % hull)
		assert_eq(HullSounds.engine(hull, "main", &"?"), &"" if capital else &"main_burst", "%s engine.main" % hull)
		assert_eq(HullSounds.engine(hull, "rcs", &"?"), &"" if capital else &"rcs_burst", "%s engine.rcs" % hull)
		var death: StringName = CAPITAL_DEATHS.get(hull, &"") if capital else &"explosion"
		assert_eq(HullSounds.sound(hull, "death", &"?"), death, "%s death" % hull)
		for slot: String in ["launch", "bay_doors", "breakup"]:
			assert_eq(HullSounds.sound(hull, slot, &"?"), &"", "%s %s" % [hull, slot])
	assert_gt(compared, 20, "the guns were compared")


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
