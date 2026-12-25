extends GutTest
## A dictionary with typed object keys cannot erase a key that was freed: Godot logs an error and keeps it for good. A table that
## drops its freed ships as it goes therefore has `Variant` keys (docs/architecture/conventions.md).

const ROOT: String = "res://src"


func test_a_table_with_variant_keys_lets_a_freed_one_go() -> void:
	var table: Dictionary[Variant, int] = {}
	var node := Node.new()
	table[node] = 1
	node.free()
	for key: Variant in table.keys():
		if not is_instance_valid(key):
			table.erase(key)
	assert_true(table.is_empty())


func test_tables_that_drop_their_freed_keys_have_variant_keys() -> void:
	var declared := RegEx.create_from_string("(?m)^(?:static )?var (\\w+): Dictionary\\[(\\w+), ")
	var seen: int = 0
	for path: String in _scripts(ROOT):
		var source: String = FileAccess.get_file_as_string(path)
		for found: RegExMatch in declared.search_all(source):
			var walks := RegEx.create_from_string("for (\\w+): Variant in %s\\.keys\\(\\):\\n\\t+if not is_instance_valid\\(\\1\\)" % found.get_string(1))
			if walks.search(source) != null:
				seen += 1
				assert_eq(found.get_string(2), "Variant", "%s: the keys of %s" % [path, found.get_string(1)])
	assert_gt(seen, 3, "tables found")


func _scripts(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for file: String in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(sub)))
	return out
