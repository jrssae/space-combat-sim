class_name CapitalParting
extends RefCounted
## How the bodies of a broken capital get clear of each other: which way each is thrown, when it leaves, and how fast it tumbles, so that
## none passes through another. A section blows on its plan's time; its body leaves then too, unless something still stands in its way.
##
## * **Speed:** the plan's kicks are dealt out by distance from the ship's middle, the fastest to what stands furthest out. A wreck that
##   turns throws its pieces harder (`breakup.turning_s`, at most `turning_most` times).
## * **Way:** straight out from the middle, or the one `breakup.ways` names for a section that is open to one side only, as many
##   times as fast as that is long; a section in several pieces may have a list of them, and each takes the one that
##   points most to its own side. A way of zero lets it lie where it is, without a tumble, and what stands
##   round it leaves.
## * **Wait:** a body leaves after the faster ones its box would run into.
## * **Slide:** a piece of a wreck that turns cannot swing out of its neighbors: they carry it round while it slides along its way, until
##   it is far enough from all of them to turn freely (`step`). A wreck that lies still lets it go at once.
## * **Tumble:** its ends swing no faster than `breakup.tip_mps`, so a long piece turns slowly and a small one as its class may.

## Two boxes that overlap by no more than this only touch.
const TOUCH_M: float = 2.0
## A wreck that turns slower than this lies still.
const STILL_RAD_S: float = 0.002
## The longest a piece is carried, s.
const LONGEST_S: float = 60.0
## How often the sliding pieces look about them, and how far ahead, s.
const LOOK_S: float = 0.2
const AHEAD_S: float = 0.5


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
			var way: Vector3 = _way_of(part, ways[b.names[part.section]])
			part.way = way.normalized()
			part.kick_mps *= way.length()
		elif part.way == Vector3.ZERO:
			part.way = b.wreck.outward(part.section)
		boxes[part] = part.pose * (part.drawn * part.mesh.get_aabb() if part.mesh != null else part.box)
		part.wreck_box = boxes[part]
		var spin: Vector3 = part.tumble if part.tumble != Vector3.ZERO else b.plan.spin[part.section]
		if part.kick_mps == 0.0:
			spin = Vector3.ZERO
		var turning: Vector3 = b.wreck.basis.inverse() * b.wreck.spin
		part.kick_mps *= harder(turning.length())
		var axis: Vector3 = turning.normalized()
		part.flung_share = 1.0 - pow(axis.dot(part.way), 2.0)
		part.flung_m = maxf(part.pose.origin.dot(part.way) - axis.dot(part.pose.origin) * axis.dot(part.way), 0.0)
		part.tumble = spin.limit_length(tip_mps() / maxf((boxes[part] as AABB).size.length() * 0.5, 1.0))
	if not b.leaves_pieces:
		return
	for part: CapitalWreckPart in boxes:
		for other: CapitalWreckPart in boxes:
			if other != part and other.kick_mps >= part.kick_mps and part.way.dot(other.pose.origin - part.pose.origin) > 0.0 \
					and runs_into(boxes[part], part.way, boxes[other]):
				part.leaves_s = maxf(part.leaves_s, b.plan.release_s[other.section])


# The way a row of `breakup.ways` gives `part`: the row itself, or of a list of them the one that points most to where it lies.
static func _way_of(part: CapitalWreckPart, row: Array) -> Vector3:
	if not row[0] is Array:
		return JsonFile.vec3(row)
	var best := Vector3.ZERO
	for one: Array in row:
		var way: Vector3 = JsonFile.vec3(one)
		if best == Vector3.ZERO or way.normalized().dot(part.pose.origin) > best.normalized().dot(part.pose.origin):
			best = way
	return best


## Slides the parts of `b` that have started `delta` seconds on: pushed off at their kick and flung on by the wreck's turning, as beads on
## turning rods are, and the wreck turns the slower the wider they stand. One that comes up behind another waits; one clear of all others
## is `free` of the wreck.
static func step(b: CapitalBreakup, delta: float) -> void:
	var age: float = b.wreck.age_s
	var turning: float = b.wreck.spin.length()
	var still: bool = turning < STILL_RAD_S or not b.leaves_pieces
	var axis: Vector3 = b.wreck.basis.inverse() * b.wreck.spin / turning if not still else Vector3.ZERO
	var sliding: Array[CapitalWreckPart] = []
	var before: float = 0.0
	var after: float = 0.0
	for part: CapitalWreckPart in b.parts:
		if part == null or part.free:
			continue
		var inertia: float = _inertia(part, axis)
		before += inertia
		if age >= part.leaves_s:
			if part.out_mps < 0.0:
				part.out_mps = part.kick_mps
				if still:
					_set_free(b, part)
					continue
			if not part.waits:
				part.out_mps += (part.flung_share * part.out_m + part.flung_m) * turning * turning * delta
				part.out_m += part.out_mps * delta
				inertia = _inertia(part, axis)
			sliding.append(part)
		after += inertia
	if sliding.is_empty():
		return
	b.wreck.spin *= before / after
	if age < b.looked_s + LOOK_S:
		return
	b.looked_s = age
	for part: CapitalWreckPart in sliding:
		_look(b, part)


# How hard `part` is to turn about `axis` through the wreck's middle: its mass where it is, and its size.
static func _inertia(part: CapitalWreckPart, axis: Vector3) -> float:
	return part.mass_kg * (axis.cross(part.wreck_box.get_center() + part.way * part.out_m).length_squared() + part.wreck_box.size.length_squared() / 18.0)


static func _set_free(b: CapitalBreakup, part: CapitalWreckPart) -> void:
	part.free = true
	part.free_at_s = b.wreck.age_s
	part.free_from = b.wreck.basis * (part.wreck_box.get_center() + part.way * part.out_m)
	part.free_mps = b.release_velocity(part) - b.wreck.velocity


# Whether `part` is clear of all others by now, and, of one that is not, whether it must wait behind another.
static func _look(b: CapitalBreakup, part: CapitalWreckPart) -> void:
	var clear: bool = true
	part.waits = false
	var box: AABB = _box_now(b, part)
	var ahead: AABB = box.merge(AABB(box.position + part.way * part.out_mps * AHEAD_S, box.size))
	for other: CapitalWreckPart in b.parts:
		if other == null or other == part:
			continue
		var its: AABB = _box_now(b, other)
		if box.get_center().distance_to(its.get_center()) < 0.5 * (box.size.length() + its.size.length()):
			clear = false
			if ahead.intersects(its) and part.way.dot(its.get_center() - box.get_center()) > 0.0 \
					and not part.wreck_box.grow(-TOUCH_M).intersects(other.wreck_box):
				part.waits = true
	if clear or b.wreck.age_s > part.leaves_s + LONGEST_S:
		_set_free(b, part)


# Where the box of `part` is now, in the wreck's body frame; of one that flies free, where its middle is.
static func _box_now(b: CapitalBreakup, part: CapitalWreckPart) -> AABB:
	if not part.free:
		return AABB(part.wreck_box.position + part.way * part.out_m, part.wreck_box.size)
	var middle: Vector3 = b.wreck.basis.inverse() * (part.free_from + part.free_mps * (b.wreck.age_s - part.free_at_s))
	return AABB(middle - 0.5 * part.wreck_box.size, part.wreck_box.size)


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
