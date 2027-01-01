class_name HullRoom
extends RefCounted
## Keeps one big ship that flies by orders (its helm held: a fleet passing by, a ship on its way through a gate, a liner) off everything
## smaller in its way: `course` takes the course it is to fly and gives the one that is safe now. It slows down for a ship ahead,
## slides away from one alongside, and begins no turn that would sweep its bow or stern through one: it holds its bow and turns once there is room.
##
## Civilians it finds in its way are told to stand aside (`StandAside`), but for its enemies'. Fighters look after themselves, except the player.
## A wreck never makes room, so it makes its own: it slides past one ahead, over the wreck's narrow side, and off one that bars its turn.
##
## Looked at every `LOOK_S`, over the civilians, the player and the other big ships near it, for the few ships that are told what to fly.

const LOOK_S: float = 0.25
## The room it keeps, m, beyond both hulls.
const ROOM_M: float = 150.0
## It looks this far ahead, s, in steps of `STEP_S`, and at ships within `NEAR_M` and a hull's length of it.
const AHEAD_S: float = 60.0
const STEP_S: float = 3.0
const NEAR_M: float = 7000.0
## It slows down on this share of its retros, and slides away from a ship alongside this fast, m/s.
const BRAKE_SHARE: float = 0.5
const SLIDE_MPS: float = 8.0
## A change of heading smaller than this sweeps nothing, degrees.
const TURN_DEG: float = 8.0
## A civilian that would meet it within this is told to stand aside, s.
const ASIDE_S: float = 45.0
## A way is clear when nobody comes into it within this, s.
const CLEAR_FOR_S: float = 25.0

var ship: CapitalShip = null
## Ships whose way and place are planned with its own (its fleet, gathering): it does not keep off these.
var mates: Array[CapitalShip] = []
## Whether it holds its bow now because a turn has no room, and what it slowed down to for a ship ahead, m/s (INF: nobody is). Readouts.
var turn_waits: bool = false
var slowed_to_mps: float = INF

var _able: ShipCapability = null
var _looked_s: float = -INF
var _near: Array[Dictionary] = []  # {body, at, moves, radius, civilian, wreck (its keel, World; zero for a ship that flies)}


func _init(p_ship: CapitalShip) -> void:
	ship = p_ship
	_able = GateDepartureOrder.capability_of(ship)


## The safe course for `heading` (World; zero holds the bow) and `velocity` (World) with everything at rest at `rest`: [heading, velocity].
func course(heading: Vector3, velocity: Vector3, rest: Vector3) -> Array[Vector3]:
	turn_waits = false
	slowed_to_mps = INF
	if _able == null or not ship.is_inside_tree():
		return [heading, velocity]
	var now: float = SimClock.now()
	if now - _looked_s >= LOOK_S or now < _looked_s:
		_looked_s = now
		_able = GateDepartureOrder.capability_of(ship)  # an engine or a retro may be gone since
		_look()
	if _near.is_empty():
		return [heading, velocity]
	var at: Vector3 = TierDirector.flying_position(ship)
	var bow: Vector3 = -TierDirector.flying_basis(ship).z.normalized()
	var wanted: Vector3 = velocity - rest
	var half: Vector3 = ship.half_extents()
	var across: float = Vector2(half.x, half.y).length()
	var turn_s: float = GateFacing.turn_s(bow.angle_to(heading), _able) if heading != Vector3.ZERO else 0.0
	var turns: bool = heading != Vector3.ZERO and bow.angle_to(heading) > deg_to_rad(TURN_DEG)
	var swept: Vector3 = bow.cross(heading).normalized() if turns else Vector3.ZERO
	var moving: Vector3 = TierDirector.flying_velocity(ship) - rest
	var speed: float = maxf(wanted.length(), moving.length())
	var along: Vector3 = wanted.normalized() if wanted.length() > 1.0 else moving.normalized()
	var slide := Vector3.ZERO
	var round_it := Vector3.ZERO
	for other: Dictionary in _near:
		var off: Vector3 = other["at"] - at
		var drift: Vector3 = (other["moves"] as Vector3) - rest
		var room: float = float(other["radius"]) + across + ROOM_M
		var met_s: float = _meets(off, drift, along * speed, bow, half.z, room, AHEAD_S)
		if met_s < INF:
			var there: Vector3 = off + (drift - along * speed) * met_s
			var ahead: float = there.dot(along)
			if ahead > 0.0:
				var free: float = maxf((off + drift * met_s).dot(along) - _reach_along(bow, along, half.z, across) - float(other["radius"]) - ROOM_M, 0.0)
				slowed_to_mps = minf(slowed_to_mps, sqrt(2.0 * BRAKE_SHARE * _able.a_retro * free))
				if other["wreck"] != Vector3.ZERO:
					round_it = _past(TierDirector.flying_position(other["body"]) - at, along, other["wreck"])
			if met_s < LOOK_S and other["wreck"] == Vector3.ZERO:
				slide -= off.slide(bow).normalized() * SLIDE_MPS
			if met_s < ASIDE_S and other["civilian"]:
				StandAside.ask(other["body"], ship, room)
		if turns and _swept(off, drift - moving, swept, half.z + room, room, turn_s):
			turn_waits = true
			if other["wreck"] != Vector3.ZERO and round_it == Vector3.ZERO:
				round_it = _past(TierDirector.flying_position(other["body"]) - at, bow, other["wreck"])
			if other["civilian"]:
				StandAside.ask(other["body"], ship, half.z + room)
	if wanted.length() > slowed_to_mps:
		wanted = along * slowed_to_mps
	return [bow if turn_waits else heading, rest + wanted + slide + round_it * SLIDE_MPS]


# The way (unit) past a wreck `off` of here whose keel lies along `keel`, for a ship that goes `along`: across both, on the side it is on.
static func _past(off: Vector3, along: Vector3, keel: Vector3) -> Vector3:
	var beside: Vector3 = -off.slide(along)
	var over: Vector3 = along.cross(keel)
	if over.length() < 0.3:  # end on: whichever side is nearer
		over = beside if beside.length() > 1.0 else along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT)
	return over.normalized() * (-1.0 if over.dot(beside) < 0.0 else 1.0)


## The direction nearest its bow (World, unit) in which nobody is or comes for `long_m`, `beside_m` to each side: where it may open a jump
## point and run in. The one with the most room when none is clear.
func clear_way(long_m: float, beside_m: float) -> Vector3:
	_look()
	var frame: Basis = TierDirector.flying_basis(ship).orthonormalized()
	var best: Vector3 = -frame.z
	var most: float = -INF
	for off_deg: float in [0.0, 30.0, 60.0, 90.0, 120.0, 150.0, 180.0]:
		for about: Vector3 in [frame.y, -frame.y, frame.x, -frame.x]:
			var way: Vector3 = (-frame.z).rotated(about, deg_to_rad(off_deg))
			var room: float = _room_along(way, long_m)
			if room >= beside_m:
				return way
			if room > most + 1.0:
				best = way
				most = room
	return best


# How near anybody is, or comes within `CLEAR_FOR_S`, to the line from here along `way`, m.
func _room_along(way: Vector3, long_m: float) -> float:
	var at: Vector3 = TierDirector.flying_position(ship)
	var drift: Vector3 = TierDirector.flying_velocity(ship)
	var out: float = INF
	for other: Dictionary in _near:
		var off: Vector3 = other["at"] - at
		var later: Vector3 = off + ((other["moves"] as Vector3) - drift) * CLEAR_FOR_S
		# Not where it lies now: what is beside the ship itself is not in its way.
		var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(way * ship.half_extents().z, way * long_m, off, later)
		out = minf(out, near[0].distance_to(near[1]) - float(other["radius"]))
	return out


# When a ship `off` of here, drifting at `drift`, first comes within `room` of the keel as this one goes on at `goes`, s; INF: never within `most_s`.
static func _meets(off: Vector3, drift: Vector3, goes: Vector3, bow: Vector3, half_m: float, room: float, most_s: float) -> float:
	var t: float = 0.0
	while t <= most_s:
		var there: Vector3 = off + (drift - goes) * t
		if (there - bow * clampf(there.dot(bow), -half_m, half_m)).length() < room:
			return t
		t += STEP_S
	return INF


# Whether a ship `off` of here, moving at `closing` against it, comes into the disk (axis `about`, `reach` round, `thick` to each side) that the hull sweeps within `turn_s`.
static func _swept(off: Vector3, closing: Vector3, about: Vector3, reach: float, thick: float, turn_s: float) -> bool:
	var t: float = 0.0
	while t <= turn_s:
		var there: Vector3 = off + closing * t
		if absf(there.dot(about)) < thick and there.length() < reach:
			return true
		t += STEP_S
	return false


# How far the hull reaches from its middle along `along`.
static func _reach_along(bow: Vector3, along: Vector3, half_m: float, across: float) -> float:
	var share: float = absf(bow.dot(along))
	return half_m * share + across * sqrt(maxf(1.0 - share * share, 0.0))


# The civilians, the player and the other big ships near enough to matter.
func _look() -> void:
	_near.clear()
	var at: Vector3 = TierDirector.flying_position(ship)
	var transits: VortexTransits = VortexTransits.of(ship.get_parent())
	var pool: ShipPool = ShipPool.for_tree(ship.get_tree())
	if pool != null:
		for c: Combatant in pool.alive():
			if not is_instance_valid(c.ship) or not c.ship.is_inside_tree() or c.ship.inside_station or c.ship.has_meta(CarrierDock.DOCKED_META):
				continue
			var player: bool = Jumpgate.pilot_of(c.ship) == null
			if c.ship.flown_body() != c.ship or not player and not ShipCatalog.is_civilian(pool.type_of(c)) or transits != null and transits.is_passing(c.ship):
				continue
			_add(c.ship, at, c.damageable.bounding_radius, not player and not Factions.is_hostile(ship.faction, c.faction))
	for node: Node in ship.get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var other := node as CapitalShip
		if other == null or other == ship or mates.has(other) and not other.is_hulk() or not FleetGroup.is_in_the_way(other) or transits != null and transits.is_passing(other):
			continue
		# A long hull counts as three balls along its keel.
		var half: Vector3 = other.half_extents()
		var along: Vector3 = TierDirector.flying_basis(other).z.normalized()
		var keel: Vector3 = along * maxf(half.z - Vector2(half.x, half.y).length(), 0.0)
		for part: float in [-1.0, 0.0, 1.0]:
			_add(other, at, Vector2(half.x, half.y).length(), false, keel * part, along if other.is_hulk() else Vector3.ZERO)


func _add(body: RigidBody3D, at: Vector3, radius: float, civilian: bool, from_middle: Vector3 = Vector3.ZERO, wreck: Vector3 = Vector3.ZERO) -> void:
	var there: Vector3 = TierDirector.flying_position(body) + from_middle
	if there.distance_to(at) < NEAR_M + ship.half_extents().z:
		_near.append({"body": body, "at": there, "moves": TierDirector.flying_velocity(body), "radius": radius, "civilian": civilian, "wreck": wreck})

