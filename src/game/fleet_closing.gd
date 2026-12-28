class_name FleetClosing
extends RefCounted
## A fleet under way toward the enemy (`fleets[].closing`): its warships run in together at one speed, each along its bow, slow down
## together before their fighting range and give their brains the helm there. Without it a fleet stands still until its brains have
## worked up speed, which takes minutes from afar. Used by `FleetSpawner`.
##
## The speed is what the slowest of its hulls can take off again on the way: each side counts on the other to slow down as it does
## itself, and keeps room to spare. A hull that turns about to brake (no retros worth the name) does it in one burn, begun so that it
## ends its way level with the others.
##
## It keeps clear of civilians on the way, all its ships slower or aside by the same (`capital_brain/bystanders/line.rs`), and tells those in
## its way to stand aside (`HullRoom`). A people that hunts minds only its friends'.
##
## Out of a jump point it runs in at once and opens out from its lanes to its places on the way (`open_out`), no faster than the
## hull with the weakest side thrusters can stop again: most have next to none.

## The fastest a fleet runs in, and what it does with no enemy known, m/s.
const MAX_MPS: float = 100.0
const COAST_MPS: float = 60.0
## Of the way left to the fighting range, the share both sides may need to slow down in at the start.
const ROOM_SHARE: float = 0.75
## Of a hull's thrust, the share its braking is planned with.
const THRUST_SHARE: float = 0.85
## Of a hull's turn rate and torque, the share its turning about is planned with (its helm's own margin).
const TURN_SHARE: float = 0.7
## A hull hurt below this share leaves the line and fights for itself.
const HURT_SHARE: float = 0.6
## The run ends this many fighting ranges off the enemy: the brains need the rest to come to a stop in.
const STAND_RANGES: float = 1.3
## A hull's helm makes a change of speed good in about this long (`capital_helm.rs`, `HORIZON_S`), s: told a falling speed, it follows
## that much late, so it is told what it should fly then.
const HELM_S: float = 4.0
## The brains take the helm once the enemy too comes on no faster than this many times `end_mps()`: a brain matches its target's speed.
const SLOW_ENOUGH: float = 1.5
## An enemy further off the bow than this (cosine) is not one it runs in on.
const AHEAD_COS: float = 0.5

## The speed it runs in at, m/s; 0 until it has set off.
var speed_mps: float = 0.0
## When it began to slow down, s of sim time; -1 before.
var brakes_s: float = -1.0
## Whether the last step had an enemy ahead.
var met: bool = false

var _hulls: Dictionary[Variant, PackedFloat64Array] = {}  # ship (`Variant`: it lets go of a freed one) -> its helm's numbers (`CapitalBrainSpec.helm_numbers`)
var _stand_m: float = 0.0
var _opens: Dictionary[CapitalShip, Vector3] = {}  # ship -> the velocity it moves out to its place with at first, World
var _opens_s: float = 0.0  # how long that takes to die away, s
var _opens_at_s: Dictionary[CapitalShip, float] = {}  # ship -> when it was out of its funnel and that began to die away
var _runs_from_s: float = -1.0  # since when the whole fleet is out and runs in
var _line: int = 0  # its id in the core, from its first step on
var _aside: Vector3 = Vector3.ZERO  # what every ship's velocity is changed by now to keep clear of civilians, World
var _stepped_s: float = 0.0
var _rooms: Dictionary[CapitalShip, HullRoom] = {}
var _clear_s: float = 0.0  # how long until a hull that turns about has room to swing round, s


## The warships of the fleet, once their brains have joined: how each brakes and how far off its target it fights.
func take(ships: Array[CapitalShip], brains: CapitalBrains) -> void:
	for ship: CapitalShip in ships:
		if ship.flight_spec != null:
			_hulls[ship] = CapitalBrainSpec.helm_numbers(ship.flight_spec, ship.layout)
	_read_stand(brains)


# How far off the enemy its run ends, by the longest fighting range of its ships in play; kept while none is.
func _read_stand(brains: CapitalBrains) -> void:
	var most: float = 0.0
	for ship: CapitalShip in _hulls.keys():
		most = maxf(most, float(brains.brain_state(ship).get("stand_m", 0.0)) if brains != null else 0.0)
	_stand_m = most * STAND_RANGES if most > 0.0 else _stand_m


## The speed two brains let their ships close at, each one's half: what the fleet slows down to, m/s.
static func end_mps() -> float:
	return 0.5 * float(CapitalData.table("capital_brain").get("approach_mps", 40.0))


## How far a hull with these helm `numbers` flies while it slows from `from_mps` to `to_mps`, its turn about included, m.
static func brake_m(numbers: PackedFloat64Array, from_mps: float, to_mps: float = end_mps()) -> float:
	if from_mps <= to_mps:
		return 0.0
	var turns: bool = turns_about(numbers)
	var push: float = maxf((numbers[2] if turns else numbers[3]) * THRUST_SHARE, 1e-3)
	return (from_mps * from_mps - to_mps * to_mps) / (2.0 * push) + (from_mps * turn_s(numbers) if turns else 0.0)


## Whether it brakes on its mains, turned about.
static func turns_about(numbers: PackedFloat64Array) -> bool:
	return numbers[0] < 0.5 and not is_equal_approx(numbers[1], 1.0)


## How long it takes to turn about, s.
static func turn_s(numbers: PackedFloat64Array) -> float:
	var rate: float = maxf(minf(numbers[6], numbers[7]) * TURN_SHARE, 1e-4)
	var alpha: float = maxf(minf(numbers[9], numbers[10]) * TURN_SHARE, 1e-5)
	return PI / rate + rate / alpha if rate * rate / alpha < PI else 2.0 * sqrt(PI / alpha)


## The speed for a fleet of these `hulls` with `room_m` to its fighting range: the most both sides can take off in `ROOM_SHARE` of it,
## when it cannot begin to for `wait_s`.
static func start_mps(hulls: Array[PackedFloat64Array], room_m: float, wait_s: float = 0.0) -> float:
	var mps: float = MAX_MPS
	while mps > end_mps() and 2.0 * (longest_brake_m(hulls, mps) + mps * wait_s) > ROOM_SHARE * room_m:
		mps -= 1.0
	return maxf(mps, end_mps())


static func longest_brake_m(hulls: Array[PackedFloat64Array], mps: float, to_mps: float = end_mps()) -> float:
	return hulls.reduce(func(most: float, n: PackedFloat64Array) -> float: return maxf(most, brake_m(n, mps, to_mps)), 0.0)


## Picks the speed from where the enemy is now, or will come in. `groups` are all the scene's fleets.
func choose(group: FleetGroup, groups: Array[FleetGroup], world: WorldFrame) -> void:
	var enemy: Dictionary = nearest(group, groups, world)
	speed_mps = start_mps(_hulls.values(), float(enemy["range_m"]) - _stand_m, _clear_s) if not enemy.is_empty() else COAST_MPS


## Every ship's way from its lane to its place, against the lead's (World, m), flown while the fleet runs in: each starts as its
## funnel slows it down (`comes_out`) and takes as long as the others, so none of a row crosses another's way. A hull that turns about to brake only goes to the side: ahead or
## astern it keeps the place it came out with.
func open_out(ways: Dictionary[CapitalShip, Vector3]) -> void:
	_opens_s = 1.0
	for ship: CapitalShip in ways:
		if _hulls.has(ship) and turns_about(_hulls[ship]):
			ways[ship] = ways[ship].slide(ship.global_basis.z.normalized())
		if _hulls.has(ship):
			_opens_s = maxf(_opens_s, open_s(_hulls[ship], ship.global_basis.inverse() * ways[ship]))
	# The funnel has given a ship this much to the side by the time it lets go: three quarters of it on average while normal space slowed it.
	for ship: CapitalShip in ways:
		_opens[ship] = 2.0 * ways[ship] / (_opens_s + 1.5 * JumpPassageRules.SLOW_S)
	_clear_s = 0.0
	var ships: Array[CapitalShip] = ways.keys()
	for i: int in ships.size():
		for j: int in range(i + 1, ships.size()):
			if _swings(ships[i]) or _swings(ships[j]):
				_clear_s = maxf(_clear_s, apart_s(ships[i].global_position - ships[j].global_position, ways[ships[i]] - ways[ships[j]],
						ships[i].half_extents().z + ships[j].half_extents().z, _opens_s))


## `ship` is out of its funnel and flies by itself: from now on it slows down on its way to its place.
func comes_out(ship: CapitalShip) -> void:
	if not _opens_at_s.has(ship):
		_opens_at_s[ship] = SimClock.now()


func _swings(ship: CapitalShip) -> bool:
	return _hulls.has(ship) and turns_about(_hulls[ship])


## When two hulls `now` apart that open out by `way` more over `over_s` are `room_m` apart, s; `over_s` if they never are.
static func apart_s(now: Vector3, way: Vector3, room_m: float, over_s: float) -> float:
	var t: float = 0.0
	while t < over_s and (now + way * (1.0 - pow(1.0 - t / over_s, 2.0))).length() < room_m:
		t += 1.0
	return minf(t, over_s)


## The least time a hull with these helm `numbers` takes over `way` (its own frame, m) when it is given its speed at the start and
## has to stop by itself, s.
static func open_s(numbers: PackedFloat64Array, way: Vector3) -> float:
	var along: float = minf(numbers[2], numbers[3])
	var out: float = 0.0
	for each: Vector2 in [Vector2(way.x, numbers[4]), Vector2(way.y, numbers[5]), Vector2(way.z, along)]:
		out = maxf(out, sqrt(2.0 * absf(each.x) / maxf(each.y * THRUST_SHARE, 1e-3)))
	return out


## What `ship` flies now at `mps` ahead, against the World's rest: on its way out to its place, that much to the side.
func velocity_of(ship: CapitalShip, ahead: Vector3, mps: float) -> Vector3:
	var left: float = 1.0 - (SimClock.now() + HELM_S - _opens_at_s[ship]) / _opens_s if _opens_at_s.has(ship) and _opens_s > 0.0 else 1.0
	return ahead * mps + _opens.get(ship, Vector3.ZERO) * clampf(left, 0.0, 1.0)


## Slows the warships of `group` down in time. True once their brains should have the helm: at the fighting range, slowed down, or
## with nobody ahead to run in on (`met` tells which).
func step(group: FleetGroup, groups: Array[FleetGroup], world: WorldFrame) -> bool:
	var enemy: Dictionary = nearest(group, groups, world)
	met = not enemy.is_empty() and bool(enemy["ahead"])
	if not met:
		return true
	_read_stand(CapitalBrains.of(world))
	var room_m: float = float(enemy["range_m"]) - _stand_m
	var hulls: Array[PackedFloat64Array] = fit_hulls()
	var brake: float = longest_brake_m(hulls, speed_mps)
	if room_m <= 0.0:
		return true
	if _runs_from_s < 0.0:
		_runs_from_s = SimClock.now()
	var theirs: FleetClosing = enemy["closing"]
	var their_brake: float = longest_brake_m(theirs._hulls.values() if theirs != null else hulls, float(enemy["closing_mps"]))
	if brakes_s < 0.0 and brake + their_brake >= room_m and SimClock.now() - _runs_from_s >= _clear_s:
		brakes_s = SimClock.now()
	var gone_s: float = SimClock.now() - brakes_s if brakes_s >= 0.0 else 0.0
	if brakes_s >= 0.0 and gone_s >= brake_s(brake) and float(enemy["closing_mps"]) <= SLOW_ENOUGH * end_mps():
		return true
	var ahead: Vector3 = group.basis * Vector3.FORWARD
	if not hulls.is_empty():
		_go_aside(ahead, hulls)
	for ship: CapitalShip in _hulls:
		var mps: float = wanted_mps(_hulls[ship], brake, gone_s) if brakes_s >= 0.0 else speed_mps
		_steer(ship, ahead, world.rest_velocity(), velocity_of(ship, ahead, mps))
	return false


# The way of the whole line past the civilians before it, as its first ship's think found it, taken up no quicker than its weakest hull can.
func _go_aside(ahead: Vector3, hulls: Array[PackedFloat64Array]) -> void:
	var core: Object = (_hulls.keys()[0] as CapitalShip).surfaces.core
	var way: Vector3 = core.capital_line_way(_line) if _line != 0 and is_instance_valid(core) else Vector3.ZERO
	var dt: float = SimClock.now() - _stepped_s if _stepped_s > 0.0 else 0.0
	_stepped_s = SimClock.now()
	var slows: float = INF
	var slides: float = INF
	for n: PackedFloat64Array in hulls:
		slows = minf(slows, n[3]) if n[3] > 0.0 else slows
		slides = minf(slides, minf(n[4], n[5]))
	var along: float = move_toward(_aside.dot(ahead), way.dot(ahead), slows * dt)
	_aside = ahead * along + _aside.slide(ahead).move_toward(way.slide(ahead), slides * dt)
	if _line == 0:
		_line = (_hulls.keys()[0] as CapitalShip).get_instance_id()


# `ship` flies `told` (against the World's rest) in the line, changed as the line's way past civilians wants it.
func _steer(ship: CapitalShip, ahead: Vector3, rest: Vector3, told: Vector3) -> void:
	var flies: Vector3 = told + _aside
	flies -= ahead * minf(flies.dot(ahead), 0.0)  # it slows down for its enemy meanwhile: never backward
	ship.set_course(ahead, rest + flies)
	if is_instance_valid(ship.surfaces.core):
		ship.surfaces.core.capital_set_line(ship.get_instance_id(), _line, rest + told, brakes_s >= 0.0)
	if not _rooms.has(ship):
		_rooms[ship] = HullRoom.new(ship)
		_rooms[ship].mates.assign(_hulls.keys())
	_rooms[ship].course(ahead, rest + flies, rest)  # for whom it tells to stand aside: its course is the line's


## The helm numbers of the ships still in the line: a wreck is out of it, and one hurt too badly gives its brain the helm.
func fit_hulls() -> Array[PackedFloat64Array]:
	var out: Array[PackedFloat64Array] = []
	for ship: Variant in _hulls.keys():
		if not is_instance_valid(ship) or not FleetGroup.is_in_play(ship as CapitalShip):
			_hulls.erase(ship)
		elif is_hurt(ship as CapitalShip):
			_hulls.erase(ship)
			(ship as CapitalShip).release_helm()
		else:
			out.append(_hulls[ship])
	return out


## How long the fleet slows down for over `brake` m to `to_mps`, s.
func brake_s(brake: float, to_mps: float = end_mps()) -> float:
	return 2.0 * brake / maxf(speed_mps + to_mps, 1e-3)


## What a hull is told to fly `gone_s` after the fleet began to slow down over `brake` m: steadily less, or for one that turns about
## the end speed at once, as late as it can.
func wanted_mps(numbers: PackedFloat64Array, brake: float, gone_s: float, to_mps: float = end_mps()) -> float:
	if turns_about(numbers):
		return speed_mps if gone_s * speed_mps < brake - brake_m(numbers, speed_mps, to_mps) else to_mps
	return maxf(speed_mps - (speed_mps - to_mps) * gone_s / maxf(brake_s(brake, to_mps), 1e-3), to_mps)


## The hostile warship nearest to `group`, or the place a hostile fleet still on its way will gather at: `{range_m, closing_mps,
## ahead, closing}` (how fast it comes nearer by its own motion; its fleet's own run in, or null), {} with none.
static func nearest(group: FleetGroup, groups: Array[FleetGroup], world: WorldFrame) -> Dictionary:
	var at: Array[Vector3] = []
	var flies: Array[Vector3] = []
	var runs: Array[FleetClosing] = []
	for ship: CapitalShip in CapitalFlight.attach(world).ships():
		if FleetGroup.is_in_play(ship) and Factions.is_hostile(group.faction, ship.faction):
			at.append(TierDirector.flying_position(ship))
			flies.append(TierDirector.flying_velocity(ship) - world.rest_velocity())
			var its: int = groups.find_custom(func(g: FleetGroup) -> bool: return g.capitals.has(ship))
			runs.append(groups[its].closing if its >= 0 else null)
	for other: FleetGroup in groups:
		if not other.is_parked() and other.state in [FleetGroup.State.WAITING, FleetGroup.State.ARRIVING] and Factions.is_hostile(group.faction, other.faction):
			for place: Vector3 in other.places:
				at.append(other.local_of(world, place))
				flies.append(other.basis * Vector3.FORWARD * other.closing.speed_mps if other.closing != null else Vector3.ZERO)
				runs.append(other.closing)
	var own: Array[Vector3] = []
	for i: int in group.capitals.size():
		if FleetGroup.is_in_play(group.capitals[i]):
			own.append(TierDirector.flying_position(group.capitals[i]))
		elif group.state == FleetGroup.State.WAITING or group.state == FleetGroup.State.ARRIVING:
			own.append(group.local_of(world, group.places[i]))
	var out: Dictionary = {}
	for from: Vector3 in own:
		for k: int in at.size():
			var way: Vector3 = at[k] - from
			if out.is_empty() or way.length() < float(out["range_m"]):
				out = {"range_m": way.length(), "closing_mps": maxf(-flies[k].dot(way.normalized()), 0.0),
						"closing": runs[k], "ahead": way.normalized().dot(group.basis * Vector3.FORWARD) > AHEAD_COS}
	return out


## Whether `ship` is hurt too badly to stay in the line.
static func is_hurt(ship: CapitalShip) -> bool:
	return (ship.damage.hull_fraction() if ship.damage != null else ship.damageable.hull.fraction()) < HURT_SHARE
