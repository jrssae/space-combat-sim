class_name CommsLayout
extends RefCounted
## Where the comms panel's subtitle plate goes and how big its text is (architecture §18 D53). Pure: the window's size in, pixels
## out. The plate sits at the bottom center, between the chase view's corner gauges and radar; in the cockpit view, where the console's
## screens are, at the top instead, under the lines that stand there. The text never drops under a legible size, so a line reads at
## 960x540 as well as at 1080p. The panel measures the wrapped text and asks `plate` for the box, with the text already on the picture
## (the station tour's caption, the control hint): the plate goes above it, or under what stands at the top, never over it.

## Sizes at 1080 px high (scaled with the window), and the floors the text keeps in a small one.
const TEXT_PX: float = 26.0
const CALLSIGN_PX: float = 20.0
const MIN_TEXT_PX: int = 17
const MIN_CALLSIGN_PX: int = 14
const PAD_PX: float = 14.0
const MIN_PAD_PX: float = 8.0
## The plate's lowest edge above the window's bottom, and the window margin it keeps at the sides.
const BOTTOM_PX: float = 40.0
## The cockpit view: where the plate's top edge stands, over every cabin's screens and off the crosshair.
const COCKPIT_TOP_PX: float = 216.0
const COCKPIT_LEAST_WIDTH_PX: float = 700.0
const SIDE_MARGIN_PX: float = 48.0
## The plate is about half the window wide, clear of the chase view's plates, never narrower than this (so a small window still wraps at a
## sensible length).
const WIDTH_SHARE: float = 0.48
const MIN_WIDTH_PX: float = 460.0
## The gap the plate leaves above other text, at 1080 px high.
const CLEAR_PX: float = 10.0
## The callsign row's height as a multiple of its size.
const CALLSIGN_ROW: float = 1.4
## How wide one character of the HUD's monospace font is, as a multiple of its size.
const MONO_ADVANCE: float = 0.6

var scale: float = 1.0
var text_px: int = 0
var callsign_px: int = 0
var pad_px: float = 0.0
var width_px: float = 0.0
## The window's size, and the y of the plate's bottom edge; in the cockpit view its top edge's.
var viewport: Vector2 = Vector2.ZERO
var bottom_y: float = 0.0
var top_y: float = 0.0
var at_top: bool = false


## The layout for a window `viewport` pixels across. `cockpit`: the pilot looks out of the cabin.
static func compute(window: Vector2, cockpit: bool = false) -> CommsLayout:
	var layout := CommsLayout.new()
	layout.viewport = window
	layout.scale = maxf(window.y / 1080.0, 0.25)
	layout.text_px = maxi(roundi(TEXT_PX * layout.scale), MIN_TEXT_PX)
	layout.callsign_px = maxi(roundi(CALLSIGN_PX * layout.scale), MIN_CALLSIGN_PX)
	layout.pad_px = maxf(PAD_PX * layout.scale, MIN_PAD_PX)
	var room: float = maxf(window.x - 2.0 * SIDE_MARGIN_PX * layout.scale, 1.0)
	layout.width_px = clampf(window.x * WIDTH_SHARE, minf(MIN_WIDTH_PX, room), room)
	layout.bottom_y = window.y - BOTTOM_PX * layout.scale
	layout.top_y = COCKPIT_TOP_PX * layout.scale
	layout.at_top = cockpit
	if cockpit:  # beside the objectives, which stand at the right in the same rows
		layout.width_px = minf(layout.width_px, maxf(window.x - 2.0 * HudLayout.OBJECTIVES_ROOM_PX * layout.scale, COCKPIT_LEAST_WIDTH_PX * layout.scale))
	return layout


## The width the wrapped text has inside the plate.
func text_width() -> float:
	return width_px - 2.0 * pad_px


## The plate for a text `text_height` pixels tall: bottom-anchored and centered, so a longer line grows it upwards (never past
## the window's top edge), or in the cockpit view hung from its top edge and growing down. It is moved up over each box of `keep_clear`
## it would cover, at the top under each.
func plate(text_height: float, keep_clear: Array[Rect2] = []) -> Rect2:
	var height: float = pad_px + float(callsign_px) * CALLSIGN_ROW + text_height + pad_px
	var box := Rect2(Vector2((viewport.x - width_px) * 0.5, top_y if at_top else bottom_y - height), Vector2(width_px, height))
	for other: Rect2 in keep_clear:
		if not other.has_area() or not box.intersects(other):
			continue
		if at_top and other.get_center().y < viewport.y * 0.5:
			box.position.y = other.end.y + CLEAR_PX * scale
		else:
			box.position.y = minf(box.position.y, other.position.y - CLEAR_PX * scale - height)
	box.position.y = maxf(box.position.y, 0.0)
	return box


## The colour of a speaker's callsign: the category of a ship of theirs to `viewer` (the player's faction), as the radar and
## target box draw it: an ally, an enemy, or another people's civilian.
static func faction_color(faction: StringName, viewer: StringName = Factions.EARTH_ALLIANCE) -> Color:
	return TargetCategories.color_for(Factions.relation(viewer, faction))
