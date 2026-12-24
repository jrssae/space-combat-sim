class_name CargoDoorGate
extends RefCounted
## The cargo bay's doors as the cargo pods' traffic sees them (the reference Babylon 5, `cargo_bay_doors`): a block or a cargo pod
## crosses the doors' plane only while they stand open, sinks into the bay's back wall or comes out of it only while they are shut,
## and blocks lie behind them on up to `most_behind` lanes (`CargoFerryPlan.SLOTS`), one on each or several of one formation.
## The doors open for anything waiting at them and shut once nothing is in the doorway and something waits at the wall (or
## nothing waits at all); open, they stay so for a block still on its way in, so blocks close behind each other go in together.
## Pure: whoever flies the pods tells it, each tick, what waits where (`report`, from `rule_craft` and `rule_block`), and
## whoever owns it steps it (`StationCargoDoors` in play, the job itself in `CargoLoadTime`'s off-screen run). Timing from
## `data/station/cargo_doors.json`.

const DATA_PATH: String = "res://data/station/cargo_doors.json"
## What a mover tells the doors: it waits to cross, it is in the doorway, it waits at (or goes through) the back wall.
const PASS: int = 1
const DOORWAY: int = 2
const WALL: int = 4
## A block on its way to the open doors, its lane behind them free: they stay open for it though something waits at the wall.
const COMING: int = 8
## A claim counts for this many steps after it was made (the doors and the traffic step in either order).
const CLAIM_STEPS: int = 2
const EPS_M: float = 0.01
## Cargo pods on one lane keep this far behind each other, m.
const QUEUE_M: float = 10.0

## The doors' plane and the bay's back wall (station z, the bay's line runs along +Z into it).
var plane_z: float = 0.0
var wall_z: float = 0.0
## Each side of the plane, the band nothing stops in, m.
var clear_m: float = 6.0
## Within this of its stop at the doors a mover asks them open, m; within the second, with the doors open, it is committed to
## crossing and counts as in the doorway, so they stay open for it.
var ask_m: float = 120.0
var commit_m: float = 40.0
## Short of the back wall, where a mover waits for the doors to shut before it goes in, m.
var wall_gap_m: float = 1.0
## The most lanes with blocks on them behind the doors at once.
var most_behind: int = 4
var doors := AirlockDoors.new()

var _claims: Dictionary = {}  # source -> [flags, step, the flags it gave]
var _steps: int = 0
var _edges: Dictionary = {}  # BotRoute -> [door s, wall s at the start, wall s at the end]


## The gate for the cargo bay `bay` (`StationHardpoints.cargo_bay`), or null when it has no doors.
static func for_bay(bay: Dictionary) -> CargoDoorGate:
	if not bay.get("cargo_bay_doors") is Vector3 or not bay.get("cargo_bay_clear_max") is Vector3:
		return null
	var gate := CargoDoorGate.new()
	gate.plane_z = (bay["cargo_bay_doors"] as Vector3).z
	gate.wall_z = (bay["cargo_bay_clear_max"] as Vector3).z + 2.0  # as `CargoFerryPlan`'s wall
	gate.load_data()
	return gate


func load_data() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH)) if FileAccess.file_exists(DATA_PATH) else null
	if not (parsed is Dictionary):
		push_warning("CargoDoorGate: %s is missing or not a JSON object; default timing" % DATA_PATH)
		return
	var data: Dictionary = parsed
	doors.open_s = maxf(float(data.get("open_s", doors.open_s)), 0.0)
	doors.close_s = maxf(float(data.get("close_s", doors.close_s)), 0.0)
	clear_m = maxf(float(data.get("clear_m", clear_m)), 0.0)
	ask_m = maxf(float(data.get("ask_m", ask_m)), 0.0)
	commit_m = maxf(float(data.get("commit_m", commit_m)), 0.0)
	most_behind = maxi(int(data.get("most_behind", most_behind)), 1)


## What `source` (a job, the pod fleet) has waiting this tick: `PASS`, `DOORWAY` and `WALL` or'd together. What was at the wall a tick
## ago has only just gone in: the doors stay shut for it that tick longer.
func report(source: Variant, flags: int) -> void:
	var before: int = int((_claims[source] as Array)[2]) if _claims.has(source) else 0
	_claims[source] = [flags | (before & WALL), _steps, flags]


## `source` has nothing at the doors any more.
func forget(source: Variant) -> void:
	_claims.erase(source)


## The claims of every source, or'd.
func claims() -> int:
	var flags: int = 0
	for source: Variant in _claims:
		var claim: Array = _claims[source]
		if _steps - int(claim[1]) <= CLAIM_STEPS:
			flags |= int(claim[0])
	return flags


## Whether the doors should stand open: always while something is in the doorway; else for something waiting to cross, unless
## something waits at the wall (they shut for that first) and no block, open, is still on its way in. The console can hold them
## either way.
func target_open() -> bool:
	match doors.mode:
		AirlockDoors.Mode.OPEN:
			return true
		AirlockDoors.Mode.SHUT:
			return false
	var flags: int = claims()
	if flags & DOORWAY != 0:
		return true
	if flags & WALL != 0:
		return flags & COMING != 0 and doors.has_ask(&"traffic")
	return flags & PASS != 0


## Moves the doors `delta` seconds toward where they are wanted.
func step(delta: float) -> void:
	_steps += 1
	if target_open():
		doors.ask(&"traffic")
	else:
		doors.release(&"traffic")
	doors.step(delta)


## A mover may go into the doorway now: the doors stand open and stay so.
func may_cross() -> bool:
	return doors.is_open() and target_open()


## A mover may go into the back wall or come out of it now: the doors are shut and stay so.
func may_wall() -> bool:
	return doors.is_shut() and not target_open()


func state_name() -> String:
	return doors.state_name()


## Behind the doors: the station z the back of a block on its way out may come to before it is in the doorway, and the length a lane
## has between the doorway and the back wall, m.
func inner_z() -> float:
	return plane_z + clear_m + CargoFerryPlan.CREW_REACH_M


func lane_m() -> float:
	return wall_z - wall_gap_m - plane_z - clear_m


# --- the cargo pods -------------------------------------------------------------------------------------------------------------


## The door rules for every one of `crafts` (`rule_craft`), and those on one lane kept in line: each follows the one ahead of it, so
## they wait at the doors and at the wall one behind the other, and one leaves the wall only once the last to leave is clear of it.
## What they have waiting, or'd.
func rule_crafts(crafts: Array[CargoPodMotion]) -> int:
	var flags: int = 0
	for i: int in crafts.size():
		var m: CargoPodMotion = crafts[i]
		flags |= rule_craft(m)
		m.follow_m = INF
		m.follow_mps = 0.0
		for j: int in crafts.size():
			var n: CargoPodMotion = crafts[j]
			if n == m or Vector2(n.position.x - m.position.x, n.position.y - m.position.y).length() > QUEUE_M:
				continue
			if m.phase == CargoPodMotion.Phase.HIDDEN:
				var leaves_first: bool = n.waits_at_wall and j < i
				m.wall_hold = m.wall_hold or leaves_first or (n.phase == CargoPodMotion.Phase.OUT and m.position.z - n.position.z < QUEUE_M)
			elif _in_line(m) and _in_line(n) and (n.phase == CargoPodMotion.Phase.OUT) == (m.phase == CargoPodMotion.Phase.OUT):
				var ahead: float = (n.position.z - m.position.z) * (-1.0 if m.phase == CargoPodMotion.Phase.OUT else 1.0)
				if (ahead > EPS_M or (absf(ahead) <= EPS_M and j < i)) and ahead - QUEUE_M < m.follow_m:
					m.follow_m = ahead - QUEUE_M
					m.follow_mps = n.speed_mps
		if m.let_go():
			_follow_blocks(m, crafts)
	return flags


# A pod that let its block go joins its lane home again only behind a block still being carried in on it (`CargoTrip.home_from_z`).
func _follow_blocks(m: CargoPodMotion, crafts: Array[CargoPodMotion]) -> void:
	for n: CargoPodMotion in crafts:
		if n.phase != CargoPodMotion.Phase.CARRY or n.pod == m.pod or n.pod.trip.slot != m.pod.trip.slot:
			continue
		if n.pod.dir < 0.0 or n.pod.inside_wall() or n.pod.front_z() < m.position.z:
			continue
		var behind_z: float = n.pod.rear_z() - CargoFerryPlan.CREW_REACH_M
		var from_z: float = m.pod.trip.home_from_z()
		var room: float = maxf(behind_z, from_z) - m.position.z
		if room < m.follow_m:
			m.follow_m = room
			m.follow_mps = n.pod.line_mps() if behind_z >= from_z else 0.0


# Whether `m` flies its lane by itself, this side of the back wall.
func _in_line(m: CargoPodMotion) -> bool:
	return not m.idle and m.position.z < wall_z \
			and m.phase in [CargoPodMotion.Phase.OUT, CargoPodMotion.Phase.BACK, CargoPodMotion.Phase.FLEE]


## Sets a cargo pod's door rules for its next tick (`CargoPodMotion.door_stop_s`, `wall_hold`) and says what it has waiting. A pod
## carrying a block follows its block (`rule_block`).
func rule_craft(m: CargoPodMotion) -> int:
	m.door_stop_s = -1.0
	m.wall_hold = false
	if m.idle:
		return 0
	if m.phase == CargoPodMotion.Phase.HIDDEN:
		m.wall_hold = not may_wall()
		return WALL if m.waits_at_wall else 0
	var route: BotRoute = m.route()
	if m.phase == CargoPodMotion.Phase.CARRY or m.phase == CargoPodMotion.Phase.WAIT or route == null or not route.valid():
		return 0
	var way: float = -1.0 if m.phase == CargoPodMotion.Phase.FLEE else 1.0
	var flags: int = 0
	var half: float = CargoFerryPlan.CRAFT_HALF_M
	if absf(m.position.z - plane_z) < clear_m + half:
		flags |= DOORWAY
	var edges: PackedFloat64Array = _edges_of(route)
	var door_s: float = edges[0]
	if door_s >= 0.0:
		var stop: float = door_s - way * (clear_m + half)
		var ahead: float = (stop - m.s) * way
		if ahead >= -EPS_M:
			if not may_cross():
				m.door_stop_s = maxf(stop, 0.0)
				if ahead <= ask_m:
					flags |= PASS
			elif ahead <= commit_m:
				flags |= DOORWAY
			elif ahead <= ask_m:
				flags |= PASS
	# The wall: out of it at the route's start, into it at its end.
	var wall_start: float = edges[1]
	var wall_end: float = edges[2]
	if way > 0.0:
		if wall_start >= 0.0 and m.s < wall_start:
			flags |= WALL  # coming out
		if wall_end >= 0.0 and m.s >= wall_end - 0.5:
			flags |= WALL  # at the wall, or going in
		if wall_end >= 0.0 and m.s <= wall_end + EPS_M and not may_wall():
			m.door_stop_s = wall_end if m.door_stop_s < 0.0 else minf(m.door_stop_s, wall_end)
	else:
		if wall_start >= 0.0 and m.s <= wall_start + 0.5:
			flags |= WALL
		if wall_start >= 0.0 and m.s >= wall_start - EPS_M and not may_wall():
			m.door_stop_s = wall_start if m.door_stop_s < 0.0 else maxf(m.door_stop_s, wall_start)
	return flags


# Where along `route` it crosses the doors' plane (-1 for nowhere), and where a pod on it is clear of the back wall from its start
# and up to its end (-1 where that end is not in the wall). Kept per route.
func _edges_of(route: BotRoute) -> PackedFloat64Array:
	if _edges.has(route):
		return _edges[route]
	var limit: float = wall_z - CargoFerryPlan.CRAFT_HALF_M - wall_gap_m
	var door_s: float = -1.0
	var n: int = route.samples.size()
	for k: int in n - 1:
		var za: float = route.samples[k].z
		var zb: float = route.samples[k + 1].z
		if (za - plane_z) * (zb - plane_z) <= 0.0 and za != zb:
			door_s = lerpf(route.along[k], route.along[k + 1], (plane_z - za) / (zb - za))
			break
	var wall_start: float = -1.0
	if n > 0 and route.samples[0].z > limit:
		for k: int in n - 1:
			var za: float = route.samples[k].z
			var zb: float = route.samples[k + 1].z
			if za > limit and zb <= limit:
				wall_start = lerpf(route.along[k], route.along[k + 1], (limit - za) / (zb - za))
				break
	var wall_end: float = -1.0
	if n > 0 and route.samples[n - 1].z > limit:
		for k: int in range(n - 1, 0, -1):
			var za: float = route.samples[k - 1].z
			var zb: float = route.samples[k].z
			if za <= limit and zb > limit:
				wall_end = lerpf(route.along[k - 1], route.along[k], (limit - za) / (zb - za))
				break
	var out := PackedFloat64Array([door_s, wall_start, wall_end])
	_edges[route] = out
	return out


# --- the blocks ---------------------------------------------------------------------------------------------------------------


## The door rules for block `p` this tick: `{flags, hold, limit}`. `hold` keeps it where it is (it may not come out of the wall
## now); `limit` is the station z its leading face may reach (toward the wall its front, toward the hull its back; INF or -INF for
## none). `room_taken`: another block lies on its lane behind the doors, or the room is full.
func rule_block(p: FerryPod, room_taken: bool) -> Dictionary:
	var out: Dictionary = {"flags": 0, "hold": false, "limit": INF if p.dir > 0.0 else -INF}
	if p.done():
		return out
	var reach: float = CargoFerryPlan.CREW_REACH_M
	var lo: float = p.rear_z() - reach
	var hi: float = p.front_z() + reach
	var at_wall: float = wall_z - wall_gap_m
	var flags: int = 0
	if hi > plane_z - clear_m and lo < plane_z + clear_m:
		flags |= DOORWAY
	if p.dir > 0.0:
		if hi <= plane_z - clear_m + EPS_M:
			var ahead: float = plane_z - clear_m - hi
			if not may_cross() or room_taken:
				out["limit"] = plane_z - clear_m - reach
				if ahead <= ask_m and p.holding.has(1) and not room_taken:
					flags |= PASS
			elif ahead <= commit_m:
				flags |= DOORWAY
			elif ahead <= ask_m and p.holding.has(1):
				flags |= PASS | (COMING if p.room_m > EPS_M else 0)
		elif lo >= plane_z + clear_m - EPS_M:
			if hi >= at_wall - 0.5:
				flags |= WALL
			if hi <= at_wall + EPS_M and not may_wall():
				out["limit"] = at_wall - reach
	else:
		if p.inside_wall() or hi > at_wall + EPS_M:
			if p.state == FerryPod.State.MOVING:
				flags |= WALL  # coming out of the wall
			else:
				# Gripped, it asks for the doors shut only once it may leave: no other block behind them, and its lane free (a pod on
				# its way home needs them open first).
				if p.holding.has(1) and not room_taken and p.room_m > EPS_M:
					flags |= WALL
				if not may_wall() or room_taken:
					out["hold"] = true
		elif lo >= plane_z + clear_m - EPS_M:
			var ahead: float = lo - plane_z - clear_m
			if not may_cross():
				out["limit"] = plane_z + clear_m + reach
				if ahead <= ask_m:
					flags |= PASS
			elif ahead <= commit_m:
				flags |= DOORWAY
			elif ahead <= ask_m:
				flags |= PASS
	out["flags"] = flags
	return out


## Whether block `p` lies behind the doors now (any of it, or its pods, past the doorway's outer edge, and not wholly in the wall
## unless it is on its way out of it).
func behind(p: FerryPod) -> bool:
	if p.done() or p.front_z() + CargoFerryPlan.CREW_REACH_M <= plane_z - clear_m:
		return false
	return not p.inside_wall() or (p.dir < 0.0 and p.state == FerryPod.State.MOVING)
