class_name ConsoleScripts
extends RefCounted
## The console's startup scripts and command files: the command line's `--console-*` arguments, a file's statements, and
## where a relative file name is looked up. Pure, static.

const ARG_EXEC: String = "--console-exec"
const ARG_FILE: String = "--console-file"
const ARG_STRICT: String = "--console-strict"


## Splits `OS.get_cmdline_user_args()`-style arguments. Accepts `--console-exec=...` and `--console-exec ...`
## (same for `--console-file`). Returns {"strict": bool, "files": PackedStringArray, "execs": PackedStringArray}.
static func parse_user_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {"strict": false, "files": PackedStringArray(), "execs": PackedStringArray()}
	var i: int = 0
	while i < args.size():
		var arg: String = args[i]
		if arg == ARG_STRICT:
			out["strict"] = true
		for pair: Array in [[ARG_EXEC, "execs"], [ARG_FILE, "files"]]:
			var flag: String = pair[0]
			var bucket: PackedStringArray = out[pair[1]]
			if arg.begins_with(flag + "="):
				bucket.append(arg.substr(flag.length() + 1))
			elif arg == flag and i + 1 < args.size():
				i += 1
				bucket.append(args[i])
			out[pair[1]] = bucket
		i += 1
	return out


## Reads a command file: one or more statements per line, `#` comments, blank lines ignored.
## Returns {"ok": bool, "statements": Array[PackedStringArray], "error": String}.
static func load_script_file(path: String) -> Dictionary:
	var statements: Array[PackedStringArray] = []
	if not FileAccess.file_exists(path):
		return {"ok": false, "statements": statements, "error": "no such file '%s'" % path}
	var text: String = FileAccess.get_file_as_string(path)
	var tokenizer := ConsoleTokenizer.new()
	var line_number: int = 0
	for line: String in text.split("\n"):
		line_number += 1
		var found: Array[PackedStringArray] = tokenizer.split(line)
		if not tokenizer.error.is_empty():
			return {"ok": false, "statements": statements,
					"error": "%s:%d: %s" % [path, line_number, tokenizer.error]}
		statements.append_array(found)
	return {"ok": true, "statements": statements, "error": ""}


## `res://`, `user://` and absolute paths as given; a relative path is looked up in user:// first, then res://.
static func resolve_script_path(path: String) -> String:
	if path.is_absolute_path():
		return path
	var user_path: String = "user://".path_join(path)
	if FileAccess.file_exists(user_path):
		return user_path
	return "res://".path_join(path)
