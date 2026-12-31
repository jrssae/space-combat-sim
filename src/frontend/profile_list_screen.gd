class_name ProfileListScreen
extends MenuScreen
## The control profiles (architecture §18.31), opened from a mapping page's profile row: a press on one uses it, and the player's own
## have a Delete beside them, which asks first. Using another one drops unsaved changes, so that asks too. The page closes once a
## profile was picked; `picked` says what happened, for the mapping page to show.

signal picked(news: String)

const ControlProfilesScript := preload("res://src/autoload/control_profiles.gd")

var profiles: ControlProfilesScript = null
## Keep the profile in use for the next start (writes the settings file).
var persist: bool = true

var _list := MappingLines.new()
var _entries: Dictionary[Control, Dictionary] = {}  # a profile's button -> its entry in the store
var _deletes: Dictionary[Control, String] = {}  # a Delete -> the profile it is for
var _status: String = ""


func _init() -> void:
	title = "Choose a profile"
	show_pad = false
	show_right = false
	wide = true


func _ready() -> void:
	_build(profiles.active_name)


## The button that uses the profile `profile_name`, or null.
func button_of(profile_name: String) -> Button:
	for button: Control in _entries:
		if _entries[button]["name"] == profile_name:
			return button as Button
	return null


## The button that deletes it; null for one that came with the game.
func delete_button(profile_name: String) -> Button:
	return _deletes.find_key(profile_name) as Button


## Under the list: what was just done, or what the button in focus is for.
func info() -> Dictionary:
	var option: Control = focused_option()
	var text: String = _status
	if text.is_empty() and _entries.has(option):
		text = ControlsModel.profile_entry_help(_entries[option])
	elif text.is_empty() and _deletes.has(option):
		text = "Deletes %s. It asks first." % ControlsModel.profile_title(_deletes[option])
	return ObjectivesModel.briefing("", text) if not text.is_empty() else {}


func focus_column() -> Array[Control]:
	return _list.first_column()


func link_rows() -> void:
	_list.link()


func at_end(by: int) -> bool:
	return _list.at_end(focused_option(), by)


func _build(focus_name: String) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_list.clear()
	_entries.clear()
	_deletes.clear()
	for entry: Dictionary in profiles.store.entries():
		_add_profile(entry)
	_list.lines.append([add_back_option()])
	link_rows()
	var first: Button = button_of(focus_name)
	if first != null:
		_grab_silently(first)
	else:
		focus_first()


func _add_profile(entry: Dictionary) -> void:
	var profile_name: String = entry["name"]
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", MenuRow.PART_GAP)
	add_child(line)
	var use_it: Button = add_option(ControlsModel.profile_entry_text(entry, profiles.active_name), _pick.bind(profile_name))
	use_it.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	use_it.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	use_it.reparent(line, false)
	_entries[use_it] = entry
	var buttons: Array[Control] = [use_it]
	if not entry["builtin"]:
		var delete: Button = add_option("Delete", _ask_delete.bind(profile_name))
		delete.reparent(line, false)
		_deletes[delete] = profile_name
		buttons.append(delete)
	_list.lines.append(buttons)


func _pick(profile_name: String) -> void:
	if not profiles.is_unsaved():
		_use(profile_name)
		return
	var ask := ConfirmScreen.new()
	ask.setup_confirm("Drop your changes?", "The changes you made to %s are not saved." % ControlsModel.profile_title(profiles.active_name))
	ask.confirmed.connect(func() -> void:
		ask.back_requested.emit()
		_use(profile_name))
	push_requested.emit(ask)


func _use(profile_name: String) -> void:
	var outcome: Dictionary = profiles.use(profile_name)
	if not outcome["ok"]:
		_say("%s cannot be used." % ControlsModel.profile_title(profile_name))
		return
	picked.emit(_with_problem("You now use %s." % ControlsModel.profile_title(profile_name)))
	back_requested.emit()


func _ask_delete(profile_name: String) -> void:
	var named: String = ControlsModel.profile_title(profile_name)
	var detail: String = "It cannot be brought back."
	if profile_name == profiles.active_name:
		detail = "You use it now: %s takes its place. %s" % [ControlsModel.profile_title(ControlProfile.DEFAULT_NAME), detail]
	var ask := ConfirmScreen.new()
	ask.setup_confirm("Delete %s?" % named, detail)
	ask.confirmed.connect(func() -> void:
		ask.back_requested.emit()
		_delete(profile_name))
	push_requested.emit(ask)


func _delete(profile_name: String) -> void:
	var problem: String = profiles.remove(profile_name)
	_build(profiles.active_name)
	var named: String = ControlsModel.profile_title(profile_name)
	_say(_with_problem("%s is deleted." % named) if problem.is_empty() else "%s could not be deleted: %s" % [named, problem])


# Writes the choice for the next start; `done`, or `done` with what went wrong.
func _with_problem(done: String) -> String:
	var problem: String = profiles.keep_choice() if persist else ""
	return done if problem.is_empty() else "%s\n%s" % [done, problem]


func _say(text: String) -> void:
	_status = text
	info_changed.emit()


func _on_option_focused(option: Control) -> void:
	if not _silent:
		_status = ""  # the player moves on
	super._on_option_focused(option)
