class_name ControlsScreen
extends MenuScreen
## A mapping page (architecture §18.31), in a `MenuFrame`: every game action in its group (`ControlHelp`), with a primary and an
## alternate control. Controls opens it twice: for the controller, with its layout row and the diagram, and for the keyboard and
## mouse, headed by the mouse's settings (`device`). A press on a control waits for the new one; a control another action has opens
## a question (move it here, use it for both, or cancel). What the row in focus does, and how to change it, stands under the list.
##
## Every change is applied at once (`ControlProfiles.change`) and kept by "Save changes", in the player's own profile in use, or by
## "Save copy as", which is the way out of a built-in one; the profile's row says there are changes, and leaving the page with some
## asks what to do with them. The question about a used control is a view of this page, so B steps back inside it (`back_step`).
## While it waits for a press (`BindingCapture`) the page swallows every pad, key and mouse-button event in `_input`, ahead of
## the GUI and of the pages' `_unhandled_input`, so the press cannot navigate or accept. In flight the same press is also the
## `pause` action, which `Main` hands to the menu a tick later through `go_back`: `back_step` refuses it for `GRACE_S` after
## the wait ends. Only the `InputAdapter.ACTIONS` are listed or changed, so the `ui_*` actions the menus use are never touched.

const ControlProfilesScript := preload("res://src/autoload/control_profiles.gd")

## After a press ended the wait, the frame is still held in place this long (see above).
const GRACE_S: float = 0.35
const KEY_LAYOUT: StringName = &"@layout"
const KEY_PROFILE: StringName = &"@profile"
const KEY_SAVE: StringName = &"@save"
const KEY_COPY: StringName = &"@copy"
const KEY_DEFAULTS: StringName = &"@defaults"
const TITLES: Dictionary[StringName, String] = {
	ControlsModel.PAD: "Controller mapping", ControlsModel.KEYS: "Keyboard and mouse mapping"}
## The settings that head the keyboard's and mouse's page; they stand on the Controls page too.
const MOUSE_SETTINGS: Array[StringName] = [&"mouse_sensitivity", &"invert_y", &"invert_look_y"]
## What the rows that are not an action are for.
const ROW_HELP: Dictionary[StringName, String] = {
	KEY_LAYOUT: "Which controller you hold, so the names on screen match the ones printed on it. Auto guesses it.",
	KEY_PROFILE: "A profile holds the controls of the controller, the keyboard, and the mouse together. Standard brings back the ones the game came with.",
	KEY_SAVE: "Keeps your changes in the profile you use.",
	KEY_COPY: "Keeps the controls you have now as a profile of your own, under a new name.",
	KEY_DEFAULTS: "Puts everything on this page back to its default. Other pages stay as they are. It asks first.",
}
const COLUMN_TITLES: Array[String] = ["Primary", "Alternate", ""]

enum View { LIST, CONFLICT }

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
var _answer_help: SymbolLabel = null  # on the question: what the answer in focus does
var _back_to: StringName = &""  # the row that opened a page over this one, and what that page said as it closed
var _news: String = ""

@onready var _heading: SymbolLabel = %Heading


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
	if has_node(^"/root/Joypads"):
		get_node(^"/root/Joypads").connect(&"changed", _on_applied.bind(""))  # another pad has other symbols
	_show_list()


func _exit_tree() -> void:
	_capture.cancel()
	if profiles != null and profiles.applied.is_connected(_on_applied):
		profiles.applied.disconnect(_on_applied)


# --- State for the frame and the tests ---------------------------------------------------------------------------


func current_view() -> View:
	return _view


func is_capturing() -> bool:
	return _capture.is_waiting()


## The wheel does not walk the rows while a press is awaited.
func takes_wheel() -> bool:
	return not _capture.is_waiting() and _grace_s <= 0.0


## The last message, in words.
func status() -> String:
	return ControlSymbols.in_menu_words(_status)


## The button of an action's control in place `at`, or null when the page does not list the action.
func cell(action: StringName, at: int) -> SymbolButton:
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
		if profiles == null or not profiles.is_unsaved():
			return false
		_ask_leave()
		return true
	sound_requested.emit(MenuFrame.SOUND_BACK)
	_cancel_question()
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
		var by: int = MappingLines.jump_for(event)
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
	_heading.say(heading)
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
	var lit: Array[StringName] = InputAdapter.ACTIONS.filter(func(action: StringName) -> bool: return action == key)
	button.focus_entered.connect(func() -> void: highlight_requested.emit(lit))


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
	_row(ControlsModel.profile_row_text(profiles.active_name, profiles.is_unsaved()), _open_profiles, KEY_PROFILE)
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


# Back, the two ways to save and the page's reset side by side at the top, on more lines where they do not fit.
func _add_bar() -> void:
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override(&"h_separation", MenuRow.PART_GAP)
	bar.add_theme_constant_override(&"v_separation", MenuRow.PART_GAP)
	add_child(bar)
	var buttons: Dictionary[Button, StringName] = {
		add_back_option(): &"",
		add_option("Save changes", _save_changes, profiles.can_save_active()): KEY_SAVE,
		add_option("Save copy as...", _open_save_as): KEY_COPY,
		add_option("Reset %s to defaults" % title, _ask_reset): KEY_DEFAULTS}
	var line: Array[Control] = []
	for button: Button in buttons:
		button.reparent(bar, false)
		_adopt(button, buttons[button])
		if not button.disabled:
			line.append(button)
	BackArrow.put_on(line[0] as Button)
	_list.lines.append(line)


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
		var button: SymbolButton = add_control_option(_begin_capture.bind(action, at))
		ControlsModel.show_place(button, live, action, device, at)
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
	return _list.first_column()


func at_end(by: int) -> bool:
	return _list.at_end(focused_option(), by) if _view == View.LIST else super.at_end(by)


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
	if persist and profiles.settings.keep_now(&"pad_layout") != OK:
		_say("The choice could not be saved: %s" % profiles.settings.get_last_error())


func _layout_setting() -> StringName:
	return StringName(String(profiles.settings.get_value(&"pad_layout"))) if profiles.settings != null else PadLayout.AUTO


func _detected_layout() -> StringName:
	var joypads: Node = get_node_or_null(^"/root/Joypads")
	return joypads.detected_layout() if joypads != null and joypads.has_method(&"detected_layout") else PadLayout.XBOX_360


func _open_profiles() -> void:
	var page := ProfileListScreen.new()
	page.profiles = profiles
	page.persist = persist
	page.picked.connect(func(news: String) -> void: _news = news)
	_open(page, KEY_PROFILE)


func _open_save_as() -> void:
	var page := ProfileNameScreen.new()
	page.profiles = profiles
	page.persist = persist
	page.saved.connect(func(news: String) -> void:
		_news = news
		_back_to = KEY_PROFILE)
	_open(page, KEY_COPY)


# Opens a page over this one, which comes back with the focus on `back_to` and tells the page's news.
func _open(page: MenuScreen, back_to: StringName) -> void:
	_say("")
	_news = ""
	_back_to = back_to
	push_requested.emit(page)


## A page over this one closed: it may have changed the profile or its controls.
func restore_focus() -> void:
	if profiles == null or _view != View.LIST:
		super.restore_focus()
		return
	_show_list(_back_to)
	_say(_news)
	_news = ""


# Leaving with changes that are not saved: keep them, drop them, or stay.
func _ask_leave() -> void:
	var ask: ChoiceListScreen = MappingQuestions.leave(profiles)
	ask.chosen.connect(func(id: StringName) -> void:
		ask.back_requested.emit()
		if id != MappingQuestions.STAY:
			_leave(id == MappingQuestions.SAVE))
	_open(ask, _focused_key())


func _leave(save: bool) -> void:
	var problem: String = MappingQuestions.settle(profiles, save, persist)
	_say(problem)
	if problem.is_empty():
		back_requested.emit()


# The control just pressed belongs to other actions already: move it, share it, or leave everything as it was.
func _ask(descriptor: String, others: Array[StringName]) -> void:
	_pressed = descriptor
	var named: String = ControlsModel.binding_mark(descriptor)
	var theirs: String = ControlsModel.titles_of(_live(), others, device)
	var mine: String = _title(_action)
	_say("")
	_begin_view(View.CONFLICT, "%s is already used for %s" % [named, theirs])
	_help[_row("Move here", _apply_press.bind(true))] = "%s works for %s and no longer for %s." % [named, mine, theirs]
	_help[_row("Use for both", _apply_press.bind(false))] = "%s works for %s and for %s at the same time." % [named, mine, theirs]
	_help[_row("Cancel", _cancel_question)] = "Nothing changes."
	_answer_help = SymbolLabel.new()
	add_child(_answer_help)
	focus_first()


func _cancel_question() -> void:
	_show_list(_action, _place)
	_say("Nothing changed.")


# --- Changes -------------------------------------------------------------------------------------------------------


func _save_changes() -> void:
	var problem: String = MappingQuestions.settle(profiles, true, persist)
	_show_list(KEY_PROFILE)
	_say("Saved in %s." % ControlsModel.profile_title(profiles.active_name) if problem.is_empty() else problem)


# Nothing but this page's own rows goes back, and it asks first.
func _ask_reset() -> void:
	var ask: ConfirmScreen = MappingQuestions.reset(title, device)
	ask.confirmed.connect(func() -> void:
		ask.back_requested.emit()
		_reset_page())
	_open(ask, KEY_DEFAULTS)


func _reset_page() -> void:
	if _mouse != null:
		_mouse.reset_listed()
	elif profiles.settings != null:
		profiles.settings.change_to_default(&"pad_layout")
	_commit(ControlEdit.reset_side(_live(), profiles.store.default_profile(), device), KEY_DEFAULTS, 0,
			"The %s has its defaults again." % title.to_lower())


# Delete, the pad's left face button or a right click on a control takes it away.
func _on_cell_input(event: InputEvent, action: StringName, at: int) -> void:
	if ControlEdit.asks_clear(event):
		get_viewport().set_input_as_handled()
		_clear(action, at)


func _clear(action: StringName, at: int) -> void:
	var live: ControlProfile = _live()
	var side: PackedStringArray = ControlEdit.on_side(live, action, device)
	if at >= side.size():
		return
	_commit(ControlEdit.clear(live, action, device, at), action, at,
			"%s no longer works for %s." % [ControlsModel.binding_mark(side[at]), _title(action)])


func _reset(action: StringName) -> void:
	_commit(ControlEdit.reset(_live(), profiles.store.default_profile(), action, device), action, 0,
			"%s has its standard controls again." % _title(action))


func _begin_capture(action: StringName, at: int) -> void:
	_action = action
	_place = at
	_capture.start(BindingCapture.TIMEOUT_S, device)
	_shown_hint = ""
	_prompt = ControlsModel.press_text(_live(), action, device)
	cell(action, at).show_words("Press...")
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
			"%s now works for %s." % [ControlsModel.binding_mark(_pressed), _title(_action)])


# Applies an edit, shows the list again on the row it was made in, and says how it went.
func _commit(edit: Dictionary, focus_key: StringName, at: int, done: String) -> void:
	var text: String = String(edit["error"])
	if edit["ok"]:
		_applying = true
		var problem: String = profiles.change(edit["profile"])
		_applying = false
		text = problem if not problem.is_empty() else "%s Not saved yet." % done if profiles.is_unsaved() else done
	_show_list(focus_key, at)
	_say(text)


func _on_applied(_profile_name: String) -> void:
	if not _applying and not _capture.is_waiting() and _view == View.LIST and is_visible_in_tree():
		_show_list(_focused_key(), _place)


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
		_answer_help.say(_help.get(option, ""))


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
