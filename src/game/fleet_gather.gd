class_name FleetGather
extends RefCounted
## The warships of a fleet on their way from a jump point or the gate to their places: each brakes in time, with thrust to spare, stops
## there, and waits for the others with its helm held. Used by `FleetSpawner` for every fleet that is not `closing`.
##
## An enemy within its fighting range ends it early, a badly hurt ship leaves it, and nobody waits for a ship for ever.

## Out of the jump point at no more than this, m/s.
const MOST_MPS: float = 60.0
## The slowest a ship starts out at, m/s.
const LEAST_MPS: float = 20.0
## Of the way to its place, the share a ship may brake over.
const ROOM_SHARE: float = 0.85
## At its place: this near it and this slow.
const THERE_M: float = 100.0
const THERE_MPS: float = 3.0
## Of the way it can stop over, the share its speed is planned with, and how much later than reckoned it may come, s.
const SPARE: float = 0.8
const LATE_S: float = 90.0
## A ship this much too fast or slow to the side of its way turns its bow to burn that off, m/s.
const OFF_MPS: float = 10.0

var _legs: Dictionary[Variant, Dictionary] = {}  # by ship (`Variant`: it lets go of a freed one)


## `ship` flies from where it is to `place` (the fleet's frame) from now on, at `mps` at most and `side_mps` across its bow. `ahead` is
## the way it faces meanwhile (World); zero: along the way to its place.
func send(ship: CapitalShip, place: Vector3, mps: float, ahead: Vector3 = Vector3.ZERO, side_mps: float = 0.0, way_m: float = 0.0) -> void:
	_legs[ship] = {"place": place, "mps": mps, "ahead": ahead, "side_mps": side_mps,
			"numbers": CapitalBrainSpec.helm_numbers(ship.flight_spec, ship.layout),
			"room": HullRoom.new(ship), "late_s": SimClock.now() + 2.0 * way_m / maxf(mps, 1.0) + LATE_S, "there": false}


func is_empty() -> bool:
	return _legs.is_empty()


## The fastest a hull with these helm `numbers` may fly `way_m` that ends at rest, `most` at the most, m/s.
static func pace(numbers: PackedFloat64Array, way_m: float, most: float) -> float:
	var mps: float = most
	while mps > LEAST_MPS and FleetClosing.brake_m(numbers, mps, 0.0) > ROOM_SHARE * way_m:
		mps -= 1.0
	return maxf(mps, minf(LEAST_MPS, most))


## Sends the ships of `group`, in `order`, from where each comes out (`from`, the fleet's frame) to their places: no faster than each can
## take off again on the way there, and all opening out over the same time. Returns what each comes out of the funnel with (World).
func open_out(group: FleetGroup, order: PackedInt32Array, from: PackedVector3Array, rest: Vector3) -> PackedVector3Array:
	var ahead: Vector3 = group.basis * Vector3.FORWARD
	var ways := PackedVector3Array()
	var numbers: Array[PackedFloat64Array] = []
	var open_s: float = 1.0
	for k: int in order.size():
		var ship: CapitalShip = group.capitals[order[k]]
		ways.append(group.places[order[k]] - from[k])
		numbers.append(CapitalBrainSpec.helm_numbers(ship.flight_spec, ship.layout))
		open_s = maxf(open_s, FleetClosing.open_s(numbers[k], Vector3(ways[k].x, ways[k].y, 0.0)))
	var out := PackedVector3Array()
	for k: int in order.size():
		var ship: CapitalShip = group.capitals[order[k]]
		var side := Vector3(ways[k].x, ways[k].y, 0.0) * 2.0 / open_s
		var mps: float = pace(numbers[k], -ways[k].z, MOST_MPS)
		send(ship, group.places[order[k]], mps, ahead, side.length(), ways[k].length())
		out.append(rest + ahead * mps + group.basis * side)
		ship.linear_velocity = out[k]
		ship.set_course(Vector3.ZERO, out[k])
	return out


## Flies on every ship that is out of its funnel (`group.there_s` lists the others). Returns those done with it, for their brains or to
## stand still: all of them at once, when an enemy is near or the last is at its place and no `more` are to come.
func step(group: FleetGroup, groups: Array[FleetGroup], world: WorldFrame, more: bool) -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for ship: Variant in _legs.keys():
		if not is_instance_valid(ship) or JumpCapability.is_destroyed(ship as Node) or (ship as CapitalShip).is_hulk():
			_legs.erase(ship)
		elif group.there_s.has(ship):
			more = true
		elif FleetClosing.is_hurt(ship as CapitalShip):
			_legs.erase(ship)
			(ship as CapitalShip).tier_exempt = false
			(ship as CapitalShip).release_helm()
		else:
			out.append(ship as CapitalShip)
	var done: bool = _meets_enemy(out, group, groups, world)
	if not done:
		done = not more
		for ship: CapitalShip in out:
			_fly(ship, _legs[ship], group, world)
			done = done and bool(_legs[ship]["there"])
	if not done:
		return []
	for ship: CapitalShip in out:
		_legs.erase(ship)
	return out


# Whether an enemy is within the fighting range of one of `ships`.
func _meets_enemy(ships: Array[CapitalShip], group: FleetGroup, groups: Array[FleetGroup], world: WorldFrame) -> bool:
	var brains: CapitalBrains = CapitalBrains.of(world)
	var stand_m: float = 0.0
	for ship: CapitalShip in ships:
		stand_m = maxf(stand_m, float(brains.brain_state(ship).get("stand_m", 0.0)) if brains != null else 0.0)
	var enemy: Dictionary = FleetClosing.nearest(group, groups, world) if stand_m > 0.0 else {}
	return not enemy.is_empty() and float(enemy["range_m"]) <= stand_m


func _fly(ship: CapitalShip, leg: Dictionary, group: FleetGroup, world: WorldFrame) -> void:
	var numbers: PackedFloat64Array = leg["numbers"]
	var way: Vector3 = group.local_of(world, leg["place"]) - TierDirector.flying_position(ship)
	var now: Vector3 = TierDirector.flying_velocity(ship) - world.rest_velocity()
	if way.length() < THERE_M and now.length() < THERE_MPS or SimClock.now() > float(leg["late_s"]):
		leg["there"] = true
	var facing: Vector3 = group.basis * Vector3.FORWARD
	(leg["room"] as HullRoom).mates = group.live_capitals()
	if bool(leg["there"]):
		_steer(ship, leg, facing, Vector3.ZERO, world)
		return
	var ahead: Vector3 = leg["ahead"]
	var wanted: Vector3 = Vector3.ZERO
	if ahead == Vector3.ZERO:  # straight to its place, bow first
		ahead = way.normalized() if way.length() > THERE_M else facing
		wanted = way.normalized() * minf(float(leg["mps"]), _stops_from(numbers, way.length(), now.dot(way.normalized())))
	else:
		var along: float = way.dot(ahead)
		var side: Vector3 = way - ahead * along
		wanted = ahead * signf(along) * minf(float(leg["mps"]), _stops_from(numbers, absf(along), now.dot(ahead)))
		wanted += side.normalized() * minf(float(leg["side_mps"]),
				_eases_from(minf(numbers[4], numbers[5]), side.length(), now.dot(side.normalized())))
	var off: Vector3 = (wanted - now).slide(ahead)
	if off.length() > OFF_MPS and way.length() > THERE_M and leg["ahead"] == Vector3.ZERO:
		ahead = off.normalized()
	_steer(ship, leg, ahead, wanted, world)


# The ship's course at `moves` against what is at rest, kept off the small ships in its way.
static func _steer(ship: CapitalShip, leg: Dictionary, ahead: Vector3, moves: Vector3, world: WorldFrame) -> void:
	var rest: Vector3 = world.rest_velocity()
	var safe: Array[Vector3] = (leg["room"] as HullRoom).course(ahead, rest + moves, rest)
	ship.set_course(safe[0], safe[1])


# The speed a hull `left_m` short of its place may still have, m/s; one that turns about to brake (now at `mps`) keeps its speed until
# it has to, then stops in one burn.
static func _stops_from(numbers: PackedFloat64Array, left_m: float, mps: float) -> float:
	if FleetClosing.turns_about(numbers):
		if mps > THERE_MPS and FleetClosing.brake_m(numbers, mps, 0.0) >= left_m:
			return 0.0
		return INF if left_m > THERE_M else sqrt(numbers[3] * left_m)
	return _eases_from(numbers[3], left_m, mps)


# The speed a hull that brakes at `push` may still have `left_m` short of its place, m/s. The helm takes `HELM_S` to answer, and at `mps`
# the ship flies on for that long before it slows.
static func _eases_from(push: float, left_m: float, mps: float) -> float:
	return sqrt(2.0 * push * FleetClosing.THRUST_SHARE * SPARE * maxf(left_m - absf(mps) * FleetClosing.HELM_S, 0.0))
