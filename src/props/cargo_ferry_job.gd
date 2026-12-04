class_name CargoFerryJob
extends RefCounted
## A freighter's cargo carried between it and the cargo bay by the station's cargo pods (M7-T30, M7-T34). Pure: `FreighterCargo`
## draws the blocks and `CargoPodFleet` steps the pods.
##
## **The convoy (M10-T101, Q131).** Up to `CONVOY_MAX` cargo pods go out together, staggered, each crew taking one block (a short
## block one pod, a long block or a tank two) and going home as soon as its block is done; a pod home again goes out for the next
## block while any remain. Blocks are worked in the plan's order (the one nearest the bay first, so a block in another's way goes
## first; loading the reverse), a block waiting for any earlier one whose way or pods would meet it (`CargoFerryPlan.conflicts`).
## They move in single file, `GAP_M` apart along the bay's line. The line past the stern is one lane, used one way at a time:
## unloading, a block waits short of it while pods still fly out, and no pod flies out while a block it would meet is out;
## loading, a pod that let go waits beside the freighter while a block is on its way out, and no block leaves the wall while a pod
## flies home.
##
## **An abort** (`abort`) keeps the blocks already carried; a block in a pod's grip goes back where it came from, the rest stay.

## The most cargo pods one freighter's job sends out (B5's convoy, Q131).
const CONVOY_MAX: int = 8
## Pods sent out together leave the wall this far apart, s.
const STAGGER_S: float = 3.0
## Blocks in single file keep this much between them along the bay's line, m (the pods holding them included).
const GAP_M: float = 30.0
## Unloading, a block waits this far short of the lane past the stern while pods still fly out, m.
const LANE_SHORT_M: float = 10.0
## A pod counts as only just gone (others leave a stagger behind it) until this far along its way, m.
const SPACING_M: float = 60.0

var plan: CargoFerryPlan = null
var loading: bool = false
## The blocks to carry, in the order they are worked, and each one's trip in the plan.
var pods: Array[FerryPod] = []
var trip_of := PackedInt32Array()
## The convoy's cargo pods (a craft each; `CargoPodFleet` flies them).
var crew: Array[CargoPodMotion] = []
## Aborted: the blocks already carried stay, those in a grip go back, nothing more is sent.
var aborted: bool = false
## Where the lane past the stern starts (station z): blocks and pods share the bay's line beyond it.
var lane_z: float = 0.0


## The job for `p_plan` (valid), unloading or loading the blocks named in `only` (all when empty), with at most `max_crafts`
## cargo pods out (more may join later, `add_craft`); its pods start hidden in the wall.
static func create(p_plan: CargoFerryPlan, p_loading: bool, only: PackedStringArray = PackedStringArray(),
		max_crafts: int = CONVOY_MAX) -> CargoFerryJob:
	var job := CargoFerryJob.new()
	job.plan = p_plan
	job.loading = p_loading
	job.lane_z = p_plan.stern_z + CargoFerryPlan.STERN_MARGIN_M
	var count: int = p_plan.trips.size()
	for n: int in count:
		var t: int = count - 1 - n if p_loading else n
		var trip: CargoTrip = p_plan.trips[t]
		if only.is_empty() or only.has(trip.pod_name):
			job.pods.append(FerryPod.new(trip, p_loading))
			job.trip_of.append(t)
	for k: int in mini(max_crafts, job.crafts_wanted()):
		job.add_craft()
	job._assign()
	return job


## How many cargo pods the job could use now: what its blocks still to carry need, up to `CONVOY_MAX`.
func crafts_wanted() -> int:
	if aborted:
		return 0
	var need: int = 0
	for p: FerryPod in pods:
		need += 0 if p.done() else p.trip.bot_count()
	return mini(need, CONVOY_MAX)


## One more cargo pod for the convoy, hidden in the wall; the caller flies it (`CargoPodFleet.add_pod`).
func add_craft() -> CargoPodMotion:
	var m := CargoPodMotion.new()
	var route: BotRoute = pods[0].trip.out_routes[0] if not pods.is_empty() else plan.trips[0].out_routes[0]
	m.setup(route, route, Vector3.UP, 0.0)
	m.carry(null, 0)
	crew.append(m)
	return m


## The first block not yet done (null once all are).
func current() -> FerryPod:
	for p: FerryPod in pods:
		if not p.done():
			return p
	return null


func done() -> bool:
	return current() == null


## Blocks carried all the way (into the bay, or onto the hull).
func pods_done() -> int:
	var n: int = 0
	for p: FerryPod in pods:
		n += 1 if p.delivered() else 0
	return n


## The names of the blocks carried all the way.
func delivered_names() -> PackedStringArray:
	var out := PackedStringArray()
	for p: FerryPod in pods:
		if p.delivered():
			out.append(p.trip.pod_name)
	return out


## Every block is done (carried, or after an abort back where it came from): the freighter's part is over, whether or not its
## pods are home.
func cargo_done() -> bool:
	return done()


## Whether a fight holds the work up (a block, or a pod of the convoy).
func held_up() -> bool:
	for p: FerryPod in pods:
		if not p.done() and p.held_up():
			return true
	for m: CargoPodMotion in crew:
		if m.held_up():
			return true
	return false


## After the pods have stepped: sends free pods to the next blocks and sets the lane rules for the next tick. True when every
## block is done.
func update() -> bool:
	if done():
		for m: CargoPodMotion in crew:
			if m.phase == CargoPodMotion.Phase.HIDDEN and not m.idle:
				m.carry(null, 0)
			m.hold_home = false
			m.hold_launch = false
		_space_out()
		return true
	if not aborted:
		_assign()
	_lane_rules()
	return false


## Whether no block has moved yet (so the job can still be planned again).
func untouched() -> bool:
	for p: FerryPod in pods:
		if p.moved() or p.state != FerryPod.State.WAITING:
			return false
	return true


## Plans the job again from `p_plan` (the freighter where it stopped) while no block has moved; the pods on their way switch to
## the new routes where they are (the lanes out of the bay are the same). False when too late.
func replan(p_plan: CargoFerryPlan) -> bool:
	if not untouched() or p_plan.trips.size() != plan.trips.size():
		return false
	for i: int in pods.size():
		var fresh := FerryPod.new(p_plan.trips[trip_of[i]], loading)
		fresh.take_over(pods[i])
		fresh.berthed = pods[i].berthed
		for m: CargoPodMotion in crew:
			if m.pod == pods[i]:
				m.retarget(fresh)
		pods[i] = fresh
	plan = p_plan
	lane_z = p_plan.stern_z + CargoFerryPlan.STERN_MARGIN_M
	return true


## Lets every block move: the freighter is at its hold point.
func berth() -> void:
	for p: FerryPod in pods:
		p.berthed = true


## Whether every pod of the convoy is inside the wall.
func crew_inside() -> bool:
	for m: CargoPodMotion in crew:
		if m.phase != CargoPodMotion.Phase.HIDDEN:
			return false
	return true


## The pilot or the traffic calls it off: the blocks carried stay, a block in a grip goes back where it came from (by the pods
## holding it), any other is left where it is, and the pods not carrying one go home.
func abort() -> void:
	if aborted:
		return
	aborted = true
	for p: FerryPod in pods:
		if p.done():
			continue
		if not (p.moved() and p.go_back()):
			p.put_back()
	for m: CargoPodMotion in crew:
		if m.pod != null and not m.idle and not (m.pod.returning and not m.pod.done() and m.phase == CargoPodMotion.Phase.CARRY):
			m.abandon()
		m.hold_home = false
		m.hold_launch = false


## The freighter left its hold point after an abort: a block on its way back onto it is put on at once.
func ship_left() -> void:
	for p: FerryPod in pods:
		if p.returning and not p.done() and p.dir < 0.0:
			p.put_back()


# Free pods take the next blocks, in order, while each one's way is clear of every earlier block still to be done.
func _assign() -> void:
	for i: int in pods.size():
		var pod: FerryPod = pods[i]
		if pod.done() or _crewed(pod):
			continue
		if _waits_for_earlier(i):
			return
		var free: Array[CargoPodMotion] = _free_crafts()
		if free.size() < pod.trip.bot_count():
			return
		for k: int in pod.trip.bot_count():
			free[k].carry(pod, k, STAGGER_S * float(_queued_out()))


# Pods waiting in the wall to fly out, or only just gone: a pod sent now leaves after them.
func _queued_out() -> int:
	var n: int = 0
	for m: CargoPodMotion in crew:
		if m.idle or m.pod == null or m.pod.done() or m.pod.started():
			continue
		if m.phase == CargoPodMotion.Phase.HIDDEN or (m.phase == CargoPodMotion.Phase.OUT and m.s < SPACING_M):
			n += 1
	return n


# Pods setting off home from beside the freighter go one by one, `STAGGER_S` apart, behind any only just gone.
func _space_out() -> void:
	var rank: int = 0
	for m: CargoPodMotion in crew:
		if m.phase == CargoPodMotion.Phase.BACK and m.s > 0.0 and m.s < SPACING_M:
			rank += 1
	for m: CargoPodMotion in crew:
		if m.phase == CargoPodMotion.Phase.BACK and m.s <= 0.0:
			m.home_stagger_s = STAGGER_S * float(rank)
			rank += 1


func _crewed(pod: FerryPod) -> bool:
	for m: CargoPodMotion in crew:
		if m.pod == pod and not m.idle:
			return true
	return false


# A block waits for each earlier one whose way or pods would meet it, until that one is done and its pods are home.
func _waits_for_earlier(i: int) -> bool:
	for a: int in i:
		if not plan.conflicts(mini(trip_of[a], trip_of[i]), maxi(trip_of[a], trip_of[i])):
			continue
		if not pods[a].done():
			return true
		for m: CargoPodMotion in crew:
			if m.pod == pods[a] and m.phase != CargoPodMotion.Phase.HIDDEN:
				return true
	return false


func _free_crafts() -> Array[CargoPodMotion]:
	var out: Array[CargoPodMotion] = []
	for m: CargoPodMotion in crew:
		if m.phase == CargoPodMotion.Phase.HIDDEN and not m.retire and (m.idle or m.pod == null or m.pod.done()):
			out.append(m)
	return out


# The convoy's single file and its one-way lane, for the next tick.
func _lane_rules() -> void:
	# Loading, a block in its pods' hands (on its way out, or about to leave the wall); unloading, a block in the lane.
	var block_out: bool = false
	var in_lane: bool = false
	for p: FerryPod in pods:
		if p.done() or p.returning:
			continue
		if p.dir < 0.0 and p.holding.has(1):
			block_out = true
		if p.dir > 0.0 and p.front_z() > lane_z - LANE_SHORT_M + 1.0:
			in_lane = true
	var homing: bool = false
	for m: CargoPodMotion in crew:
		homing = homing or (not m.idle and m.pod != null and (m.phase == CargoPodMotion.Phase.FLEE
				or (m.phase == CargoPodMotion.Phase.BACK and (m.s > 0.0 or m.hold_home == false))))
	# Who may fly out: none past a block in the lane or a pod coming home.
	var flying_out: bool = false
	for m: CargoPodMotion in crew:
		var waiting: bool = not m.idle and m.pod != null and not m.pod.done() and not m.pod.returning \
				and not m.pod.started() and m.phase == CargoPodMotion.Phase.HIDDEN
		m.hold_launch = not aborted and (homing or (in_lane and waiting))
		if not m.idle and m.pod != null and (m.phase == CargoPodMotion.Phase.OUT
				or (waiting and not loading and not m.hold_launch)):
			flying_out = true
	# Who may fly home: none while a block comes out or a pod flies out.
	for m: CargoPodMotion in crew:
		m.hold_home = not aborted and (block_out or flying_out)
	_space_out()
	for i: int in pods.size():
		pods[i].room_m = _room(i, flying_out, homing)


# How far block `i` may go the way it goes now: short of the block ahead in single file, and the lane rules.
func _room(i: int, flying_out: bool, homing: bool) -> float:
	var p: FerryPod = pods[i]
	if p.done():
		return INF
	if p.dir > 0.0:
		# Toward the bay: its front stays a gap behind the back of any block ahead (a block inside the wall is out of the way).
		var limit: float = INF
		for j: int in pods.size():
			var q: FerryPod = pods[j]
			if j == i or q.done() or q.inside_wall() or not _ahead(q, j, p, i, 1.0):
				continue
			limit = minf(limit, q.rear_z() - GAP_M)
		if flying_out and not p.returning and p.front_z() <= lane_z - LANE_SHORT_M + 1.0:
			limit = minf(limit, lane_z - LANE_SHORT_M)
		return p.room_to(limit)
	# Toward the hull: its back stays a gap behind the front of any block ahead still on the lane; none leaves the wall while a
	# pod flies home.
	if homing and p.inside_wall() and not p.returning:
		return 0.0
	var low: float = -INF
	for j: int in pods.size():
		var q: FerryPod = pods[j]
		if j == i or q.done() or q.centre_z() <= lane_z or not _ahead(q, j, p, i, -1.0):
			continue
		low = maxf(low, q.front_z() + GAP_M)
	return p.room_to(low)


# Whether block `q` (index `j`) is ahead of block `p` (index `i`) going `way` (+1 toward the bay); level blocks go in order.
static func _ahead(q: FerryPod, j: int, p: FerryPod, i: int, way: float) -> bool:
	var dq: float = q.rear_z() if way > 0.0 else -q.front_z()
	var dp: float = p.rear_z() if way > 0.0 else -p.front_z()
	return dq > dp + 0.5 or (absf(dq - dp) <= 0.5 and j < i)
