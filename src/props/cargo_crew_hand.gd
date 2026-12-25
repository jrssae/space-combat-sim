class_name CargoCrewHand
extends RefCounted
## The small human differences in how one block's crew works (`FerryPod.hand`): the pilots of a convoy act together, but not to the
## tick. Each takes hold a moment sooner or later, now and then at the second try; the blocks of a formation come free of the ship's
## arms one after another within `SPREAD_S`, in an order of their own each visit, hang a moment and then draw away; under way each
## holds its place by a meter or two, a little higher or lower than the next, and one that came off late catches up.
##
## Every value is a hash of the job's seed, the block and the step of the work, never a shared generator, so a visit looks the same
## however often it runs. The way itself varies with the place along it, not with time: a block let go in a fight stays where it is.
## Blocks off a spindle keep their exact timing (`plain`): one goes after the other there, and every wait would add up.

## From the first block of a job to come free to the last, s: between these, and how unevenly the ones between follow.
const SPREAD_S := Vector2(1.2, 2.3)
const UNEVEN: float = 0.35
## The most a block waits at a later stop on its way (a corner of the lift, after a fight), s.
const PAUSE_S: float = 0.5
## Just free, a block hangs before it draws away, s.
const HANG_S := Vector2(0.2, 1.0)
## A pod at its hold steadies this long before it takes hold, s; one in `RETRY_ONE_IN` misses, opens its jaws, backs off
## `RETRY_BACK_M` and comes again, which takes `RETRY_S` more.
const STEADY_S := Vector2(0.1, 1.4)
const RETRY_ONE_IN: float = 14.0
const RETRY_S: float = 2.6
const RETRY_BACK_M: float = 0.6
## A pod leaves the wall up to this much later than its place in the file, and holds still this much longer after letting go, s.
const LAUNCH_S: float = 0.7
const LINGER_S: float = 0.9
## Under way: how far a block wanders about its place in the formation, up and down and sideways, m (each its own share, at least
## half), over about `WANDER_LENGTH_M` of the way.
const PLACE_M: float = 1.6
const HEIGHT_M: float = 1.1
const SIDE_M: float = 0.5
const WANDER_LENGTH_M: float = 320.0
## It starts to wander over this length past the lift, and is steady again this far before the bay's mouth, m.
const WANDER_IN_M: float = 120.0
const STEADY_BEFORE_M: float = 120.0
## Keeping its place: how much faster it flies for every meter it is behind, the most it slows and the most it gains.
const CATCH_PER_M: float = 0.025
const SLOWEST: float = 0.96
const FASTEST: float = 1.16
## Unloading, one more than `AHEAD_M` ahead of a block of its formation holds back for it: no more than this much faster, m/s.
const AHEAD_M: float = 3.0
const DRAW_AWAY_MPS: float = 1.0
## Blocks whose centers hung this near each other along the ship are level, m.
const LEVEL_M: float = 5.0

var seed_value: int = 0
var block: String = ""
## Nothing varies.
var plain: bool = true
## How long after the formation is ready this block comes free, s.
var free_s: float = 0.0


## Gives each of a job's `pods` its crew's hand; blocks off a spindle stay exact.
static func give(pods: Array[FerryPod], job_seed: int) -> void:
	var names := PackedStringArray()
	var exact := PackedStringArray()
	for p: FerryPod in pods:
		names.append(p.trip.pod_name)
		if p.trip.on_spindle:
			exact.append(p.trip.pod_name)
	var hands: Array[CargoCrewHand] = for_job(job_seed, names, exact)
	for i: int in pods.size():
		pods[i].hand = hands[i]


## Sets the pace of a job's `pods` (their trips `trip_of` in `plan`) for the next tick: one flies faster while others of its
## formation, as they hung, are ahead of it, and slower while one is behind. Loading, only those it hung level with count (the
## fore ones lead), and none holds back.
static func keep_places(pods: Array[FerryPod], trip_of: Array[int], plan: CargoFerryPlan) -> void:
	for i: int in pods.size():
		var p: FerryPod = pods[i]
		p.pace = 1.0
		if not _under_way(p) or p.s <= p.trip.unberth_s:
			continue
		var behind_m: float = 0.0
		var most_mps: float = INF
		for j: int in pods.size():
			var q: FerryPod = pods[j]
			if j == i or q.dir != p.dir or not plan.together(trip_of[i], trip_of[j]):
				continue
			var apart_m: float = q.trip.centre_at(0.0).z - p.trip.centre_at(0.0).z
			var ahead_m: float = (p.centre_z() - q.centre_z() + apart_m) * p.dir
			if _under_way(q) and (p.dir > 0.0 or absf(apart_m) < LEVEL_M):
				behind_m = maxf(behind_m, -ahead_m)
			if p.dir > 0.0 and ahead_m > AHEAD_M and q.held_or_moving() and _keeps_place(p, q, trip_of[i], trip_of[j], plan):
				most_mps = minf(most_mps, q.speed_mps + DRAW_AWAY_MPS)
		p.pace = minf(p.hand.pace(behind_m, p.s), most_mps / FerryPod.CRUISE_MPS)


# Whether block `q` can fly as it hung with block `p` ahead of it or level: on a way of its own, or in line far enough back. One that
# must drop back into line first, or that waits for the block it follows, is not waited for.
static func _keeps_place(p: FerryPod, q: FerryPod, trip_p: int, trip_q: int, plan: CargoFerryPlan) -> bool:
	var hung_m: float = p.trip.centre_at(0.0).z - q.trip.centre_at(0.0).z - 0.5 * (p.trip.size.z + q.trip.size.z)
	return q.follow_m > AHEAD_M and (plan.abreast(trip_p, trip_q) or hung_m >= plan.file_gap(trip_p, trip_q))


static func _under_way(p: FerryPod) -> bool:
	return p.state == FerryPod.State.MOVING and p.centre_z() < p.trip.lane_from_z


## The hands for a job's blocks `names`, in the job's order, those in `exact` plain.
static func for_job(job_seed: int, names: PackedStringArray, exact: PackedStringArray = PackedStringArray()) -> Array[CargoCrewHand]:
	var out: Array[CargoCrewHand] = []
	var order: Array[CargoCrewHand] = []
	for block_name: String in names:
		var hand := CargoCrewHand.new()
		hand.seed_value = job_seed
		hand.block = block_name
		hand.plain = exact.has(block_name)
		out.append(hand)
		if not hand.plain:
			order.append(hand)
	# The order they come free in, and the moments, evenly spread but for each one's share of `UNEVEN`; the first and last stay put.
	order.sort_custom(func(a: CargoCrewHand, b: CargoCrewHand) -> bool: return a.unit("order") < b.unit("order"))
	var last: int = order.size() - 1
	var spread: float = lerpf(SPREAD_S.x, SPREAD_S.y, _unit([job_seed, "cargo spread"]))
	for i: int in order.size():
		var off: float = (2.0 * order[i].unit("uneven") - 1.0) * UNEVEN if i > 0 and i < last else 0.0
		order[i].free_s = spread * (float(i) + off) / float(last) if last > 0 else 0.0
	return out


## A number from 0 to 1 for `what`, at step `k` of the work.
func unit(what: String, k: int = 0) -> float:
	return _unit([seed_value, "cargo " + what, block, k])


static func _unit(key: Array) -> float:
	return float(hash(key)) / 4294967296.0


## How long the block waits, held and free to go, before it moves for the `starts`-th time, s; `on_ship`: it comes off its slot or
## goes onto it.
func start_s(starts: int, on_ship: bool) -> float:
	if plain:
		return 0.0
	return free_s if on_ship else PAUSE_S * unit("pause", starts)


## How long it hangs, just free of the ship, before it draws away, s.
func hang_s() -> float:
	return 0.0 if plain else lerpf(HANG_S.x, HANG_S.y, unit("hang"))


## How long pod `k` steadies itself at its hold, and whether it needs a second try, at step `starts` of the work.
func steady_s(k: int, starts: int) -> float:
	return 0.0 if plain else lerpf(STEADY_S.x, STEADY_S.y, unit("steady", starts * 10 + k))


func tries_again(k: int, starts: int) -> bool:
	return not plain and unit("retry", starts * 10 + k) * RETRY_ONE_IN < 1.0


func launch_s(k: int) -> float:
	return 0.0 if plain else LAUNCH_S * unit("launch", k)


func linger_s(k: int) -> float:
	return 0.0 if plain else LINGER_S * unit("linger", k)


## How far it means to be ahead of its place in the formation with `s` meters of its way behind it, m.
func place_m(s: float) -> float:
	return 0.0 if plain else PLACE_M * _wave("place", s)


## How much faster or slower than the others it flies, `behind_m` behind its place, `s` meters along its way.
func pace(behind_m: float, s: float) -> float:
	return 1.0 if plain else clampf(1.0 + CATCH_PER_M * (behind_m + place_m(s)), SLOWEST, FASTEST)


## How far off its path it is carried, `s` meters along `trip`: up or down and to the side, none near the ship and the bay.
func sway(trip: CargoTrip, s: float) -> Vector3:
	if plain or s <= trip.unberth_s:
		return Vector3.ZERO
	var steady_z: float = trip.mouth_z - STEADY_BEFORE_M - 0.5 * trip.size.z
	var share: float = smoothstep(0.0, WANDER_IN_M, s - trip.unberth_s) * smoothstep(0.0, WANDER_IN_M, steady_z - trip.centre_at(s).z)
	return Vector3(SIDE_M * _wave("side", s), HEIGHT_M * _wave("height", s), 0.0) * share


# A slow wave along the way from -1 to 1, its height, length and start the block's own.
func _wave(what: String, s: float) -> float:
	var length: float = WANDER_LENGTH_M * lerpf(0.8, 1.25, unit(what + " length"))
	return lerpf(0.5, 1.0, unit(what)) * sin(TAU * (s / length + unit(what + " start")))
