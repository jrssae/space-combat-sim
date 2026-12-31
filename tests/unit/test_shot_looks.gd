extends GutTest
## Shots that look different from one hull (`shot_looks` in `loadouts.json`): the Hyperion's plasma is turquoise round a pale heart and her
## light pulses are pale cream, while the same weapons on every other hull keep their own look; nothing but the look differs.

const HYPERION: String = "ea_hyperion"
const PLASMA: Array[String] = ["ea_plasma_heavy", "ea_plasma_medium"]
const PULSE: String = "ea_pulse_light"
## What a look may change; the rest, its size among it, stays the weapon's.
const LOOK: Array[String] = ["bolt_material", "bolt_color", "bolt_light_m", "bolt_light_energy"]
const HEAVY_SOUND: StringName = &"hyperion_heavy_plasma_gun"


func _halo(spec: WeaponSpec) -> Color:
	return ((spec.bolt_material.next_pass as ShaderMaterial).get_shader_parameter(&"halo") as Color)


func _mounts(hull: StringName) -> Array[Dictionary]:
	return CapitalGunMounts.of_hardpoints(JsonFile.object_if_any("res://assets/generated/%s/hardpoints.json" % hull), hull)


func test_only_the_hyperion_has_looks_of_her_own() -> void:
	for hull: StringName in ShipCatalog.data().ids():
		var loadout: Dictionary = CapitalData.hull_entry(String(hull))
		for weapon: String in (loadout.get("weapons", {}) as Dictionary).keys() + (loadout.get("interceptors", {}) as Dictionary).keys():
			var own: bool = String(hull) == HYPERION and (PLASMA.has(weapon) or weapon == PULSE)
			assert_eq(CapitalData.spec_on(String(hull), weapon) != WeaponSpec.of_weapon(StringName(weapon)), own, "%s on %s" % [weapon, hull])


func test_her_shots_differ_in_their_look_alone() -> void:
	for weapon: String in PLASMA + [PULSE] as Array[String]:
		var plain: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
		var hers: WeaponSpec = CapitalData.spec_on(HYPERION, weapon)
		assert_same(hers, CapitalData.spec_on(HYPERION, weapon), "made once")
		for property: Dictionary in plain.get_property_list():
			var key: String = property["name"]
			if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and property["usage"] & PROPERTY_USAGE_STORAGE and not LOOK.has(key):
				assert_eq(hers.get(key), plain.get(key), "%s: %s" % [weapon, key])


func test_her_plasma_is_turquoise_round_a_pale_heart_and_her_pulse_cream() -> void:
	for weapon: String in PLASMA:
		var spec: WeaponSpec = CapitalData.spec_on(HYPERION, weapon)
		var heart: Color = (spec.bolt_material.next_pass as ShaderMaterial).get_shader_parameter(&"heart")
		for glow: Color in [_halo(spec), spec.bolt_color]:
			assert_gt(minf(glow.g, glow.b), 2.0 * glow.r, "%s: the glow and the strike are turquoise" % weapon)
		assert_gt(minf(heart.r, heart.g), 1.1 * heart.b, "%s: the heart leans to yellow" % weapon)
		assert_gt(spec.bolt_light_m, 0.0, "%s lights her hull" % weapon)
	var pulse: WeaponSpec = CapitalData.spec_on(HYPERION, PULSE)
	for color: Color in [_halo(pulse), pulse.bolt_color, (pulse.bolt_material as StandardMaterial3D).albedo_color]:
		assert_true(color.r > color.g and color.g > color.b and color.b > 0.6 * color.r, "cream: %s" % color)


func test_the_guns_of_a_hyperion_and_an_omega_take_their_own_hulls_look() -> void:
	var seen: Dictionary = {}
	for hull: StringName in [&"ea_hyperion", &"ea_omega", &"ea_warlock"]:
		for m: Dictionary in _mounts(hull):
			seen["%s@%s" % [m["weapon"], hull]] = true
			assert_same(m["spec"], CapitalData.spec_on(String(hull), m["weapon"]), "%s on %s" % [m["name"], hull])
	assert_true(seen.has_all(["ea_plasma_heavy@ea_hyperion", "ea_plasma_heavy@ea_omega", "ea_plasma_medium@ea_hyperion", "ea_plasma_medium@ea_warlock"]))


func test_a_first_hit_of_each_look_finds_its_flash_made() -> void:
	for weapon: String in PLASMA + [PULSE] as Array[String]:
		assert_has(CapitalData.own_shot_colors(), CapitalData.spec_on(HYPERION, weapon).bolt_color, weapon)


func test_her_heavy_guns_alone_play_their_sound() -> void:
	for hull: StringName in ShipCatalog.data().ids():
		for weapon: String in HullSounds.parts_of(hull)["guns"]:
			assert_eq(HullSounds.gun(hull, weapon) == HEAVY_SOUND, String(hull) == HYPERION and weapon == "ea_plasma_heavy", "%s on %s" % [weapon, hull])
