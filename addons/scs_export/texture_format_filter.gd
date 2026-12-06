@tool
class_name TextureFormatFilter
extends RefCounted
## Keeps one texture format family out of an export (M9-T31): Godot packs the ETC2/ASTC copies into every arm64 macOS export
## (it insists the project imports them), though the M1 reads the S3TC/BPTC copies the pack also holds. They were 2.2 GB of
## the 4.9 GB pack, and macOS reads the whole app before its first launch. Pure: the export plugin hands it an imported
## file's `.import` text.

## The remap keys of the formats left out, as `path.<format>` in an `.import` file.
const DROPPED: PackedStringArray = ["etc2", "astc"]


## What to export for one imported file: {"import": the `.import` text with the dropped formats removed, "files": the
## imported files still referenced}. {} when nothing is dropped (no such format, or no other format would be left).
static func strip(import_text: String) -> Dictionary:
	var config := ConfigFile.new()
	if config.parse(import_text) != OK or not config.has_section("remap"):
		return {}
	var kept: PackedStringArray = []
	var dropped: bool = false
	for key: String in config.get_section_keys("remap"):
		if not key.begins_with("path."):
			continue
		if DROPPED.has(key.get_slice(".", 1)):
			dropped = true
		else:
			kept.append(str(config.get_value("remap", key)))
	if not dropped or kept.is_empty():
		return {}
	var out := ConfigFile.new()
	for key: String in config.get_section_keys("remap"):
		if key.begins_with("path.") and DROPPED.has(key.get_slice(".", 1)):
			continue
		out.set_value("remap", key, config.get_value("remap", key))
	var metadata: Variant = config.get_value("remap", "metadata", null)
	if metadata is Dictionary and (metadata as Dictionary).has("imported_formats"):
		var formats: Array = []
		for format: Variant in (metadata as Dictionary)["imported_formats"]:
			if not DROPPED.has(str(format).get_slice("_", 0)):
				formats.append(format)
		var trimmed: Dictionary = (metadata as Dictionary).duplicate()
		trimmed["imported_formats"] = formats
		out.set_value("remap", "metadata", trimmed)
	return {"import": out.encode_to_text(), "files": kept}
