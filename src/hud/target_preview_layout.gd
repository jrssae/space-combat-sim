class_name TargetPreviewLayout
extends RefCounted
## Where the target preview's panel sits (architecture §18.20, M5-T43), pure: vertically centred at the side of the screen
## opposite the radial menu, the hull's drawing at the top, the title and the rows under it. Sizes are for a window 1080 px
## high and scale with the ring (`RadialLayout`) at the default text size, so the two shrink together in a narrow window. Larger text (`HudText`)
## moves what stands under the drawing apart and makes the panel wider and taller for it; the drawing keeps its height.

const PANEL_PX := Vector2(552.0, 624.0)
const PAD_PX: float = 24.0
## The drawing's height; its width is the panel's inside its padding.
const WIRE_HEIGHT_PX: float = 300.0
## Baselines from the panel's top.
const TITLE_Y_PX: float = 374.0
const SUBTITLE_Y_PX: float = 406.0
const FIRST_ROW_Y_PX: float = 456.0
const ROW_STEP_PX: float = 40.0
## A wrapped line of text (an objective) under the one before it.
const TEXT_STEP_PX: float = 28.0
const BAR_HEIGHT_PX: float = 20.0
## The hull bar starts this far from the panel's left and leaves this much at the right for the percentage.
const BAR_LEFT_PX: float = 110.0
const BAR_RIGHT_PX: float = 96.0
const CORNER_PX: float = 12.0
## Where the texts under the drawing start.
const TEXTS_Y_PX: float = PAD_PX + WIRE_HEIGHT_PX


## The ring's scale: 1 at 1080 px high, less when a narrow window shrinks the ring.
static func scale_for(viewport: Vector2) -> float:
	return RadialLayout.default_radius(viewport) / RadialLayout.OUTER_PX


## The scale of `panel`, from its height.
static func scale_of(panel: Rect2) -> float:
	return panel.size.y / down(PANEL_PX.y)


## Where what stands `y` px under the panel's top by default goes.
static func down(y: float) -> float:
	return TEXTS_Y_PX + (y - TEXTS_Y_PX) * HudText.larger()


## The panel: centred where the ring would be if it sat at the other side (`ring_right_side` is the ring's side).
static func panel_rect(viewport: Vector2, ring_right_side: bool = false) -> Rect2:
	var s: float = scale_for(viewport)
	var half: float = viewport.x * 0.5
	var size := Vector2(PANEL_PX.x * s, down(PANEL_PX.y) * s)
	if HudText.scale > 1.0:
		size.x = maxf(minf(size.x * HudText.scale, half - 2.0 * RadialLayout.SIDE_MARGIN_PX), size.x)
	var centre: Vector2 = RadialLayout.centre(viewport, not ring_right_side)
	# Inside its own half of the window.
	var low: float = (half if not ring_right_side else 0.0) + size.x * 0.5
	var high: float = (viewport.x if not ring_right_side else half) - size.x * 0.5
	centre.x = clampf(centre.x, minf(low, high), maxf(low, high))
	return Rect2(centre - size * 0.5, size)


## The hull's drawing inside `panel`.
static func wire_rect(panel: Rect2) -> Rect2:
	var s: float = scale_of(panel)
	return Rect2(panel.position + Vector2(PAD_PX, PAD_PX) * s, Vector2(panel.size.x - 2.0 * PAD_PX * s, WIRE_HEIGHT_PX * s))


## The hull bar of a row whose baseline is `baseline_y` (panel space).
static func bar_rect(panel: Rect2, baseline_y: float) -> Rect2:
	var s: float = scale_of(panel)
	var larger: float = HudText.larger()
	return Rect2(panel.position.x + (PAD_PX + BAR_LEFT_PX * larger) * s, baseline_y - (BAR_HEIGHT_PX - 3.0) * s,
			panel.size.x - (2.0 * PAD_PX + (BAR_LEFT_PX + BAR_RIGHT_PX) * larger) * s, BAR_HEIGHT_PX * s)
