class_name VortexShape
extends RefCounted
## The funnel of a jump vortex as it is drawn at one moment, unfolding, open or folding: what the picture is set from and what a
## hull inside it is measured against. Pure.

## How far it has unfolded from its center toward the rim, a share of the mouth's radius.
var shown: float = 1.0
## Its depth now, the depth it is unfolding to, and the mouth's half height, m.
var depth_m: float = 0.0
var full_m: float = 0.0
var radius_m: float = 1.0
## While it opens, its unfolded rim stays in the mouth's plane; folding, it goes back into the base.
var opening: bool = true

var _rim: float = 0.0  # the depth share of its rim


## The funnel of `fit` at `age_s` of `timing`; `ring_start` and `shallow` as `JumpVortex` has them, `burst` its starburst.
func _init(fit: VortexFit, timing: VortexTiming, age_s: float, burst: VortexBurst, ring_start: float, shallow: float) -> void:
	var grown: float = timing.growth(age_s)
	# Wide and shallow as it starts to unfold, the full funnel once open.
	full_m = fit.depth_m * lerpf(shallow, 1.0, smoothstep(0.0, 0.7, grown))
	# Opening, the funnel starts at the starburst's size, its rays shooting forward to form its walls: its rim widens in the
	# mouth's plane while its base goes back with the star's core. Otherwise a point's funnel springs out as a ring, then grows,
	# and a gate's grows from its center.
	opening = age_s < timing.close_from_s
	depth_m = full_m * (maxf(timing.burst_travel(age_s), 1e-3) if opening else 1.0)
	shown = lerpf(burst.size(timing, age_s), 1.0, grown) if opening and grown > 0.0 else lerpf(ring_start * minf(grown * 10.0, 1.0), 1.0, grown)
	radius_m = fit.mouth_radius_m
	_rim = VortexTransit.depth_share_at(shown)


## The funnel of `fit` fully open.
static func whole(fit: VortexFit) -> VortexShape:
	var timing := VortexTiming.new()
	return VortexShape.new(fit, timing, timing.open_at_s, VortexBurst.new(), 0.0, 1.0)


## How far behind the mouth's plane its wall lies at radius share `s`, m; 0 past its rim, where nothing may stand behind that plane.
func wall_m(s: float) -> float:
	if s >= shown:
		return 0.0
	var deep: float = VortexTransit.depth_share_at(s)
	return depth_m * ((deep - _rim) / maxf(1.0 - _rim, 1e-4) if opening else deep)
