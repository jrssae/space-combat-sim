extends Node
## Photographs ships at their far mesh's swap distance, near and far (M10-T135): the game's main scene, the player alone and
## hidden, the `sheet` command parking a ship of an asset ahead of the chase camera, then its far mesh node set to draw never
## (`full`: the hull and its importer levels, as the game draws it before the swap) or always (`far`). The sheet is put together
## from the shots by tools/refview/swap_sheet.py (`scripts/swap_sheet.sh`).
##
## Arguments after `--`: out=<dir> settle=<frames> shots=<name>|<asset>|<distance_m>|<full or far>,...

var main: Main
var options: Dictionary = {"out": "", "settle": "60", "shots": ""}
var shots: Array[PackedStringArray] = []
var _index: int = -1
var _frame: int = 0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	for shot: String in String(options["shots"]).split(",", false):
		if shot.split("|").size() == 4:
			shots.append(shot.split("|"))
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	var tree: SceneTree = get_tree()
	tree.root.add_child.call_deferred(main)
	tree.set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "despawn all", "camera chase", "flare off", "fps off", "scaled hide"]:
		_run(line)
	for child_name: StringName in [&"Station", &"DrumBody"]:
		var scenery := main.world.get_node_or_null(NodePath(child_name)) as Node3D
		if scenery != null:
			scenery.visible = false  # the scenario's station stays out of the picture
	var hud: Node = main.get_node_or_null(^"Hud")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = false
	if main.overlay != null:
		main.overlay.visible = false
	get_tree().process_frame.connect(_on_frame)
	_next()


func _run(line: String) -> void:
	for result: ConsoleResult in DebugConsole.registry.execute(line):
		print("[swap sheet] %s%s: %s" % ["" if result.ok else "console error on ", line, "; ".join(result.lines)])


func _next() -> void:
	_index += 1
	_frame = 0
	if _index >= shots.size():
		print("[swap sheet] renderer %s, gpu %s" % [DebugConsole.registry.read("render.renderer")["value"], DebugConsole.registry.read("render.gpu")["value"]])
		get_tree().quit()
		return
	var shot: PackedStringArray = shots[_index]
	_run("sheet %s %d lit - three_quarter" % [shot[1], int(shot[2])])
	var look := get_tree().root.find_child("LookScene", true, false) as LookScene
	var parked: Combatant = look.parked() if look != null else null
	var far := parked.ship.get_node_or_null(^"HullFar") as MeshInstance3D if parked != null else null
	if far == null:
		print("[swap sheet] %s: no far mesh node on %s" % [shot[0], shot[1]])
		return
	var mode: FarMeshRange.Mode = FarMeshRange.Mode.FAR if shot[3] == "far" else FarMeshRange.Mode.FULL
	FarMeshRange.apply(far, MeshAssets.far_lod_of(shot[1]), mode)


func _on_frame() -> void:
	if _index < 0 or _index >= shots.size():
		return
	_frame += 1
	if _frame < int(options["settle"]):
		return
	var shot: PackedStringArray = shots[_index]
	var path: String = "%s/%s.png" % [options["out"], shot[0]]
	var saved: Error = get_viewport().get_texture().get_image().save_png(path)
	print("[swap sheet] %s -> %s%s" % [shot[0], path, "" if saved == OK else " FAILED: %s" % error_string(saved)])
	_next()
