class_name VortexBurst
extends RefCounted
## A jump point's opening starburst (Q149), one per vortex: a small star at the mouth's centre swells, then its rays shoot
## forward and become the funnel's walls, starting at its size, the walls filling in round them; its core goes back along the
## axis with the funnel's base while the rim widens in the mouth's plane, so star and funnel stay one shape from any side.

## The starburst, the same for every jump point, in shares of the mouth's radius: its size as it appears and its whole size;
## its spin, rad/s; and how long its rays take to pass from the star onto the unfolding funnel's walls, s.
static var FROM_SIZE: float = VortexLook.number("burst", "from_size", 0.03)
static var MAX_SIZE: float = VortexLook.number("burst", "max_size", 0.26)
static var SPIN: float = VortexLook.number("burst", "spin", 0.12)
static var HANDOVER_S: float = VortexLook.number("burst", "handover_s", 0.15)

## Its radius now, a share of the mouth's, before the perspective that keeps its size on screen.
var share: float = 0.0
var _rays_on: bool = false


## Its radius `age_s` into an opening timed by `timing`, a share of the mouth's.
func size(timing: VortexTiming, age_s: float) -> float:
	return lerpf(FROM_SIZE, MAX_SIZE, timing.burst_swell(age_s))


## How far its rays have passed onto the funnel's walls, 0..1.
func handed(timing: VortexTiming, age_s: float) -> float:
	var grow_from: float = timing.lead_s + VortexTiming.FLASH_S
	return smoothstep(grow_from, grow_from + HANDOVER_S, age_s)


## Its rays' level on the funnel's walls, 0..1: up as they pass onto the walls, then melting into the walls as these fill in
## round them.
func on_walls(timing: VortexTiming, age_s: float) -> float:
	return handed(timing, age_s) * (1.0 - smoothstep(0.5, 1.0, timing.burst_fill(age_s)))


## Draws it on `vortex`'s flash quad and funnel at `level`, the funnel `depth_m` deep now, seen from `cam_local`. Its core sits on
## the funnel's base; it grows by as much as the camera's distance shrinks it, so on screen it only grows; its white core holds a
## moment inside the widening ring, then fades into the throat.
func draw(vortex: JumpVortex, level: float, depth_m: float, cam_local: Vector3) -> void:
	var timing: VortexTiming = vortex.timing
	var age_s: float = vortex.age_s
	var quad: MeshInstance3D = vortex.flash_quad
	quad.position = Vector3(0.0, 0.0, depth_m)
	share = size(timing, age_s)
	var away: float = clampf(cam_local.distance_to(quad.position) / maxf(cam_local.length(), 1.0), 1.0, 4.0)
	quad.scale = Vector3.ONE * vortex.fit.mouth_radius_m * share * away
	var seed: float = _seed(vortex)
	var turn: float = age_s * SPIN + seed
	var fill: float = timing.burst_fill(age_s)
	var rays: float = level * (1.0 - handed(timing, age_s))
	quad.set_instance_shader_parameter(&"burst_state", Vector4(rays, timing.burst_core(age_s), turn, seed))
	vortex.funnel.set_instance_shader_parameter(&"vortex_rays", Vector4(on_walls(timing, age_s), fill, turn, seed))
	_rays_on = true


## Takes its rays off `funnel`'s walls once the opening is over.
func clear_walls(funnel: MeshInstance3D) -> void:
	if _rays_on:
		_rays_on = false
		funnel.set_instance_shader_parameter(&"vortex_rays", Vector4(0.0, 1.0, 0.0, 0.0))


# A seed that varies this opening's rays from other points' and `vortex`'s own last opening's.
static func _seed(vortex: JumpVortex) -> float:
	return float((vortex.get_instance_id() + vortex.openings * 7) % 97) * 0.31
