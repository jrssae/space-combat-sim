class_name GateShotSun
extends RefCounted
## Which side the gate jump's last takes film the ship from (`GateShotDirector`): the sunlit one, whichever way the gate faces. Of the takes
## tagged `slows` that keep clear and land on a new angle, one that sees the hull about as brightly lit as any does, the sun well out of the
## picture. Pure but for the takes' tests it is given.

## A take plays when it sees the hull at least this share as bright as the best one.
const NEAR_BEST: float = 0.85
## The sun stays this far outside the picture's corners, degrees: its disc and glare.
const SUN_MARGIN_DEG: float = 4.0
const ASPECT: float = 16.0 / 9.0
## A take is judged this often, s.
const SAMPLE_S: float = 0.4


## The take to cut to from take `previous`, `left_s` before control returns: `ctx` as in `GateShotDirector.begin_arrival`, `fresh` and `usable` its tests
## (`func(slot, id) -> bool`). A take that stands still shows the speed go, so one riding with the ship plays only where none of those is lit
## well enough. "" when the sun is unknown or no take will do.
static func pick(rng: RandomNumberGenerator, pool: GateShotPool, ctx: Dictionary, left_s: float, previous: String, fresh: Callable,
		usable: Callable) -> String:
	var to_sun: Vector3 = ctx.get("to_sun", Vector3.ZERO)
	if to_sun.is_zero_approx():
		return ""
	var slot: StringName = GateShotPool.ARRIVAL_OUT
	var light: Dictionary = {}
	for id: String in pool.ids(slot):
		if id != previous and pool.when(slot, id) == GateShotPool.SLOWS:
			light[id] = brightness(pool, id, ctx, left_s, to_sun.normalized())
	var order: Array = light.keys()
	order.sort_custom(func(a: String, b: String) -> bool: return light[a] > light[b])
	var best: float = 0.0
	var stands := PackedStringArray()
	var rides := PackedStringArray()
	for id: String in order:  # the brightest first: the dim ones are never tested for room, which takes many ray casts
		if float(light[id]) <= 0.0 or float(light[id]) < best * NEAR_BEST:
			break
		if bool(fresh.call(slot, id)) and bool(usable.call(slot, id)):
			best = maxf(best, light[id])
			(rides if _rides(pool, id) else stands).append(id)
	var choices: PackedStringArray = rides if stands.is_empty() else stands
	return choices[rng.randi_range(0, choices.size() - 1)] if not choices.is_empty() else ""


## How well take `id` shows the hull in the sun (`lit`), played from `left_s` before control returns until then (0..1, the mean
## over the take); 0 when the sun comes into the picture.
static func brightness(pool: GateShotPool, id: String, ctx: Dictionary, left_s: float, to_sun: Vector3) -> float:
	var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": pool.keys(GateShotPool.ARRIVAL_OUT, id, String(ctx["gate_actor"]))})
	if not bool(made["ok"]):
		return 0.0
	var since_s: float = float(ctx["clear_m"]) / JumpPassageRules.EXIT_MPS + JumpPassageRules.SLOW_S - left_s
	var plays_s: float = clampf(left_s, 0.0, pool.max_s(GateShotPool.ARRIVAL_OUT, id))
	var count: int = ceili(plays_s / SAMPLE_S) + 1
	var sum: float = 0.0
	for i: int in count:
		var t: float = plays_s * i / maxi(count - 1, 1)
		var ship: Transform3D = GateShotClearance.way_out_pose(ctx, since_s + t)
		var pose: CinematicShot.Pose = (made["shot"] as CinematicShot).pose_at(t, func(actor: String) -> Variant:
				if actor == GateShotPool.SLOWED_ACTOR:
					return ctx["slowed_pose"]
				return (ctx["gate"] as Jumpgate).global_transform if actor == String(ctx["gate_actor"]) else ship, Callable())
		if in_picture(pose, to_sun):
			return 0.0
		sum += lit(ship.basis.inverse() * to_sun, ship.affine_inverse() * pose.transform.origin, ctx.get("half_m", Vector3.ONE))
	return sum / count


## How well a box, half its size `half`, shows itself lit from `to_sun` to `eye` (both in the box's frame): how brightly the faces it shows
## are lit, times the share of them in the sun at all, so a bright bow never makes up for a long dark flank. 0 (all in shadow) to 1.
static func lit(to_sun: Vector3, eye: Vector3, half: Vector3) -> float:
	var seen: float = 0.0
	var sunny: float = 0.0
	var light: float = 0.0
	var toward: Vector3 = eye.normalized()
	for axis: int in 3:
		var area: float = half[(axis + 1) % 3] * half[(axis + 2) % 3] * absf(toward[axis])
		var falls: float = maxf(to_sun[axis] * signf(toward[axis]), 0.0)
		seen += area
		sunny += area if falls > 0.0 else 0.0
		light += area * falls
	return light * sunny / maxf(seen * seen, 1e-6)


## Whether the sun, toward `to_sun`, stands in the picture `pose` takes or close beside it.
static func in_picture(pose: CinematicShot.Pose, to_sun: Vector3) -> bool:
	var corner: float = atan(tan(deg_to_rad(pose.fov) * 0.5) * Vector2(ASPECT, 1.0).length())
	return (-pose.transform.basis.z).angle_to(to_sun) < corner + deg_to_rad(SUN_MARGIN_DEG)


static func _rides(pool: GateShotPool, id: String) -> bool:
	for key: Dictionary in pool.keys(GateShotPool.ARRIVAL_OUT, id, ""):
		if String((key["position"] as Dictionary).get("actor", "")) == GateShotPool.PLAYER_ACTOR:
			return true
	return false
