class_name RepairCrew
extends RefCounted
## The construction tenders and maintenance bots that repair a capital ship alongside Babylon 5 (`StationRepairs`): out of the cargo bay two
## by two, round the station and the ship to her damaged places, several at once and on from one to the next, and home again. The work
## is done by those at their places (`step`'s `amount` shared among them). On the ship they fly in her frame, so they keep off her while she turns.

const LEAST: int = 4
const MOST: int = 10
const SPOTS: int = 4
const LOOKS_A_TICK: int = 3
## Two leave the bay every so often, s, in lanes so far from its middle and above it, m: clear of a freighter in the trunk.
const LEAVE_EVERY_S: float = 1.2
const LANES: Array[float] = [-34.0, 34.0]
const ABOVE_M: float = 24.0
## Where they start behind the bay's doors, and where they stop before shut ones, m.
const BEHIND_M: float = 75.0
const BEFORE_M: float = 40.0
## The doors are asked open for one this near them, m.
const ASK_M: float = 1300.0
const OPEN_MPS: float = 200.0
## On the hull it flies so fast that a way takes this long, s, between these speeds.
const HOP_S: float = 7.0
const HULL_MPS := Vector2(25.0, 150.0)
const HANDOVER_MPS: float = 50.0
## Round the station: what they keep off it, how wide they turn, m.
const KEEP_OFF_M: float = 50.0
const VIA_M: float = 170.0
const TURN_M: float = 200.0
const HULL_TURN_M: float = 60.0
## The shell round the ship where they come into her frame and leave it, and how far apart, m.
const SHELL_M: float = 120.0
const APART_M: float = 30.0
## How long one stays at a place, s.
const STAY_S := Vector2(8.0, 14.0)
const LEAST_STAY_S: float = 2.5
## The work done is booked on the ship this often, s: each time goes through her whole damage.
const BOOK_S: float = 0.1
## How much the way to a place counts, a ship's length against another craft at the same job.
const NEAR_COUNTS: float = 4.0

var craft: Array[RepairCraft] = []
var going_home: bool = false

var _services: GameServices = null
var _station: Station = null
var _ship: CapitalShip = null
var _work: CapitalRepair = null
var _spots: RepairSpots = null
var _places: Dictionary[CapitalRepair.Job, Array] = {}
var _search: RepairSpots.Search = null
var _boxes: Array[AABB] = []
var _trunk_end: Vector3 = Vector3.ZERO
var _door_z: float = 0.0
var _out_s: float = 0.0
var _owed: float = 0.0
var _book_in_s: float = 0.0


## The crew for `work`, aboard the station until it is stepped.
static func make(services: GameServices, station: Station, work: CapitalRepair, boxes: Array[AABB]) -> RepairCrew:
	var out := RepairCrew.new()
	out._services = services
	out._station = station
	out._ship = work.ship
	out._work = work
	out._boxes = boxes
	out._spots = RepairSpots.of_ship(work.ship)
	var trunk: PackedVector3Array = BotData.load_file().trunk
	out._trunk_end = trunk[-1]
	out._door_z = station.cargo_doors.gate.plane_z if station.cargo_doors != null and station.cargo_doors.gate != null else trunk[1].z
	var count: int = clampi(3 + ceili(work.severity * 5.0) + work.jobs.size() / 4, LEAST, MOST)
	for i: int in count:
		var made: RepairCraft = RepairCraft.make(i, i % 2 == 0, services)
		made.wait_s = LEAVE_EVERY_S * (i / 2)
		made.ride(station)
		out.craft.append(made)
	return out


## Asks the bay's doors open for a crew about to leave.
static func open_doors(station: Station, who: Variant) -> void:
	if station.cargo_doors != null and station.cargo_doors.gate != null:
		station.cargo_doors.gate.report(who, CargoDoorGate.PASS)


func working() -> int:
	return craft.filter(func(c: RepairCraft) -> bool: return c.state == RepairCraft.State.WORKING).size()


func is_home() -> bool:
	return craft.all(func(c: RepairCraft) -> bool: return c.state == RepairCraft.State.HOME)


## All fly home, from wherever they are.
func recall() -> void:
	going_home = true


## The ship is gone: those at her fly home on their own.
func lose_ship() -> void:
	craft = craft.filter(func(c: RepairCraft) -> bool: return is_instance_valid(c))
	for c: RepairCraft in craft:
		if c.get_parent() != _station:
			c.stop_welding()
			c.state = RepairCraft.State.LEAVING
			_fly_to_bay(c)
	going_home = true


## One tick, with `amount` of work done if anyone is at it.
func step(delta: float, amount: float) -> void:
	_out_s += delta if _doors_open() else 0.0
	if not going_home and is_instance_valid(_ship) and _places.size() < _work.jobs.size():
		_look_for_places()
	var at_work: Array[RepairCraft] = []
	for c: RepairCraft in craft:
		_step_one(c, delta)
		if c.state == RepairCraft.State.WORKING and c.job.done < 1.0:
			at_work.append(c)
	_owed += amount
	_book_in_s -= delta
	if _book_in_s <= 0.0:
		_book_in_s = BOOK_S
		for c: RepairCraft in at_work if not going_home else ([] as Array[RepairCraft]):
			_work.work(c.job, _owed / at_work.size())
		_owed = 0.0
	_tell_doors()


## Takes them all out of the scene.
func clear() -> void:
	for c: RepairCraft in craft:
		if is_instance_valid(c):
			c.queue_free()
	craft.clear()
	if is_instance_valid(_station) and _station.cargo_doors != null and _station.cargo_doors.gate != null:
		_station.cargo_doors.gate.forget(self)


func _step_one(c: RepairCraft, delta: float) -> void:
	match c.state:
		RepairCraft.State.INSIDE:
			if going_home:
				c.state = RepairCraft.State.HOME
			elif _out_s >= c.wait_s and _doors_open() and not _places.is_empty():
				_send_out(c)
		RepairCraft.State.COMING:
			if going_home:
				if c.get_parent() == _station:
					if c.turn_back():
						c.state = RepairCraft.State.LEAVING
				elif c.is_there():
					_send_home(c)
			elif c.is_there():
				_reach(c)
			c.advance(delta)
			_heed_doors(c)
		RepairCraft.State.MOVING:
			c.advance(delta)
			if c.is_there():
				_reach(c)
		RepairCraft.State.WORKING:
			if going_home:
				_send_home(c)
				return
			c.weld(_ship, delta)
			if c.here_s >= c.stays_s or c.job.done >= 1.0 and c.here_s >= LEAST_STAY_S:
				_send_on(c)
		RepairCraft.State.LEAVING:
			c.advance(delta)
			_heed_doors(c)
			if c.is_there():
				if c.get_parent() != _station:
					_fly_to_bay(c)
				else:
					c.state = RepairCraft.State.HOME
					c.visible = false


# Out of the bay and round the station to the ship's shell.
func _send_out(c: RepairCraft) -> void:
	var lane := Vector3(LANES[c.index % 2], ABOVE_M, 0.0)
	var inside: Vector3 = Vector3(_trunk_end.x, _trunk_end.y, _door_z + BEHIND_M) + lane
	var to: Vector3 = _station.global_transform.affine_inverse() * (_ship.global_transform * _shell_point(c))
	c.show_at(inside, Vector3.FORWARD)
	c.fly(PackedVector3Array([inside, _trunk_end + lane]) + DockKeepOut.build(_boxes, to, KEEP_OFF_M, VIA_M).way(_trunk_end + lane), TURN_M, OPEN_MPS, HANDOVER_MPS)
	c.state = RepairCraft.State.COMING


# Where craft `c` comes into the ship's frame and leaves it, on the side of the station's bow.
func _shell_point(c: RepairCraft) -> Vector3:
	var toward: Vector3 = (_ship.global_transform.affine_inverse() * (_station.global_transform * _trunk_end)).normalized()
	var aside: Vector3 = toward.cross(Vector3.UP if absf(toward.y) < 0.9 else Vector3.RIGHT).normalized()
	return toward * (_spots.box.size.length() * 0.5 + _spots.box.get_center().length() + SHELL_M) \
			+ (aside * (c.index % 5 - 2) + aside.cross(toward) * (c.index / 5)) * APART_M


# It has come to the ship, or to its next place on her.
func _reach(c: RepairCraft) -> void:
	if c.get_parent() == _station:
		c.ride(_ship)
		_pick(c)
		c.fly(_spots.way_in(c.position, c.spot, c.is_tender), HULL_TURN_M, OPEN_MPS * 0.6)
		return
	c.state = RepairCraft.State.WORKING
	c.here_s = 0.0
	c.stays_s = lerpf(STAY_S.x, STAY_S.y, BotTripPlanner.unit([c.name, c.moves, "stay"]))


func _send_on(c: RepairCraft) -> void:
	var from: RepairSpots.Spot = c.spot
	_pick(c)
	if c.spot == from:  # the only place there is
		c.here_s = 0.0
		return
	c.moves += 1
	c.state = RepairCraft.State.MOVING
	var way: PackedVector3Array = _spots.way_between(from, c.spot, c.is_tender)
	var length: float = 0.0
	for i: int in range(1, way.size()):
		length += way[i].distance_to(way[i - 1])
	c.fly(way, 10.0 if way.size() == 4 else HULL_TURN_M, clampf(length / HOP_S, HULL_MPS.x, HULL_MPS.y), 0.0, -from.out)


# The next place for `c`: a job with work left and few at it, the nearer first, and there a place nobody has.
func _pick(c: RepairCraft) -> void:
	var best: CapitalRepair.Job = null
	var least: float = INF
	for job: CapitalRepair.Job in _places:
		var others: int = craft.filter(func(o: RepairCraft) -> bool: return o != c and o.job == job and o.spot != null).size()
		var far: float = ((_places[job][0] as RepairSpots.Spot).point - c.position).length() / maxf(_spots.box.size.length(), 1.0)
		var cost: float = (10.0 if job.done >= 1.0 else 0.0) + others / (0.3 + job.weight * (1.0 - job.done)) + NEAR_COUNTS * far
		if cost < least:
			least = cost
			best = job
	c.job = best
	var free: Array = _places[best].filter(func(s: RepairSpots.Spot) -> bool:
		return s != c.spot and craft.all(func(o: RepairCraft) -> bool: return o == c or o.spot != s))
	if free.is_empty():
		for job: CapitalRepair.Job in _places:
			free += _places[job].filter(func(s: RepairSpots.Spot) -> bool: return craft.all(func(o: RepairCraft) -> bool: return o.spot != s))
	if not free.is_empty():
		c.spot = free[int(BotTripPlanner.unit([c.name, c.moves, "spot"]) * free.size()) % free.size()]
	elif c.spot == null:
		c.spot = _places[best][0]


# A few looks a tick, one job after the other: a look goes over the whole hull.
func _look_for_places() -> void:
	var job: CapitalRepair.Job = _work.jobs[_places.size()]
	if _search == null:
		var s: CapitalSection = _ship.damage.any_section(job.section)
		_search = _spots.seek(s.box if s != null else _spots.box, SPOTS, job.section)
	_spots.look_on(_search, LOOKS_A_TICK)
	if not _search.done:
		return
	if _search.found.is_empty():  # nothing of her can be reached straight in: beside her
		var beside := RepairSpots.Spot.new()
		beside.out = Vector3.RIGHT
		beside.point = Vector3(_spots.box.end.x, 0.0, 0.0)
		beside.tender = beside.point + beside.out * RepairSpots.PASS_M
		beside.bot = beside.tender
		beside.outside = beside.point + beside.out * RepairSpots.OUT_M
		_search.found.append(beside)
	_places[job] = _search.found
	_search = null


# From its place on the ship out to her shell.
func _send_home(c: RepairCraft) -> void:
	c.stop_welding()
	c.state = RepairCraft.State.LEAVING
	if not is_instance_valid(_ship):
		return
	c.fly(_spots.way_out(c.spot, _shell_point(c), c.is_tender), HULL_TURN_M, OPEN_MPS * 0.6, HANDOVER_MPS, -c.spot.out)


func _fly_to_bay(c: RepairCraft) -> void:
	c.ride(_station)
	var lane := Vector3(LANES[c.index % 2], ABOVE_M, 0.0)
	var inside: Vector3 = Vector3(_trunk_end.x, _trunk_end.y, _door_z + BEHIND_M) + lane
	c.fly(PackedVector3Array([c.position]) + DockKeepOut.build(_boxes, _trunk_end + lane, KEEP_OFF_M, VIA_M).way(c.position) + PackedVector3Array([inside]),
			TURN_M, OPEN_MPS)


func _doors_open() -> bool:
	return _station.cargo_doors == null or _station.cargo_doors.gate == null or _station.cargo_doors.gate.may_cross()


# One that flies to shut doors stops before them.
func _heed_doors(c: RepairCraft) -> void:
	if going_home and c.state == RepairCraft.State.LEAVING and c.get_parent() == _station:
		var door_m: float = c.route.length_m - BEHIND_M - BEFORE_M
		c.stop_m = door_m if c.along_m < door_m and not _doors_open() else INF


func _tell_doors() -> void:
	if _station.cargo_doors == null or _station.cargo_doors.gate == null:
		return
	var flags: int = 0
	for c: RepairCraft in craft:
		var waits: bool = c.state == RepairCraft.State.INSIDE and not going_home
		var near: bool = c.visible and c.get_parent() == _station and absf(c.position.x) < 60.0 and absf(c.position.z - _door_z) < ASK_M
		if waits or near:
			flags |= CargoDoorGate.PASS
		if near and absf(c.position.z - _door_z) < BEHIND_M + 10.0:
			flags |= CargoDoorGate.DOORWAY
	_station.cargo_doors.gate.report(self, flags)
