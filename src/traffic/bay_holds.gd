class_name BayHolds
extends RefCounted
## Where a capital's craft fly outside its bays so that none meets another: the places craft coming home wait at, beside every
## lane, and the way each launch runs out of its lane. Pure: a carrier's bays (`CarrierCradles`) in, points and ways in the
## carrier's frame out. `HangarTraffic` says who waits and who goes; the native rows fly it (`dock_kernels.rs`).

## Two hold places are at least this far apart, m, and each keeps this far from the axis of every bay's lane.
const SPACING_M: float = 50.0
const LANE_KEEP_M: float = 60.0
## The nearest hold places are this far beside their lane and this far out past its approach points, m.
const BESIDE_M: float = 90.0
const AHEAD_M: float = 40.0
## They stand at most this many deep ahead of the mouth, short of where launches are let go; more craft wait further to the side.
const DEEP: int = 4
## How many steps out from there a place is looked for.
const STEPS: int = 24
## A launch runs out this much outward from the bay's middle lane, and turns up by each of these in turn along its axis,
## degrees: a pilot with nobody to fight stops where it is let go.
const FAN_OUT_DEG: float = 3.0
const FAN_UP_DEG: PackedFloat32Array = [4.0, 12.0, 20.0, 28.0]
## Out of a bay whose launches break off (`CarrierCradles.breaks`) they turn up, or down, by these instead, degrees.
const BREAK_DEG: PackedFloat32Array = [40.0, 50.0, 60.0, 70.0]
## Each round of those ways runs this much further than the one before, m, so many rounds.
const FURTHER_M: float = 60.0
const FURTHER_ROUNDS: int = 3
## So many ways round the carrier lie one outside the other.
const ROUND_LEVELS: int = 8
## Lanes of a bay closer than this side by side share one axis, m (rows of craft on a lift).
const SAME_AXIS_M: float = 5.0
## A craft this little behind its approach point is still before its lane, m.
const BEFORE_SLACK_M: float = 10.0
## Seen from the carrier's middle within this angle of its approach point a craft flies straight there (`DIRECT_COS` of `dock_kernels.rs`).
const DIRECT_COS: float = 0.5


## A free hold place for a craft at `local` (the carrier's frame) coming home to cradle `index`, on its own lane's side of the bay
## so that no two cross on their way in: beside an outer lane, above the middle one of three, on the craft's side of a lone one, and
## above or below where its launches break off that way (`CarrierCradles.breaks`). Of
## the nearest places clear of `taken` and of every lane, the one nearest the craft.
static func place(cradles: CarrierCradles, index: int, local: Vector3, taken: PackedVector3Array) -> Vector3:
	var out: Vector3 = cradles.far_axis(index)
	var up: Vector3 = cradles.bases[index].y
	var right: Vector3 = cradles.bases[index].x
	var from: Vector3 = cradles.approach_point(index)
	var side: float = beside(cradles, index)
	var ways: Array[Vector3] = [right * signf(side)]
	if cradles.break_of(index) != 0.0:
		ways.assign([up * cradles.break_of(index)])  # never across what the launches break away from
	elif absf(side) < SAME_AXIS_M:
		ways.assign([up] if _lanes_abreast(cradles, index) else [right, -right])
	for step: int in STEPS:
		var best: Vector3 = Vector3.INF
		for ahead: int in mini(step + 1, DEEP):
			for way: Vector3 in ways:
				var across: Vector3 = up if absf(way.dot(up)) < 0.5 else right
				for level: int in 2:
					var at: Vector3 = from + out * (AHEAD_M + SPACING_M * float(ahead)) + across * (SPACING_M * float(level)) \
							+ way * (BESIDE_M + SPACING_M * float(step - ahead))
					if at.distance_squared_to(local) < best.distance_squared_to(local) and _is_free(cradles, at, taken):
						best = at
		if best != Vector3.INF:
			return best
	return from + out * (AHEAD_M + SPACING_M * float(STEPS + taken.size()))


## The way launch `nth` (0 first) on the axis of cradle `index` runs out past the mouth: a little up, or steeply to the side it breaks off to.
static func way_out(cradles: CarrierCradles, index: int, nth: int) -> Vector3:
	var side: float = beside(cradles, index)
	var across: float = signf(side) * tan(deg_to_rad(FAN_OUT_DEG)) if absf(side) > SAME_AXIS_M else 0.0
	var off: float = cradles.break_of(index)
	var climb: float = tan(deg_to_rad(FAN_UP_DEG[nth % FAN_UP_DEG.size()])) if off == 0.0 else off * tan(deg_to_rad(BREAK_DEG[nth % BREAK_DEG.size()]))
	return (cradles.far_axis(index) + cradles.bases[index].x * across + cradles.bases[index].y * climb).normalized()


## Whether cradles `a` and `b` lie on one axis of one bay, one behind the other.
static func same_axis(cradles: CarrierCradles, a: int, b: int) -> bool:
	if cradles.bays[a] != cradles.bays[b]:
		return false
	return _off_axis(cradles, a, cradles.positions[b]) < SAME_AXIS_M


## How much further launch `nth` on an axis runs than the first ones, m: past the craft its way brought to a stop before it.
static func further_out(nth: int) -> float:
	return FURTHER_M * float(nth / FAN_UP_DEG.size() % FURTHER_ROUNDS)


## How much further out than the nearest way round the carrier the craft flies that is called home with `others` on their way, m.
static func further_round(others: int) -> float:
	return SPACING_M * float(others % ROUND_LEVELS)


## The first cradle on the axis of cradle `index`: the axis' own number.
static func axis_of(cradles: CarrierCradles, index: int) -> int:
	for i: int in index:
		if same_axis(cradles, i, index):
			return i
	return index


# How far `at` lies beside the axis of cradle `index`'s lane, m.
static func _off_axis(cradles: CarrierCradles, index: int, at: Vector3) -> float:
	var rel: Vector3 = at - cradles.positions[index]
	return (rel - cradles.out_axis(index) * rel.dot(cradles.out_axis(index))).length()


## Whether a craft at `local` (the carrier's frame) is before cradle `index`'s lane: out past its approach point and on that side of the
## hull, whence the native rows fly it straight in (`return_aim`); from anywhere else they take it round the hull. A lane that turns away
## under the hull (`LaneBend`) has it on the other side: only a craft on the side its launches break off to is before that one.
static func before(cradles: CarrierCradles, index: int, local: Vector3) -> bool:
	var from: Vector3 = cradles.approach_point(index)
	if cradles.bend_of(index) != null and (local - from).dot(cradles.bases[index].y) * cradles.break_of(index) < 0.0:
		return false
	return (local - from).dot(cradles.far_axis(index)) > -BEFORE_SLACK_M and local.normalized().dot(from.normalized()) > DIRECT_COS


## How far cradle `index`'s lane lies to starboard of the middle of its bay's lanes, m.
static func beside(cradles: CarrierCradles, index: int) -> float:
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0
	for i: int in cradles.count():
		if cradles.bays[i] == cradles.bays[index]:
			sum += cradles.approach_point(i)
			n += 1
	return (cradles.approach_point(index) - sum / float(n)).dot(cradles.bases[index].x)


# Whether cradle `index`'s bay has other lanes beside its own.
static func _lanes_abreast(cradles: CarrierCradles, index: int) -> bool:
	for i: int in cradles.count():
		if cradles.bays[i] == cradles.bays[index] and not same_axis(cradles, i, index):
			return true
	return false


static func _is_free(cradles: CarrierCradles, at: Vector3, taken: PackedVector3Array) -> bool:
	for other: Vector3 in taken:
		if other.distance_to(at) < SPACING_M - 0.01:
			return false
	for i: int in cradles.count():
		var from: Vector3 = cradles.positions[i] if cradles.bend_of(i) == null else cradles.approach_point(i)
		var rel: Vector3 = at - from
		if rel.dot(cradles.far_axis(i)) > 0.0 and rel.slide(cradles.far_axis(i)).length() < LANE_KEEP_M:
			return false
	return true
