extends GutTest
## `Livery` (M4-T30b, Q35): a wing's livery from the Starfury manifest's table, the fallback for any other wing name (the same FNV-1a
## and the same picks as procgen's `livery_for`), the plain livery for no wing, the player as Alpha 01, and the pool's names parsed.

const STARFURY: String = "starfury_aurora"


func _section() -> Dictionary:
	return MeshAssets.livery_section(STARFURY)


func test_fnv1a_is_procgens() -> void:
	assert_eq(Livery.fnv1a(""), 0x811C9DC5)
	assert_eq(Livery.fnv1a("a"), 0xE40C292C)
	assert_eq(Livery.fnv1a("foobar"), 0xBF9CF968)
	assert_eq(Livery.fnv1a("kilo"), 0xC20F40E0, "tools/procgen/core/livery.py fnv1a32('kilo')")


func test_a_named_wing_gets_its_own_livery_and_number() -> void:
	var section: Dictionary = _section()
	assert_false(section.is_empty(), "run scripts/gen_assets.sh first")
	var alpha: Livery = Livery.for_wing("ALPHA", 2, section)
	assert_eq(alpha.wing, "alpha")
	assert_eq(alpha.pattern, "bands")
	assert_eq(alpha.pattern_index, (section["patterns"] as Dictionary).keys().find("bands"))
	assert_eq(alpha.number, 2)
	assert_eq(alpha.number_text(), "02")
	var row: Array = section["liveries"]["alpha"]["primary"]
	assert_true(alpha.primary.is_equal_approx(Color(row[0], row[1], row[2])), str(alpha.primary))
	var dorsal: int = (section["number_fields"] as Dictionary).keys().find("dorsal")
	assert_true(alpha.field_bits & (1 << dorsal) != 0, "the dorsal number")
	var wing_field: int = (section["number_fields"] as Dictionary).keys().find("wing")
	assert_eq(alpha.field_bits, (1 << dorsal) | (1 << wing_field), "Q37: the deck and the upper left wing, no pods")
	for wing: String in ["beta", "delta", "zeta"]:
		var other: Livery = Livery.for_wing(wing, 3, section)
		assert_ne(other.pattern, alpha.pattern, wing)
		assert_ne(other.primary, alpha.primary, wing)


func test_a_table_colour_reaches_the_shader_turned_linear_once() -> void:
	# M10-T106: Alpha's authored sRGB (182, 194, 82) and the renegades' red (178, 34, 30) arrive as srgb_to_linear(authored), as
	# vectors the engine passes unconverted; the faction's engine tint stays a Color, converted once by the engine.
	var section: Dictionary = _section()
	var livery: Livery = Livery.for_wing("alpha", 1, section).with_marking("renegades", section).with_engine_glow(Color(1.9, 0.3, 0.2))
	var node := MeshInstance3D.new()
	add_child_autofree(node)
	livery.apply(node)
	var alpha: Color = Color8(182, 194, 82).srgb_to_linear()
	var red: Color = Color8(178, 34, 30).srgb_to_linear()
	var primary: Variant = node.get_instance_shader_parameter(&"livery_primary")
	assert_typeof(primary, TYPE_VECTOR4, "a vector, which the engine does not convert again")
	assert_almost_eq(primary as Vector4, Vector4(alpha.r, alpha.g, alpha.b, 1.0), Vector4.ONE * 1e-4)
	assert_almost_eq((primary as Vector4).y, 0.539, 0.001, "not 0.253, converted twice")
	var marker: Variant = node.get_instance_shader_parameter(&"livery_marker_colour")
	assert_typeof(marker, TYPE_VECTOR4)
	assert_almost_eq(marker as Vector4, Vector4(red.r, red.g, red.b, 1.0), Vector4.ONE * 1e-4)
	assert_typeof(node.get_instance_shader_parameter(&"livery_secondary"), TYPE_VECTOR4)
	assert_typeof(node.get_instance_shader_parameter(&"livery_number_colour"), TYPE_VECTOR4)
	assert_typeof(node.get_instance_shader_parameter(&"livery_engine_tint"), TYPE_COLOR, "the faction's sRGB engine colour")


func test_another_wing_gets_procgens_fallback() -> void:
	var section: Dictionary = _section()
	var kilo: Livery = Livery.for_wing("Kilo", 4, section)
	# procgen: livery_for("kilo") is palette 2 (black and white) with the two_tone pattern (Q41: the fallback family).
	var palette: Array = section["fallback"]["palettes"][2]["primary"]
	assert_true(kilo.primary.is_equal_approx(Color(palette[0], palette[1], palette[2])), str(kilo.primary))
	assert_eq(kilo.pattern, "two_tone")
	assert_eq(kilo.number, 4)
	var again: Livery = Livery.for_wing("KILO", 4, section)
	assert_eq(again.primary, kilo.primary, "stable for a name in any case")
	var lima: Livery = Livery.for_wing("lima", 4, section)
	assert_ne(lima.primary, kilo.primary)


func test_no_wing_is_the_plain_livery_without_a_number() -> void:
	var plain: Livery = Livery.for_wing("", 5, _section())
	assert_eq(plain.pattern, "plain")
	assert_eq(plain.pattern_index, 0)
	assert_eq(plain.number, 0)
	assert_eq(plain.field_bits, 0)
	assert_eq(plain.number_text(), "")


func test_the_player_flies_alpha_01() -> void:
	var player: Livery = Livery.player(_section())
	assert_eq(player.wing, "alpha")
	assert_eq(player.number, 1)
	assert_eq(player.number_text(), "01")


func test_the_pools_names_parse_into_wing_and_number() -> void:
	assert_eq(Livery.parse_name("ALPHA 2"), ["ALPHA", 2])
	assert_eq(Livery.parse_name("DELTA 12"), ["DELTA", 12])
	assert_eq(Livery.parse_name("SHEET"), ["", 0])
	assert_eq(Livery.parse_name("PLAYER"), ["", 0])
	assert_eq(Livery.parse_name(""), ["", 0])


func test_an_engine_glow_becomes_a_peak_one_tint_and_none_leaves_the_map() -> void:
	var tinted: Livery = Livery.for_wing("", 0, _section()).with_engine_glow(Color(1.9, 0.3, 0.2, 1.0))
	assert_almost_eq(tinted.engine_tint.r, 1.0, 1e-6)
	assert_almost_eq(tinted.engine_tint.g, 0.3 / 1.9, 1e-6)
	assert_eq(tinted.engine_tint.a, 1.0)
	assert_eq(tinted.with_engine_glow(Color(0.0, 0.0, 0.0, 0.0)).engine_tint.a, 0.0, "alpha 0 is no tint")


func test_the_renegades_marker_is_in_the_starfury_table_and_a_faction_applies_it() -> void:
	var section: Dictionary = _section()
	assert_eq((section["markers"] as Dictionary).keys(), ["renegades"], "one marker for every renegade ship")
	var livery: Livery = Livery.for_wing("", 0, section).with_faction(Factions.table(), &"renegades", section)
	assert_eq(livery.marker, "renegades")
	assert_eq(livery.engine_tint.a, 1.0)
	var plain: Livery = Livery.for_wing("", 0, section).with_faction(Factions.table(), &"earth_alliance", section)
	assert_eq(plain.marker, "")
	assert_eq(plain.engine_tint.a, 0.0)
