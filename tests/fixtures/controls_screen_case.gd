class_name ControlsScreenCase
extends GutTest
## The shared harness of the mapping pages' tests: the frame and the page on a scratch user folder, a recording game, and the
## helpers that dispatch pad, key and mouse events and read the list back.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const USER_DIR := "user://test_controls_screen"
const SETTINGS_PATH := "user://test_controls_screen_settings.cfg"

var frame: MenuFrame
var screen: ControlsScreen
var game: RecordingGame
var saved_user_dir: String
var saved_settings_path: String


func before_each() -> void:
	get_tree().paused = false
	saved_user_dir = ControlProfiles.store.user_dir
	saved_settings_path = Settings.config_path
	ControlProfiles.store.user_dir = USER_DIR
	_clean()
	ControlProfiles.use(ControlProfile.DEFAULT_NAME)
	Settings.reset(&"pad_layout")
	game = RecordingGame.new()
	autofree(game)


func after_each() -> void:
	get_tree().paused = false
	Settings.reset(&"pad_layout")
	ControlProfiles.use(ControlProfile.DEFAULT_NAME)  # a test that rebinds leaves the project's map as it found it
	ControlProfiles.store.user_dir = saved_user_dir
	Settings.config_path = saved_settings_path
	_clean()


func _clean() -> void:
	for path: String in [SETTINGS_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if DirAccess.dir_exists_absolute(USER_DIR):
		for file_name: String in DirAccess.get_files_at(USER_DIR):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(USER_DIR.path_join(file_name)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(USER_DIR))


# --- Helpers -----------------------------------------------------------------------------------------------------


## A frame whose root is a one-entry page, with a mapping page pushed on it: B can leave the page and `depth()` is 2. The
## focus is on the profile row.
func _open_controls(device: StringName = ControlsModel.PAD) -> void:
	frame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(frame)
	var home := ChoiceListScreen.new()
	home.setup("HOME", [{"id": &"controls", "text": "Controls"}] as Array[Dictionary])
	frame.set_root(home)
	screen = MenuScreens.mapping(device) as ControlsScreen
	screen.persist = false
	frame.push_screen(screen)
	await wait_process_frames(2)
	for i: int in 6:
		if not _focused_text().begins_with("Profile:"):
			await _pad(&"ui_down")


func _dispatch(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame


## One pad press of a `ui_*` action, delivered to the tree.
func _pad(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		event.strength = 1.0 if pressed else 0.0
		await _dispatch(event)


func _button_event(index: int, pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = index as JoyButton
	event.pressed = pressed
	return event


## A real pad button, down and up.
func _press_button(index: int) -> void:
	await _dispatch(_button_event(index, true))
	await _dispatch(_button_event(index, false))


func _press_key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		await _dispatch(event)


func _axis_event(axis: int, value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = axis as JoyAxis
	event.axis_value = value
	return event


func _focused_text() -> String:
	var page: MenuScreen = frame.current_page()
	var focused: Control = page.focused_option()
	return (focused as Button).text if focused is Button else ""


## Walks the D-pad down until the focused row starts with `prefix`.
func _walk_to(prefix: String) -> void:
	for i: int in 80:
		if _focused_text().begins_with(prefix):
			return
		await _pad(&"ui_down")
	fail_test("no row starting with '%s' (stopped on '%s')" % [prefix, _focused_text()])


## The page over the mapping page now, or the mapping page itself.
func _page() -> MenuScreen:
	return frame.current_page()


## Walks to the row or button starting with `prefix` and presses A on it.
func _choose(prefix: String) -> void:
	await _walk_to(prefix)
	await _pad(&"ui_accept")


## A button of the bar over the list, by its text.
func _bar_button(prefix: String) -> Button:
	for node: Node in screen.get_child(1).get_children():  # after the heading of the question
		if (node as Button).text.begins_with(prefix):
			return node as Button
	return null


## Takes the first control of an action away, which is a change that is not saved.
func _clear_control(action: StringName) -> void:
	screen.cell(action, 0).grab_focus()
	await _press_key(KEY_DELETE)


## Presses A on an action's control in place `at`, which waits for a new one.
func _start_capture_on(action: StringName, at: int = 0) -> void:
	screen.cell(action, at).grab_focus()
	await _pad(&"ui_accept")
	assert_true(screen.is_capturing(), "A on a control waits for a press")


## What a control of the page shows.
func _cell_text(action: StringName, at: int = 0) -> String:
	return screen.cell(action, at).text


func _bindings(action: StringName) -> PackedStringArray:
	return ControlProfile.from_input_map("live").descriptors_for(action)


func _ui_snapshot() -> Dictionary:
	var out: Dictionary = {}
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			var events: Array[String] = []
			for event: InputEvent in InputMap.action_get_events(action):
				events.append(event.as_text())
			out[action] = [events, InputMap.action_get_deadzone(action)]
	return out
