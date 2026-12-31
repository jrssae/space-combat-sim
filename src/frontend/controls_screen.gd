class_name ControlsScreen
extends MenuScreen
## A mapping page (architecture §18.31), in a `MenuFrame`: every game action in its group (`ControlHelp`), with a primary and an
## alternate control. Controls opens it twice: for the controller, with its layout row and the diagram, and for the keyboard and
## mouse, headed by the mouse's settings (`device`). A press on a control waits for the new one; a control another action has opens
## a question (move it here, use it for both, or cancel). What the row in focus does, and how to change it, stands under the list.
##
## Every change is applied and saved at once (`ControlProfiles.change`), as "My controls" when the profile in use is a built-in one.
## The page has views of its own (the list, the profile picker, the question, save as), so B steps back inside the page
## (`back_step`) before the frame leaves it.
##
## While it waits for a press (`BindingCapture`) the page swallows every pad, key and mouse-button event in `_input`, ahead of
## the GUI and of the pages' `_unhandled_input`, so the press cannot navigate or accept. In flight the same press is also the
## `pause` action, which `Main` hands to the menu a tick later through `go_back`: `back_step` refuses it for `GRACE_S` after
## the wait ends. Only the `InputAdapter.ACTIONS` are listed or changed, so the `ui_*` actions the menus use are never touched.

const ControlProfilesScript := preload("res://src/autoload/control_profiles.gd")

## After a press ended the wait, the frame is still held in place this long (see above).
const GRACE_S: float = 0.35
const NAME_MAX_LENGTH: int = 32  # ControlProfile.NAME_PATTERN
const KEY_LAYOUT: StringName = &"@layout"
const KEY_PROFILE: StringName = &"@profile"
const KEY_SAVE: StringName = &"@save"
const TITLES: Dictionary[StringName, String] = {
	ControlsModel.PAD: "Controller mapping", ControlsModel.KEYS: "Keyboard and mouse mapping"}
## The settings that head the keyboard's and mouse's page; they stand on the Controls page too.
const MOUSE_SETTINGS: Array[StringName] = [&"mouse_sensitivity", &"invert_y", &"invert_look_y"]
## What the rows that are not an action are for.
const ROW_HELP: Dictionary[StringName, String] = {
	KEY_LAYOUT: "Which controller you hold, so the names on screen match the ones printed on it. Auto guesses it.",
	KEY_PROFILE: "A profile holds the controls of the controller, the keyboard, and the mouse together. Standard brings back the ones the game came with.",
	KEY_SAVE: "Keeps a copy of the controls you have now under a name of your own.",
}
const COLUMN_TITLES: Array[String] = ["Primary", "Alternate", ""]

enum View { LIST, PROFILES, CONFLICT, SAVE_AS }

## The side this page maps (`ControlsModel.PAD` or `KEYS`), set before the page is shown.
var device: StringName = ControlsModel.PAD
var profiles: ControlProfilesScript = null  ## null: /root/ControlProfiles
## Keep the profile in use for the next start after a change (writes the settings file).
var persist: bool = true

var _view: View = View.LIST
var _action: StringName = &""  # what a wait or the question is about, and its place
var _place: int = 0
var _pressed: String = ""  # the control the question is about
var _capture := BindingCapture.new()
var _prompt: String = ""
var _shown_hint: String = ""
var _grace_s: float = 0.0
var _applying: bool = false  # our own change is going through: the `applied` signal is not news
var _status: String = ""
var _rows: Dictionary = {}  # Button -> the action it concerns, or a KEY_
var _help: Dictionary[Control, String] = {}  # what a row of the other views is for
var _list := MappingLines.new()
var _mouse: SettingsScreen = null
var _answer_help: Label = null  # on the question: what the answer in focus does
var _name_edit: LineEdit = null

@onready var _heading: Label = %Heading


func _ready() -> void:
	title = TITLES[device]
	show_pad = device == ControlsModel.PAD  # the diagram has nothing to say about keys
	show_right = false
	wide = true
	set_process(false)
	set_process_input(false)
	if profiles == null:
		profiles = get_node_or_null(^"/root/ControlProfiles") as ControlProfilesScript
	if profiles == null:
		push_error("ControlsScreen: no ControlProfiles autoload; nothing can be changed")
		_say("The controls cannot be changed.")
		add_back_option()
		return
	profiles.applied.connect(_on_applied)
	_show_list()


func _exit_tree() -> void:
	_capture.cancel()
	if profiles != null and profiles.applied.is_connected(_on_applied):
		profiles.applied.disconnect(_on_applied)


# --- State for the frame and the tests ---------------------------------------------------------------------------


func current_view() -> View:
	return _view


## True while the page waits for a press.
func is_capturing() -> bool:
	return _capture.is_waiting()


## The wheel does not walk the rows while a press is awaited.
func takes_wheel() -> bool:
	return not _capture.is_waiting() and _grace_s <= 0.0


func status() -> String:
	return _status


func name_edit() -> LineEdit:
	return _name_edit


## The button of an action's control in place `at`, or null when the page does not list the action.
func cell(action: StringName, at: int) -> Button:
	for line: Array in _list.lines:
		if _rows.get(line[0]) == action and line.size() > at:
			return line[at]
	return null


## The button that gives an action its standard controls back.
func reset_button(action: StringName) -> Button:
	var primary: Button = cell(action, 0)
	return primary.get_parent().get_child(-1) as Button if primary != null else null


## The mouse's settings at the head of the keyboard's page, else null.
func mouse_settings() -> SettingsScreen:
	return _mouse


## Under the list: what just happened, or what the row in focus is for, and how to change it.
func info() -> Dictionary:
	var lines := PackedStringArray()
	var key: StringName = _focused_key()
	if not _status.is_empty():
		lines.append(_status)
	elif _mouse != null and _mouse.focused_option() != null:
		lines.append(_mouse.short_help())
	elif _help.has(focused_option()):
		if _view != View.CONFLICT:  # the question says it under its answers
			lines.append(_help[focused_option()])
	elif ROW_HELP.has(key):
		lines.append(ROW_HELP[key])
	elif InputAdapter.ACTIONS.has(key):
		lines.append(ControlsModel.help_text(_live(), key, device))
	if _view == View.LIST and InputAdapter.ACTIONS.has(key) and not _capture.is_waiting():
		var at: int = _focused_place(key)
		lines.append(ControlsModel.keys_text(DeviceInUse.current(), at >= 0, ControlEdit.can_clear(_live(), key, device, at)))
	return ObjectivesModel.briefing("", "\n".join(lines)) if not lines.is_empty() else {}


## Time for the wait: a held cancel button or Esc ends it, and so does silence. Called every frame by `_process`.
func advance(delta: float) -> void:
	if _capture.is_waiting():
		_capture.advance(delta)
		if not _capture.is_waiting():
			_finish_capture()
	elif _grace_s > 0.0:
		_grace_s -= delta
	if not _capture.is_waiting() and _grace_s <= 0.0:
		set_process(false)


## B, or the pause action in flight: step back inside the page, or let the frame leave it. Never while a press is awaited.
func back_step() -> bool:
	if _capture.is_waiting() or _grace_s > 0.0:
		return true
	if _view == View.LIST:
		return false
	sound_requested.emit(MenuFrame.SOUND_BACK)
	match _view:
		View.CONFLICT:
			_cancel_question()
		View.SAVE_AS:
			_say("")
			_show_list(KEY_SAVE)
		_:
			_say("")
			_show_list(KEY_PROFILE)
	return true


func _process(delta: float) -> void:
	advance(delta)


func _input(event: InputEvent) -> void:
	if not _capture.is_waiting():
		return
	if _capture.feed(event):
		get_viewport().set_input_as_handled()
	if not _capture.is_waiting():
		_finish_capture()
	elif _capture.hint != _shown_hint:
		_shown_hint = _capture.hint
		_say("%s %s" % [_prompt, _shown_hint])


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and _view == View.LIST and focused_option() != null and event.is_pressed():
		var pad := event as InputEventJoypadButton
		var by: int = 0
		if event.is_action_pressed(&"ui_page_up", true) or (pad != null and pad.button_index == JOY_BUTTON_LEFT_SHOULDER):
			by = -1
		elif event.is_action_pressed(&"ui_page_down", true) or (pad != null and pad.button_index == JOY_BUTTON_RIGHT_SHOULDER):
			by = 1
		if by != 0:
			get_viewport().set_input_as_handled()
			jump_group(by)
			return
	super._unhandled_input(event)


# --- Views ---------------------------------------------------------------------------------------------------------


func _begin_view(view: View, heading: String) -> void:
	_view = view
	for child: Node in get_children():
		if child != _heading:
			remove_child(child)
			child.queue_free()
	_rows.clear()
	_help.clear()
	_list.clear()
	_mouse = null
	_answer_help = null
	_name_edit = null
	_heading.text = heading
	_heading.visible = not heading.is_empty()


# A row the pad can focus; `key` is the action it concerns (the diagram lights its buttons while the row has the focus).
func _row(text: String, on_accept: Callable, key: StringName = &"") -> Button:
	var button: Button = add_option(text, on_accept)
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_adopt(button, key)
	_list.lines.append([button])
	return button


func _adopt(button: Button, key: StringName) -> void:
	_rows[button] = key
	button.focus_entered.connect(func() -> void:
		var lit: Array[StringName] = []
		if InputAdapter.ACTIONS.has(key):
			lit.append(key)
		highlight_requested.emit(lit))


func _show_list(focus_key: StringName = &"", focus_place: int = 0) -> void:
	_begin_view(View.LIST, "")
	var live: ControlProfile = _live()
	var standard: ControlProfile = profiles.store.default_profile()
	_add_bar()
	_list.start_group(null)
	if device == ControlsModel.PAD:
		_row(ControlsModel.layout_row_text(_layout_setting(), _detected_layout()), _cycle_layout, KEY_LAYOUT)
	else:
		_add_mouse_settings()
	_row(ControlsModel.profile_row_text(profiles.active_name, profiles.is_unsaved()), _show_profiles, KEY_PROFILE)
	for group: Dictionary in ControlHelp.GROUPS:
		var heading: Control = MappingLines.heading(String(group["title"]), COLUMN_TITLES)
		add_child(heading)
		_list.start_group(heading)
		for action: StringName in group["actions"]:
			if ControlsModel.shows(live, action, device):
				_add_action(action, live, standard)
	_list.even_out(_mouse)
	link_rows()
	_focus_key(focus_key, focus_place)


# Back and the copy side by side at the top, as on the settings pages.
func _add_bar() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", MenuRow.PART_GAP)
	add_child(bar)
	var back: Button = add_back_option()
	var copy: Button = add_option("Save a copy...", _show_save_as)
	for button: Button in [back, copy] as Array[Button]:
		button.reparent(bar, false)
		_adopt(button, KEY_SAVE if button == copy else &"")
	BackArrow.put_on(back)
	_list.lines.append([back, copy])


# The mouse's rows of the Controls page, first on this one.
func _add_mouse_settings() -> void:
	_mouse = MenuScreens.settings_part(MOUSE_SETTINGS) as SettingsScreen
	if profiles.settings != null:
		_mouse.settings = profiles.settings
	add_child(_mouse)
	_mouse.cancel_ignores_keys = cancel_ignores_keys
	_mouse.back_requested.connect(func() -> void: back_requested.emit())
	_mouse.sound_requested.connect(func(sound: StringName) -> void: sound_requested.emit(sound))
	_mouse.info_changed.connect(func() -> void:
		_status = ""
		link_rows()
		info_changed.emit())
	for control: Control in _mouse.focus_column():
		_list.lines.append([control])


# An action: its name, its two controls, and the way back to the standard ones.
func _add_action(action: StringName, live: ControlProfile, standard: ControlProfile) -> void:
	var cells: Array[Button] = []
	for at: int in ControlEdit.PLACES:
		var button: Button = add_option(ControlsModel.place_text(live, action, device, at), _begin_capture.bind(action, at))
		button.gui_input.connect(_on_cell_input.bind(action, at))
		button.focus_entered.connect(func() -> void: _place = at)
		if ControlEdit.on_side(live, action, device).size() <= at:
			button.add_theme_color_override(&"font_color", ObjectivesPanel.OPTIONAL_COLOR)
		_adopt(button, action)
		cells.append(button)
	var changed: bool = ControlEdit.differs(live, standard, action, device)
	var back: Button = add_option("Reset", _reset.bind(action), changed)
	back.modulate.a = 1.0 if changed else 0.0
	_adopt(back, action)
	_help[back] = "Gives %s its standard controls back." % _title(action)
	cells.append(back)
	add_child(MappingLines.row_of(ControlsModel.row_title(live, action, device), cells))
	_list.add_cells(cells, cells.size() if changed else ControlEdit.PLACES)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and _list != null:
		_list.even_out(_mouse)  # the text has another size


## The list's first column; the other views' rows.
func focus_column() -> Array[Control]:
	if _view != View.LIST or _list.lines.is_empty():
		return super.focus_column()
	var out: Array[Control] = []
	for line: Array in _list.lines:
		out.append(line[0])
	return out


## The list walks by lines and columns, the other views as every page does.
func link_rows() -> void:
	if _view == View.LIST and not _list.lines.is_empty():
		_list.link()
	else:
		super.link_rows()


## Moves to the first row of the next group (`by` 1) or the one before (-1), round at the ends.
func jump_group(by: int) -> void:
	var to: Dictionary = _list.group_from(_list.line_of(focused_option()), by)
	(to["control"] as Control).grab_focus()
	reveal(to["control"], to["heading"] if to["heading"] != null else self)


# The controller layout steps to the next choice and the list is redrawn, so every button name on the page follows.
func _cycle_layout() -> void:
	var choices: Array[StringName] = PadLayout.CHOICES
	var next: StringName = choices[(choices.find(_layout_setting()) + 1) % choices.size()]
	if profiles.settings == null or profiles.settings.set_value(&"pad_layout", next) != OK:
		_say("The controller layout cannot be changed.")
		return
	_show_list(KEY_LAYOUT)
	_say(_keep(&"pad_layout"))


func _layout_setting() -> StringName:
	if profiles.settings == null:
		return PadLayout.AUTO
	return StringName(String(profiles.settings.get_value(&"pad_layout")))


func _detected_layout() -> StringName:
	var joypads: Node = get_node_or_null(^"/root/Joypads")
	return joypads.detected_layout() if joypads != null and joypads.has_method(&"detected_layout") else PadLayout.XBOX_360


func _show_profiles() -> void:
	_say("")
	_begin_view(View.PROFILES, "Choose a profile")
	for entry: Dictionary in profiles.store.entries():
		var profile_name: String = entry["name"]
		var button: Button = _row(ControlsModel.profile_entry_text(entry, profiles.active_name), _pick_profile.bind(profile_name), StringName("@" + profile_name))
		_help[button] = ControlsModel.profile_entry_help(entry)
	add_back_option()
	_focus_key(StringName("@" + profiles.active_name))


func _show_save_as() -> void:
	_say("")
	_begin_view(View.SAVE_AS, "Save a copy")
	_name_edit = LineEdit.new()
	_name_edit.max_length = NAME_MAX_LENGTH
	_name_edit.placeholder_text = "Name"
	_name_edit.text = ControlsModel.profile_title(profiles.store.free_name())
	_name_edit.text_submitted.connect(func(_text: String) -> void: _save())
	add_child(_name_edit)
	_row("Save", _save, KEY_SAVE)
	add_back_option()
	_focus_key(KEY_SAVE)  # the pad's A saves under the suggested name; the keyboard can edit it first


# The control just pressed belongs to other actions already: move it, share it, or leave everything as it was.
func _ask(descriptor: String, others: Array[StringName]) -> void:
	_pressed = descriptor
	var named: String = ControlsModel.binding_text(descriptor)
	var theirs: String = ControlsModel.titles_of(_live(), others, device)
	var mine: String = _title(_action)
	_say("")
	_begin_view(View.CONFLICT, "%s is already used for %s" % [named, theirs])
	_help[_row("Move here", _apply_press.bind(true))] = "%s works for %s and no longer for %s." % [named, mine, theirs]
	_help[_row("Use for both", _apply_press.bind(false))] = "%s works for %s and for %s at the same time." % [named, mine, theirs]
	_help[_row("Cancel", _cancel_question)] = "Nothing changes."
	_answer_help = Label.new()
	_answer_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_answer_help)
	focus_first()


func _cancel_question() -> void:
	_show_list(_action, _place)
	_say("Nothing changed.")


# --- Changes -------------------------------------------------------------------------------------------------------


func _pick_profile(profile_name: String) -> void:
	_applying = true
	var outcome: Dictionary = profiles.use(profile_name)
	_applying = false
	if not outcome["ok"]:
		_say("%s cannot be used." % ControlsModel.profile_title(profile_name))
		return
	var problem: String = _keep(ControlProfilesScript.SETTING_KEY)
	_show_list(KEY_PROFILE)
	_say("You now use %s.%s" % [ControlsModel.profile_title(profile_name), "" if problem.is_empty() else "\n" + problem])


# Delete, the pad's left face button or a right click on a control takes it away.
func _on_cell_input(event: InputEvent, action: StringName, at: int) -> void:
	var key := event as InputEventKey
	var pad := event as InputEventJoypadButton
	var mouse := event as InputEventMouseButton
	if (key != null and key.pressed and not key.echo and key.keycode == KEY_DELETE) \
			or (pad != null and pad.pressed and pad.button_index == JOY_BUTTON_X) \
			or (mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT):
		get_viewport().set_input_as_handled()
		_clear(action, at)


func _clear(action: StringName, at: int) -> void:
	var live: ControlProfile = _live()
	var side: PackedStringArray = ControlEdit.on_side(live, action, device)
	if at >= side.size():
		return
	_commit(ControlEdit.clear(live, action, device, at), action, at,
			"%s no longer works for %s." % [ControlsModel.binding_text(side[at]), _title(action)])


func _reset(action: StringName) -> void:
	_commit(ControlEdit.reset(_live(), profiles.store.default_profile(), action, device), action, 0,
			"%s has its standard controls again." % _title(action))


func _begin_capture(action: StringName, at: int) -> void:
	_action = action
	_place = at
	_capture.start(BindingCapture.TIMEOUT_S, device)
	_shown_hint = ""
	_prompt = ControlsModel.press_text(_live(), action, device)
	cell(action, at).text = "Press..."
	set_process(true)
	set_process_input(true)
	_say("%s Hold %s to cancel. It stops by itself after %d seconds." % [_prompt,
			ControlsModel.cancel_text(DeviceInUse.current()), int(BindingCapture.TIMEOUT_S)])


func _finish_capture() -> void:
	set_process_input(false)
	_grace_s = GRACE_S
	if _capture.state != BindingCapture.State.CAPTURED:
		_cancel_question()
		return
	var refused: String = ControlEdit.refusal(_capture.descriptor)
	var others: Array[StringName] = ControlEdit.users(_live(), _capture.descriptor, _action)
	if not refused.is_empty():
		_show_list(_action, _place)
		_say(refused)
	elif others.is_empty():
		_pressed = _capture.descriptor
		_apply_press(false)
	else:
		_ask(_capture.descriptor, others)


func _apply_press(move: bool) -> void:
	_commit(ControlEdit.put(_live(), _action, _place, _pressed, move), _action, _place,
			"%s now works for %s." % [ControlsModel.binding_text(_pressed), _title(_action)])


# Applies and saves an edit, shows the list again on the row it was made in, and says how it went.
func _commit(edit: Dictionary, action: StringName, at: int, done: String) -> void:
	var text: String = String(edit["error"])
	if edit["ok"]:
		_applying = true
		var problem: String = profiles.change(edit["profile"], persist)
		_applying = false
		text = "%s Saved as %s." % [done, ControlsModel.profile_title(profiles.active_name)] if problem.is_empty() \
				else "%s\n%s" % [done, problem]
	_show_list(action, at)
	_say(text)


func _save() -> void:
	_applying = true
	var errors: PackedStringArray = profiles.save_as(ControlsModel.clean_name(_name_edit.text))
	_applying = false
	if not errors.is_empty():
		_say("Not saved. Use another name: letters, digits, and spaces, and not the name of a profile the game came with.")
		return
	var problem: String = _keep(ControlProfilesScript.SETTING_KEY)
	_show_list(KEY_SAVE)
	_say("Saved as %s.%s" % [ControlsModel.profile_title(profiles.active_name), "" if problem.is_empty() else "\n" + problem])


# Writes one setting to the file, so the next start has it; returns what went wrong, "" when nothing did.
func _keep(key: StringName) -> String:
	if not persist or profiles.settings == null:
		return ""
	return "" if profiles.settings.keep_now(key) == OK else "The choice could not be saved: %s" % profiles.settings.get_last_error()


func _on_applied(_profile_name: String) -> void:
	if _applying or _capture.is_waiting():
		return
	match _view:
		View.LIST:
			_show_list(_focused_key(), _place)
		View.PROFILES:
			_show_profiles()


# --- Helpers -------------------------------------------------------------------------------------------------------


func _live() -> ControlProfile:
	return ControlProfile.from_input_map(profiles.active_name)


func _title(action: StringName) -> String:
	return ControlsModel.title_of(_live(), action, device)


# Which place of the action's row has the focus; -1 for its Reset.
func _focused_place(action: StringName) -> int:
	for at: int in ControlEdit.PLACES:
		if cell(action, at) == focused_option():
			return at
	return -1


func _say(text: String) -> void:
	_status = text
	info_changed.emit()


func _on_option_focused(option: Control) -> void:
	if not _silent and not _capture.is_waiting():
		_status = ""  # the player moves on
	super._on_option_focused(option)
	if _answer_help != null:
		_answer_help.text = _help.get(option, "")


## The first row of the list, under the bar.
func focus_first() -> void:
	if _view == View.LIST and _list.lines.size() > 1:
		_grab_silently(_list.lines[1][0])
	else:
		super.focus_first()


func _focused_key() -> StringName:
	return _rows.get(focused_option(), &"")


func _focus_key(key: StringName, at: int = 0) -> void:
	for line: Array in _list.lines:
		for i: int in line.size():
			if not key.is_empty() and _rows.get(line[i]) == key:
				_grab_silently(line[mini(i + at, line.size() - 1)])
				return
	focus_first()
