extends SceneTree
## Rewrites the generated word lists of `docs/missions/scenario-schema.md` (`ScenarioSchemaDoc`). Run through
## `scripts/gen_scenario_schema.sh`.


func _init() -> void:
	var page: String = FileAccess.get_file_as_string(ScenarioSchemaDoc.OUT_PATH)
	if not page.contains(ScenarioSchemaDoc.BEGIN):
		printerr("gen_scenario_schema: %s has no %s marker" % [ScenarioSchemaDoc.OUT_PATH, ScenarioSchemaDoc.BEGIN])
		quit(1)
		return
	var file := FileAccess.open(ScenarioSchemaDoc.OUT_PATH, FileAccess.WRITE)
	if file == null:
		printerr("gen_scenario_schema: cannot write %s" % ScenarioSchemaDoc.OUT_PATH)
		quit(1)
		return
	file.store_string(ScenarioSchemaDoc.splice(page))
	file.close()
	print("gen_scenario_schema: wrote %s" % ScenarioSchemaDoc.OUT_PATH)
	quit(0)
