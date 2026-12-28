class_name CapitalParting
extends RefCounted
## How the bodies of a broken capital get clear of each other: which way each is thrown, when it leaves, and how fast it tumbles, so that
## none passes through another. A section blows on its plan's time; its body leaves then too, unless something still stands in its way.
##
## * **Speed:** the plan's kicks are dealt out by distance from the ship's middle, the fastest to what stands furthest out.
## * **Way:** straight out from the middle, or the one `breakup.ways` names for a section that is open to one side only, as many
##   times as fast as that is long. A way of zero lets it lie where it is, without a tumble, and what stands round it leaves.
## * **Turning:** a wreck that turns throws its pieces harder (`breakup.turning_s`, at most `turning_most` times).
## * **Wait:** a body leaves after the faster ones its box would run into.
## * **Tumble:** its ends swing no faster than `breakup.tip_mps`, so a long piece turns slowly and a small one as its class may.

## Two boxes that overlap by no more than this only touch.
const TOUCH_M: float = 2.0


## Sets `way`, `kick_mps`, `leaves_s` and `tumble` of every part of `b`, whose plan is made.
static func plan(b: CapitalBreakup) -> void:
	b.plan.deal_kicks_outward(b.poses.map(func(pose: Transform3D) -> float: return pose.origin.length()))
	var ways: Dictionary = (CapitalData.table("breakup").get("ways", {}) as Dictionary).get(String(b.type_id), {})
	var boxes: Dictionary = {}
	for part: CapitalWreckPart in b.parts:
		if part == null:
			continue
		part.kick_mps = b.plan.kick_mps[part.section]
		part.leaves_s = b.plan.release_s[part.section]
		if ways.has(b.names[part.section]):
			var way: Vector3 = JsonFile.vec3(ways[b.names[part.section]])
			part.way = way.normalized()
			part.kick_mps *= way.length()
		elif part.way == Vector3.ZERO:
			part.way = b.wreck.outward(part.section)
		boxes[part] = part.pose * (part.drawn * part.mesh.get_aabb() if part.mesh != null else part.box)
		var spin: Vector3 = part.tumble if part.tumble != Vector3.ZERO else b.plan.spin[part.section]
		if part.kick_mps == 0.0:
			spin = Vector3.ZERO
		part.tumble = spin.limit_length(tip_mps() / maxf((boxes[part] as AABB).size.length() * 0.5, 1.0))
	if not b.leaves_pieces:
		return
	for part: CapitalWreckPart in boxes:
		for other: CapitalWreckPart in boxes:
			if other != part and other.kick_mps >= part.kick_mps and part.way.dot(other.pose.origin - part.pose.origin) > 0.0 \
					and runs_into(boxes[part], part.way, boxes[other]):
				part.leaves_s = maxf(part.leaves_s, b.plan.release_s[other.section])


## How fast the ends of a tumbling piece may swing, m/s.
static func tip_mps() -> float:
	return float(CapitalData.table("breakup").get("tip_mps", 0.35))


## How many times harder a wreck that turns at `spin` rad/s throws its pieces: they would else swing through each other as they turn.
static func harder(spin: float) -> float:
	var row: Dictionary = CapitalData.table("breakup")
	return minf(1.0 + spin * float(row.get("turning_s", 100.0)), float(row.get("turning_most", 7.0)))


## Whether `box`, moved along `way`, meets `other`.
static func runs_into(box: AABB, way: Vector3, other: AABB) -> bool:
	var first: float = 0.0
	var last: float = INF
	for axis: int in 3:
		var near: float = other.position[axis] - box.end[axis] + TOUCH_M
		var far: float = other.end[axis] - box.position[axis] - TOUCH_M
		if absf(way[axis]) < 1e-9:
			if near > 0.0 or far < 0.0:
				return false
			continue
		first = maxf(first, minf(near / way[axis], far / way[axis]))
		last = minf(last, maxf(near / way[axis], far / way[axis]))
	return first < last
