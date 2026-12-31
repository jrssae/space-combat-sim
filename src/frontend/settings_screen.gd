class_name SettingsScreen
extends MenuScreen
## The settings page (architecture §18, D57, AC3), opened from the pause menu and the front end inside the `MenuFrame`.
## It is built from `SettingsSchema` through `SettingsMenuModel`: a heading per category, then a switch, a slider or an option
## list per entry; nothing is written here per setting. Entries the schema marks `menu: false` do not appear. A group with pages
## of its own (Controls: the two mapping pages) lists them first, as rows that open them.
##
## The pad: D-pad up and down walk the rows, left and right change the value in the row, A flips a switch, opens an option
## list and confirms in it, and presses Back at the top left or the reset at the top right; B goes back. A change applies at once, so
## a volume is heard while it moves, and is written to the settings file by itself (`Settings.change`). The reset asks first, then
## puts every setting listed here back to its default.

const SettingsScript := preload("res://src/autoload/settings.gd")
const NAME_MIN_WIDTH: float = 150.0
const SLIDER_WIDTH: float = 190.0
const VALUE_WIDTH: float = 96.0  # with the default text
const LIST_ARROW_ROOM: float = 8.0  # between a choice and its list's arrow
## A heading under other rows is this tall, its text at the bottom, so it stands clear of the row above it.
const HEADING_HEIGHT: float = 48.0
const ACTIONS: Array[Dictionary] = [
	{"id": &"back", "text": "Back", "help": "Leave this page. Every change is saved as you make it."},
	{"id": &"defaults", "text": "Reset %s to defaults", "help": "Put every setting on this page back to its default. Other pages stay as they are. It asks first."},
]
## The button of the bar one press up from the first row, and one down from the last.
const ENTRY_ACTION: StringName = &"back"
## A slider whose value moves the page itself: the mouse shows the number while it drags, and lets go to apply it.
const APPLIED_ON_RELEASE: Array[StringName] = [MenuText.SETTING]
## At least this much lies between Back and the reset, so neither is pressed for the other.
const BAR_GAP: float = 96.0

## The settings to edit: the `Settings` autoload, unless a test hands in a scratch one before the page is shown.
var settings: SettingsScript = null
var model := SettingsMenuModel.new()
## The settings group this page edits (`SettingsSchema.GROUPS`), set before the page is shown. Empty: every setting on one page.
var group: StringName = &""
## These settings alone and no buttons: the rows are a part of another page. Set before the page is shown. Empty: a page.
var part_of: Array[StringName] = []

var _controls: Dictionary = {}  # key -> the Control the pad focuses (CheckButton, HSlider or OptionButton)
var _names: Dictionary = {}  # key -> its Label
var _values: Dictionary = {}  # key -> the Label that reads a slider's value
var _actions: Dictionary = {}  # action id -> Button
var _pages: Dictionary = {}  # id of a page the group links to -> its Button
var _help: Dictionary = {}  # focusable Control of the bar or a page -> right-panel content
var _rows_of: Dictionary[StringName, MenuRow] = {}  # key -> its line
var _status: Label = null
var _refreshing: bool = false
var _fields: Dictionary[StringName, Control] = {}  # key -> the box in the column with its control, and a slider's value
var _beside: float = 0.0  # as a part of another page: how wide that page's own controls are, from the same column on
var _dragged: StringName = &""  # the setting of `APPLIED_ON_RELEASE` whose slider the mouse holds


func _init() -> void:
	title = "Settings"


func _ready() -> void:
	show_pad = false  # the diagram has nothing to say here; the controller's mapping page keeps it
	_apply_group()
	if settings == null:
		settings = get_node_or_null(^"/root/Settings") as SettingsScript
	if settings == null:
		push_error("SettingsScreen: no Settings to edit")
		return
	_build()
	settings.changed.connect(_on_setting_changed)
	refresh_all()
	_size_column()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_size_column()  # the text has another size


func _exit_tree() -> void:
	if settings != null and settings.changed.is_connected(_on_setting_changed):
		settings.changed.disconnect(_on_setting_changed)
		settings.flush()


# Titles the page and narrows the model to the group's categories.
func _apply_group() -> void:
	for entry: Dictionary in SettingsSchema.GROUPS:
		if entry["id"] == group:
			title = String(entry["title"])
	var categories: Array[StringName] = SettingsSchema.categories_of_group(group)
	model = SettingsMenuModel.new(null, categories)


# --- What the pad and the tests see ---------------------------------------------------------------------------------


## The keys on the page, in the order the pad walks them.
func listed_keys() -> Array[StringName]:
	return model.visible_keys() if part_of.is_empty() else part_of


## The control that shows `key`, or null when the page does not list it.
func control_of(key: StringName) -> Control:
	return _controls.get(key)


func action_button(id: StringName) -> Button:
	return _actions.get(id)


## The row that opens the group's page `id`, or null when the group has no such page.
func page_button(id: StringName) -> Button:
	return _pages.get(id)


## The setting whose row has the focus, or "" when the focus is on one of the buttons.
func focused_key() -> StringName:
	var holder: Control = focused_option()
	for key: StringName in _controls:
		if _controls[key] == holder:
			return key
	return &""


## What the line under the buttons says.
func status() -> String:
	return _status.text if _status != null else ""


## The row's name as shown.
func row_text(key: StringName) -> String:
	return (_names[key] as Label).text if _names.has(key) else ""


## The text a slider shows next to it, or a switch or list shows on it.
func value_text(key: StringName) -> String:
	var control: Control = _controls.get(key)
	if control is HSlider:
		return (_values[key] as Label).text
	if control is OptionButton:
		return (control as OptionButton).text
	return (control as Button).text if control != null else ""


## The right panel shows what the focused setting is for, or what the focused button does.
func info() -> Dictionary:
	var key: StringName = focused_key()
	if key.is_empty():
		return _help.get(focused_option(), {})
	var text: String = model.help_text(key, SettingsHelp.blocked_by(key, settings.get_value))
	return _panel(settings.schema.label_of(key), ControlSymbols.resolve(text, DeviceInUse.current()))


## What the setting in focus does, in its help's first words, where there is little room.
func short_help() -> String:
	return ControlSymbols.resolve(model.help_text(focused_key()), DeviceInUse.current()).get_slice("\n", 0)


## The first row takes the focus, so the pad's first press already acts on it; Back is one press up.
func focus_first() -> void:
	var rows: Array[Control] = _rows()
	var first: Control = rows[0] if not rows.is_empty() else null
	if first != null:
		_grab_silently(first)
	else:
		super.focus_first()


## Back from a page opened over this one, which may have changed a setting: the values are read again.
func restore_focus() -> void:
	if settings != null:
		refresh_all()
	super.restore_focus()


# --- Building --------------------------------------------------------------------------------------------------------


func _build() -> void:
	if not part_of.is_empty():
		for key: StringName in part_of:
			_add_row(model.row(key))
		return
	var bar := HBoxContainer.new()
	add_child(bar)
	for entry: Dictionary in ACTIONS:
		if bar.get_child_count() > 0:
			var gap := Control.new()
			gap.custom_minimum_size.x = BAR_GAP
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.add_child(gap)
		_add_action(bar, entry)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_add_pages()
	var sections: Array[Dictionary] = model.sections()
	for section: Dictionary in sections:
		if sections.size() > 1 or not _pages.is_empty():  # one section alone has the page's own title
			_add_heading(String(section["title"]))
		for row: Dictionary in section["rows"]:
			_add_row(row)
	_link_focus()


# The rows that open the group's own pages, above its settings.
func _add_pages() -> void:
	var pages: Array[Dictionary] = SettingsSchema.pages_of_group(group)
	if pages.is_empty():
		return
	_add_heading("Mapping")
	for page: Dictionary in pages:
		var id: StringName = page["id"]
		var button: Button = add_option("%s..." % page["title"], func() -> void: push_requested.emit(MenuScreens.mapping(id)))
		_pages[id] = button
		_help[button] = _panel(String(page["title"]), String(page["help"]))


func _add_heading(text: String) -> void:
	var heading := Label.new()
	heading.text = text.to_upper()
	heading.theme_type_variation = &"Heading"
	if get_child(get_child_count() - 1) != _status:  # the first has the status line's room above it
		heading.custom_minimum_size.y = HEADING_HEIGHT
		heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(heading)


# One column of controls, all as wide as a slider and its value in the text's size, or up to the longest choice of a list as far as the
# names leave room (half the line). A choice still too long for that wraps.
func _size_column() -> void:
	var value: float = ceilf(MenuText.scaled(VALUE_WIDTH))
	var least: float = SLIDER_WIDTH + MenuRow.PART_GAP + value
	var most: float = least
	for key: StringName in _controls:
		if _controls[key] is OptionButton:
			most = maxf(most, _longest_choice(_controls[key] as OptionButton))
	for key: StringName in _fields:
		_fields[key].custom_minimum_size.x = least
		_fields[key].custom_maximum_size.x = most
		if _values.has(key):
			(_values[key] as Label).custom_minimum_size.x = value
		if not part_of.is_empty():
			(_names[key] as Label).get_parent_control().custom_maximum_size.x = MappingLines.name_width()
			(_fields[key].get_parent().get_child(-1) as Control).custom_minimum_size.x = maxf(_beside - least - MenuRow.PART_GAP, 0.0)


# How wide `list` is with its longest choice on one line.
func _longest_choice(list: OptionButton) -> float:
	var text: float = 0.0
	for i: int in list.item_count:
		text = maxf(text, list.get_theme_font(&"font").get_string_size(list.get_item_text(i), HORIZONTAL_ALIGNMENT_LEFT, -1, list.get_theme_font_size(&"font_size")).x)
	return ceilf(text + list.get_theme_stylebox(&"normal").get_minimum_size().x + list.get_theme_icon(&"arrow").get_width()
			+ list.get_theme_constant(&"arrow_margin") + list.get_theme_constant(&"h_separation") + LIST_ARROW_ROOM)


## On another page: its own controls take `width` from the column on that these settings' stand in too.
func line_up(width: float) -> void:
	_beside = width
	_size_column()


func _add_action(bar: HBoxContainer, entry: Dictionary) -> void:
	var button := Button.new()
	button.text = _action_text(entry)
	var id: StringName = entry["id"]
	button.pressed.connect(func() -> void:
		sound_requested.emit(SOUND_ACCEPT)
		_run_action(id))
	button.focus_entered.connect(_on_option_focused.bind(button))
	focus_on_motion(button, button)
	bar.add_child(button)
	if id == &"back":
		BackArrow.put_on(button)
	_actions[id] = button
	_help[button] = _panel(button.text, String(entry["help"]))


# The reset names its page.
func _action_text(entry: Dictionary) -> String:
	var text: String = entry["text"]
	return text % ("all settings" if group.is_empty() else title) if text.contains("%s") else text


func _add_row(row: Dictionary) -> void:
	var key: StringName = row["key"]
	var menu_row := MenuRow.new()
	var line: HBoxContainer = menu_row.line
	var name_label := Label.new()
	name_label.custom_minimum_size.x = NAME_MIN_WIDTH
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(MenuRow.held(name_label))
	_names[key] = name_label
	var parts := HBoxContainer.new()
	parts.add_theme_constant_override(&"separation", MenuRow.PART_GAP)
	parts.mouse_filter = Control.MOUSE_FILTER_PASS
	var field: Control = MenuRow.held(parts)
	field.mouse_filter = Control.MOUSE_FILTER_PASS
	line.add_child(field)
	_fields[key] = field
	var control: Control
	match row["kind"]:
		SettingsMenuModel.KIND_TOGGLE:
			control = _make_toggle(key, parts)
		SettingsMenuModel.KIND_SLIDER:
			control = _make_slider(key, row, parts)
		_:
			control = _make_choice(key, parts)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not part_of.is_empty():
		line.add_child(Control.new())  # the rest of the other page's controls (`line_up`)
	control.gui_input.connect(_on_control_input.bind(key))
	control.focus_entered.connect(_on_option_focused.bind(control))
	_controls[key] = control
	focus_on_motion(control, control)
	menu_row.watch(control)
	_rows_of[key] = menu_row
	add_child(menu_row)


func _make_toggle(key: StringName, parts: HBoxContainer) -> Control:
	var check := CheckButton.new()
	check.toggled.connect(func(on: bool) -> void:
		if not _refreshing:
			sound_requested.emit(SOUND_ACCEPT)
			_commit(key, on))
	parts.add_child(check)
	return check


func _make_slider(key: StringName, row: Dictionary, parts: HBoxContainer) -> Control:
	var slider := HSlider.new()
	slider.min_value = float(row["min"])
	slider.max_value = float(row["max"])
	slider.step = float(row["step"])
	slider.exp_edit = bool(row["exp"])
	slider.scrollable = false  # the wheel scrolls the list, it does not move a setting
	slider.custom_minimum_size.x = SLIDER_WIDTH
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(value: float) -> void:
		if _dragged == key:
			(_values[key] as Label).text = model.format_value(key, _clean(key, value))
		elif not _refreshing:  # the mouse; the pad steps through `_nudge`
			_commit(key, _clean(key, value)))
	if APPLIED_ON_RELEASE.has(key):
		slider.drag_started.connect(func() -> void: _dragged = key)
		slider.drag_ended.connect(func(_changed: bool) -> void:
			_dragged = &""
			_commit(key, _clean(key, slider.value)))
	parts.add_child(slider)
	var value_label := Label.new()
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parts.add_child(value_label)
	_values[key] = value_label
	return slider


func _make_choice(key: StringName, parts: HBoxContainer) -> Control:
	var list := OptionButton.new()
	list.fit_to_longest_item = false  # the column has one width for all
	list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fill_choices(list, key)
	MenuScreen.wheel_steps(list.get_popup())
	list.item_selected.connect(func(index: int) -> void:
		if not _refreshing:
			sound_requested.emit(SOUND_ACCEPT)
			_commit(key, StringName(list.get_item_metadata(index))))
	parts.add_child(list)
	return list


# The choices the player has now, each with its id.
func _fill_choices(list: OptionButton, key: StringName) -> void:
	list.clear()
	for choice: StringName in model.choices_of(key, settings.get_value(key)):
		list.add_item(model.format_value(key, choice))
		list.set_item_metadata(-1, choice)


# Up and down walk the rows in the order they are listed whatever the layout, wrapping at the ends (`link_rows`); the buttons
# are one row above the first, and left and right walk them.
func _link_focus() -> void:
	var bar: Array[Button] = _bar()
	for i: int in bar.size():
		var button: Button = bar[i]
		button.focus_neighbor_left = button.get_path_to(bar[maxi(i - 1, 0)])
		button.focus_neighbor_right = button.get_path_to(bar[mini(i + 1, bar.size() - 1)])
	link_rows()


## The bar's Back, then every listed row.
func focus_column() -> Array[Control]:
	var out: Array[Control] = []
	if part_of.is_empty():
		out.append(_actions[ENTRY_ACTION])
	out.append_array(_rows())
	return out


# The rows under the bar in the order shown: the group's pages, then its settings.
func _rows() -> Array[Control]:
	var out: Array[Control] = []
	out.assign(_pages.values())
	for key: StringName in listed_keys():
		out.append(_controls[key])
	return out


## The bar's other button leaves it as Back does.
func focus_alike() -> Dictionary:
	var out: Dictionary = {}
	if not part_of.is_empty():
		return out
	for button: Button in _bar():
		if button != _actions[ENTRY_ACTION]:
			out[button] = 0
	return out


func _bar() -> Array[Button]:
	var bar: Array[Button] = []
	for entry: Dictionary in ACTIONS:
		bar.append(_actions[entry["id"]])
	return bar


# --- Changing --------------------------------------------------------------------------------------------------------


## Puts every row on what `Settings` holds now.
func refresh_all() -> void:
	for key: StringName in _controls:
		_refresh(key)
	_set_status("")


func _refresh(key: StringName) -> void:
	var control: Control = _controls.get(key)
	if control == null:
		return
	var value: Variant = settings.get_value(key)
	_refreshing = true
	if control is CheckButton:
		(control as CheckButton).set_pressed_no_signal(bool(value))
		(control as CheckButton).text = model.format_value(key, value)
	elif control is HSlider:
		(control as HSlider).set_value_no_signal(float(value))
		(_values[key] as Label).text = model.format_value(key, value)
	elif control is OptionButton:
		var list := control as OptionButton
		var choices: Array = model.choices_of(key, value)
		if choices.size() != list.item_count:
			_fill_choices(list, key)
		list.select(choices.find(StringName(value)))
	_refreshing = false
	(_names[key] as Label).text = settings.schema.label_of(key)
	for other: StringName in _rows_of:  # one that depends on this may work now, or no longer
		_rows_of[other].set_dim(not SettingsHelp.blocked_by(other, settings.get_value).is_empty())


# One D-pad press on a row.
func _nudge(key: StringName, direction: int) -> void:
	var current: Variant = settings.get_value(key)
	var next: Variant = model.next_value(key, current, direction)
	if next == current:
		return
	sound_requested.emit(SOUND_MOVE)
	_commit(key, next)


# Every change the player makes goes through here: Settings checks it, applies it and keeps it.
func _commit(key: StringName, value: Variant) -> void:
	if settings.change(key, value) != OK:
		_set_status(settings.get_last_error())
	else:
		_set_status("")
	_refresh(key)
	info_changed.emit()


func _on_control_input(event: InputEvent, key: StringName) -> void:
	var direction: int = 0
	if event.is_action_pressed(&"ui_left", true):
		direction = -1
	elif event.is_action_pressed(&"ui_right", true):
		direction = 1
	if direction == 0:
		return
	(_controls[key] as Control).accept_event()
	_nudge(key, direction)


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	_refresh(key)


func _run_action(id: StringName) -> void:
	match id:
		&"defaults":
			_ask_reset()
		&"back":
			back_requested.emit()


# The reset is written at once and nothing brings the old values back, so it asks first; the question starts on No.
func _ask_reset() -> void:
	var confirm := ConfirmScreen.new()
	confirm.setup_confirm("Reset %s to defaults?" % ("all settings" if group.is_empty() else title), "Only the settings on this page change.")
	confirm.confirmed.connect(func() -> void:
		confirm.back_requested.emit()
		reset_listed())
	push_requested.emit(confirm)


## Puts the settings listed here back to their defaults, and no other.
func reset_listed() -> void:
	for key: StringName in listed_keys():
		settings.change_to_default(key)
		for other: StringName in settings.schema.reset_with(key):
			settings.change_to_default(other)
	refresh_all()
	_set_status("Settings are back to their defaults.")


# The line under the buttons: what the reset just did, or why a value was refused.
func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


# A value from a slider with the float noise taken off, as a whole number for an int setting.
func _clean(key: StringName, value: float) -> Variant:
	var entry: Dictionary = settings.schema.get_entry(key)
	var clean: float = clampf(snappedf(value, 1e-9), float(entry["min"]), float(entry["max"]))
	return roundi(clean) if settings.schema.get_type(key) == TYPE_INT else clean


func _panel(heading: String, text: String) -> Dictionary:
	return ObjectivesModel.briefing(heading, text, "SETTING")
