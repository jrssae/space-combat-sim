class_name MissionScriptReader
extends RefCounted
## Reads a mission script as text for `MissionLint`: which dictionaries are spawn entries and which are behaviour blocks, the
## names the script gives the ships it spawns, and the literal values an argument holds.
##
## A spawn's name is read when it is a literal, a constant, a local `var`, a loop over literals or a `MissionKit.names` run, in
## an entry passed to `spawn`, `MissionKit.carried` or `MissionKit.spawn_wave`, or in a `carrier` block. A `"name"` anywhere
## else names no ship. A spawn whose name comes any other way is kept in `unread`, so the lint leaves an objective on it to the
## dry run instead of passing or refusing it unseen.

## A string literal: its text in group 1.
const _LITERAL: String = "^&?\"((?:[^\"\\\\]|\\\\.)*)\""
const _IDENT: String = "^([A-Za-z_][A-Za-z0-9_]*)\\s*(?:\\[.*\\]|\\.duplicate\\(.*\\))?$"
## The calls that take a spawn entry or make names: `m.spawn`, `MissionKit.carried`, `.spawn_wave` and `.names`.
const _VERBS: String = "\\b(?:MissionKit\\.(names|carried|spawn_wave)|(spawn))\\("
## The text before a dictionary's `{` when it is the value of `key`: `"key": {` or `x["key"] = {`.
const _VALUE_OF: String = "\"%s\"\\s*(?:\\]\\s*=|:)\\s*$"
const _OWNER: String = "\\b(?:const|var)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*(?::[^=\\n]*)?:?=\\s*$"
## How deep a name is followed through variables before it counts as unread.
const _DEPTH: int = 6

## The script's code: comments blanked, every line where the file has it.
var code: String = ""
## The ship names the script spawns, and the names it builds in part (`"RAIDER %d"`, a `MissionKit.names` with computed numbers).
var names: PackedStringArray = PackedStringArray()
var patterns: Array[RegEx] = []
## The lines of spawns whose name the text does not show.
var unread: PackedInt32Array = PackedInt32Array()

var _strings: PackedByteArray = PackedByteArray()
var _pairs: Dictionary = {}
var _funcs: Array[Vector2i] = []
var _spawn_dicts: Dictionary = {}


func _init(lines: PackedStringArray) -> void:
	var kept := PackedStringArray()
	for line: String in lines:
		kept.append(_without_comment(line))
	code = "\n".join(kept)
	_scan()
	var body_end: RegEx = RegEx.create_from_string("\\n(?=\\S)")
	for found: RegExMatch in RegEx.create_from_string("(?m)^(?:static\\s+)?func\\s").search_all(code):
		var end: RegExMatch = body_end.search(code, found.get_end())
		_funcs.append(Vector2i(found.get_start(), end.get_start() if end != null else code.length()))
	for found: RegExMatch in RegEx.create_from_string(_VERBS).search_all(code):
		if not _in_string(found.get_start()) and not code.substr(maxi(found.get_start() - 5, 0), 5).ends_with("func "):
			_read_verb(found.get_string(1) + found.get_string(2), found.get_end() - 1)
	var carrier: RegEx = RegEx.create_from_string(_VALUE_OF % "carrier")
	for open: int in _pairs:
		if carrier.search(code.substr(maxi(open - 40, 0), mini(open, 40))) != null and _keys(open).has("name"):
			_name(_keys(open)["name"])


## The 1-based line of offset `at` in `code`.
func line_of(at: int) -> int:
	return code.substr(0, at).count("\n") + 1


## What the dictionary holding offset `at` is: &"behaviour" (a `behaviour` value, a constant used as one, or holding a key
## only a behaviour takes), &"spawn" (passed to a spawn verb, or holding a key only a spawn takes) or &"" when the text cannot say.
func dict_role(at: int) -> StringName:
	var open: int = _enclosing(at)
	if open < 0:
		return &""
	var before: String = code.substr(maxi(open - 60, 0), mini(open, 60))
	if RegEx.create_from_string(_VALUE_OF % "behaviour").search(before) != null:
		return &"behaviour"
	var owner: RegExMatch = RegEx.create_from_string(_OWNER).search(before)
	if owner != null and RegEx.create_from_string("\"behaviour\"\\s*(?:\\]\\s*=|:)\\s*%s\\b" % owner.get_string(1)).search(code) != null:
		return &"behaviour"
	if _spawn_dicts.has(open):
		return &"spawn"
	var keys: Dictionary = _keys(open)
	for key: StringName in ScenarioLoader.SPAWN_KEYS + ScenarioLoader.LOAD_SPAWN_KEYS + ScenarioLoader.MISSION_SPAWN_KEYS:
		if key != &"type" and keys.has(String(key)):
			return &"spawn"
	for key: StringName in BrainFactory.BEHAVIOUR_KEYS:
		if key != &"type" and keys.has(String(key)):
			return &"behaviour"
	return &""


## The literal strings the expression at offset `at` can hold (a literal, a constant, a local variable, a loop over literals),
## or empty when the text does not show them.
func literals(at: int) -> PackedStringArray:
	var out := PackedStringArray()
	return out if _values(at, 0, out) else PackedStringArray()


## The offset where each argument of the call whose `(` is at `paren` starts.
func args(paren: int) -> PackedInt32Array:
	var out := PackedInt32Array([paren + 1])
	var depth: int = 0
	for i: int in range(paren + 1, code.length()):
		if _in_string(i):
			continue
		var c: String = code[i]
		if "([{".contains(c):
			depth += 1
		elif ")]}".contains(c):
			if depth == 0:
				return out if not code.substr(paren + 1, i - paren - 1).strip_edges().is_empty() else PackedInt32Array()
			depth -= 1
		elif c == "," and depth == 0:
			out.append(i + 1)
	return out


## The expression at offset `at`, without the space around it.
func expression(at: int) -> String:
	return code.substr(at, _expression_end(at) - at).strip_edges()


# --- the spawns --------------------------------------------------------------------------------------------------------------


func _read_verb(verb: String, paren: int) -> void:
	var given: PackedInt32Array = args(paren)
	if verb == "names":
		_read_names_run(given)
	elif verb == "spawn" and given.size() >= 1:
		_spawn_entry(given[0], true)
	elif verb == "carried" and given.size() >= 2:
		_spawn_entry(given[0], true)
		_name(given[1])
	elif verb == "spawn_wave" and given.size() >= 3:
		_spawn_entry(given[1], false)
		_name(given[2])


# The entry a spawn verb takes at `at`: its dictionaries become spawn entries and, when `named`, their names are read.
func _spawn_entry(at: int, named: bool) -> void:
	var idents := PackedStringArray()
	var opens := PackedInt32Array()
	var ok: bool = _dicts(at, 0, opens, idents)
	for open: int in opens:
		_spawn_dicts[open] = true
		if named and _keys(open).has("name"):
			_name(_keys(open)["name"])
	if not named:
		return
	var assigned: bool = false
	var region: Vector2i = _region(at)
	if region.x < 0:
		region = Vector2i(0, code.length())
	for ident: String in idents:
		var site: RegEx = RegEx.create_from_string("\\b%s\\s*\\[\\s*\"name\"\\s*\\]\\s*=\\s*" % ident)
		for found: RegExMatch in site.search_all(code.substr(region.x, region.y - region.x)):
			assigned = true
			_name(region.x + found.get_end())
	if not ok and not assigned:
		unread.append(line_of(at))


# The dictionaries the expression at `at` stands for, followed through constants, variables and `.duplicate()`.
func _dicts(at: int, depth: int, opens: PackedInt32Array, idents: PackedStringArray) -> bool:
	var start: int = _skip_space(at)
	var text: String = expression(at)
	if text.begins_with("{"):
		opens.append(start)
		return true
	if text.begins_with("MissionKit.carried("):
		return true  # read as its own call
	var ident: RegExMatch = RegEx.create_from_string(_IDENT).search(text)
	if ident == null or depth > _DEPTH:
		return false
	idents.append(ident.get_string(1))
	var binds: Array[Dictionary] = _binds(ident.get_string(1), at)
	var ok: bool = not binds.is_empty()
	for bind: Dictionary in binds:
		ok = bind["kind"] == &"value" and _dicts(bind["at"], depth + 1, opens, idents) and ok
	return ok


# The name expression at `at`: its literals become names, and a name the text cannot show marks the spawn unread.
func _name(at: int) -> void:
	var found := PackedStringArray()
	if not _values(at, 0, found):
		unread.append(line_of(at))
	for text: String in found:
		if text.contains("%d") or text.contains("%s"):
			var source: String = escaped(text).replace("%d", "\\d+").replace("%s", ".+")
			patterns.append(RegEx.create_from_string("^%s$" % source))
		elif not text.is_empty() and not names.has(text):
			names.append(text)


# `MissionKit.names(prefix, first, count)`: every name when the numbers are literals, else the prefix as a pattern.
func _read_names_run(given: PackedInt32Array) -> void:
	var prefixes: PackedStringArray = literals(given[0]) if given.size() >= 1 else PackedStringArray()
	if prefixes.is_empty():
		unread.append(line_of(given[0] if given.size() >= 1 else 0))
	var numbers: bool = given.size() == 3 and expression(given[1]).is_valid_int() and expression(given[2]).is_valid_int()
	for prefix: String in prefixes:
		if not numbers:
			patterns.append(RegEx.create_from_string("^%s \\d+$" % escaped(prefix)))
			continue
		for name: String in MissionKit.names(prefix, int(expression(given[1])), int(expression(given[2]))):
			if not names.has(name):
				names.append(name)


# Adds to `out` the literals the expression at `at` holds; false when it holds something the text does not show. A
# `MissionKit.names` run adds nothing here: its names are read at the call.
func _values(at: int, depth: int, out: PackedStringArray) -> bool:
	var start: int = _skip_space(at)
	var text: String = expression(at)
	var literal: RegExMatch = RegEx.create_from_string(_LITERAL).search(text)
	if literal != null:
		out.append(literal.get_string(1).c_unescape())
		return true
	if text.begins_with("MissionKit.names("):
		return true
	if depth > _DEPTH:
		return false
	var wrapped: RegExMatch = RegEx.create_from_string("^(?:String|StringName|Packed\\w*Array|Array)\\(").search(text)
	if wrapped != null and text.ends_with(")"):
		var inner: PackedInt32Array = args(start + wrapped.get_end() - 1)
		return inner.size() == 1 and _values(inner[0], depth + 1, out)
	if text.begins_with("["):
		var ok: bool = true
		for element: int in args(start):
			ok = _values(element, depth + 1, out) and ok
		return ok
	var ident: RegExMatch = RegEx.create_from_string(_IDENT).search(text)
	if ident == null:
		return false
	var binds: Array[Dictionary] = _binds(ident.get_string(1), at)
	var ok: bool = not binds.is_empty()
	for bind: Dictionary in binds:
		ok = bind["kind"] != &"param" and _values(bind["at"], depth + 1, out) and ok
	return ok


# Where `ident` gets its value as seen from offset `at`: `{kind, at}`, kind &"value" (`var`/`const ... = <at>`), &"each" (`for
# ident in <at>`) or &"param" (a parameter of the function). The function's own bindings first, then the script's.
func _binds(ident: String, at: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var region: Vector2i = _region(at)
	if region.x >= 0:
		var text: String = code.substr(region.x, region.y - region.x)
		var signature: String = text.substr(0, text.find(")") + 1)
		if RegEx.create_from_string("[(,]\\s*%s\\s*[:=,)]" % ident).search(signature) != null:
			out.append({"kind": &"param", "at": -1})
		for found: RegExMatch in RegEx.create_from_string("(?m)^[ \\t]+.*?\\bvar\\s+%s\\s*(?::[^=\\n]*)?:?=\\s*" % ident).search_all(text):
			out.append({"kind": &"value", "at": region.x + found.get_end()})
		for found: RegExMatch in RegEx.create_from_string("\\bfor\\s+%s\\b(?:\\s*:\\s*[\\w\\[\\]]+)?\\s+in\\s+" % ident).search_all(text):
			out.append({"kind": &"each", "at": region.x + found.get_end()})
	if out.is_empty():
		var top: RegEx = RegEx.create_from_string("(?m)^(?:static\\s+)?(?:const|var)\\s+%s\\s*(?::[^=\\n]*)?:?=\\s*" % ident)
		for found: RegExMatch in top.search_all(code):
			out.append({"kind": &"value", "at": found.get_end()})
	return out


# --- the text ----------------------------------------------------------------------------------------------------------------


# Pairs every brace and marks every offset inside a string, so neither is fooled by the other.
func _scan() -> void:
	_strings.resize(code.length())
	var stack: Array[int] = []
	var quote: String = ""
	var i: int = 0
	while i < code.length():
		var c: String = code[i]
		if not quote.is_empty():
			_strings[i] = 1
			if c == "\\":
				i += 1
				if i < code.length():
					_strings[i] = 1
			elif c == quote or c == "\n":
				quote = ""
		elif c == "\"" or c == "'":
			quote = c
			_strings[i] = 1
		elif c == "{":
			stack.append(i)
		elif c == "}" and not stack.is_empty():
			_pairs[stack.pop_back()] = i
		i += 1


func _in_string(at: int) -> bool:
	return at >= 0 and at < _strings.size() and _strings[at] == 1


# The innermost dictionary around offset `at` (its `{`), or -1.
func _enclosing(at: int) -> int:
	var best: int = -1
	for open: int in _pairs:
		if open < at and at < int(_pairs[open]) and open > best:
			best = open
	return best


# The top-level keys of the dictionary opening at `open`, each with the offset of its value.
func _keys(open: int) -> Dictionary:
	var out: Dictionary = {}
	var key: RegEx = RegEx.create_from_string("^\"([^\"]+)\"\\s*:")
	var depth: int = 0
	for i: int in range(open + 1, int(_pairs.get(open, open))):
		var c: String = code[i]
		if _in_string(i) and not (c == "\"" and not _in_string(i - 1)):
			continue
		if "([{".contains(c):
			depth += 1
		elif ")]}".contains(c):
			depth -= 1
		elif c == "\"" and depth == 0:
			var found: RegExMatch = key.search(code.substr(i, 80))
			if found != null:
				out[found.get_string(1)] = i + found.get_end()
	return out


func _expression_end(at: int) -> int:
	var depth: int = 0
	var start: int = _skip_space(at)
	for i: int in range(at, code.length()):
		if _in_string(i):
			continue
		var c: String = code[i]
		if "([{".contains(c):
			depth += 1
		elif ")]}".contains(c):
			if depth == 0:
				return i
			depth -= 1
		elif depth == 0 and (c == "," or c == ":" or c == "\n") and i > start:
			return i
	return code.length()


func _skip_space(at: int) -> int:
	var i: int = at
	while i < code.length() and " \t\n\\".contains(code[i]):
		i += 1
	return i


# The span of the function holding offset `at`, or (-1, -1) outside every function.
func _region(at: int) -> Vector2i:
	for span: Vector2i in _funcs:
		if span.x <= at and at < span.y:
			return span
	return Vector2i(-1, -1)


# `line` without its comment, so documentation examples and notes are not read as code.
static func _without_comment(line: String) -> String:
	var quote: String = ""
	var i: int = 0
	while i < line.length():
		var c: String = line[i]
		if not quote.is_empty():
			if c == "\\":
				i += 1
			elif c == quote:
				quote = ""
		elif c == "\"" or c == "'":
			quote = c
		elif c == "#":
			return line.substr(0, i)
		i += 1
	return line


## `text` with every regex metacharacter escaped.
static func escaped(text: String) -> String:
	var out: String = ""
	for c: String in text:
		out += "\\" + c if "\\^$.|?*+()[]{}".contains(c) else c
	return out
