class_name ProfileNameScreen
extends MenuScreen
## "Save copy as" of a mapping page: the controls there are now, under a new name. A name that cannot be used turns the field's
## outline red with the reason under it, from the first letter that is wrong until the name is right again.

signal saved(news: String)

const ControlProfilesScript := preload("res://src/autoload/control_profiles.gd")
const WRONG_FIELD: StringName = &"WrongField"  # the theme's

var profiles: ControlProfilesScript = null
## Keep the new profile for the next start (writes the settings file).
var persist: bool = true

var _edit: LineEdit = null
var _why: Label = null
var _save_button: Button = null


func _init() -> void:
	title = "Save copy as"
	show_pad = false
	show_right = false
	wide = true


func _ready() -> void:
	_edit = LineEdit.new()
	_edit.placeholder_text = "Name"
	_edit.text = ControlsModel.profile_title(profiles.store.free_name())
	_edit.text_changed.connect(func(_text: String) -> void: _check())
	_edit.text_submitted.connect(func(_text: String) -> void: _save())
	_edit.focus_entered.connect(_on_option_focused.bind(_edit))
	_edit.gui_input.connect(_leave_by_arrow)
	add_child(_edit)
	_why = Label.new()
	_why.theme_type_variation = &"Warning"
	_why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_why.visible = false
	add_child(_why)
	_save_button = add_option("Save", _save)
	add_back_option()


func name_edit() -> LineEdit:
	return _edit


## Why the name cannot be used, as it stands under the field, or "".
func problem() -> String:
	return _why.text if _why.visible else ""


## The pad's A saves under the suggested name; the keyboard can edit it first.
func focus_first() -> void:
	_grab_silently(_save_button)


func info() -> Dictionary:
	return ObjectivesModel.briefing("", "Keeps the controls you have now as a profile of your own, and uses it from now on.")


# The field keeps the up and down keys for itself while it is edited; here they walk the page as on every row.
func _leave_by_arrow(event: InputEvent) -> void:
	var by: int = -1 if event.is_action_pressed(&"ui_up") else (1 if event.is_action_pressed(&"ui_down") else 0)
	if by != 0:
		_edit.accept_event()
		var column: Array[Control] = focus_column()
		column[ListWrap.move(column.find(_edit), by, column.size())].grab_focus()


func _check() -> bool:
	var why: String = ControlsModel.name_problem(_edit.text, profiles.store.entries())
	_show_problem(why)
	return why.is_empty()


func _show_problem(why: String) -> void:
	_why.text = why
	_why.visible = not why.is_empty()
	_edit.theme_type_variation = WRONG_FIELD if _why.visible else &""


func _save() -> void:
	if not _check():
		_edit.grab_focus()
		return
	var errors: PackedStringArray = profiles.save_as(ControlsModel.clean_name(_edit.text))
	if not errors.is_empty():
		_show_problem("Not saved: %s" % errors[0])
		return
	var problem_after: String = profiles.keep_choice() if persist else ""
	saved.emit("Saved as %s.%s" % [ControlsModel.profile_title(profiles.active_name),
			"" if problem_after.is_empty() else "\n" + problem_after])
	back_requested.emit()
