class_name ShipListScreen
extends MenuScreen
## The free-flight ship list (M10-T98, Q122), shared by the Free flight page's Ship row and the pause menu's Change ship
## entry: every ship under its faction's name (`ShipListModel`), the highlighted one turning in the right panel. Up and down
## (d-pad, left stick, arrow keys, the mouse wheel) walk the list and wrap at the ends, LB/RB and PageUp/PageDown jump a page
## (stopping at an end before wrapping), Home and End go to the ends; the list scrolls to keep the highlight and its faction's
## name in view. A (Enter, a click) emits `chosen`; B (Esc) goes back and chooses nothing. What a choice means is the host's:
## the Free flight page keeps it, the pause menu swaps the ship in place.

signal chosen(type: StringName)

## The jumps past single steps, each with its key and, where the pad has a spare button for it, its pad button (keyboard
## parity: every pad jump has a key).
const JUMPS: Array[Dictionary] = [
	{"jump": &"page_up", "action": &"ui_page_up", "pad": JOY_BUTTON_LEFT_SHOULDER},
	{"jump": &"page_down", "action": &"ui_page_down", "pad": JOY_BUTTON_RIGHT_SHOULDER},
	{"jump": &"home", "action": &"ui_home", "pad": JOY_BUTTON_INVALID},
	{"jump": &"end", "action": &"ui_end", "pad": JOY_BUTTON_INVALID},
]
## Marks the ship flying or already chosen in the list.
const CURRENT_MARK: String = "  (current)"

var model: ShipListModel = null
## The right panel's text under the highlighted ship's name and wireframe.
var text: String = ""
var view: ShipWireView = null

var _buttons: Array[Button] = []
var _headers: Dictionary = {}  # row index -> Label
var _reveal_index: int = -1


## Fills the page: `current` is the ship flying, or the saved choice, marked in the list; the list opens on `start`, or on
## `current` when it is empty.
func setup_ship_list(page_title: String, current: StringName, panel_text: String, start: StringName = &"") -> void:
	title = page_title
	text = panel_text
	compact = true
	wide_right = true
	show_pad = false
	model = ShipListModel.from_free_flight()
	current = FreeFlightShips.resolve(current)
	for i: int in model.rows.size():
		var row: Dictionary = model.rows[i]
		if row["kind"] == ShipListModel.HEADER:
			var heading := Label.new()
			heading.text = String(row["text"]).to_upper()
			heading.theme_type_variation = &"Heading"
			add_child(heading)
			_headers[i] = heading
		else:
			var type: StringName = row["type"]
			var label: String = String(row["name"]) + (CURRENT_MARK if type == current else "")
			_buttons.append(add_option(label, func() -> void: chosen.emit(type)))
	model.highlight_type(current if start.is_empty() else start)
	view = ShipWireView.new()
	view.show_type(model.highlighted())


## The ship highlighted now.
func highlighted() -> StringName:
	return model.highlighted() if model != null else &""


func button_of(type: StringName) -> Button:
	var i: int = model.ships().find(type)
	return _buttons[i] if i >= 0 else null


## The list opens on its highlighted ship (the current one), not the first.
func focus_first() -> void:
	if model == null or _buttons.is_empty():
		super.focus_first()
		return
	_grab_silently(_buttons[model.highlight])
	_reveal_later(model.highlight)  # also when the focus was already there and no focus signal comes


func restore_focus() -> void:
	focus_first()


## Moves the highlight by one of `JUMPS` (`page_up`, `page_down`, `home`, `end`) and focuses it.
func jump(kind: StringName) -> void:
	match kind:
		&"page_up":
			model.page_up()
		&"page_down":
			model.page_down()
		&"home":
			model.home()
		&"end":
			model.end()
	_buttons[model.highlight].grab_focus()


func info() -> Dictionary:
	return ShipWireView.panel_content(view, highlighted(), text, true) if model != null else {}


func _unhandled_input(event: InputEvent) -> void:
	if model != null and is_visible_in_tree() and _owns_focus():
		var kind: StringName = jump_for(event)
		if not kind.is_empty():
			get_viewport().set_input_as_handled()
			jump(kind)
			return
	super._unhandled_input(event)


## Which jump `event` asks for, or &"" for none.
static func jump_for(event: InputEvent) -> StringName:
	if not event.is_pressed():
		return &""
	var pad := event as InputEventJoypadButton
	for entry: Dictionary in JUMPS:
		if pad != null and pad.button_index == entry["pad"]:
			return entry["jump"]
		if pad == null and event.is_action_pressed(entry["action"], true):  # a held key repeats
			return entry["jump"]
	return &""


# The highlight follows the focus: the model and the wireframe first, then the frame's panel.
func _on_option_focused(option: Control) -> void:
	var i: int = _buttons.find(option as Button)
	if i >= 0:
		model.highlight = i
		view.show_type(model.highlighted())
		_reveal_later(i)
	super._on_option_focused(option)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and view != null and is_instance_valid(view):
		ShipWireView.release(view)


func _owns_focus() -> bool:
	var holder: Control = get_viewport().gui_get_focus_owner()
	return holder != null and is_ancestor_of(holder)


# A control added this frame cannot be scrolled to yet, so the scroll waits a frame (the last ask wins).
func _reveal_later(index: int) -> void:
	_reveal_index = index
	if is_inside_tree() and not get_tree().process_frame.is_connected(_reveal):
		get_tree().process_frame.connect(_reveal, CONNECT_ONE_SHOT)


# Scrolls the frame's list so the asked ship and its faction's name show.
func _reveal() -> void:
	var scroll: ScrollContainer = _scroll_container()
	var index: int = _reveal_index
	if scroll == null or index < 0 or index >= _buttons.size() or not _buttons[index].is_inside_tree():
		return
	# In one step: the controls move only after a scroll, so a second one would start from where they were.
	var wanted: Rect2 = _buttons[index].get_global_rect()
	var header: Label = _headers.get(model.scroll_row(index))
	if header != null:
		wanted = wanted.merge(header.get_global_rect())
	var shown: Rect2 = scroll.get_global_rect()
	scroll.scroll_vertical += roundi(minf(wanted.position.y - shown.position.y, 0.0) + maxf(wanted.end.y - shown.end.y, 0.0))


func _scroll_container() -> ScrollContainer:
	var at: Node = get_parent()
	while at != null and not at is ScrollContainer:
		at = at.get_parent()
	return at as ScrollContainer
