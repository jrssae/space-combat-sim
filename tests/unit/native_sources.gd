class_name NativeSources
extends RefCounted
## The native source walk the Rust guards share: every `.rs` file that is code, so a guard and the completeness list agree on
## what is exempt.


# True for a Rust test module: a file named `tests.rs`, or one under a `tests/` folder whose parent module declares
# `#[cfg(test)] mod tests;`. Any other file is code and gets the guards.
static func is_test_only(path: String) -> bool:
	if path.get_file() == "tests.rs":
		return true
	var cut: int = path.find("/tests/")
	if cut < 0:
		return false
	var parent: String = path.substr(0, cut)
	var declare := RegEx.create_from_string("#\\[cfg\\(test\\)\\]\\s*mod tests\\s*;")
	for module_file: String in [parent + ".rs", parent + "/mod.rs"]:
		if FileAccess.file_exists(module_file) and declare.search(FileAccess.get_file_as_string(module_file)) != null:
			return true
	return false


# Every native source file under `dir` that is code (test modules left out), recursively.
static func code_files(dir: String) -> PackedStringArray:
	var found := PackedStringArray()
	for file: String in DirAccess.get_files_at(dir):
		if file.ends_with(".rs") and not is_test_only(dir.path_join(file)):
			found.append(dir.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir):
		found.append_array(code_files(dir.path_join(sub)))
	return found
