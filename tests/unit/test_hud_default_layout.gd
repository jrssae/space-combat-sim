extends "res://tests/unit/hud_text_case.gd"
## At the default text size the HUD and its panels put every text where they did before their text followed a setting: each scene's texts, as
## they are drawn, against the ones kept in `tests/fixtures/hud_default_layout.json`. A layout changed on purpose is recorded anew by a run with
## `SCS_RECORD_HUD_LAYOUT=1`.

const Rig = preload("res://tests/unit/hud_panel_rig.gd")
const KEPT: String = "res://tests/fixtures/hud_default_layout.json"
## How far a text may stand from its place, px: the fixture's rounding.
const CLOSE_PX: float = 0.06

var _seen: Dictionary = {}
var _kept: Dictionary = {}


func before_all() -> void:
	if not _records():
		_kept = JSON.parse_string(FileAccess.get_file_as_string(KEPT))


func after_all() -> void:
	if _records():
		FileAccess.open(KEPT, FileAccess.WRITE).store_string(JSON.stringify(_seen).replace("]],", "]],\n") + "\n")


static func _records() -> bool:
	return OS.get_environment("SCS_RECORD_HUD_LAYOUT") == "1"


func _check(scene: String, boxes: Array[Dictionary]) -> void:
	var rows: Array = []
	for box: Dictionary in boxes:
		var rect: Rect2 = box["rect"]
		rows.append([ControlSymbols.plain(box["text"]), snappedf(rect.position.x, 0.1), snappedf(rect.end.y, 0.1), snappedf(rect.size.x, 0.1), snappedf(rect.size.y, 0.1)])
	assert_gt(rows.size(), 0, "%s was drawn" % scene)
	_seen[scene] = rows
	if _records():
		return
	var wanted: Array = _kept.get(scene, [])
	assert_eq(rows.size(), wanted.size(), "%s: as many texts" % scene)
	for i: int in mini(rows.size(), wanted.size()):
		var same: bool = rows[i][0] == wanted[i][0]
		for k: int in range(1, 5):
			same = same and absf(float(rows[i][k]) - float(wanted[i][k])) <= CLOSE_PX + 0.1
		assert_true(same, "%s: %s stood at %s" % [scene, rows[i], wanted[i]])


func test_the_window_and_the_screens() -> void:
	for view: Vector2 in VIEWS:
		var chase: HudInput = _hud_input(view, false)
		chase.target = _target()
		chase.selected_id = 7
		chase.has_waypoint = true
		chase.waypoint_label = "NAV 2"
		chase.waypoint_position = Vector3(900.0, 400.0, -2000.0)
		chase.clock_text = "2:28.32"
		chase.clock_mark = MissionClock.BEST
		var frame: HudFrame = HudLayout.compute(chase)
		_check("chase %s" % view, await _painted(frame, frame))
		frame = HudLayout.compute(_in_a_capital(view))
		_check("capital %s" % view, await _painted(frame, frame))
		var cabin: HudInput = _hud_input(view, true)
		cabin.target = _target()
		cabin.selected_id = 7
		frame = HudLayout.compute(cabin)
		_check("cockpit %s" % view, await _painted(frame, frame))
		for id: StringName in SCREENS:
			_check("%s %s" % [id, view], await _painted(frame, frame.screens[id]))
		for below: bool in [false, true]:
			var prompt: HudFrame = HudStatusLayout.prompt_frame(view, "HOLD X: ABORT", 0.5, below)
			_check("prompt %s %s" % [below, view], await _painted(prompt, prompt))
		var notice: HudFrame = HudStatusLayout.notice_frame(view, AutopilotNotice.ENGAGED)
		_check("notice %s" % view, await _painted(notice, notice))


func test_the_panels() -> void:
	for view: Vector2 in VIEWS:
		for cockpit: bool in [false, true]:
			_check("radio %s %s" % [cockpit, view], await Rig.drawn(self, Rig.radio(Rig.LINE, cockpit), view))
		var wheel: RadialMenuView = Rig.wheel(Rig.WHEEL)
		_check("wheel %s" % view, await Rig.drawn(self, wheel, view, wheel.set_showing.bind(true)))
		var list: TargetListView = Rig.contacts()
		_check("list %s" % view, await Rig.drawn(self, list, view, list.set_showing.bind(true)))
		for model: TargetPreviewModel in [Rig.ship_model(), Rig.objective_model()]:
			var preview := TargetPreview.new()
			_check("preview %d %s" % [model.kind, view], await Rig.drawn(self, preview, view, preview.show_model.bind(model)))
		_check("hint %s" % view, await Rig.drawn(self, Rig.check_hint(), view))
