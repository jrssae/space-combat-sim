class_name HudHitsLayout
extends RefCounted
## Turns the sides the ship was hit from (`HudInput.hit_sides`) into arcs round the crosshair, pure: up for ahead of or over the pilot's
## view, down for behind, as the arrows to things off screen point.

## Half as wide as an arc is, rad: a shot from near dead ahead comes from no side in particular, so its arc is wider.
const SIDE_HALF: float = 0.42
const AHEAD_HALF: float = 1.2
## A shot from behind the pilot pulls its arc down by this many times how far behind it came from: enough that only one from right overhead
## still points up.
const BEHIND_DOWN: float = 1.5
const RADIUS_PX: float = 96.0


## Fills `f.hit_arcs`, their middle and how strongly the hull flashes.
static func compute(input: HudInput, f: HudFrame) -> void:
	f.hit_flash = clampf(input.hit_flash, 0.0, 1.0)
	f.hit_centre = f.boresight_pos if f.boresight_visible and f.view_area.has_point(f.boresight_pos) else f.view_area.get_center()
	f.hit_radius_px = RADIUS_PX * f.scale
	var view: Basis = input.camera_transform.basis.orthonormalized().transposed()
	for side: Vector4 in input.hit_sides:
		f.hit_arcs.append(_arc(view * Vector3(side.x, side.y, side.z), side.w))
	if not f.hit_arcs.is_empty():
		f.items.append(HudSurface.HIT)


# `(angle, half, strength)` of the arc for a shot from `from` (unit, the camera's frame: right, up, back).
static func _arc(from: Vector3, strength: float) -> Vector3:
	var across := Vector2(from.x, -from.y + maxf(from.z, 0.0) * BEHIND_DOWN)
	var half: float = lerpf(AHEAD_HALF, SIDE_HALF, smoothstep(0.05, 0.4, across.length())) if from.z < 0.0 else SIDE_HALF
	return Vector3(across.angle() if across.length() > 1e-3 else -PI * 0.5, half, strength)
