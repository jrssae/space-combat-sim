class_name MenuFrame
extends Control
## The three-panel layout the pause menu, the front end and the settings and controls pages share (architecture §18, D57,
## Q15): the options at the top left, scrolling when long; below them the controller diagram with what each button does
## now; on the right the mission objectives (or the run, or a briefing).
##
## The frame holds a stack of `MenuScreen` pages and shows the top one. Its panels read small providers, so the frame needs
## nothing from a running mission: `bindings_source` for the diagram, `objectives_source` and `request_source` for the right
## panel. A page can put its own content on the right (`MenuScreen.info`), as the mission list does with a briefing.
## Held directions repeat (`MenuRepeat`), and a wheel notch over the options steps the rows too: the D-pad's walk wraps
## at both ends (`MenuScreen.link_rows`), the wheel's stops there (`at_end`). A text too long for the right panel scrolls by the pad's right stick, the wheel over
## the panel, and Page Up and Page Down, or with Shift where the page has a use of its own for them (`MenuScreen.text_keys`).

const SettingsScript := preload("res://src/autoload/settings.gd")
const SOUND_BACK: StringName = &"ui_back"
## The options column's width when the right panel is hidden (the start screen), so a short list is not stretched across.
const SLIM_WIDTH: float = 680.0
## A compact page (M7-T31) sizes every box to what it shows. The options box is never narrower than this, so a page's text wraps
## at a readable width, and the right panel is this wide, both with the default text and in proportion with another size.
const COMPACT_WIDTH: float = 600.0
const COMPACT_MAX_SHARE: float = 0.5  # of a narrow window: the right panel needs the rest
const COMPACT_RIGHT_WIDTH: float = 440.0
## The right panel's narrowest, and the sizes of what sits between the boxes: the gap between the columns, between the options and
## pad boxes, and a panel's padding (the theme's content margins).
const COMPACT_RIGHT_MIN_WIDTH: float = 180.0
const COLUMN_GAP: float = 24.0
const BOX_GAP: float = 16.0
const PANEL_PAD_X: float = 36.0
const PANEL_PAD_Y: float = 28.0

## Under a wide page's list this many lines stay free for its text, so the list keeps its place whatever the text says.
const WIDE_DETAIL_LINES: int = 3
const WIDE_LIST_SHARE: float = 2.2  # of the height, to the diagram's 1
const LIST_SHARE: float = 1.5  # on the other pages
## On a page that fills the window the diagram, whose legend is never set smaller, may take this share of the height; where it needs
## more, or on a wide page in a window lower than this, it gives way to the list.
const PAD_MAX_SHARE: float = 0.36
const WIDE_PAD_MIN_HEIGHT: float = 1000.0
## The box of a page to read is this wide with the default text, in proportion with another size, where the window has it.
const FULL_PAGE_WIDTH: float = 1150.0

## The right stick held full scrolls the right panel's text this fast, px/s, and a wheel notch by this many lines.
const TEXT_SCROLL_SPEED: float = 900.0
const TEXT_NOTCH_LINES: float = 3.0

## The root page asked to go back: the pause menu resumes, the front end ignores it.
signal closed

## A Callable returning the `ControlProfile` the diagram shows. Unset: the profile in the InputMap right now, so a rebind
## shows at once.
var bindings_source: Callable = Callable()
## A Callable returning the running mission's objectives, `Array[Dictionary]` (`ObjectivesModel`). Unset: none.
var objectives_source: Callable = Callable()
## A Callable returning the flight's tally, `PackedStringArray`, shown under the objectives. Unset: none.
var tally_source: Callable = Callable()
## A Callable returning `Game`'s request, for the right panel when no objective shows. Unset: none.
var request_source: Callable = Callable()
## Plays the menu sounds (`play_ui`). Null: silent.
var audio: AudioDirector = null

var _pages: Array[MenuScreen] = []
var _lit_actions: Array[StringName] = []
var _presses: PadPresses = PadPresses.new()
## Held up/down/left/right keep moving the highlight (M10-T98).
var _repeat: MenuRepeat = MenuRepeat.new()
var _injecting: bool = false
var _own: Dictionary = {}  # what the page says of itself, read once a refresh
var _content: Dictionary = {"title": "", "lines": []}  # what the right panel says: that, else the run
var _text_stick: Dictionary[int, float] = {}  # pad -> how far its right stick is pushed down (up: negative), past the deadzone

@onready var _title: Label = %Title
@onready var _host: VBoxContainer = %Host
@onready var _message: Label = %Message
@onready var _pad: PadDiagram = %PadDiagram
@onready var _objectives: ObjectivesPanel = %Objectives
@onready var _margin: MarginContainer = $Margin
@onready var _left: Control = %Left
@onready var _options_panel: Control = %OptionsPanel
@onready var _scroll: ScrollContainer = %Scroll
@onready var _pad_panel: Control = %PadPanel
@onready var _right_panel: Control = %RightPanel
@onready var _detail: Label = %Detail


func _ready() -> void:
	var profiles: Node = get_node_or_null(^"/root/ControlProfiles")
	if profiles != null:
		profiles.applied.connect(_on_profile_applied)
	var joypads: Node = get_node_or_null(^"/root/Joypads")
	if joypads != null:
		joypads.connect(&"changed", _forget_presses)  # a pad that goes away never sends its releases
		joypads.connect(&"changed", _apply_layout)  # a page may show the diagram only for a pad that is there
	MenuText.follow()
	resized.connect(_apply_layout)
	_options_panel.minimum_size_changed.connect(_apply_fitted_again, CONNECT_DEFERRED)
	_scroll.resized.connect(_keep_focus_shown, CONNECT_DEFERRED)
	visibility_changed.connect(_repeat.clear)
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus keep working while the pause menu holds the tree
	refresh()


# The diagram lights what the player presses on the real pad, in any menu that shows it (M8-T22). These are the events the
# menus themselves get, so nothing here reads the pad's state.
func _input(event: InputEvent) -> void:
	if DeviceInUse.note(event) and is_visible_in_tree():
		refresh_panel()  # texts name the buttons of the device in hand
		if current_page() != null:
			current_page().device_changed()
	if _pages.is_empty() or not is_visible_in_tree():
		return
	if _presses.feed(event) and _pad != null:
		_pad.set_pressed(_presses.widgets())
	if _injecting:
		return
	if _scroll_text(event):
		get_viewport().set_input_as_handled()
		return
	var notch: StringName = _wheel_step(event)
	if not notch.is_empty():
		get_viewport().set_input_as_handled()  # the list scrolls with the focus, not on its own
		if not current_page().at_end(-1 if notch == MenuRepeat.UP else 1):
			_inject(notch)
	elif _track_direction(event):
		get_viewport().set_input_as_handled()


# The keys come here after the page, which may have a use for them.
func _unhandled_input(event: InputEvent) -> void:
	if _pages.is_empty() or not is_visible_in_tree() or not _text().can_scroll() or not _focus_in_frame():
		return
	for by: int in [-1, 1]:
		if event is InputEventKey and event.is_action_pressed(&"ui_page_up" if by < 0 else &"ui_page_down", true):
			_text().scroll_page(by)
			get_viewport().set_input_as_handled()


# The text that scrolls on this page: its own, else the right panel's.
func _text() -> ScrollText:
	var own: ScrollText = current_page().text_area() if current_page() != null else null
	return own if own != null else _objectives.text_area()


# The page's text by the right stick, which is followed here and moves it in `_process`, and by the wheel over it (over the
# whole panel, for the right one). True for a wheel notch it took.
func _scroll_text(event: InputEvent) -> bool:
	var motion := event as InputEventJoypadMotion
	if motion != null and motion.axis == JOY_AXIS_RIGHT_Y:
		var deadzone: float = float(Settings.get_value(&"stick_deadzone"))
		var pushed: float = clampf((absf(motion.axis_value) - deadzone) / (1.0 - deadzone), 0.0, 1.0)
		_text_stick[motion.device] = signf(motion.axis_value) * pushed
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or not button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		return false
	var text: ScrollText = _text()
	if not text.can_scroll() or not text.is_visible_in_tree() or not _focus_in_frame() or _popup_open() \
			or not current_page().takes_wheel():
		return false
	var box: Control = _right_panel if _right_panel.is_ancestor_of(text) else text
	var local := box.make_input_local(button) as InputEventMouseButton
	if not Rect2(Vector2.ZERO, box.size).has_point(local.position):
		return false
	text.scroll_lines(-TEXT_NOTCH_LINES if button.button_index == MOUSE_BUTTON_WHEEL_UP else TEXT_NOTCH_LINES)
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		_apply_layout.call_deferred()  # the type size changed: what fits did too
		_pad.queue_redraw()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_repeat.clear()  # a release that happens in another window never arrives
		_text_stick.clear()


func _process(delta: float) -> void:
	if _pages.is_empty() or not is_visible_in_tree():
		return
	if not current_page().takes_wheel():
		_text_stick.clear()  # a page waiting for a press swallows the stick's release
	if _focus_in_frame():
		for pad: int in _text_stick:
			_text().scroll_by(_text_stick[pad] * TEXT_SCROLL_SPEED * delta)
	var direction: StringName = _repeat.active()
	for i: int in _repeat.advance(delta):
		if not _focus_in_frame():
			break
		_inject(direction)


# Follows which menu directions are held, from the events themselves (key, pad button, stick or action alike). True for an
# event that must not move the highlight again: a key's OS echo or a stick jittering past the deadzone.
func _track_direction(event: InputEvent) -> bool:
	var swallow: bool = false
	for direction: StringName in MenuRepeat.OPPOSITE:
		if event.is_action_pressed(direction, true):
			swallow = not _repeat.press(direction) and _focus_in_frame()
		elif event.is_action_released(direction):
			_repeat.release(direction)
	return swallow


# A wheel notch over the options steps the rows as the D-pad does, up to the ends: the up or down it sends, or &"" for any other event.
func _wheel_step(event: InputEvent) -> StringName:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return &""
	if button.button_index != MOUSE_BUTTON_WHEEL_UP and button.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return &""
	var page: MenuScreen = current_page()
	if page == null or not page.takes_wheel() or not _focus_in_frame() or _popup_open():
		return &""
	var local := _options_panel.make_input_local(button) as InputEventMouseButton
	if not Rect2(Vector2.ZERO, _options_panel.size).has_point(local.position):
		return &""
	return MenuRepeat.UP if button.button_index == MOUSE_BUTTON_WHEEL_UP else MenuRepeat.DOWN


# An option list's choices are open: the wheel is theirs.
func _popup_open() -> bool:
	var holder := get_viewport().gui_get_focus_owner() as OptionButton
	return holder != null and holder.get_popup().visible


func _focus_in_frame() -> bool:
	var holder: Control = get_viewport().gui_get_focus_owner()
	return holder == null or is_ancestor_of(holder)  # the console has the arrows otherwise


# One repeat move, sent as the press the focus walk and the settings rows already understand.
func _inject(direction: StringName) -> void:
	var event := InputEventAction.new()
	event.action = direction
	event.pressed = true
	event.strength = 1.0
	_injecting = true
	get_viewport().push_input(event)
	_injecting = false


## Replaces every page with `page`, the first of the stack.
func set_root(page: MenuScreen) -> void:
	clear()
	_show_page(page)


## Drops every page (the pause menu does when it closes, so nothing stays focusable behind the game).
func clear() -> void:
	for old: MenuScreen in _pages:
		_drop(old)
	_pages.clear()
	_title.text = ""
	_message.text = ""
	_lit_actions.clear()
	_forget_presses()


## Puts `page` on top of the current one.
func push_screen(page: MenuScreen) -> void:
	if not _pages.is_empty():
		_pages.back().visible = false
	_show_page(page)


## Leaves the top page for the one under it, with the back sound. Returns false when the top page is the root: then
## `closed` is emitted instead, silently (the host decides whether leaving is worth a sound). A page that steps back inside
## itself (`MenuScreen.back_step`) keeps the frame where it is.
func go_back() -> bool:
	if not _pages.is_empty() and _pages.back().back_step():
		return true
	if _pages.size() <= 1:
		closed.emit()
		return false
	_play(SOUND_BACK)
	_drop(_pages.pop_back())
	var below: MenuScreen = _pages.back()
	below.visible = true
	_objectives.text_area().scroll_to_top()
	_show_title(below)
	_lit_actions.clear()
	_apply_layout()
	below.restore_focus()
	refresh()
	return true


func current_page() -> MenuScreen:
	return _pages.back() if not _pages.is_empty() else null


func depth() -> int:
	return _pages.size()


## The stack, the root first.
func pages() -> Array[MenuScreen]:
	return _pages.duplicate()


## Says something under the options (a start that was refused); empty clears it.
func show_message(text: String) -> void:
	_message.text = text
	_sync_visibility()


func message() -> String:
	return _message.text


## Lights the pad parts of these game actions (a mapping page: the action in focus).
func highlight_actions(actions: Array[StringName]) -> void:
	_lit_actions = actions.duplicate()
	refresh_legend()


## Redraws the diagram and the right panel from their sources.
func refresh() -> void:
	refresh_legend()
	refresh_panel()


func refresh_legend() -> void:
	if _pad == null:
		return
	var profile: ControlProfile = null
	if bindings_source.is_valid():
		profile = bindings_source.call() as ControlProfile
	if profile == null:
		profile = ControlProfile.from_input_map("active")
	var legend: PadLegend = PadLegend.from_profile(profile)
	var before: Vector2 = _pad.least_size()
	_pad.set_legend(legend)
	if _pad.least_size() != before:
		_apply_layout()  # a longer legend needs more room
	var lit: Array[StringName] = []
	for action: StringName in _lit_actions:
		for widget: StringName in legend.widgets_for(action):
			if not lit.has(widget):
				lit.append(widget)
	_pad.set_highlight(lit)


func refresh_panel() -> void:
	if _objectives != null:
		_objectives.scroll_keys = current_page().text_keys() if current_page() != null else ObjectivesPanel.PAGE_KEYS
		_own = current_page().info() if current_page() != null else {}
		_content = _content_of(_own)
		_objectives.show_content(_content)
	if _detail != null:
		_detail.text = detail_text() if _detail_shows() else ""
		_keep_detail_room()
	_sync_visibility()


## What the right panel should say: the page's own content, else the mission's objectives or the run, else nothing.
func right_content() -> Dictionary:
	return _content_of(current_page().info() if current_page() != null else {})


func _content_of(own: Dictionary) -> Dictionary:
	if not own.is_empty():
		return own
	var objectives: Array[Dictionary] = []
	if objectives_source.is_valid():
		objectives.assign(objectives_source.call())
	var request: Dictionary = request_source.call() if request_source.is_valid() else {}
	if objectives.is_empty() and request.is_empty():
		return {"title": "", "lines": []}
	var tally: PackedStringArray = tally_source.call() if tally_source.is_valid() else PackedStringArray()
	return ObjectivesModel.content(objectives, request, MissionCatalog.title_of(StringName(str(request.get("scenario_id", "")))), tally)


## The page's own text, a line per paragraph: under the list while the right panel is hidden, else in the right panel.
func detail_text() -> String:
	var lines := PackedStringArray()
	for line: Dictionary in (_own.get("lines", []) as Array):
		lines.append(String(line["text"]))
	return "\n".join(lines)


# The text under a wide page's list keeps the most room it has needed, so the list does not change height from row to row.
func _keep_detail_room() -> void:
	if current_page() == null or not current_page().wide or size.x <= 0.0:
		return
	var font: Font = _detail.get_theme_font(&"font")
	var px: int = _detail.get_theme_font_size(&"font_size")
	var width: float = size.x - _edges().x - PANEL_PAD_X  # the label has it a frame later
	var lines: int = roundi(font.get_multiline_string_size(_detail.text, HORIZONTAL_ALIGNMENT_LEFT, width, px).y / font.get_height(px))
	_detail.custom_minimum_size.y = maxf(_detail.custom_minimum_size.y, _lines_height(lines))


# How tall this many lines are under a list.
func _lines_height(lines: int) -> float:
	return lines * _objectives.text_area().line_height() + (lines - 1) * _detail.get_theme_constant(&"line_spacing")


# The list became lower or higher: the row in focus stays in it.
func _keep_focus_shown() -> void:
	if current_page() != null and current_page().is_visible_in_tree():
		current_page().reveal_focused()


# The page has no right panel: what it says stands under its list.
func _detail_shows() -> bool:
	return current_page() != null and not current_page().show_right


func _show_title(page: MenuScreen) -> void:
	_title.text = page.title
	_title.visible = not page.own_title
	if page.title_color.a > 0.0:
		_title.add_theme_color_override(&"font_color", page.title_color)
	else:
		_title.remove_theme_color_override(&"font_color")


func pad_diagram() -> PadDiagram:
	return _pad


func objectives_panel() -> ObjectivesPanel:
	return _objectives


func _show_page(page: MenuScreen) -> void:
	_pages.append(page)
	page.back_requested.connect(go_back)
	page.sound_requested.connect(_play)
	page.info_changed.connect(refresh_panel)
	page.highlight_requested.connect(highlight_actions)
	page.push_requested.connect(func(next: MenuScreen) -> void:
		next.cancel_ignores_keys = page.cancel_ignores_keys  # the pause menu's Esc is one edge, whatever the depth
		push_screen(next))
	_lit_actions.clear()
	_objectives.text_area().scroll_to_top()
	_host.add_child(page)
	page.sort_children.connect(_apply_fitted_again, CONNECT_DEFERRED)
	_show_title(page)
	_apply_layout()
	_message.text = ""
	page.focus_first()
	refresh()


# The panels the top page asks for. Without the right panel the options column keeps a modest width and the page's text sits
# under its list. A compact page shrinks each box to its content and packs them at the top left (M7-T31).
func _apply_layout() -> void:
	if _left == null:
		return
	var page: MenuScreen = current_page()
	var pad_on: bool = page == null or page.wants_pad()
	var right_on: bool = page == null or page.show_right
	var full: bool = page != null and page.full_page
	var wide: bool = page != null and page.wide
	_pad_panel.visible = pad_on and (page == null or page.compact or _pad_has_room(right_on, wide))
	_detail.custom_minimum_size.y = _lines_height(WIDE_DETAIL_LINES) if wide else 0.0
	_keep_detail_room()
	if page != null and page.compact:
		_apply_compact_layout(pad_on, right_on)
	else:
		_apply_filled_layout(right_on, wide)
	if full:
		_apply_full_page_layout(page)
	_sync_visibility()


# Whether a page that fills the window has room for the controller diagram beside its list.
func _pad_has_room(right_on: bool, wide: bool) -> bool:
	if size.x <= 0.0 or size.y <= 0.0:
		return true
	if wide and size.y < WIDE_PAD_MIN_HEIGHT:
		return false
	var room: Vector2 = size - _edges()
	if right_on:
		room.x = (room.x - COLUMN_GAP) * _left.size_flags_stretch_ratio / (_left.size_flags_stretch_ratio + 1.0)
	return _pad.fitted(Vector2(room.x - PANEL_PAD_X, (room.y - BOX_GAP) * PAD_MAX_SHARE - PANEL_PAD_Y)) != Vector2.ZERO


# What the margins take of the window.
func _edges() -> Vector2:
	return Vector2(_margin.get_theme_constant(&"margin_left") + _margin.get_theme_constant(&"margin_right"),
			_margin.get_theme_constant(&"margin_top") + _margin.get_theme_constant(&"margin_bottom"))


# These pages' boxes go by the options box's height, which is known once its title and rows have their widths.
func _apply_fitted_again() -> void:
	if current_page() != null and (current_page().compact or current_page().full_page):
		for button: Node in current_page().find_children("*", "Button", true, false):
			(button as Button).update_minimum_size()  # a wrapped one answers with its height from before it got its width
		_apply_layout()


func _apply_filled_layout(right_on: bool, wide: bool) -> void:
	var stretch: bool = right_on or wide
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL if stretch else Control.SIZE_SHRINK_BEGIN
	_left.custom_minimum_size.x = 0.0 if stretch else SLIM_WIDTH
	_options_panel.size_flags_horizontal = Control.SIZE_FILL
	_options_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_options_panel.size_flags_stretch_ratio = WIDE_LIST_SHARE if wide else LIST_SHARE
	_options_panel.custom_minimum_size.x = 0.0
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.custom_minimum_size.y = 0.0
	_pad_panel.size_flags_horizontal = Control.SIZE_FILL
	_pad_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pad.custom_minimum_size = _pad.least_size()
	_right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_panel.size_flags_vertical = Control.SIZE_FILL
	_right_panel.custom_minimum_size.x = 0.0
	_objectives.set_fit_content(false)


# One box in the middle of the window, over the filled layout. Its own text takes the height the rest of the box leaves it.
func _apply_full_page_layout(page: MenuScreen) -> void:
	var edges: Vector2 = _edges()
	var width: float = MenuText.scaled(FULL_PAGE_WIDTH)
	_left.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	_left.custom_minimum_size.x = width if size.x <= 0.0 else clampf(size.x - edges.x, 0.0, width)
	_options_panel.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var text: ScrollText = page.text_area()
	if text != null:
		var rest: float = _options_panel.get_combined_minimum_size().y - text.custom_minimum_size.y
		text.custom_minimum_size.y = clampf(size.y - edges.y - rest, 0.0, text.content_height())


func _apply_compact_layout(pad_on: bool, right_on: bool) -> void:
	var edges: Vector2 = _edges()
	_left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left.custom_minimum_size.x = 0.0
	_options_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_options_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var options_width: float = MenuText.scaled(COMPACT_WIDTH) if size.x <= 0.0 else minf(MenuText.scaled(COMPACT_WIDTH), size.x * COMPACT_MAX_SHARE)
	_options_panel.custom_minimum_size.x = options_width
	# The options list is as tall as its buttons unless the window cannot hold them, then it scrolls as before.
	var list_h: float = _host.get_combined_minimum_size().y
	var around: float = _options_panel.get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y
	var room: float = maxf(size.y - edges.y - around, 0.0)
	var fits: bool = size.y <= 0.0 or list_h <= room
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if fits else ScrollContainer.SCROLL_MODE_AUTO
	_scroll.custom_minimum_size.y = 0.0 if fits else room
	(_left as Container).queue_sort()  # its box may ask for the same height as before with a wrapped title and list that traded theirs
	# The pad box is docked to the lower left corner (the column's spare height is its slot, it sits at the slot's end). The
	# diagram keeps its drawn size where the window has the room, otherwise shrinks or goes, never into the options box above.
	_pad_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_pad_panel.size_flags_vertical = Control.SIZE_SHRINK_END | Control.SIZE_EXPAND
	var pad_size := Vector2.ZERO
	if pad_on:
		var left_over: Vector2 = size - edges - Vector2(PANEL_PAD_X + (COMPACT_RIGHT_MIN_WIDTH + COLUMN_GAP if right_on else 0.0),
				_options_panel.get_combined_minimum_size().y + BOX_GAP + PANEL_PAD_Y)
		pad_size = _pad.fitted(left_over if size.x > 0.0 and size.y > 0.0 else Vector2(INF, INF))
		pad_on = pad_size != Vector2.ZERO
		_pad_panel.visible = pad_on
	_pad.custom_minimum_size = pad_size
	# The right panel sits beside the left column and gives way, down to a narrow strip, in a narrow window.
	var left_width: float = maxf(options_width, pad_size.x + PANEL_PAD_X if pad_on else 0.0)
	var right_width: float = COMPACT_RIGHT_WIDTH if size.x <= 0.0 else clampf(size.x - edges.x - COLUMN_GAP - left_width,
			COMPACT_RIGHT_MIN_WIDTH, MenuText.scaled(COMPACT_RIGHT_WIDTH))
	var wide: bool = current_page() != null and current_page().wide_right
	_right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_SHRINK_BEGIN
	_right_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_right_panel.custom_minimum_size.x = COMPACT_RIGHT_MIN_WIDTH if wide else right_width
	_objectives.set_fit_content(true, size.y - edges.y - PANEL_PAD_Y if size.y > 0.0 else 0.0)


# What shows depends on the content too: a compact page has no empty box, so no right panel without anything to say, and like a
# page over the whole window no detail line without text. No page keeps room for a message there is none of.
func _sync_visibility() -> void:
	if _left == null:
		return
	var page: MenuScreen = current_page()
	var compact: bool = page != null and page.compact
	var close_fit: bool = compact or (page != null and page.full_page)
	var right_on: bool = page == null or page.show_right
	if compact and right_on:
		right_on = not String(_content.get("title", "")).is_empty() or not (_content.get("lines", []) as Array).is_empty()
	_right_panel.visible = right_on
	_detail.visible = _detail_shows() and not (close_fit and _detail.text.is_empty())
	_message.visible = not _message.text.is_empty()


func _drop(page: MenuScreen) -> void:
	if is_instance_valid(page):
		_host.remove_child(page)
		page.queue_free()


func _forget_presses() -> void:
	_presses.clear()
	_repeat.clear()
	_text_stick.clear()
	if _pad != null:
		_pad.set_pressed([])


func _play(sound: StringName) -> void:
	if audio != null:
		audio.play_ui(sound)


func _on_profile_applied(_profile_name: String) -> void:
	refresh_legend()
