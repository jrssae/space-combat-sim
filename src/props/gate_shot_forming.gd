class_name GateShotForming
extends RefCounted
## The gate jump's takes of the jump point forming as a whole, for `GateShotDirector`. On the way back (Q147) the arms' glow
## take and a forming take are picked as a pair whose cut lands on a new angle. On the way in (Q156) a gate-wide take plays as
## the gate activates, the player's ship small in the foreground flying in, or one riding with the ship, large in the foreground
## with the vortex forming beyond it (Q159): from the arms' first glow until the vortex is open,
## then the close mouth takes hold the entry (when none keeps clear, the director keeps the mouth's usual timing). Pure but for the clearance's physics queries (main thread).

## How far the ship stays ahead of a departure forming take's camera along the gate's axis, m: flying in, never past it.
const AHEAD_M: float = 50.0

## Seconds from the gate's activation to the departure vortex being open: the arms' glow, the flash and the unfolding.
static func departure_opening_s() -> float:
	return GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S


## The departure's forming take on the run-in's clock (`ctx` as in `GateShotDirector.begin`, with `activates_in_s` when the
## gate is already activating): `[start, end]`, from the arms' first glow (or a second into the run-in, so it never opens it)
## until the vortex is open (`GateFacing.OPEN_SLACK_S` before the ship reaches the mouth); empty when less than a feature's
## least is left of it.
static func departure_window(ctx: Dictionary) -> PackedFloat32Array:
	var arrival: float = ctx["arrival_s"]
	var activates: float = float(ctx.get("activates_in_s", INF))
	if not is_finite(activates):
		activates = arrival - GateFacing.OPEN_SLACK_S - departure_opening_s()  # the run-in asks for it just in time
	var open_at: float = activates + departure_opening_s()
	var start: float = maxf(activates, GateShotPool.MIN_HOLD_S)
	if open_at - start < GateShotPool.FEATURE_MIN_S:
		return PackedFloat32Array()
	return PackedFloat32Array([start, open_at])


## Where the run-in brings the ship `t` seconds after it began (`ctx` as in `GateShotDirector.begin`): flown down the axis as
## the run-in paces it.
static func player_at(ctx: Dictionary, t: float) -> Transform3D:
	var start: Transform3D = ctx.get("start_pose", (ctx["ship"] as Node3D).global_transform)
	var flown: float = GateAutopilot.run_in_travel_m(PackedFloat32Array([t]), ctx["to_plane_m"], ctx["open_in_s"],
			ctx["speed_mps"], ctx["capability"])[0]
	return Transform3D(start.basis, start.origin + (ctx["axis"] as Vector3) * flown)


## Take `id`'s camera `t` seconds in, with the gate where it is and the player at `player` (null for an unknown take).
static func pose_of(pool: GateShotPool, slot: StringName, id: String, t: float, ctx: Dictionary,
		player: Transform3D) -> CinematicShot.Pose:
	var gate_actor: String = ctx["gate_actor"]
	var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": pool.keys(slot, id, gate_actor)})
	if not bool(made["ok"]):
		return null
	var gate: Transform3D = (ctx["gate"] as Node3D).global_transform
	return (made["shot"] as CinematicShot).pose_at(t, func(actor: String) -> Variant: return gate if actor == gate_actor else player,
			func(_offset: PackedFloat64Array) -> Vector3: return Vector3.ZERO)


## Whether a cut from `before` to `after` lands on a new angle on the player at `player` (`CutAngle`).
static func cut_is_new(before: CinematicShot.Pose, after: CinematicShot.Pose, player: Transform3D) -> bool:
	return before != null and after != null and CutAngle.is_new(before.transform, after.transform,
			CutAngle.subject_of(after.transform, after.look_at, after.fov, player.origin))


## Whether departure forming take `id` keeps clear through its window and has the ship ahead of it, in the picture and in sight
## the whole take (`ctx` as in `GateShotDirector.begin`).
static func departure_clear(pool: GateShotPool, id: String, ctx: Dictionary) -> bool:
	var window: PackedFloat32Array = departure_window(ctx)
	if window.is_empty():
		return false
	var gate: Jumpgate = ctx["gate"]
	var sample := PackedFloat32Array()
	var poses: Array[Transform3D] = []
	var watch := PackedByteArray()
	var t: float = 0.0
	while t <= window[1] - window[0] + 1e-3:
		var player: Transform3D = player_at(ctx, window[0] + t)
		var pose: CinematicShot.Pose = pose_of(pool, GateShotPool.MOUTH, id, t, ctx, player)
		if pose == null or gate.local_of(pose.transform.origin).z > gate.local_of(player.origin).z - AHEAD_M \
				or not _in_picture(pose, player.origin):
			return false
		sample.append(t)
		poses.append(player)
		watch.append(1)
		t += GateShotClearance.SAMPLE_S
	return GateShotClearance.take_clear(pool, GateShotPool.MOUTH, id, ctx, sample, poses, watch)


# Whether `point` is inside the picture of `pose` (16:9, the letterbox's bars and a margin off).
static func _in_picture(pose: CinematicShot.Pose, point: Vector3) -> bool:
	var local: Vector3 = pose.transform.affine_inverse() * point
	if local.z >= 0.0:
		return false
	var half: float = tan(deg_to_rad(pose.fov) * 0.5) * 0.95
	return absf(local.x / -local.z) <= half * 16.0 / 9.0 and absf(local.y / -local.z) <= half * 0.76


## Whether approach take `id`, begun at `from_s` on the run-in's clock, leads into a departure forming take on a new angle at the
## window's start: some clear forming take is a new angle from it then (`usable(slot, id) -> bool`).
static func leads_in(pool: GateShotPool, ctx: Dictionary, window: PackedFloat32Array, id: String, from_s: float,
		usable: Callable) -> bool:
	var player: Transform3D = player_at(ctx, window[0])
	var before: CinematicShot.Pose = pose_of(pool, GateShotPool.APPROACH, id, window[0] - from_s, ctx, player)
	for forming: String in pool.forming(GateShotPool.MOUTH):
		if usable.call(GateShotPool.MOUTH, forming) and cut_is_new(before, pose_of(pool, GateShotPool.MOUTH, forming, 0.0, ctx,
				player), player):
			return true
	return false


## The departure's forming take for its cut: clear, on a new angle from the take on screen (`fresh(slot, id) -> bool`) while one
## is, leaving an entry take on a new angle at its end, and not `avoid` (the last jump's) while another is left. "" for none.
static func departure_pick(pool: GateShotPool, ctx: Dictionary, window: PackedFloat32Array, usable: Callable, fresh: Callable,
		avoid: String, rng: RandomNumberGenerator) -> String:
	var player: Transform3D = player_at(ctx, window[1])
	var clear := PackedStringArray()
	for id: String in pool.forming(GateShotPool.MOUTH):
		if not usable.call(GateShotPool.MOUTH, id):
			continue
		var end: CinematicShot.Pose = pose_of(pool, GateShotPool.MOUTH, id, window[1] - window[0], ctx, player)
		for entry: String in pool.ids(GateShotPool.MOUTH):
			if pool.when(GateShotPool.MOUTH, entry) == GateShotPool.ENTRY and usable.call(GateShotPool.MOUTH, entry) \
					and cut_is_new(end, pose_of(pool, GateShotPool.MOUTH, entry, 0.0, ctx, player), player):
				clear.append(id)
				break
	for keep: Callable in [func(id: String) -> bool: return fresh.call(GateShotPool.MOUTH, id) and id != avoid,
			func(id: String) -> bool: return fresh.call(GateShotPool.MOUTH, id), func(_id: String) -> bool: return true]:
		var kept: PackedStringArray = PackedStringArray(Array(clear).filter(keep))
		if not kept.is_empty():
			return kept[rng.randi_range(0, kept.size() - 1)]
	return ""


## The way back's glow take and forming take (Q147): a clear pair whose cut lands on a new angle (`gate_cut_is_new`, never given
## up), then, among those, not the last way back's forming take (`last_forming`) or opener (`last_opening`) while another pair
## keeps them. A pinned opener is kept (its pair or none), a pinned forming take gets a glow take fresh to it. `[glow, forming]`,
## or empty when no pair keeps the angle rule: the pool's other takes cut the opening instead.
static func arrival_pair(pool: GateShotPool, pinned: String, usable: Callable, last_forming: String, last_opening: String,
		rng: RandomNumberGenerator) -> PackedStringArray:
	var slot: StringName = GateShotPool.ARRIVAL_OPEN
	var formings: PackedStringArray = PackedStringArray([pinned]) if pool.forms(slot, pinned) else pool.forming(slot)
	var glows: PackedStringArray = pool.openers(slot)
	if not pinned.is_empty() and not pool.forms(slot, pinned):
		glows = PackedStringArray([pinned])
	var pairs: Array[PackedStringArray] = []
	for forming: String in formings:
		for glow: String in glows:
			if pool.when(slot, glow) != GateShotPool.AFTER and gate_cut_is_new(pool, slot, glow, GateShotDirector.FORM_LEAD_S,
					forming) and usable.call(slot, forming) and usable.call(slot, glow):
				pairs.append(PackedStringArray([glow, forming]))
	for keep: Callable in [func(pair: PackedStringArray) -> bool: return pair[1] != last_forming,
			func(pair: PackedStringArray) -> bool: return pair[0] != last_opening]:
		var kept: Array[PackedStringArray] = []
		for pair: PackedStringArray in pairs:
			if keep.call(pair):
				kept.append(pair)
		if not kept.is_empty():
			pairs = kept
	return pairs[rng.randi_range(0, pairs.size() - 1)] if not pairs.is_empty() else PackedStringArray()


## Whether the cut from way-back take `from_id`, `from_s` into it, to take `to_id`'s start lands on a new angle (`CutAngle`, on
## the point the second aims at). Every such take films the gate alone, so this holds at any gate: both are placed in its frame.
static func gate_cut_is_new(pool: GateShotPool, slot: StringName, from_id: String, from_s: float, to_id: String) -> bool:
	var frame := func(_actor: String) -> Variant: return Transform3D.IDENTITY
	var nowhere := func(_offset: PackedFloat64Array) -> Vector3: return Vector3.ZERO
	var poses: Array[CinematicShot.Pose] = []
	for pick: Array in [[from_id, from_s], [to_id, 0.0]]:
		var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": pool.keys(slot, String(pick[0]), "gate")})
		var pose: CinematicShot.Pose = (made["shot"] as CinematicShot).pose_at(float(pick[1]), frame, nowhere) if bool(made["ok"]) \
				else null
		if pose == null:
			return false
		poses.append(pose)
	return CutAngle.is_new(poses[0].transform, poses[1].transform, poses[1].look_at)
