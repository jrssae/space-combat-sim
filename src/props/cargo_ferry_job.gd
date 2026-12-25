class_name CargoFerryJob
extends RefCounted
## A freighter's cargo carried between it and the cargo bay by the station's cargo pods (M7-T30, M7-T34). Pure: `FreighterCargo`
## draws the blocks and `CargoPodFleet` steps the pods.
##
## **The convoy (M10-T101, Q131).** Up to `CONVOY_MAX` cargo pods go out together, staggered, each crew taking one block (a box
## one pod, a tank two) and going home as soon as its block is done; a pod home again goes out for the next
## block while any remain. Blocks are worked in the plan's order (the one nearest the bay first, so a block in another's way goes
## first; loading the reverse). Blocks of one formation leave together (below); any others move in single file, `GAP_M` apart along
## the bay's line. The line past the stern is one lane,
## used one way at a time: unloading, no block leaves its slot while pods still fly out and none enters the lane while they fly
## along it; loading, a pod that let go waits beside the freighter while a block is on its way out, and no block leaves the wall
## while a pod flies home.
##
## **A formation.** Blocks the plan lets go together (`CargoFerryPlan.together`) are taken hold of at the same time: none
## leaves the hull until every one of them that has a crew is in its pods' grip. They are carried as they hung, level side by side,
## nose to tail in line, each braking with the one ahead, and the ones in line may share a lane behind the doors as far as it holds
## them. Loading is the reverse: the fore blocks come out first. Each block stays its own, so a partial load, an abort or a fight
## works block by block as before.
##
## **One wave (Q134).** Every block's crew goes out at once, even for a block in another's way (`CargoFerryPlan.conflicts`: on a
## Saturn 8 the aft pods' before the fore ones on their side): its pods wait on their way, clear of the other block's work
## (`CargoFerryPlan.stage_s`), until that block is past (`clear_z`), then go on to it. Loading, the fore block goes on first, its
## pods back off to the same places, and the aft block waits short of them until they have. A pair with nowhere to wait is
## worked one after the other, as before.
##
## **By hand.** The crews are not in step to the tick: `CargoCrewHand` spreads their grips, the moments the blocks come free and
## their places on the way a little, by `crew_seed`.
##
## **An abort** (`abort`) keeps the blocks already carried; a block in a pod's grip goes back where it came from, the rest stay.
##
## **The cargo bay's doors** (the reference station's, `gate`): its blocks and pods cross the doors' plane only while they stand
## open, go into the back wall or come out of it only while they are shut, and blocks lie behind them on up to four lanes side by
## side, one on each or blocks of one formation nose to tail (`CargoDoorGate`, `CargoFerryPlan.SLOTS`). The job tells the doors
## what waits where each tick; `CargoLoadTime`'s off-screen run has the job step its own doors (`steps_gate`), so the time it gives
## counts them.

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
## The cargo bay's doors (null where the bay has none), and whether the job steps them itself (off screen; in play the station does).
var gate: CargoDoorGate = null
var steps_gate: bool = false


## The job for `p_plan` (valid), unloading or loading the blocks named in `only` (all when empty), with at most `max_crafts`
## cargo pods out (more may join later, `add_craft`); its pods start hidden in the wall.
static func create(p_plan: CargoFerryPlan, p_loading: bool, only: PackedStringArray = PackedStringArray(),
		max_crafts: int = CONVOY_MAX, crew_seed: int = 0) -> CargoFerryJob:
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
	CargoCrewHand.give(job.pods, crew_seed)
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


## After the pods have stepped: sends free pods to the next blocks and sets the lane rules and the doors' rules for the next tick,
## `delta` the tick (for doors the job steps itself). True when every block is done.
func update(delta: float = 0.0) -> bool:
	var all_done: bool = done()
	if all_done:
		for m: CargoPodMotion in crew:
			if m.phase == CargoPodMotion.Phase.HIDDEN and not m.idle:
				m.carry(null, 0)
			m.hold_home = false
			m.hold_launch = false
			m.stage_s = -1.0
		_space_out()
	else:
		if not aborted:
			_assign()
		_lane_rules()
	_door_rules()
	if steps_gate and gate != null:
		gate.step(delta)
	return all_done


## The job is over: it has nothing at the doors any more.
func leave_doors() -> void:
	if gate != null:
		gate.forget(self)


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
		m.stage_s = -1.0


## The freighter left its hold point after an abort: a block on its way back onto it is put on at once.
func ship_left() -> void:
	for p: FerryPod in pods:
		if p.returning and not p.done() and p.dir < 0.0:
			p.put_back()


# Free pods take the next blocks, in order (a block whose pods have nowhere to wait waits for the one in its way). A formation's pods
# leave the longest way first, a side each side by side, so they reach their holds together and none passes another at its own.
func _assign() -> void:
	var free: Array[CargoPodMotion] = _free_crafts()
	var wave: Array[Dictionary] = []
	var first: int = -1
	var group: int = 0
	for i: int in pods.size():
		var pod: FerryPod = pods[i]
		if pod.done() or _crewed(pod):
			continue
		if _waits_for_earlier(i) or free.size() - wave.size() < pod.trip.bot_count():
			break
		if first < 0 or not _mates(first, i):
			first = i
			group += 1
		for k: int in pod.trip.bot_count():
			wave.append({"pod": pod, "k": k, "group": group, "way_m": roundf(pod.trip.out_routes[k].length_m), "at": wave.size()})
	wave.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x["group"] != y["group"]:
			return x["group"] < y["group"]
		return x["way_m"] > y["way_m"] or (x["way_m"] == y["way_m"] and x["at"] < y["at"]))
	for n: int in wave.size():
		var pod: FerryPod = wave[n]["pod"]
		var k: int = wave[n]["k"]
		free[n].carry(pod, k, STAGGER_S * float(_queued_out(pod.trip.out_side)) + pod.hand.launch_s(k))


# Pods waiting in the wall to fly out on side `side` of the bay's line, or only just gone: a pod sent now leaves after them.
func _queued_out(side: int) -> int:
	var n: int = 0
	for m: CargoPodMotion in crew:
		if m.idle or m.pod == null or m.pod.done() or m.pod.started() or m.pod.trip.out_side != side:
			continue
		if m.phase == CargoPodMotion.Phase.HIDDEN or (m.phase == CargoPodMotion.Phase.OUT and m.s < SPACING_M):
			n += 1
	return n


# Pods setting off home from beside the freighter go one by one on each side, the nearest the bay first, `STAGGER_S` apart, behind
# any only just gone.
func _space_out() -> void:
	var waiting: Array[CargoPodMotion] = []
	var rank: Dictionary = {-1: 0, 1: 0}
	for m: CargoPodMotion in crew:
		if m.phase != CargoPodMotion.Phase.BACK or m.pod == null:
			continue
		if m.s <= 0.0 or m.at_stage():
			waiting.append(m)
		if m.s > 0.0 and m.s < SPACING_M:
			rank[m.pod.trip.out_side] += 1
	waiting.sort_custom(func(x: CargoPodMotion, y: CargoPodMotion) -> bool:
		return x.route().length_m - x.s < y.route().length_m - y.s)
	for m: CargoPodMotion in waiting:
		m.home_stagger_s = STAGGER_S * float(rank[m.pod.trip.out_side])
		rank[m.pod.trip.out_side] += 1


func _crewed(pod: FerryPod) -> bool:
	for m: CargoPodMotion in crew:
		if m.pod == pod and not m.idle:
			return true
	return false


# A block waits for each earlier one whose way or pods would meet it with nowhere for its pods to wait, until that one is done
# and its pods are home.
func _waits_for_earlier(i: int) -> bool:
	for a: int in i:
		var first: int = mini(trip_of[a], trip_of[i])
		var later: int = maxi(trip_of[a], trip_of[i])
		if not plan.conflicts(first, later) or plan.staged(first, later) or plan.together(first, later):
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


# The convoy's single file, its one-way lane and one wave's waits, for the next tick.
func _lane_rules() -> void:
	for m: CargoPodMotion in crew:
		m.stage_s = _stage_of(m)
		m.waited = m.waited or m.at_stage()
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
		homing = homing or (not m.idle and m.pod != null and m.stage_s < 0.0 and not m.at_stage() and m.homing())
	# Who may fly out: none past a block in the lane or a pod coming home.
	var flying_out: bool = false
	for m: CargoPodMotion in crew:
		var waiting: bool = not m.idle and m.pod != null and not m.pod.done() and not m.pod.returning \
				and not m.pod.started() and m.phase == CargoPodMotion.Phase.HIDDEN
		m.hold_launch = not aborted and (homing or (in_lane and waiting))
		if not m.idle and m.pod != null and ((m.phase == CargoPodMotion.Phase.OUT and not m.at_stage() and not m.waited)
				or (waiting and not loading and not m.hold_launch)):
			flying_out = true
	# Who may fly home: none while a block comes out or a pod flies out.
	for m: CargoPodMotion in crew:
		m.hold_home = not aborted and (block_out or flying_out)
	_space_out()
	for i: int in pods.size():
		pods[i].room_m = _room(i, flying_out, homing)
		_follow(i)
	CargoCrewHand.keep_places(pods, trip_of, plan)


# The doors' rules for the next tick (after the lane rules): each block's room shortened to where it waits for them, each pod's
# stop; and what waits where, told to the doors.
func _door_rules() -> void:
	if gate == null:
		return
	var flags: int = gate.rule_crafts(crew)
	# A block let out of the wall this tick lies behind the doors for the blocks after it.
	var let_out: Array[int] = []
	for i: int in pods.size():
		var p: FerryPod = pods[i]
		var rule: Dictionary = gate.rule_block(p, _lane_taken(i, let_out))
		flags |= int(rule["flags"])
		if p.done():
			continue
		if bool(rule["hold"]):
			p.room_m = 0.0
		elif not is_inf(float(rule["limit"])):
			p.room_m = minf(p.room_m, p.room_to(float(rule["limit"])))
		if p.dir < 0.0 and p.inside_wall() and p.room_m > 0.0:
			let_out.append(i)
	gate.report(self, flags)


# Whether block `i` finds no room behind the doors: its lane holds a block it does not fly with, or no more of those it does, or
# blocks lie on as many lanes as the room takes.
func _lane_taken(i: int, let_out: Array[int]) -> bool:
	var trip: CargoTrip = pods[i].trip
	var lanes: Array[int] = []
	var length: float = trip.size.z + 2.0 * CargoFerryPlan.CREW_REACH_M
	for j: int in pods.size():
		if j == i or not (gate.behind(pods[j]) or let_out.has(j)):
			continue
		var other: CargoTrip = pods[j].trip
		if other.slot == trip.slot:
			if not _mates(i, j):
				return true
			length += other.size.z + maxf(plan.file_gap(trip_of[i], trip_of[j]), plan.file_gap(trip_of[j], trip_of[i]))
		elif not lanes.has(other.slot):
			lanes.append(other.slot)
	return length > gate.lane_m() or lanes.size() >= gate.most_behind


# Whether blocks `i` and `j` leave as one formation.
func _mates(i: int, j: int) -> bool:
	return plan.together(trip_of[i], trip_of[j])


# A formation, unloading: whether a block of it still on the hull waits for its pods' grip (one nobody was sent for is not waited for).
func _mates_wait(i: int) -> bool:
	for j: int in pods.size():
		if _mates(i, j) and pods[j].aboard() and not pods[j].done() and _crewed(pods[j]) and not pods[j].held_fast():
			return true
	return false


# A formation: block `i` follows the ones of it ahead in line. Out of the bay the fore block goes first; behind the doors one on
# another lane may come up level and waits at the doorway for its place.
func _follow(i: int) -> void:
	var p: FerryPod = pods[i]
	p.follow_m = INF
	p.follow_mps = 0.0
	if p.done():
		return
	var nearest: FerryPod = null
	var nearest_z: float = INF * p.dir
	for j: int in pods.size():
		var q: FerryPod = pods[j]
		if j == i or q.done() or not _mates(i, j) or plan.abreast(trip_of[i], trip_of[j]):
			continue
		var limit: float = 0.0
		if p.dir > 0.0:
			if q.inside_wall() or _beside(q, p) or not _ahead(q, j, p, i, 1.0):
				continue
			limit = q.rear_z() - plan.file_gap(trip_of[j], trip_of[i])
		else:
			if trip_of[j] < trip_of[i]:
				continue
			limit = q.front_z() + plan.file_gap(trip_of[i], trip_of[j])
			if gate != null and q.trip.slot != p.trip.slot and limit > gate.inner_z():
				p.room_m = minf(p.room_m, p.room_to(gate.inner_z()))
				continue
		if (limit - nearest_z) * p.dir < 0.0:
			nearest = q
			nearest_z = limit
	if nearest != null:
		p.follow_m = p.follow_to(nearest_z)
		p.follow_mps = nearest.line_mps() if nearest.dir == p.dir and not is_inf(p.follow_m) else 0.0


# How far block `i` may go the way it goes now: short of the block ahead in single file, the lane rules and one wave's waits.
func _room(i: int, flying_out: bool, homing: bool) -> float:
	var p: FerryPod = pods[i]
	if p.done():
		return INF
	if p.dir > 0.0:
		# Unloading, it stays on its slot while pods fly out past it, and until each block in its way is past.
		if not loading and not p.returning and p.aboard() and (flying_out or _mates_wait(i) or _behind_unloading(i)):
			return 0.0
		# Toward the bay: its front stays a gap behind the back of any block ahead (a block inside the wall is out of the way).
		var limit: float = INF
		for j: int in pods.size():
			var q: FerryPod = pods[j]
			if j == i or q.done() or _mates(i, j) or q.inside_wall() or _beside(q, p) or not _ahead(q, j, p, i, 1.0):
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
		if j == i or q.done() or _mates(i, j):
			continue
		if _beside(q, p):
			# Side by side behind the doors, a block never leads one worked before it, so they meet the bay's line in the order
			# they are worked (a later block ahead would wait at the hull for the earlier one, stuck behind it).
			if j < i:
				low = maxf(low, q.rear_z())
			continue
		if (q.centre_z() <= lane_z and not _waits_on(i, j)) or not _out_first(q, j, p, i):
			continue
		low = maxf(low, q.front_z() + GAP_M)
	# Loading, a block in a block's way comes no nearer than the pods of that one need until it is on and they have backed off.
	if not p.returning:
		for j: int in pods.size():
			if _waits_on(i, j) and not _settled(j):
				low = maxf(low, plan.clear_z(trip_of[i], trip_of[j]) + CargoFerryPlan.CREW_REACH_M)
	return p.room_to(low)


# Whether blocks `i` and `j` wait on each other in one wave: `j` is in `i`'s way, or `i` in `j`'s, and the later one's pods have
# somewhere to wait. Loading, true when `i` is the block in the way (it goes on last).
func _waits_on(i: int, j: int) -> bool:
	var first: int = trip_of[i] if loading else trip_of[j]
	var later: int = trip_of[j] if loading else trip_of[i]
	return first < later and plan.conflicts(first, later) and plan.staged(first, later) and not plan.together(first, later)


# Unloading: whether a block in block `i`'s way is still too near for it (or its pods) to go on.
func _behind_unloading(i: int) -> bool:
	for j: int in pods.size():
		if j != i and _waits_on(i, j) and not _past(j, i):
			return true
	return false


# Unloading: whether block `a` (in block `b`'s way) and its pods are past `b` and its waiting pods.
func _past(a: int, b: int) -> bool:
	var q: FerryPod = pods[a]
	return q.done() or q.rear_z() - CargoFerryPlan.CREW_REACH_M > plan.clear_z(trip_of[a], trip_of[b])


# Loading: whether block `j` (going on before the block in its way) is on and its pods out of that block's way.
func _settled(j: int) -> bool:
	if not pods[j].done():
		return false
	for m: CargoPodMotion in crew:
		if m.pod == pods[j] and not m.idle and m.phase != CargoPodMotion.Phase.HIDDEN and m.stage_s >= 0.0 and not m.at_stage():
			return false
	return true


# Where pod `m` waits now (`CargoPodMotion.stage_s`): on its way out, while a block in its block's way is worked.
func _stage_of(m: CargoPodMotion) -> float:
	if aborted or m.idle or m.pod == null or m.pod.returning:
		return -1.0
	var b: int = pods.find(m.pod)
	if b < 0:
		return -1.0
	var at: float = INF
	for a: int in pods.size():
		# Block `a` is in the way of `m`'s block: loading it goes on after, unloading it comes off first.
		var waits: bool = _waits_on(a, b) if loading else _waits_on(b, a)
		if a == b or not waits:
			continue
		# Loading, a block nobody was sent for yet is not waited for: with few pods it is this one that fetches it next.
		if (pods[a].done() or not _crewed(pods[a]) if loading else _past(a, b)):
			continue
		var first: int = mini(trip_of[a], trip_of[b])
		at = minf(at, plan.stage_s(first, maxi(trip_of[a], trip_of[b]), m.crew_index))
	return at if at < m.pod.trip.out_routes[m.crew_index].length_m - FerryPod.EPS_M else -1.0


# Loading: whether block `q` (index `j`) is ahead of block `p` (index `i`) on the way out. Two still in the wall go in the order
# they started, else the plan's (a block that waits for the other goes after it), else their own: never by how deep each sits.
func _out_first(q: FerryPod, j: int, p: FerryPod, i: int) -> bool:
	if not (q.inside_wall() and p.inside_wall()):
		return _ahead(q, j, p, i, -1.0)
	var q_moving: bool = q.state == FerryPod.State.MOVING
	var p_moving: bool = p.state == FerryPod.State.MOVING
	if q_moving and p_moving:
		return _ahead(q, j, p, i, -1.0)
	if q_moving != p_moving:
		return q_moving
	if _waits_on(j, i) != _waits_on(i, j):
		return _waits_on(i, j)
	return j < i


# Whether blocks `q` and `p` are out of each other's way: both on lanes of their own toward the bay's doors.
static func _beside(q: FerryPod, p: FerryPod) -> bool:
	return q.trip.slot != p.trip.slot and q.centre_z() >= q.trip.lane_from_z and p.centre_z() >= p.trip.lane_from_z


# Whether block `q` (index `j`) is ahead of block `p` (index `i`) going `way` (+1 toward the bay); level blocks go in order.
static func _ahead(q: FerryPod, j: int, p: FerryPod, i: int, way: float) -> bool:
	var dq: float = q.rear_z() if way > 0.0 else -q.front_z()
	var dp: float = p.rear_z() if way > 0.0 else -p.front_z()
	return dq > dp + 0.5 or (absf(dq - dp) <= 0.5 and j < i)
