class_name ScrollText
extends ScrollContainer
## A part of a menu page that is longer than its room and scrolls without the focus: the right panel's text, a debrief's middle.
## `MenuFrame` hands on the right stick, the wheel, and the page keys.

## A page step keeps this many lines in view.
const PAGE_OVERLAP_LINES: float = 1.0

var _at: float = 0.0  # how far down it is, px, with the part of a pixel a slow stick adds up


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED


## The line that says how to scroll with the device in hand, its controls marked; `keys` are the page's.
static func hint(keys: String) -> String:
	if DeviceInUse.current() == InputSource.Device.PAD:
		return "More: " + ControlSymbols.mark("pad:rs:ud")
	return "More: %s or %s" % [ControlSymbols.mark("mouse:wheel"), keys]


## Whether what it holds is taller than its room.
func can_scroll() -> bool:
	return _most() > 0.5


## How tall what it holds is.
func content_height() -> float:
	var tallest: float = 0.0
	for child: Node in get_children():
		if child is Control and (child as Control).visible:
			tallest = maxf(tallest, (child as Control).get_combined_minimum_size().y)
	return tallest


## Moves by `px`, down when positive, to its ends at most.
func scroll_by(px: float) -> void:
	if absf(_at - float(scroll_vertical)) >= 1.0:
		_at = scroll_vertical  # the bar was dragged
	_at = clampf(_at + px, 0.0, _most())
	scroll_vertical = roundi(_at)


func scroll_to_top() -> void:
	_at = 0.0
	scroll_vertical = 0


## Moves by `lines` lines of body text.
func scroll_lines(lines: float) -> void:
	scroll_by(lines * line_height())


## Moves by its own height (`by` 1 down, -1 up), less a line that stays in view.
func scroll_page(by: int) -> void:
	scroll_by(by * maxf(size.y - PAGE_OVERLAP_LINES * line_height(), line_height()))


func line_height() -> float:
	return get_theme_font(&"font", &"Label").get_height(get_theme_font_size(&"font_size", &"Label"))


func _most() -> float:
	return maxf(content_height() - size.y, 0.0)
