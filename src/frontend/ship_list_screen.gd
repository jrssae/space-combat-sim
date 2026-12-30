class_name ShipListScreen
extends MenuScreen
## The free-flight ship list (M10-T98, Q122), shared by the Free flight page's Ship row and the pause menu's Change ship
## entry: every ship under its faction's name (`ShipListModel`), the highlighted one turning in the right panel. Up and down
## (d-pad, left stick, arrow keys, the mouse wheel) walk the list and wrap at the ends, LB/RB and PageUp/PageDown jump a page
## (stopping at an end before wrapping), Home and End go to the ends; the list scrolls to keep the highlight and its faction's
## name in view. Those keys with Shift scroll the ship's text (`MenuFrame`). A (Enter, a click) emits `chosen`; B (Esc) goes back and chooses nothing. What a choice means is the host's:
## the Free flight page keeps it, the pause menu swaps the ship in place.
##
## Where the host offers liveries, left and right (D-pad, left stick, arrow keys, the panel's two arrows) go through the
## highlighted ship's, and the panel shows the hull painted (`ShipLiveryView`). A pick is the page's own until its ship is
## chosen: the host reads `picked_livery` then, and going back drops it.

signal chosen(type: StringName)

## The jumps past single steps, each with its key and, where the pad has a spare button for it, its pad button (keyboard
## parity: every pad jump has a key).
const JUMPS: Array[Dictionary] = [
	{"jump": &"page_up", "action": &"ui_page_up", "pad": JOY_BUTTON_LEFT_SHOULDER},
	{"jump": &"page_down", "action": &"ui_page_down", "pad": JOY_BUTTON_RIGHT_SHOULDER},
	{"jump": &"home", "action": &"ui_home", "pad": JOY_BUTTON_INVALID},
	{"jump": &"end", "action": &"ui_end", "pad": JOY_BUTTON_INVALID},
]
## The two ways through a ship's liveries, each with its key and its pad button (the left stick sends the same actions).
const LIVERY_STEPS: Array[Dictionary] = [
	{"by": -1, "action": &"ui_left", "pad": JOY_BUTTON_DPAD_LEFT},
	{"by": 1, "action": &"ui_right", "pad": JOY_BUTTON_DPAD_RIGHT},
]
## Marks the ship flying or already chosen in the list.
const CURRENT_MARK: String = "  (current)"

var model: ShipListModel = null
## The right panel's text under the highlighted ship's name and wireframe.
var text: String = ""
var view: ShipWireView = null
## The painted hull and the wireframe together, where the host offers liveries; else null.
var livery_view: ShipLiveryView = null

var _buttons: Array[Button] = []
var _headers: Dictionary = {}  # row index -> Label
var _reveal_index: int = -1
var _picks: Dictionary = {}  # type -> the livery picked on this page


## Fills the page: `current` is the ship flying, or the saved choice, marked in the list; the list opens on `start`, or on
## `current` when it is empty. `liveries`: the host flies the livery picked here.
func setup_ship_list(page_title: String, current: StringName, panel_text: String, start: StringName = &"", liveries: bool = false) -> void:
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
			if liveries:
				_buttons[-1].gui_input.connect(_on_ship_input)
	add_back_option()
	model.highlight_type(current if start.is_empty() else start)
	if liveries:
		livery_view = ShipLiveryView.new()
		livery_view.step_asked.connect(step_livery)
		view = livery_view.wire
	else:
		view = ShipWireView.new()
	_show_highlighted()


## The ship highlighted now.
func highlighted() -> StringName:
	return model.highlighted() if model != null else &""


## The livery picked for the highlighted ship, or kept from before; "" for a ship with no choice.
func picked_livery() -> String:
	var type: StringName = highlighted()
	return String(_picks.get(type, FreeFlightLivery.chosen(type))) if livery_view != null else ""


## Steps the highlighted ship's livery, round at the ends; nothing on a ship with no choice.
func step_livery(by: int) -> void:
	var next: String = FreeFlightLivery.step(highlighted(), picked_livery(), by) if livery_view != null else ""
	if next.is_empty():
		return
	_picks[highlighted()] = next
	_show_highlighted()
	sound_requested.emit(SOUND_MOVE)
	info_changed.emit()


## The right panel's pictures: the painted hull with the wireframe, or the wireframe alone.
func panel_view() -> Control:
	return livery_view if livery_view != null else view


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
	return ShipWireView.panel_content(panel_view(), highlighted(), text, true) if model != null else {}


func _unhandled_input(event: InputEvent) -> void:
	if model != null and is_visible_in_tree() and _owns_focus():
		var kind: StringName = jump_for(event)
		if not kind.is_empty():
			get_viewport().set_input_as_handled()
			jump(kind)
			return
	super._unhandled_input(event)


func text_keys() -> String:
	return "Shift + Page Up and Page Down"


## Which jump `event` asks for, or &"" for none.
static func jump_for(event: InputEvent) -> StringName:
	if not event.is_pressed() or (event is InputEventKey and (event as InputEventKey).shift_pressed):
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
		_show_highlighted()
		_reveal_later(i)
	super._on_option_focused(option)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and view != null and is_instance_valid(panel_view()):
		ShipWireView.release(panel_view())


func _show_highlighted() -> void:
	if livery_view != null:
		livery_view.show_ship(model.highlighted(), picked_livery())
	else:
		view.show_type(model.highlighted())


# Left and right on a ship with liveries go through them and never move the focus off it.
func _on_ship_input(event: InputEvent) -> void:
	for entry: Dictionary in LIVERY_STEPS:
		if event.is_action_pressed(entry["action"], true) and not picked_livery().is_empty():
			_buttons[model.highlight].accept_event()
			step_livery(entry["by"])
			return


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
