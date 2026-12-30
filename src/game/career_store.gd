class_name CareerStore
extends RefCounted
## Keeps the `Career` on disk beside the settings (M8 D79), so a rank survives a restart (`JsonFile.save`, which never leaves a
## save half written).

const DEFAULT_PATH: String = "user://career.json"
const TMP_SUFFIX: String = JsonFile.TMP_SUFFIX


## The career saved at `path`; a fresh one when none reads.
static func load_file(path: String = DEFAULT_PATH) -> Career:
	return Career.from_dict(JsonFile.load_saved(path))


## Returns "" or why it could not be written.
static func save_file(career: Career, path: String = DEFAULT_PATH) -> String:
	return JsonFile.save(career.to_dict(), path)
