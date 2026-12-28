class_name WireFraming
extends RefCounted
## How the target preview looks at a hull (architecture §18.20, M5-T43), pure: the hull turns about its own up axis under a
## fixed orthographic view from a little above, sized from its bounding box so a Starfury and a Saturn 8 both fill the
## panel at every angle of the turn.

## The turn, degrees a second, and where it starts (from ahead and well to one side, so a long hull shows its length).
const TURN_DEG_S: float = 15.0
const START_YAW_DEG: float = 125.0
## The camera looks down on the hull by this, degrees.
const ELEVATION_DEG: float = 20.0
## Share of the view the hull takes at its widest.
const FILL: float = 0.9
## The HUD's damage wireframes hold still: the bow toward the camera, turned this far to show a side, seen from
## this far above. The camera stands on +Z, so a yaw of 180 degrees faces the bow (-Z) at it.
const FIXED_YAW_DEG: float = 150.0
const FIXED_ELEVATION_DEG: float = 30.0


## The hull's yaw `seconds` after it was highlighted, radians.
static func yaw_at(seconds: float) -> float:
	return deg_to_rad(fposmod(START_YAW_DEG + TURN_DEG_S * seconds, 360.0))


## The widest the box gets across the view over a whole turn about its centre: half the diagonal of its plan.
static func half_width(bounds: AABB) -> float:
	return Vector2(bounds.size.x, bounds.size.z).length() * 0.5


## The tallest it gets, seen from `elevation_deg` above.
static func half_height(bounds: AABB, elevation_deg: float = ELEVATION_DEG) -> float:
	var e: float = deg_to_rad(elevation_deg)
	return bounds.size.y * 0.5 * cos(e) + half_width(bounds) * sin(e)


## The height of an orthographic view of `aspect` (width / height) that holds the box through the turn. Never zero.
static func view_height(bounds: AABB, aspect: float, elevation_deg: float = ELEVATION_DEG, fill: float = FILL) -> float:
	return height_of(Vector2(half_width(bounds), half_height(bounds, elevation_deg)), aspect, fill)


## The same for a hull whose own reach over the turn is known (`reach_of`), half its width and half its height.
static func height_of(reach: Vector2, aspect: float, fill: float = FILL) -> float:
	return maxf(maxf(2.0 * reach.y, 2.0 * reach.x / maxf(aspect, 0.01)) / maxf(fill, 0.01), 0.01)


## How far `points` (in the hull's frame) reach across and up the view over a whole turn about `center`: tighter than the box, whose
## corners most hulls leave empty.
static func reach_of(points: PackedVector3Array, center: Vector3, elevation_deg: float = ELEVATION_DEG) -> Vector2:
	var e: float = deg_to_rad(elevation_deg)
	var out := Vector2.ZERO
	for point: Vector3 in points:
		var p: Vector3 = point - center
		var r: float = Vector2(p.x, p.z).length()
		out = Vector2(maxf(out.x, r), maxf(out.y, absf(p.y) * cos(e) + r * sin(e)))
	return out


## A sphere about the box's centre that holds it: the camera stands off by it and the depth range spans it.
static func radius(bounds: AABB) -> float:
	return maxf(bounds.size.length() * 0.5, 0.01)


## Where the camera sits, the box's centre at the origin: `distance` away, `elevation_deg` above the horizon, on +Z.
static func camera_offset(distance: float, elevation_deg: float = ELEVATION_DEG) -> Vector3:
	var e: float = deg_to_rad(elevation_deg)
	return Vector3(0.0, sin(e), cos(e)) * distance


## The height of an orthographic view of `aspect` (width / height) that holds the box turned by `yaw` (radians) about its
## centre and seen from `elevation_deg` above, with nothing to spare for a turn. Never zero.
static func fixed_view_height(bounds: AABB, yaw: float, aspect: float, elevation_deg: float = FIXED_ELEVATION_DEG,
		fill: float = FILL) -> float:
	var e: float = deg_to_rad(elevation_deg)
	var reach := Vector2.ZERO
	for i: int in 8:
		var p: Vector3 = Basis(Vector3.UP, yaw) * (bounds.get_endpoint(i) - bounds.get_center())
		reach = Vector2(maxf(reach.x, absf(p.x)), maxf(reach.y, absf(p.y * cos(e) - p.z * sin(e))))
	return maxf(maxf(2.0 * reach.y, 2.0 * reach.x / maxf(aspect, 0.01)) / maxf(fill, 0.01), 0.01)
