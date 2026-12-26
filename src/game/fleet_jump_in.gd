class_name FleetJumpIn
extends RefCounted
## A fleet coming in by its own jump points, each as wide as its opener makes it and no wider for the others (`FleetLanes.shares`): the
## ships come out side by side, those with no room abreast behind them, and go on to their places. Used by `FleetSpawner`.
##
## A point stays open until the last of its ships is out and `VortexTiming.POINT_AFTER_S` more, but no longer than its opener's drive
## holds it. With an asteroid field in the way all its points move aside together (`JumpFields`). What no point has room or time for
## comes by the gate; with none it stands at its place from the start.

var _spawner: FleetSpawner = null


func _init(spawner: FleetSpawner) -> void:
	_spawner = spawner


## The whole fleet, out of as many points as it takes.
func bring_in(group: FleetGroup) -> void:
	var wings: Array = group.fleet["wings"]
	var plan: Dictionary = FleetLanes.shares(group.types, group.places, wings)
	_bring_out(group, plan["shares"])
	var left: PackedInt32Array = plan["left"]
	for w: int in plan["left_wings"] as PackedInt32Array:
		left.append(group.capitals.size() + w)
	if not left.is_empty():
		_spawner.bring_by_gate(group, left)


## Warship `index` alone, out of its own point.
func bring_one(group: FleetGroup, index: int) -> void:
	var share: FleetShare = FleetShare.opened_by(index, group.types[index], group.places[index])
	share.mouth.z += FleetLanes.RUN_OUT_M + share.out_m(index)
	_bring_out(group, [share] as Array[FleetShare])


func _bring_out(group: FleetGroup, shares: Array[FleetShare]) -> void:
	var basis: Basis = group.basis
	_clear_of_fields(group, shares)
	var ships := PackedInt32Array()
	var from := PackedVector3Array()  # where each flies by itself, in the fleet's frame
	for share: FleetShare in shares:
		for k: int in share.capitals.size():
			ships.append(share.capitals[k])
			var at: Vector3 = share.mouth + Vector3(share.capital_lanes[k].x, share.capital_lanes[k].y, 0.0)
			# Under way all go on at one speed, the rows as far apart as they come out; else each brakes from where it is whole.
			from.append(at + (Vector3.BACK * share.behind_m(share.capital_rows[k]) if group.closing != null
					else Vector3.FORWARD * share.out_m(share.capitals[k])))
			_spawner.enter(group.capitals[share.capitals[k]], Transform3D(basis, group.local_of(_world(), at)), _rest())
	var velocities: PackedVector3Array = _run_out(group, ships, from) if group.closing != null else group.gather.open_out(group, ships, from, _rest())
	var n: int = 0
	for share: FleetShare in shares:
		_open(group, share, velocities.slice(n, n + share.capitals.size()))
		n += share.capitals.size()


# Moves the points of `shares` off the asteroid fields in their way, all alike, so the fleet still comes out in its order; its places go
# with them where one lies in a field, for no ship could stop there.
func _clear_of_fields(group: FleetGroup, shares: Array[FleetShare]) -> void:
	var ways: Array[JumpFields.Way] = []
	for share: FleetShare in shares:
		var out_m: float = JumpFields.OUT_LENGTHS * group.capitals[share.lead].length_m()
		for index: int in share.capitals:
			out_m = maxf(out_m, share.out_m(index))
		ways.append(JumpFields.of_point(Transform3D(group.basis, group.local_of(_world(), share.mouth)), share.fit, out_m))
	var by: Vector3 = group.basis.inverse() * JumpFields.room(ways)
	var indexes: Array = []
	for share: FleetShare in shares:
		share.mouth += by
		indexes.append_array(share.capitals)
	if by != Vector3.ZERO and indexes.any(func(i: int) -> bool: return JumpFields.holds(group.local_of(_world(), group.places[i]))):
		for i: int in indexes:
			group.places[i] += by


# One point, and the ships of `share` out of it, `velocities` those of its warships.
func _open(group: FleetGroup, share: FleetShare, velocities: PackedVector3Array) -> void:
	var basis: Basis = group.basis
	var ahead: Vector3 = basis * Vector3.FORWARD
	var mouth: Vector3 = group.local_of(_world(), share.mouth)
	var lead: CapitalShip = group.capitals[share.lead]
	var point: JumpVortex = _spawner.pool().open_with(Transform3D(basis, mouth), share.fit, JumpVortex.Direction.ARRIVAL, 0.0, lead)
	if point == null:
		push_warning("FleetSpawner: %s could not open its jump point; its ships stand where they would have come out" % lead.name)
	else:
		point.limit_s = share.hold_s
		point.waits_for_opener = true
		group.point = point if group.point == null or not group.point.is_active() else group.point
		group.points.append(point)
		group.points_opened += 1
	var transits: VortexTransits = VortexTransits.attach(_world())
	var pace: float = INF
	for v: Vector3 in velocities:
		pace = minf(pace, (v - _rest()).dot(ahead))
	for k: int in share.capitals.size():
		var ship: CapitalShip = group.capitals[share.capitals[k]]
		var after_s: float = share.after_s(share.capital_rows[k], pace)
		_spawner.keep_aboard(ship, true)
		_spawner.fly_out(group, ship, ahead, velocities[k])
		group.there_s[ship] = SimClock.now() + (after_s + VortexTransit.MAX_TRANSIT_S if group.closing != null else 0.0)
		if point != null:
			transits.begin_arrival(ship, point, ship.global_position, velocities[k], true, false, after_s, group.closing != null, true)
	for k: int in share.wings.size():
		var w: int = share.wings[k]
		var lane: Vector2 = share.wing_lanes[k]
		var middle: Vector3 = group.fleet["wings"][w]["offset"]
		var places: PackedVector3Array = FleetData.wing_places(group.fleet["wings"][w])
		# A fleet under way comes on as one; else they come out as every ship does.
		var velocity: Vector3 = _rest() + ahead * (pace if group.closing != null else JumpPassageRules.SETTLE_MPS)
		var ships: Array[Combatant] = _spawner.wings().take(group, w, func(j: int) -> Transform3D:
			var off: Vector3 = places[j] - middle
			return Transform3D(basis, mouth + basis * Vector3(lane.x + off.x, lane.y - off.z, 0.0)), velocity)
		for c: Combatant in ships:
			if point != null:
				transits.begin_arrival(c.ship, point, c.ship.global_position, velocity, false, false, share.after_s(share.wing_rows[k], pace),
						group.closing != null, group.closing != null)
		_spawner.wings().form(group, ships)


# What the warships `ships` of a closing `group` come out of the funnel with: its speed at once, and their ways out from where they come
# out (`from`, the fleet's frame) to their places, against the first's.
func _run_out(group: FleetGroup, ships: PackedInt32Array, from: PackedVector3Array) -> PackedVector3Array:
	var first: Vector3 = group.places[ships[0]] - from[0]
	var ways: Dictionary[CapitalShip, Vector3] = {}
	for k: int in ships.size():
		ways[group.capitals[ships[k]]] = group.basis * (group.places[ships[k]] - from[k] - first)
	group.closing.open_out(ways)
	group.closing.choose(group, _spawner.groups, _world())
	var out := PackedVector3Array()
	for k: int in ships.size():
		var ship: CapitalShip = group.capitals[ships[k]]
		out.append(_rest() + group.closing.velocity_of(ship, group.basis * Vector3.FORWARD, group.closing.speed_mps))
		ship.linear_velocity = out[k]
		ship.set_course(Vector3.ZERO, out[k])
	return out


func _world() -> WorldFrame:
	return _spawner.services.world


func _rest() -> Vector3:
	return _world().rest_velocity()
