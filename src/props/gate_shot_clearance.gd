class_name GateShotClearance
extends RefCounted
## Whether a gate jump take's camera keeps clear (`GateShotDirector`): of every collision surface (the gate's arms, the station,
## rocks, capital hulls) and every planet, and in sight of the ship it films, sampled along the take where its stage may play it.
## Physics queries: main thread only.

## The least room the camera keeps from any collision surface, m.
const CLEAR_M: float = 40.0
## Above a planet's atmosphere by at least this, m.
const PLANET_MARGIN_M: float = 2000.0
## The clearance test samples a take this often, s.
const SAMPLE_S: float = 0.25
## A take may lose sight of the ship behind something for at most this share of its samples.
const MAX_BLOCKED_SHARE: float = 0.2
## What a camera keeps clear of and cannot see through: the gate's arms, the station, rocks and capital hulls.
const SOLID_MASK: int = CollisionLayers.ROCK | CollisionLayers.CAPITAL | CollisionLayers.HELD_WRECK


## Whether a run-in take (approach or mouth) keeps clear wherever the stage may play it (`ctx` as in `GateShotDirector.begin`).
static func is_clear(pool: GateShotPool, slot: StringName, id: String, ctx: Dictionary) -> bool:
	if pool.forms(slot, id):
		return GateShotForming.departure_clear(pool, id, ctx)
	var arrival: float = ctx["arrival_s"]
	var cut: float = pool.cut_s(arrival)
	var starts: Array[float] = []
	match slot:
		GateShotPool.APPROACH:
			starts = [0.0, cut * 0.5, maxf(cut - GateShotPool.TAKE_MAX_S, 0.0)]
		_:
			starts = [cut, maxf(arrival - GateShotPool.TAKE_MAX_S * 0.5, cut), arrival + 1.0]
	var times := PackedFloat32Array()  # run-in seconds
	for start: float in starts:
		var t: float = 0.0
		while t <= pool.max_s(slot, id) + 1e-3:
			times.append(start + t)
			t += SAMPLE_S
	var order: Array = Array(times)
	order.sort()
	var sorted := PackedFloat32Array(order)
	var travel: PackedFloat32Array = GateAutopilot.run_in_travel_m(sorted, ctx["to_plane_m"], ctx["open_in_s"], ctx["speed_mps"],
			ctx["capability"])
	var ship: Ship = ctx["ship"]
	var axis: Vector3 = ctx["axis"]
	var at_time: Dictionary = {}
	for i: int in sorted.size():
		at_time[snappedf(sorted[i], 1e-3)] = Transform3D(ship.global_transform.basis, ship.global_transform.origin + axis * travel[i])
	var ok: bool = true
	for start: float in starts:
		var sample := PackedFloat32Array()
		var poses: Array[Transform3D] = []
		var watch := PackedByteArray()
		var t: float = 0.0
		while t <= pool.max_s(slot, id) + 1e-3:
			sample.append(t)
			poses.append(at_time.get(snappedf(start + t, 1e-3), ship.global_transform))
			watch.append(1 if start + t < arrival - 0.3 else 0)
			t += SAMPLE_S
		ok = ok and take_clear(pool, slot, id, ctx, sample, poses, watch)
	return ok


## Whether hold take `id`'s camera keeps clear and, when `sees_wingman`, sees the watched wingman, held where it is now (the
## gate's own take films the gate: an arm may hide the wingman).
static func hold_clear(pool: GateShotPool, slot: StringName, id: String, ctx: Dictionary, sees_wingman: bool) -> bool:
	var sample := PackedFloat32Array()
	var poses: Array[Transform3D] = []
	var watch := PackedByteArray()
	var t: float = 0.0
	var pose: Transform3D = (ctx["lead_pose_now"] as Callable).call() if ctx.get("lead_pose_now") is Callable else ctx["lead_pose"]
	var sees: int = 1 if sees_wingman else 0
	while t <= pool.max_s(slot, id) + 1e-3:
		sample.append(t)
		poses.append(pose)
		watch.append(sees)
		t += SAMPLE_S
	return take_clear(pool, slot, id, ctx, sample, poses, watch)


## Where the ship is on its way out of the gate, `since_s` after it came out of the ring (`ctx` as in `GateShotDirector.begin_arrival`): back
## from where it has slowed down, for the passage takes it out of the ring, deeper than the gate's placing point.
static func way_out_pose(ctx: Dictionary, since_s: float) -> Transform3D:
	var slowed: Transform3D = ctx["slowed_pose"]
	var to_go_m: float = float(ctx["clear_m"]) + JumpPassageRules.slow_m() - JumpPassageRules.way_m(since_s, ctx["clear_m"])
	return Transform3D((ctx["arrival_pose"] as Transform3D).basis, slowed.origin + slowed.basis.z.normalized() * to_go_m)


## Whether a way-back take keeps clear: the vortex opening (the ship not yet out) or the ship's way out along its exit path,
## seen once it is out in front of the mouth (`ctx` as in `GateShotDirector.begin_arrival`). A take of the slowing down is tested where it
## plays, and nothing at all may stand before the hull.
static func arrival_clear(pool: GateShotPool, slot: StringName, id: String, ctx: Dictionary) -> bool:
	var gate: Jumpgate = ctx["gate"]
	var coming_out: bool = slot == GateShotPool.ARRIVAL_OUT
	var slows: bool = coming_out and pool.when(slot, id) == GateShotPool.SLOWS
	var starts: Array[float] = [0.0]
	if slows:
		var clear_s: float = float(ctx["clear_m"]) / JumpPassageRules.EXIT_MPS
		starts = [clear_s + GateShotPool.SLOWS_AFTER_S, clear_s + JumpPassageRules.SLOW_S - pool.max_s(slot, id)]
	elif coming_out:
		starts.append_array([3.0, 6.0, 9.0])
	var ok: bool = true
	for start: float in starts:
		var sample := PackedFloat32Array()
		var poses: Array[Transform3D] = []
		var watch := PackedByteArray()
		var t: float = 0.0
		while t <= pool.max_s(slot, id) + 1e-3:
			var pose: Transform3D = way_out_pose(ctx, start + t) if coming_out else ctx["arrival_pose"]
			sample.append(t)
			poses.append(pose)
			watch.append(1 if coming_out and gate.local_of(pose.origin).z < -CLEAR_M else 0)
			t += SAMPLE_S
		ok = ok and take_clear(pool, slot, id, ctx, sample, poses, watch, ctx.get("half_m", Vector3.ZERO) if slows else Vector3.ZERO)
	return ok


# One take's camera, sampled at `sample` (s into it) with the ship at `poses`, kept clear of every solid and planet, and in sight
# of the ship at the samples `watch` marks; with the hull's half extents given, of the whole hull at each of them.
static func take_clear(pool: GateShotPool, slot: StringName, id: String, ctx: Dictionary, sample: PackedFloat32Array, poses: Array[Transform3D],
		watch: PackedByteArray, half: Vector3 = Vector3.ZERO) -> bool:
	var gate: Jumpgate = ctx["gate"]
	var ship: Ship = ctx["ship"]
	var gate_actor: String = ctx["gate_actor"]
	var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": pool.keys(slot, id, gate_actor)})
	if not bool(made["ok"]):
		return false
	var cameras: PackedVector3Array = GateShotPool.camera_path(made["shot"], sample,
			func(actor: String, i: int) -> Variant:
				if actor == GateShotPool.SLOWED_ACTOR:
					return ctx["slowed_pose"]
				return gate.global_transform if actor == gate_actor else poses[i])
	var space: PhysicsDirectSpaceState3D = ctx.get("space")
	var planet: ReferenceFrame.Candidate = ctx.get("planet")
	var blocked: int = 0
	var looked: int = 0
	for i: int in cameras.size():
		if planet != null and cameras[i].distance_to(planet.position) < planet.radius_m + planet.atmosphere_top_m + PLANET_MARGIN_M:
			return false
		if space == null:
			continue
		if inside(space, cameras[i], ship):
			return false
		if watch[i] == 1:
			looked += 1
			if view_blocked(space, cameras[i], poses[i].origin, ship):
				blocked += 1
			if half != Vector3.ZERO and _hull_covered(space, gate, cameras[i], poses[i], half, ship):
				return false
	return looked == 0 or float(blocked) / float(looked) <= MAX_BLOCKED_SHARE


# The camera sits within `CLEAR_M` of something solid (the gate's arms, the station, a rock).
static func inside(space: PhysicsDirectSpaceState3D, at: Vector3, ship: Ship) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = CLEAR_M
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, at)
	query.collision_mask = SOLID_MASK
	query.exclude = _own(ship)
	return not space.intersect_shape(query, 1).is_empty()


# Something solid stands between the camera and the ship.
static func view_blocked(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, ship: Ship) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, SOLID_MASK, _own(ship))
	return not space.intersect_ray(query).is_empty()


# Something stands between the camera and a part of the hull: a solid, or the vortex's flare, seen from beside the funnel.
static func _hull_covered(space: PhysicsDirectSpaceState3D, gate: Jumpgate, from: Vector3, pose: Transform3D, half: Vector3, ship: Ship) -> bool:
	var into: Transform3D = gate.vortex.true_frame().affine_inverse()
	var eye: Vector3 = into * from
	for k: int in 8:
		var corner: Vector3 = pose * (half * Vector3(1.0 if k & 1 else -1.0, 1.0 if k & 2 else -1.0, 1.0 if k & 4 else -1.0))
		if view_blocked(space, from, corner, ship):
			return true
		var there: Vector3 = into * corner
		if eye.z > 0.0 and there.z < 0.0:
			var crosses: Vector3 = eye.lerp(there, eye.z / (eye.z - there.z))
			if Vector2(crosses.x / gate.vortex.fit.mouth_half_width_m, crosses.y / gate.vortex.fit.mouth_radius_m).length() < 1.0:
				return true
	return false


static func _own(ship: Ship) -> Array[RID]:
	var out: Array[RID] = []
	for body: PhysicsBody3D in ship.own_bodies():
		out.append(body.get_rid())
	return out
