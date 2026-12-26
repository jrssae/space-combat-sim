extends GutTest
## M9-T31: the macOS export leaves out the ETC2/ASTC texture copies the M1 never reads, and keeps every other format and key.

const BOTH: String = """[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://c301l0f7hql07"
path.s3tc="res://.godot/imported/a.png-1.s3tc.ctex"
path.etc2="res://.godot/imported/a.png-1.etc2.ctex"
metadata={
"imported_formats": ["s3tc_bptc", "etc2_astc"],
"vram_texture": true
}

[deps]

source_file="res://a.png"
"""


func test_the_etc2_copy_is_dropped_and_the_s3tc_copy_kept() -> void:
	var plan: Dictionary = TextureFormatFilter.strip(BOTH)
	assert_eq(plan["files"], PackedStringArray(["res://.godot/imported/a.png-1.s3tc.ctex"]))
	var out := ConfigFile.new()
	assert_eq(out.parse(plan["import"]), OK, "the new .import parses")
	assert_false(out.has_section_key("remap", "path.etc2"))
	assert_eq(out.get_value("remap", "path.s3tc"), "res://.godot/imported/a.png-1.s3tc.ctex")
	assert_eq(out.get_value("remap", "uid"), "uid://c301l0f7hql07", "the uid stays")
	assert_eq(out.get_value("remap", "type"), "CompressedTexture2D")
	assert_eq(out.get_value("remap", "metadata")["imported_formats"], ["s3tc_bptc"])
	assert_true(out.get_value("remap", "metadata")["vram_texture"])
	assert_false(out.has_section("deps"), "only the remap goes into the pack")


func test_a_streamed_texture_keeps_its_bptc_copy_and_drops_its_astc_copy() -> void:
	# Godot 4.8's streamed importer names its variants by codec: high-quality maps are BPTC and ASTC.
	var streamed: String = BOTH.replace('importer="texture"', 'importer="streamed_texture_2d"') \
			.replace('type="CompressedTexture2D"', 'type="StreamedTexture2D"') \
			.replace("path.s3tc=\"res://.godot/imported/a.png-1.s3tc.ctex\"", "path.bptc=\"res://.godot/imported/a.png-1.bptc.stex\"") \
			.replace("path.etc2=\"res://.godot/imported/a.png-1.etc2.ctex\"", "path.astc=\"res://.godot/imported/a.png-1.astc.stex\"")
	var plan: Dictionary = TextureFormatFilter.strip(streamed)
	assert_eq(plan["files"], PackedStringArray(["res://.godot/imported/a.png-1.bptc.stex"]))
	var out := ConfigFile.new()
	assert_eq(out.parse(plan["import"]), OK)
	assert_false(out.has_section_key("remap", "path.astc"))
	assert_eq(out.get_value("remap", "type"), "StreamedTexture2D")
	assert_eq(out.get_value("remap", "metadata")["imported_formats"], ["s3tc_bptc"])


func test_a_texture_imported_on_linux_is_named_for_the_pack_too() -> void:
	# CI's Mac gets these. Godot's arm64 export packs no BPTC file on its own, so the map would be missing from the app.
	var linux: String = BOTH.replace('path.s3tc="res://.godot/imported/a.png-1.s3tc.ctex"\npath.etc2="res://.godot/imported/a.png-1.etc2.ctex"',
			'path.bptc="res://.godot/imported/a.png-1.bptc.stex"').replace('"s3tc_bptc", "etc2_astc"', '"s3tc_bptc"')
	var plan: Dictionary = TextureFormatFilter.strip(linux)
	assert_eq(plan.get("files"), PackedStringArray(["res://.godot/imported/a.png-1.bptc.stex"]))
	var out := ConfigFile.new()
	assert_eq(out.parse(str(plan.get("import"))), OK)
	assert_eq(out.get_value("remap", "path.bptc", ""), "res://.godot/imported/a.png-1.bptc.stex")


func test_a_file_without_a_kept_format_is_left_to_godot() -> void:
	assert_eq(TextureFormatFilter.strip(BOTH.replace('path.s3tc="res://.godot/imported/a.png-1.s3tc.ctex"\n', "")), {},
			"never drop the only format")
	assert_eq(TextureFormatFilter.strip('[remap]\n\nimporter="scene"\npath="res://.godot/imported/a.glb-1.scn"\n'), {}, "no formats")
	assert_eq(TextureFormatFilter.strip('[remap]\n\nimporter="keep"\n'), {}, "a kept file")
	assert_eq(TextureFormatFilter.strip("not a config ["), {})


func test_the_export_plugin_is_registered() -> void:
	var source: String = FileAccess.get_file_as_string("res://addons/scs_export/plugin.gd")
	assert_string_contains(source, "macos_texture_export_plugin.gd")
