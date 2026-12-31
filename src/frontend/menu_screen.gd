class_name MenuScreen
extends VBoxContainer
## One page of a menu (architecture §18, D57): a column of options the D-pad and left stick walk through (Godot's `ui_*`
## focus), A accepts and B (or Esc) asks to go back. Menus are UI, so they use `ui_*` and never the game's actions. The walk
## wraps (Q177): down from the last option is the first and up from the first the last (`link_rows`); the frame turns the
## mouse wheel into the same steps, but the wheel stops at both ends (`at_end`).
##
## A page never plays sound or changes screens itself: it asks. `sound_requested` for the move/accept sounds, `back_requested`
## for B, `info_changed` when the frame's right panel may need new content, and `highlight_requested` when the diagram should
## light the buttons of some actions. The `MenuFrame` that holds the page answers.

signal back_requested
signal sound_requested(sound: StringName)
signal info_changed
signal highlight_requested(actions: Array[StringName])
## The page opens another one over itself (the settings list opening a group); the frame pushes it.
signal push_requested(page: MenuScreen)

const SOUND_MOVE: StringName = &"ui_move"
const SOUND_ACCEPT: StringName = &"ui_accept"

## Shown above the options.
var title: String = ""
## The pause menu sets this: there Esc is the `pause` action, which `Main` hands to the menu as one edge, so the page must
## not also act on the key or one press would go back twice.
var cancel_ignores_keys: bool = false
## Whether the frame shows the controller diagram and the right panel while this page is up. Without the right panel the
## page's `info()` shows under its list instead (the start screen's slim layout).
var show_pad: bool = true
var show_right: bool = true
## The frame sizes its boxes to what this page shows instead of filling the window (M7-T31). Settings pages leave it off.
var compact: bool = false
## A compact page's right box takes all the width left of the options box (a description) instead of the fixed objectives width.
var wide_right: bool = false
## The page has the window to itself, to be read: one box in the middle, no wider than its lines read well and as tall as what it
## shows. In a low window its own middle (`text_area`) scrolls.
var full_page: bool = false
## The list takes the whole width, with the page's text (`info`) under it in room of its own; it needs `show_right` off.
var wide: bool = false
## The page shows its title itself, so the frame does not.
var own_title: bool = false
## The title's color, or transparent for the theme's.
var title_color: Color = Color.TRANSPARENT

var _to_reveal: Array[int] = [0, 0]  # ids of what `reveal` was asked for, until the next frame
var _last_focus: Control = null
var _silent: bool = false


## Adds a button the pad can focus. `on_accept` runs when it is pressed (A, Enter or a click).
func add_option(text: String, on_accept: Callable, enabled: bool = true, accept_sound: bool = true) -> Button:
	var button := Button.new()
	button.text = text
	_adopt_option(button, on_accept, enabled, accept_sound)
	return button


## `add_option` for a button that shows a control.
func add_control_option(on_accept: Callable) -> SymbolButton:
	var button := SymbolButton.new()
	_adopt_option(button, on_accept)
	return button


func _adopt_option(button: Button, on_accept: Callable, enabled: bool = true, accept_sound: bool = true) -> void:
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.disabled = not enabled
	button.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	button.pressed.connect(func() -> void:
		if accept_sound:
			sound_requested.emit(SOUND_ACCEPT)
		on_accept.call())
	button.focus_entered.connect(_on_option_focused.bind(button))
	focus_on_motion(button, button)
	add_child(button)


## Pointing at `area` gives `control` the focus, so the mouse and the pad share one highlight. Only a mouse that moves does it: one
## at rest under a list that scrolls keeps out of the pad's way.
static func focus_on_motion(area: Control, control: Control) -> void:
	area.gui_input.connect(func(event: InputEvent) -> void:
		var motion := event as InputEventMouseMotion
		if motion != null and not motion.relative.is_zero_approx() and control.focus_mode != FOCUS_NONE and not control.has_focus():
			control.grab_focus())


## The last option of a page that can be left, for the mouse (the pad has B). The frame plays the back sound.
func add_back_option() -> Button:
	return add_option("Back", func() -> void: back_requested.emit(), true, false)


## Puts the focus on the first option without a move sound (the page has only just been shown).
func focus_first() -> void:
	var first: Control = _first_focusable(self)
	if first != null:
		_grab_silently(first)


## Gives the focus back to the option that had it when the page was hidden, or the first one.
func restore_focus() -> void:
	if _last_focus != null and is_instance_valid(_last_focus) and _last_focus.is_visible_in_tree() \
			and _last_focus.focus_mode != Control.FOCUS_NONE:
		_grab_silently(_last_focus)
	else:
		focus_first()


## The right panel's content while this page is up (`ObjectivesModel` shape), or empty for the frame's own.
func info() -> Dictionary:
	return {}


## Asked by the frame before it leaves this page. A page with views of its own, or one that is waiting for a press, takes
## the step itself and returns true; the frame then stays.
func back_step() -> bool:
	return false


## The controls up and down walk, top first: every visible option the focus can take, in the page's order. A page whose rows
## are not one control each overrides it with `focus_alike`.
func focus_column() -> Array[Control]:
	var out: Array[Control] = []
	_collect_focusable(self, out)
	return out


## More controls that walk up and down as a row of `focus_column` does: control -> the row's index. None by default.
func focus_alike() -> Dictionary:
	return {}


## Points every row's up and down neighbors along the column with the shared wrap (`ListWrap.link_focus`). Run on each focus
## move, so rows a page adds, rebuilds or disables later wrap as well.
func link_rows() -> void:
	ListWrap.link_focus(focus_column(), focus_alike())


## Whether the option in focus is the list's first (`by` -1) or last (1), where the wheel stops.
func at_end(by: int) -> bool:
	var option: Control = focused_option()
	var column: Array[Control] = focus_column()
	var at: int = focus_alike().get(option, column.find(option))
	return at >= 0 and at == (0 if by < 0 else column.size() - 1)


## A choice list's popup (an `OptionButton`'s) steps by the wheel, a notch a row, and stops at both ends like the rows (the engine's
## popup wraps its keys and the pad). Without this the wheel only scrolls it.
static func wheel_steps(popup: PopupMenu) -> void:
	popup.window_input.connect(func(event: InputEvent) -> void:
		var button := event as InputEventMouseButton
		if button == null or not button.pressed:
			return
		if button.button_index != MOUSE_BUTTON_WHEEL_UP and button.button_index != MOUSE_BUTTON_WHEEL_DOWN:
			return
		var dir: int = -1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1
		var at: int = popup.get_focused_item()
		var count: int = popup.item_count
		# After the popup's own handling, which puts the highlight under the pointer.
		popup.set_focused_item.call_deferred(clampi(at + dir, 0, count - 1))
		popup.set_input_as_handled())


## Whether the mouse wheel steps the rows now. A page waiting for a press (a mapping page's capture) says no.
func takes_wheel() -> bool:
	return true


## Whether the controller diagram shows now.
func wants_pad() -> bool:
	return show_pad


## The keys that scroll the right panel's text on this page, as its hint names them.
func text_keys() -> String:
	return ObjectivesPanel.page_keys()


## The part of the page that scrolls by the right stick, the wheel over it, and the page keys, or null for the right panel's text.
func text_area() -> ScrollText:
	return null


## The player took up another device: a page that names buttons outside its `info` names them again.
func device_changed() -> void:
	pass


## Scrolls the frame's list so the whole row in focus shows.
func reveal_focused() -> void:
	var option: Control = focused_option()
	if option != null:
		var row: MenuRow = MenuRow.of(option)
		reveal(row if row != null else option)


## Scrolls the frame's list so `control` shows, or with a `top` so that this stands at the list's top, as far as its end allows. A
## control added this frame cannot be scrolled to yet, and the list first follows the focus by itself, so it waits a frame. It waits by
## ids, as any of the three may be gone by then.
func reveal(control: Control, top: Control = null) -> void:
	_to_reveal = [control.get_instance_id(), top.get_instance_id() if top != null else 0]  # a later wish in the same frame counts alone
	if not get_tree().process_frame.is_connected(_reveal_now):
		get_tree().process_frame.connect(_reveal_now, CONNECT_ONE_SHOT)


func _reveal_now() -> void:
	var control := instance_from_id(_to_reveal[0]) as Control
	if control == null or not control.is_inside_tree() or not is_inside_tree():
		return
	var top: Control = instance_from_id(_to_reveal[1]) as Control if _to_reveal[1] != 0 else null
	scroll_into_view(top.get_global_rect() if top != null else control.get_global_rect(), top != null)


## Scrolls the frame's list, in one step, so `wanted` shows, or `at_top` stands at its top. It goes by the place in the list, as
## what is in the list moves only a frame after a scroll and may be asked for twice before that.
func scroll_into_view(wanted: Rect2, at_top: bool = false) -> void:
	var list: Control = self
	while list != null and not list.get_parent() is ScrollContainer:
		list = list.get_parent_control()
	if list == null:
		return
	var at := list.get_parent() as ScrollContainer
	var top: float = wanted.position.y - list.global_position.y
	at.scroll_vertical = roundi(top if at_top else minf(maxf(float(at.scroll_vertical), top + wanted.size.y - at.size.y), top))


## The option that has the focus now, or null when it is elsewhere.
func focused_option() -> Control:
	var holder: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return holder if holder != null and is_ancestor_of(holder) else null


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or event.is_echo():
		return
	if _is_navigation(event) and get_viewport().gui_get_focus_owner() == null:
		# Focus is nowhere (a click on empty space, a page that came back empty): the pad takes the first option.
		get_viewport().set_input_as_handled()
		focus_first()
		return
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if cancel_ignores_keys and event is InputEventKey:
		return
	var holder: Control = get_viewport().gui_get_focus_owner()
	if holder != null and not is_ancestor_of(holder):
		return  # the console, or another page, has the keyboard
	get_viewport().set_input_as_handled()
	back_requested.emit()


func _is_navigation(event: InputEvent) -> bool:
	for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_accept"]:
		if event.is_action_pressed(action):
			return true
	return false


func _on_option_focused(option: Control) -> void:
	_last_focus = option
	link_rows()
	if not _silent:
		sound_requested.emit(SOUND_MOVE)
	info_changed.emit()
	var row: MenuRow = MenuRow.of(option)
	if row != null:
		reveal(row)  # the list follows the control alone, which leaves its row's edge cut


func _grab_silently(control: Control) -> void:
	_silent = true
	control.grab_focus()
	_silent = false


func _first_focusable(node: Node) -> Control:
	for child: Node in node.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		if control.focus_mode != Control.FOCUS_NONE:
			return control
		var deeper: Control = _first_focusable(control)
		if deeper != null:
			return deeper
	return null


func _collect_focusable(node: Node, out: Array[Control]) -> void:
	for child: Node in node.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		if control.focus_mode != Control.FOCUS_NONE:
			out.append(control)
		else:
			_collect_focusable(control, out)
