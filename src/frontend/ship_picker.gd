class_name ShipPicker
extends RefCounted
## The ship choice the Free flight page and the pause menu's Change ship page share (M10-T98, Q116): a `Ship: <name>` row that
## steps to the next ship in `FreeFlightShips` on each press, and the right panel's content for the chosen ship: its name, its
## turning wireframe (`ShipWireView`) and the page's text below.
##
## The page owns the picker and calls `release` when it goes, since the wireframe lives in the frame's panel, not in the page.

## The ship chosen on the row.
var type: StringName = &""
## The Free flight page keeps each press in the setting; the Change ship page keeps it only on Confirm.
var keeps_setting: bool = false
var view: ShipWireView = null

var _page: MenuScreen = null
var _button: Button = null


func _init(start: StringName, p_keeps_setting: bool = false) -> void:
	type = FreeFlightShips.resolve(start)
	keeps_setting = p_keeps_setting


## Adds the row to `page` at its end.
func add_row(page: MenuScreen) -> Button:
	_page = page
	_button = page.add_option(row_text(), cycle)
	return _button


## The row's press: the next ship, shown at once in the row and the panel.
func cycle() -> void:
	type = FreeFlightShips.next(type)
	if keeps_setting:
		Settings.set_value(FreeFlightShips.SETTING, String(type))
	if _button != null and is_instance_valid(_button):
		_button.text = row_text()
	if view != null and is_instance_valid(view):
		view.show_type(type)
	if _page != null and is_instance_valid(_page):
		_page.info_changed.emit()


func row_text() -> String:
	return "Ship: %s" % FreeFlightShips.display_name(type)


## The right panel: the ship's name, its wireframe, then `text` a paragraph a line (`ObjectivesModel.briefing`'s shape, with
## a `view` line the panel shows as the control itself).
func panel(text: String) -> Dictionary:
	if view == null or not is_instance_valid(view):
		view = ShipWireView.new()
		view.show_type(type)
	var content: Dictionary = ObjectivesModel.briefing(FreeFlightShips.display_name(type), text)
	(content["lines"] as Array).insert(1, {"text": "", "view": view})
	return content


## Frees the wireframe; the page calls it as it goes.
func release() -> void:
	if view != null and is_instance_valid(view):
		view.queue_free()
	view = null
