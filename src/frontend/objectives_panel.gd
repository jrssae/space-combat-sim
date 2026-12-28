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

const DONE_COLOR: Color = Color(0.4, 0.75, 0.5)
const FAILED_COLOR: Color = Color(1.0, 0.42, 0.36)
const OPTIONAL_COLOR: Color = Color(0.55, 1.0, 0.65, 0.7)
## A content with `compact: true` (the debrief, which is the longest) sets its lines smaller and closer together.
const LINE_SEPARATION: int = 10
const COMPACT_SEPARATION: int = 4
## The room a paragraph that stands apart keeps above and below itself (`pad`), besides the separation, px.
const TEXT_PAD: float = 10.0
const COMPACT_VARIATION: StringName = &"Small"
const SCROLL_HINT: String = "More text: right stick, mouse wheel, or %s"
const PAGE_KEYS: String = "Page Up and Page Down"
## The scroll bar stands in the box's own margin, this far beside the text and this wide, so the text wraps the same with it.
const BAR_GAP: float = 7.0
const BAR_WIDTH: float = 5.0
## A page step keeps this many lines of the text in view.
const PAGE_OVERLAP_LINES: float = 1.0

## What is showing now (tests).
var content: Dictionary = {"title": "", "lines": []}

## The keys the hint names, where a page has other uses for `PAGE_KEYS`.
var scroll_keys: String = PAGE_KEYS:
	set(value):
		scroll_keys = value
		if _hint != null:
			_hint.text = SCROLL_HINT % value

var _heading: Label = null
var _rule: HSeparator = null
var _pinned: VBoxContainer = null  # what stands still above the text
var _area: MarginContainer = null
var _scroll: ScrollContainer = null
var _lines: VBoxContainer = null
var _bar: VScrollBar = null
var _hint: Label = null
var _fit: bool = false
var _max_height: float = 0.0
var _fitting: bool = false
var _scrolls: bool = false
var _at: float = 0.0  # how far down the text is scrolled, px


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
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_area.add_child(_scroll)
	_lines = VBoxContainer.new()
	_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_lines)
	_add_bar()
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.theme_type_variation = COMPACT_VARIATION
	_hint.add_theme_color_override(&"font_color", OPTIONAL_COLOR)
	_hint.text = SCROLL_HINT % scroll_keys
	_hint.visible = false
	add_child(_hint)
	for box: VBoxContainer in [_pinned, _lines]:
		box.minimum_size_changed.connect(_refit)
		box.sort_children.connect(_refit)  # new lines have their width now
	_scroll.resized.connect(_refit)
	resized.connect(_refit)
	show_content(content)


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
	_bar.value_changed.connect(func(value: float) -> void:
		if not is_equal_approx(roundf(_at), value):
			_at = value)  # dragged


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
	_scrolls = text > room + 0.5
	if _scrolls:
		_hint.size.x = size.x  # a wrapped line's height needs its width
		_hint.update_minimum_size()
		room -= _hint.get_combined_minimum_size().y + get_theme_constant(&"separation")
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


# A label answers with its height from before its last change of width or type size until it is told to measure again.
func _measure_again() -> void:
	for box: VBoxContainer in [_pinned, _lines]:
		for label: Node in box.find_children("*", "Label", true, false):
			(label as Label).update_minimum_size()


# Whether every line has the panel's width: until then a wrapped line's height means nothing.
func _laid_out() -> bool:
	for box: VBoxContainer in [_pinned, _lines]:
		for child: Node in box.get_children():
			if child is Label and not is_equal_approx((child as Label).size.x, box.size.x):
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


## Whether the text is longer than its area.
func can_scroll() -> bool:
	return _scrolls


## Moves the text by `px`, down when positive, to its ends at most.
func scroll_by(px: float) -> void:
	if not _scrolls:
		return
	var most: float = maxf(_lines.size.y - _scroll.size.y, 0.0)
	_at = clampf(_at + px, 0.0, most)
	_scroll.scroll_vertical = roundi(_at)


func scroll_to_top() -> void:
	_at = 0.0
	_scroll.scroll_vertical = 0


## Moves the text by `lines` lines of body text.
func scroll_lines(lines: float) -> void:
	scroll_by(lines * _line_height())


## Moves the text by the height of its area (`by` 1 down, -1 up), less a line that stays in view.
func scroll_page(by: int) -> void:
	scroll_by(by * maxf(_scroll.size.y - PAGE_OVERLAP_LINES * _line_height(), _line_height()))


func _line_height() -> float:
	return get_theme_font(&"font", &"Label").get_height(get_theme_font_size(&"font_size", &"Label"))


func show_content(new_content: Dictionary) -> void:
	var another: bool = _texts_of(new_content) != _texts_of(content)
	content = new_content
	if _lines == null:
		return
	if another:
		scroll_to_top()
	_heading.text = String(content.get("title", ""))
	var compact: bool = bool(content.get("compact", false))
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
		box.add_theme_constant_override(&"separation", COMPACT_SEPARATION if compact else LINE_SEPARATION)
		for child: Node in box.get_children():
			if child is Label:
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
		var label := Label.new()
		var mark: String = String(line.get("mark", ""))
		label.text = "%s %s" % [mark, line["text"]] if not mark.is_empty() else String(line["text"])
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if bool(line.get("headline", false)):
			label.theme_type_variation = &"Headline"
		elif compact:
			label.theme_type_variation = COMPACT_VARIATION
		if bool(line.get("italic", false)):
			label.add_theme_font_override(&"font", GameFonts.slanted_body())
		if line.has("pad"):
			label.add_theme_stylebox_override(&"normal", spacing(line["pad"]))
		match StringName(line.get("state", &"")):
			&"done":
				label.add_theme_color_override(&"font_color", DONE_COLOR)
			&"failed":
				label.add_theme_color_override(&"font_color", FAILED_COLOR)
			_:
				if bool(line.get("optional", false)):
					label.add_theme_color_override(&"font_color", OPTIONAL_COLOR)
		var box: VBoxContainer = _pinned if index < pins else _lines
		box.add_child(label)
		box.move_child(label, index if index < pins else index - pins)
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
func scroll_container() -> ScrollContainer:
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
			if child is Label and not child.is_queued_for_deletion():
				out.append((child as Label).text)
	return out
