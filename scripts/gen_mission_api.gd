extends SceneTree
## Rewrites the generated section of `docs/missions/api.md` (`MissionApiDoc`). Run through `scripts/gen_mission_api.sh`.


func _init() -> void:
	var page: String = FileAccess.get_file_as_string(MissionApiDoc.OUT_PATH)
	if not page.contains(MissionApiDoc.BEGIN):
		printerr("gen_mission_api: %s has no %s marker" % [MissionApiDoc.OUT_PATH, MissionApiDoc.BEGIN])
		quit(1)
		return
	var file := FileAccess.open(MissionApiDoc.OUT_PATH, FileAccess.WRITE)
	if file == null:
		printerr("gen_mission_api: cannot write %s" % MissionApiDoc.OUT_PATH)
		quit(1)
		return
	file.store_string(MissionApiDoc.splice(page))
	file.close()
	print("gen_mission_api: wrote %s" % MissionApiDoc.OUT_PATH)
	quit(0)
