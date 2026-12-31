class_name ObjectivesPanel
extends VBoxContainer
## The menu frame's right panel (architecture §18, D57, Q15): a heading and the lines of an `ObjectivesModel` content. It only
## draws what it is given; the frame decides whether that is a mission's objectives, the run, or a briefing. A line with a
## `view` (a page's control, M10-T98) shows that control in its place; one with `italic: true` is set slanted, and one with a
## `pad` keeps that much room above (x) and below (y) itself. A view that can grow (`fit_height`) gets the room the text leaves it.
##
## A text the panel has no room for scrolls in its own area under what stands still: the heading, the headline and the views with
## what is above them. A thin bar beside it shows how much more there is, and a line under it names what scrolls it (`MenuFrame`
## hands on the stick, the wheel and the keys). Another text starts at its top.

const DONE_COLOR: Color = Color(0.5, 0.88, 0.6)
const FAILED_COLOR: Color = Color(1.0, 0.42, 0.36)
const OPTIONAL_COLOR: Color = Color(0.55, 1.0, 0.65, 0.7)
const LINE_SEPARATION: int = 10
const MARK_GAP: int = 12  # between an objective and its mark
## Where a text that scrolls would show fewer lines than this, the views above it leave out what they can (`leave_out`).
const LEAST_LINES: int = 3
## The room a paragraph that stands apart keeps above and below itself (`pad`), besides the separation, px.
const TEXT_PAD: float = 10.0
## The lines that say which control does something.
const HINT_VARIATION: StringName = &"Small"
## The scroll bar stands in the box's own margin, so the text wraps the same with it. Its width has the room the theme leaves
## before every bar, which here starts at the text's edge.
const BAR_GAP: float = -1.0
const BAR_WIDTH: float = 18.0

## An objective: its mark, then its text.
class MarkedLine extends HBoxContainer:
	var label: Label = null

	func _init(state: StringName, color: Color, text: Label) -> void:
		label = text
		add_theme_constant_override(&"separation", MARK_GAP)
		var mark := StateMark.new(state, color)
		mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		add_child(mark)
		add_child(label)


## What is showing now (tests).
var content: Dictionary = {"title": "", "lines": []}

## The keys the hint names, where a page has other uses for `page_keys`.
var scroll_keys: String = page_keys():
	set(value):
		scroll_keys = value
		if _hint != null:
			_hint.say(ScrollText.hint(value))

var _heading: Label = null
var _rule: HSeparator = null
var _pinned: VBoxContainer = null  # what stands still above the text
var _area: MarginContainer = null
var _scroll: ScrollText = null
var _lines: VBoxContainer = null
var _bar: VScrollBar = null
var _hint: SymbolLabel = null
var _fit: bool = false
var _max_height: float = 0.0
var _fitting: bool = false
var _scrolls: bool = false


func _ready() -> void:
	_heading = Label.new()
	_heading.theme_type_variation = &"Heading"
	add_child(_heading)
	_rule = HSeparator.new()
	add_child(_rule)
	_pinned = VBoxContainer.new()
	add_child(_pinned)
	_area = MarginContainer.new()
	_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_area)
	_scroll = ScrollText.new()
	_area.add_child(_scroll)
	_lines = VBoxContainer.new()
	_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_lines)
	_add_bar()
	_hint = SymbolLabel.new()
	_hint.theme_type_variation = HINT_VARIATION
	_hint.add_theme_color_override(&"font_color", OPTIONAL_COLOR)
	_hint.say(ScrollText.hint(scroll_keys))
	_hint.visible = false
	add_child(_hint)
	for box: VBoxContainer in [_pinned, _lines]:
		box.minimum_size_changed.connect(_refit)
		box.sort_children.connect(_refit)  # new lines have their width now
	_scroll.resized.connect(_refit)
	resized.connect(_refit)
	show_content(content)


## The keys that scroll a page's text, marked.
static func page_keys() -> String:
	return "%s and %s" % [ControlSymbols.key("PAGE UP"), ControlSymbols.key("PAGE DOWN")]


# A bar of the panel's own beside the scroll area, sharing the value of the container's hidden one.
func _add_bar() -> void:
	var beside := Control.new()
	beside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_area.add_child(beside)
	_bar = VScrollBar.new()
	_bar.visible = false
	beside.add_child(_bar)
	_bar.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_bar.offset_left = BAR_GAP
	_bar.offset_right = BAR_GAP + BAR_WIDTH
	_scroll.get_v_scroll_bar().share(_bar)


## Whether the panel is as tall as its lines (a compact page) instead of filling a box the frame stretches. With `max_height`
## (> 0) it stops at that height, and a longer text scrolls.
func set_fit_content(fit: bool, max_height: float = 0.0) -> void:
	_fit = fit
	_max_height = max_height
	_refit()


# Gives the growing views and the text the panel's height: the views shrink first, then the text scrolls.
func _refit() -> void:
	if _scroll == null or _fitting or not _laid_out():
		return
	_fitting = true  # what it sets makes the lines ask again
	_measure_again()
	var room: float = INF
	if _fit and _max_height > 0.0:
		room = maxf(_max_height - _chrome(), 0.0)
	elif not _fit and size.y > 0.0:
		room = maxf(size.y - _chrome(), 0.0)
	var text: float = _lines.get_combined_minimum_size().y
	_fit_views(room - text if _fit else INF)
	room -= _pinned.get_combined_minimum_size().y
	_hint.size.x = size.x  # a wrapped line's height needs its width
	_hint.update_minimum_size()
	var hint_room: float = _hint.get_combined_minimum_size().y + get_theme_constant(&"separation")
	room += _leave_out(text, room, hint_room)
	_scrolls = text > room + 0.5
	if _scrolls:
		room -= hint_room
	_hint.visible = _scrolls
	_bar.visible = _scrolls
	var mode: ScrollContainer.ScrollMode = ScrollContainer.SCROLL_MODE_DISABLED if _fit and not _scrolls \
			else ScrollContainer.SCROLL_MODE_SHOW_NEVER
	if _scroll.vertical_scroll_mode != mode:
		_scroll.vertical_scroll_mode = mode
	var min_h: float = maxf(room, 0.0) if _fit and _scrolls else 0.0
	if not is_equal_approx(_scroll.custom_minimum_size.y, min_h):
		_scroll.custom_minimum_size.y = min_h
	_fitting = false


# Has the views leave out what they can where the text gets too few lines, or show all again. Returns the height that gives it now;
# asked with the whole view's height each time, so the answer holds.
func _leave_out(text: float, room: float, hint_room: float) -> float:
	var gained: float = 0.0
	for view: Control in shown_views():
		if view.has_method(&"leave_out"):
			var before: float = view.get_combined_minimum_size().y
			var whole: float = room + before - float(view.call(&"whole_height"))
			view.call(&"leave_out", text > whole + 0.5 and whole - hint_room < LEAST_LINES * _scroll.line_height())
			gained += before - view.get_combined_minimum_size().y
	return gained


# A label answers with its height from before its last change of width or type size until it is told to measure again.
func _measure_again() -> void:
	for box: VBoxContainer in [_pinned, _lines]:
		for label: Node in box.find_children("*", "Label", true, false):
			(label as Label).update_minimum_size()


# Whether every line has the panel's width: until then a wrapped line's height means nothing.
func _laid_out() -> bool:
	for box: VBoxContainer in [_pinned, _lines]:
		for child: Node in box.get_children():
			if (child is Label or child is MarkedLine) and not is_equal_approx((child as Control).size.x, box.size.x):
				return false
			var marked := child as MarkedLine
			if marked != null and not is_equal_approx(marked.label.get_rect().end.x, marked.size.x):
				return false
	return true


# What the panel's own parts take: the heading, the rule and the gaps between them, what stands still and the text.
func _chrome() -> float:
	var gaps: int = 3 if _pinned.visible else 2
	return _heading.get_combined_minimum_size().y + _rule.get_combined_minimum_size().y + float(gaps * get_theme_constant(&"separation"))


# Tells the page's growing views how tall they may be: `room` less the lines that stand still with them.
func _fit_views(room: float) -> void:
	for view: Control in shown_views():
		if view.has_method(&"fit_height"):
			var others: float = _pinned.get_combined_minimum_size().y - view.get_combined_minimum_size().y
			view.call(&"fit_height", maxf(room - others, 0.0))


## The text's own area, which `MenuFrame` scrolls.
func text_area() -> ScrollText:
	return _scroll


## Whether the text is longer than its area.
func can_scroll() -> bool:
	return _scrolls


func show_content(new_content: Dictionary) -> void:
	var another: bool = _texts_of(new_content) != _texts_of(content)
	content = new_content
	if _lines == null:
		return
	if another:
		_scroll.scroll_to_top()
	_heading.text = String(content.get("title", ""))
	var views: Array[Control] = []
	var pins: int = 0  # how many of the lines stand still: the headline, and all down to the last view
	var lines: Array = content.get("lines", [])
	for i: int in lines.size():
		if lines[i].get("view") is Control:
			views.append(lines[i]["view"])
			pins = i + 1
		elif i == 0 and bool(lines[i].get("headline", false)):
			pins = 1
	_pinned.visible = pins > 0
	for box: VBoxContainer in [_pinned, _lines]:
		box.add_theme_constant_override(&"separation", LINE_SEPARATION)
		for child: Node in box.get_children():
			if child is Label or child is MarkedLine:
				box.remove_child(child)
				child.queue_free()
			elif not views.has(child):
				box.remove_child(child)  # a page's view: the page frees it
	var index: int = 0
	for line: Dictionary in lines:
		if line.get("view") is Control:
			_place_view(line["view"] as Control, index)
			index += 1
			continue
		var label := SymbolLabel.new()
		label.say(String(line["text"]))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if bool(line.get("headline", false)):
			label.theme_type_variation = &"Headline"
		if bool(line.get("italic", false)):
			label.add_theme_font_override(&"font", GameFonts.slanted_body())
		if line.has("pad"):
			label.add_theme_stylebox_override(&"normal", spacing(line["pad"]))
		var state := StringName(line.get("state", &""))
		var color: Color = get_theme_color(&"font_color", &"Label")
		if state == &"done" or state == &"failed":
			color = DONE_COLOR if state == &"done" else FAILED_COLOR
		elif bool(line.get("optional", false)):
			color = OPTIONAL_COLOR
		if color != get_theme_color(&"font_color", &"Label"):
			label.add_theme_color_override(&"font_color", color)
		var shown: Control = label if state.is_empty() else MarkedLine.new(state, color, label)
		var box: VBoxContainer = _pinned if index < pins else _lines
		box.add_child(shown)
		box.move_child(shown, index if index < pins else index - pins)
		index += 1


# The words of a content, to tell another text from the same one drawn again.
static func _texts_of(of: Dictionary) -> PackedStringArray:
	var out := PackedStringArray([String(of.get("title", ""))])
	for line: Dictionary in of.get("lines", []):
		out.append(String(line.get("text", "")))
	return out


## An empty box that keeps `pad` px free above (x) and below (y) what it is put round.
static func spacing(pad: Vector2) -> StyleBoxEmpty:
	var out := StyleBoxEmpty.new()
	out.content_margin_top = pad.x
	out.content_margin_bottom = pad.y
	return out


# A line that is a control of the page's (the Free flight page's turning ship, M10-T98): kept in place across refreshes, so it
# does not leave the tree and start over each time the panel is redrawn.
func _place_view(view: Control, index: int) -> void:
	if view.get_parent() != _pinned:
		if view.get_parent() != null:
			view.get_parent().remove_child(view)
		_pinned.add_child(view)
	_pinned.move_child(view, index)


## The page's controls showing among the lines, for tests.
func shown_views() -> Array[Control]:
	var out: Array[Control] = []
	if _pinned != null:
		for child: Node in _pinned.get_children():
			if not child is Label and not child.is_queued_for_deletion():
				out.append(child as Control)
	return out


## The scroll area, what stands still above it, the line that says how to scroll, and the height the text wants, for tests.
func scroll_container() -> ScrollText:
	return _scroll


func pinned() -> Control:
	return _pinned


func hint() -> Label:
	return _hint


func bar() -> VScrollBar:
	return _bar


func content_height() -> float:
	return _lines.get_combined_minimum_size().y if _lines != null else 0.0


## The text of every line as it is drawn, for tests.
func shown_lines() -> PackedStringArray:
	var out := PackedStringArray()
	if _lines != null:
		for child: Node in _pinned.get_children() + _lines.get_children():
			if child.is_queued_for_deletion():
				continue
			if child is Label or child is MarkedLine:
				out.append((child as Label).text if child is Label else (child as MarkedLine).label.text)
	return out


## The state each objective's mark shows, top first, for tests.
func shown_marks() -> Array[StringName]:
	var out: Array[StringName] = []
	for mark: Node in _lines.find_children("*", "StateMark", true, false):
		out.append((mark as StateMark).state)
	return out
