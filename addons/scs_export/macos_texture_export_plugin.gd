@tool
extends EditorExportPlugin
## Leaves the ETC2/ASTC texture copies out of the macOS export (M9-T31): the M1 reads the S3TC/BPTC copies, and the unused ones
## doubled the app that macOS reads in full before its first launch. Each texture's file goes in with an `.import` that names
## only the formats kept (`TextureFormatFilter`), so a texture imported on Linux, with no copy to leave out, is packed too. Linux
## and Windows exports are untouched: they never had the copies.


func _get_name() -> String:
	return "scs_macos_textures"


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	if not features.has("macos") or not FileAccess.file_exists(path + ".import"):
		return
	var plan: Dictionary = TextureFormatFilter.strip(FileAccess.get_file_as_string(path + ".import"))
	if plan.is_empty():
		return
	for file: String in plan["files"]:
		add_file(file, FileAccess.get_file_as_bytes(file), false)
	add_file(path + ".import", (plan["import"] as String).to_utf8_buffer(), false)
	skip()
