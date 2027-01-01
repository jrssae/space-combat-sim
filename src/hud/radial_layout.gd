class_name RadialLayout
extends RefCounted
## Where a radial menu sits on screen (architecture §18.19, M5-T25), pure: the ring vertically centred at one side, its slices
## as polygons and the points their labels hang on. Sizes are for a window 1080 px high and scale with it. `RadialMenuView`
## draws from this; T43's target panel takes the opposite side.
##
## With larger text (`HudText`) the whole ring grows as its labels do, as far as the window has room between the heading and the lines under
## it, so every label fits its slice as it does at the default size. For smaller text it keeps its size.

const OUTER_PX: float = 276.0
const INNER_PX: float = 108.0
## The ring's centre from the near side edge.
const CENTRE_X_PX: float = 432.0
## Where the labels' middle line sits, between the hub and the rim.
const LABEL_RADIUS_PX: float = 196.0
const SIDE_MARGIN_PX: float = 24.0
## The heading's baseline from the top, and the hint's below the ring.
const HEADING_Y_PX: float = 72.0
const HINT_BELOW_PX: float = 60.0
## The detail line (the highlighted entry's long text) under the hint.
const DETAIL_BELOW_PX: float = 96.0
## How much closer the hint comes, and how much farther the detail line goes, as the ring grows to twice its size.
const HINT_CLOSER_PX: float = 24.0
const DETAIL_FARTHER_PX: float = 4.0
## What a larger ring leaves free over it for the heading, and under it for those two lines.
const OVER_RING_PX: float = 100.0
const UNDER_RING_PX: float = 127.0
# Arc steps per slice outline: smooth at 4K, a few dozen points per ring.
const _ARC_STEPS: int = 12
# The gap left at the bottom of a ring of one, radians.
const _SEAM_RAD: float = 1e-3


static func scale_for(viewport: Vector2) -> float:
	return maxf(viewport.y / 1080.0, 0.25)


static func outer_radius(viewport: Vector2) -> float:
	var larger: float = HudText.larger()
	if larger <= 1.0:
		return default_radius(viewport)
	var room: float = (viewport.y - (OVER_RING_PX + UNDER_RING_PX) * scale_for(viewport)) * 0.5
	return maxf(minf(_within(viewport, OUTER_PX * larger), room), default_radius(viewport))


## The ring's radius at the default text size.
static func default_radius(viewport: Vector2) -> float:
	return _within(viewport, OUTER_PX)


# A narrow window shrinks the ring rather than letting it run off the side.
static func _within(viewport: Vector2, radius_px: float) -> float:
	return minf(radius_px * scale_for(viewport), maxf((viewport.x * 0.5 - SIDE_MARGIN_PX) * 0.5, 8.0))


## How far under the ring the middle of the hint is, and of the detail line (`detail`), px.
static func line_below(viewport: Vector2, detail: bool) -> float:
	var grown: float = outer_radius(viewport) / default_radius(viewport) - 1.0
	return (DETAIL_BELOW_PX + DETAIL_FARTHER_PX * grown if detail else HINT_BELOW_PX - HINT_CLOSER_PX * grown) * default_radius(viewport) / OUTER_PX


static func inner_radius(viewport: Vector2) -> float:
	return outer_radius(viewport) * INNER_PX / OUTER_PX


static func label_radius(viewport: Vector2) -> float:
	return outer_radius(viewport) * LABEL_RADIUS_PX / OUTER_PX


## The ring's centre: vertically centred, at the left side or (`right_side`) the right.
static func centre(viewport: Vector2, right_side: bool = false) -> Vector2:
	var r: float = outer_radius(viewport)
	# Inside its own half of the window, whatever the window's shape.
	var x: float = clampf(CENTRE_X_PX * scale_for(viewport), r + SIDE_MARGIN_PX, maxf(viewport.x * 0.5 - r, r + SIDE_MARGIN_PX))
	var y: float = viewport.y * 0.5
	if r > default_radius(viewport):
		y = clampf(y, OVER_RING_PX * scale_for(viewport) + r, maxf(viewport.y - UNDER_RING_PX * scale_for(viewport) - r, OVER_RING_PX * scale_for(viewport) + r))
	return Vector2(viewport.x - x if right_side else x, y)


## The screen direction (y down) of an angle measured clockwise from straight up.
static func direction(angle: float) -> Vector2:
	return Vector2(sin(angle), -cos(angle))


## The outline of slice `index` of `count` between the hub and the rim, closed, clockwise from its hub corner. A ring of one is
## the whole annulus but for a hairline seam at the bottom, so it stays one simple polygon.
static func slice_polygon(at: Vector2, inner: float, outer: float, index: int, count: int) -> PackedVector2Array:
	var half: float = minf(PI / float(maxi(count, 1)), PI - _SEAM_RAD)
	var mid: float = RadialMenu.slice_angle(index, count)
	# Wide slices (a ring of one to three) get more steps, so their arcs stay as smooth as narrow ones.
	var steps: int = maxi(_ARC_STEPS, ceili(float(_ARC_STEPS) * half / (PI / 4.0)))
	var points := PackedVector2Array()
	for k: int in steps + 1:
		points.append(at + direction(mid - half + 2.0 * half * float(k) / float(steps)) * inner)
	for k: int in steps + 1:
		points.append(at + direction(mid + half - 2.0 * half * float(k) / float(steps)) * outer)
	return points


## The spoke between slice `index` and the one before it: from the hub to the rim. A ring of one has none to draw.
static func spoke(at: Vector2, inner: float, outer: float, index: int, count: int) -> PackedVector2Array:
	var dir: Vector2 = direction(RadialMenu.slice_angle(index, count) - PI / float(maxi(count, 1)))
	return PackedVector2Array([at + dir * inner, at + dir * outer])


## The middle of slice `index`'s label block.
static func label_pos(at: Vector2, radius: float, index: int, count: int) -> Vector2:
	return at + direction(RadialMenu.slice_angle(index, count)) * radius


## The tip of the stick's pointer in the hub for a direction `v` (x right, y up, 0..1).
static func pointer_tip(at: Vector2, inner: float, v: Vector2) -> Vector2:
	return at + Vector2(v.x, -v.y).limit_length(1.0) * inner * 0.88
