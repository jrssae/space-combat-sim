class_name RackJump
extends RefCounted
## The warships off a carrier's racks go through its jump point with it, in the places they have beside it (`RackFlights.form_place`), and
## come out with it: the player's ship brings them back, and a computer-flown one has them on their racks once they are through.
## Nobody is called home for a jump; one that was on its way home already goes on, and who is not there in time stays.

## Seconds more than the ship itself needs that the point takes them.
const LATE_S: float = 1.0
## Out of the funnel they are side by side: each pair of wings this much below the last, m, until it takes its place again.
const TIER_M: float = 260.0

## Those through, out of sight, until they come out again.
var away: Array[CapitalShip] = []

var _racks: WarshipRacks = null
var _ship: CapitalShip = null
var _flights: RackFlights = null
var _under_way: Array[CapitalShip] = []
var _arriving: Array[CapitalShip] = []


func _init(racks: WarshipRacks = null, ship: CapitalShip = null, flights: RackFlights = null) -> void:
	_racks = racks
	_ship = ship
	_flights = flights


## `ship`'s; one that does nothing for a ship without racks, or none at all.
static func of(ship: Variant) -> RackJump:
	var racks: WarshipRacks = WarshipRacks.of(ship as Node) if is_instance_valid(ship) else null
	return racks.jump() if racks != null else RackJump.new()


## How many are in their places to go through with it (x), and how many it waits for (y).
func along() -> Vector2i:
	return _racks.along() if _racks != null else Vector2i.ZERO


## `ship`'s drive pushes it into its point by `push`, m/s2: those in their places beside it go with it, or it would leave them behind.
static func carry(ship: CapitalBody, push: Vector3) -> void:
	ship.apply_central_force(push * ship.mass)
	var racks: WarshipRacks = WarshipRacks.of(ship)
	if racks != null and push != Vector3.ZERO:
		racks.jump()._flights.carry(push)


## The ship is gone.
func part() -> void:
	if _racks != null:
		_racks.part(true)


## Their ship is on its way into `point`: it harms none of them.
func let_near(point: JumpVortex) -> void:
	for hull: CapitalShip in _out():
		point.spare(hull)


## The ship is about to cross `point`'s mouth: those in their places go in beside it, watched by `jumps`.
func follow(point: JumpVortex, jumps: CarrierJumps, crosses_in_s: float) -> void:
	var until_s: float = SimClock.now() + crosses_in_s + CapitalWithdraw.PASSAGE_S + LATE_S
	for hull: CapitalShip in _out():
		if _flights.stage_of(hull) != RackFlights.Stage.FORMING or _under_way.has(hull):
			continue
		_under_way.append(hull)
		jumps.send_through_point(hull, point, _through.bind(hull), {"swallow_s": CapitalWithdraw.PASSAGE_S, "until_s": until_s,
				"on_mouth": func(_body: Node3D) -> void: _flights.hand_over(hull), "on_stay": func(_body: Node3D) -> void: _stays(hull)})


func is_pending() -> bool:
	return not _under_way.is_empty()


## The wait for them is over: one in the funnel is through, one outside stays; with `near_too` those on their way in are through too.
func settle(near_too: bool) -> void:
	if _under_way.is_empty():
		return
	var transits: VortexTransits = VortexTransits.of(_ship.get_parent())
	var jumps: CarrierJumps = CarrierJumps.attach(WorldFrame.of(_ship))
	for hull: CapitalShip in _under_way.duplicate():
		var in_it: bool = transits != null and transits.is_passing(hull)
		jumps.cancel_departure(hull)
		if in_it:
			transits.cancel(hull)
		if in_it or near_too:
			_flights.hand_over(hull)
			_through(hull, hull)
		else:
			_stays(hull)


## They come out of `point` with the ship, which stands at `place` and flies at `velocity` (World).
func bring_out(point: JumpVortex, place: Transform3D, velocity: Vector3) -> void:
	var transits: VortexTransits = VortexTransits.for_node(point)
	for hull: CapitalShip in _out():
		if _flights.stage_of(hull) != RackFlights.Stage.AWAY:  # left behind near the mouth: they keep clear, and it kills none of them
			point.let_off(hull)
			_flights.turn_back(hull)
			_arriving.append(hull)
	for hull: CapitalShip in _taken():
		var wing: RackWing = _racks.wings.of(hull)
		var at: Vector3 = _flights.form_place(_flights.rack_of(hull)) * Vector3(1.0, 1.0, 0.0) + Vector3.DOWN * TIER_M * float(_racks.wings.pair_of(wing))
		_into_play(hull, Transform3D(place.basis, place * at), velocity)
		transits.begin_arrival(hull, point, hull.global_position, velocity, true)
		_arriving.append(hull)


## The jump is off, and they are beside their ship again.
func put_back() -> void:
	settle(false)
	for hull: CapitalShip in _taken():
		var place: Vector3 = _flights.form_place(_flights.rack_of(hull))
		_into_play(hull, _ship.global_transform.orthonormalized() * Transform3D(Basis.IDENTITY, place), _ship.linear_velocity)
		_arriving.append(hull)


## Several times a second: those out of their funnel are the racks' again once the ship is out of it too, for it flies in it where they would
## take their places.
func look() -> void:
	if _arriving.is_empty() or VortexTransits.carries(_ship.get_parent(), _ship):
		return
	for hull: Variant in _arriving.duplicate():
		if not is_instance_valid(hull) or not VortexTransits.carries(_ship.get_parent(), hull as Node):
			_arriving.erase(hull)
			if is_instance_valid(hull) and _flights.stage_of(hull as CapitalShip) in [RackFlights.Stage.AWAY, RackFlights.Stage.OUT]:
				_racks.take_back(hull as CapitalShip)


## `hull` is no longer one of the carrier's.
func forget(hull: CapitalShip) -> void:
	away.erase(hull)
	_under_way.erase(hull)
	_arriving.erase(hull)


func _through(_body: Node3D, hull: CapitalShip) -> void:
	_under_way.erase(hull)
	if _flights.stage_of(hull) < 0:
		return
	if _ship.pilot == null:
		_racks.take_in(hull)
		return
	RackHulls.stow(hull)
	away.append(hull)


func _stays(hull: CapitalShip) -> void:
	_under_way.erase(hull)
	if _flights.stage_of(hull) == RackFlights.Stage.AWAY:
		_racks.take_back(hull)


func _out() -> Array[CapitalShip]:
	return _flights.ships() if _flights != null else ([] as Array[CapitalShip])


func _taken() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = away.duplicate()
	away.clear()
	return out


func _into_play(hull: CapitalShip, at: Transform3D, velocity: Vector3) -> void:
	ShiftableRegistry.set_out(hull, WorldFrame.PARKED_META, false)
	CapitalComeback.into_play(hull, at, velocity)
	hull.set_course(Vector3.ZERO, velocity, true)
