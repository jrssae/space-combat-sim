class_name JsonFile
extends RefCounted
## The one reader of the JSON files and of the vectors in them, and the one writer of the saves. What the values mean, and which are
## wrong, is their reader's to say.

## The file beside a save that a write goes to first.
const TMP_SUFFIX: String = ".tmp"

# The files `entry` has read, by path.
static var _tables: Dictionary[String, Dictionary] = {}


## What the file at `path`, which must be there, holds; null, with the engine's error, when it is missing or no JSON.
static func read(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## `read` for a file that may be missing (a generated one, or one with defaults to fall back on): null then, without an error.
static func read_if_any(path: String) -> Variant:
	var text: String = FileAccess.get_file_as_string(path)
	return JSON.parse_string(text) if not text.is_empty() else null


## The object in the file at `path`, or {} when it is missing or holds something else.
static func object_if_any(path: String) -> Dictionary:
	var data: Variant = read_if_any(path)
	return data if data is Dictionary else {}


## Entry `key` of the table in the file at `path` (an object of objects, read once), as a copy; {} when there is none.
static func entry(path: String, key: String) -> Dictionary:
	if not _tables.has(path):
		_tables[path] = object_if_any(path)
	var found: Variant = _tables[path].get(key)
	return (found as Dictionary).duplicate() if found is Dictionary else {}


## `text` as `{data, error}`: the error, "" for none, names `source` and the line.
static func parse(text: String, source: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"data": null, "error": "%s: invalid JSON at line %d: %s" % [source, json.get_error_line(), json.get_error_message()]}
	return {"data": json.data, "error": ""}


## `parse` of the file at `path`; the error says why it cannot be opened.
static func load_checked(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"data": null, "error": "%s: cannot open (%s)" % [path, error_string(FileAccess.get_open_error())]}
	return parse(file.get_as_text(), path)


## Writes `data` to the save at `path`: to a file beside it first, which then takes its place, so a crash in the middle of a write
## cannot leave the save half written. If the move fails after the old save had to go first, the new one stays in that file and
## `load_saved` reads it from there. Returns "" or why it could not be written.
static func save(data: Variant, path: String) -> String:
	var tmp: String = path + TMP_SUFFIX
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return "cannot write %s (%s)" % [tmp, error_string(FileAccess.get_open_error())]
	file.store_string(JSON.stringify(data, " "))
	file.close()
	var moved: Error = DirAccess.rename_absolute(tmp, path)
	if moved != OK and FileAccess.file_exists(path):
		# Where a rename will not replace a file (Windows), the old one goes first.
		DirAccess.remove_absolute(path)
		moved = DirAccess.rename_absolute(tmp, path)
	if moved != OK:
		# The temporary file goes only while the save it could not replace still stands: with that gone it is the one copy.
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(tmp)
		return "cannot move %s to %s (%s)" % [tmp, path, error_string(moved)]
	return ""


## The object in the save at `path`, or when that is missing or unreadable in the file a write left beside it; null for neither.
static func load_saved(path: String) -> Variant:
	for from: String in [path, path + TMP_SUFFIX]:
		var saved: Variant = load_checked(from)["data"]
		if saved is Dictionary:
			return saved
	return null


## Whether `raw` is `[x, y, z]`, three numbers.
static func is_vec3(raw: Variant) -> bool:
	if not (raw is Array) or (raw as Array).size() != 3:
		return false
	for part: Variant in raw as Array:
		if not (part is float or part is int):
			return false
	return true


## `raw`, `[x, y, z]` or already a vector, as a vector; `fallback` when it is neither.
static func vec3(raw: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if is_vec3(raw):
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return raw if raw is Vector3 else fallback


## `vec3`, or null when `raw` is no vector.
static func vec3_or_null(raw: Variant) -> Variant:
	return vec3(raw) if is_vec3(raw) or raw is Vector3 else null
