class_name TrafficBay
extends RefCounted
## The main docking bay for the station's traffic (`StationTraffic`): a hull that fits the mouth flies the lane in, matching
## the drum's turn; the inner doors open ahead of it, it flies through into the black void behind them, they shut, and it goes
## back to its pool (it left the world). **Undocking** is the same backwards: it waits in the void, the doors open, it comes
## out turning with the drum and they shut. Fighters go first: a civilian not yet committed to the lane stands aside for one.

## A craft that folds its wings for the docking bay (`WingFold.folds_for_station`) has them folded from this far short of the
## mouth on its way in, and until it is this far out of it on its way out, metres.
const FOLD_IN_M: float = 400.0
const FOLD_OUT_M: float = 120.0
## Ships that stand aside for a fighter together keep this far apart beside the lane, metres.
const YIELD_SPACING_M: float = 250.0

## Times a docking civilian stood aside for a fighter (fighters first at the bay).
var yielded_count: int = 0

var _services: GameServices = null
var _ships: TrafficShips = null


func _init(services: GameServices, ships: TrafficShips) -> void:
	_services = services
	_ships = ships


## Whether one of the traffic's ships has the docking bay and cannot be asked aside: a civilian on the lane's last stretch, in
## the tunnel or the void, or one coming out. A fighter docking for repair waits for these only; every other civilian yields
## to it.
func bay_busy() -> bool:
	for entry: Dictionary in _ships.own:
		if (entry["kind"] == &"dock" and entry["state"] == &"lane" and committed(entry)) \
				or (entry["kind"] == &"undock" and (entry["state"] == &"airlock" or entry["state"] == &"lane")):
			return true
	return false


## How far along the docking lane a ship is, m from the mouth (negative outside).
func along(entry: Dictionary) -> float:
	var plan: DockingPlan = _ships.plan
	var local: Vector3 = _ships.station().global_transform.affine_inverse() * (entry["combatant"] as Combatant).ship.global_position
	return (local - plan.mouth).dot(TrafficPlaces.lane_axis(plan))


## A docking civilian too far in to stand aside: on the lane's last stretch (`commit_out_m`), or through the doors.
func committed(entry: Dictionary) -> bool:
	if bool(entry.get("through", false)) or _services == null or _services.docking == null:
		return true
	return along(entry) >= -_services.docking.commit_out_m


## Fighters first: a docking civilian not yet on the lane's last stretch leaves the lane for a point beside it, on its own side,
## and waits there.
func yield_lane(entry: Dictionary) -> void:
	var plan: DockingPlan = _ships.plan
	var s: Station = _ships.station()
	var c: Combatant = entry["combatant"]
	var axis: Vector3 = TrafficPlaces.lane_axis(plan)
	var local: Vector3 = s.global_transform.affine_inverse() * c.ship.global_position
	var at_m: float = (local - plan.mouth).dot(axis)
	var side: Vector3 = axis.cross(Vector3.UP).normalized()
	if (local - plan.mouth).dot(side) < 0.0:
		side = -side
	# Each at its own distance from the lane, so two that stand aside together never want the same place.
	var slot: int = _free_yield_slot(entry)
	entry["yield_slot"] = slot
	var at: Vector3 = plan.mouth + axis * at_m + side * (_services.docking.yield_off_m + YIELD_SPACING_M * float(slot))
	_ships.let_doors_go(entry)
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.leg_route(_services.world, "YIELDING",
			c.ship.global_position, s.global_transform * at, 1.0e9, DockingPlan.DOCK_CRUISE_MPS))
	entry["state"] = &"yield"
	yielded_count += 1
	_ships.last_event = "%s yields the docking bay to a fighter" % c.display_name


## The fighters are in: a ship that stood aside goes round to an entry point off the lane's start and comes in again as any
## arrival does, in its turn (resuming the lane from the middle flew it badly: a Skylark clipped the mouth).
func requeue(entry: Dictionary) -> void:
	var plan: DockingPlan = _ships.plan
	var s: Station = _ships.station()
	var c: Combatant = entry["combatant"]
	var inward: Vector3 = ((plan.dock_in[1]["at"] as Vector3) - (plan.dock_in[0]["at"] as Vector3)).normalized()
	var at: Vector3 = (plan.dock_in[0]["at"] as Vector3) - inward * (TrafficPlaces.ENTRY_OUT_M
			+ TrafficPlaces.QUEUE_SPACING_M * float(_ships.queue_slot()))
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.leg_route(_services.world, "TO THE STATION",
			c.ship.global_position, s.global_transform * at, TrafficPlaces.ENTRY_HOLD_S, TrafficPlaces.TRANSIT_CRUISE_MPS))
	entry["state"] = &"transit"
	entry["inner"] = false
	entry.erase("through")


# The lowest place beside the lane no other yielding ship holds.
func _free_yield_slot(entry: Dictionary) -> int:
	var taken: Array[int] = []
	for other: Dictionary in _ships.own:
		if not is_same(other, entry) and other["state"] == &"yield" and TrafficShips.still_ours(other):
			taken.append(int(other.get("yield_slot", -1)))
	var slot: int = 0
	while taken.has(slot):
		slot += 1
	return slot


## A docking ship asks the inner doors open on its way in and lets go once it lies wholly past their plane, in the black void;
## once they have shut it has docked and leaves the world. True when it has docked.
func dock_step(entry: Dictionary, path: BehaviourFollowPath, done: bool) -> bool:
	if not bool(entry.get("inner", false)) and path != null and path.index > DockingPlan.DOCK_INNER_FROM:
		# Past the approach's far point: the rest of the lane slower, to stop in the void.
		entry["inner"] = true
		BehaviourFollowPath.attach(entry["brain"] as AiPilot, DockingPlan.route_of(_ships.plan.dock_in.slice(DockingPlan.DOCK_INNER_FROM + 1),
				_ships.station().global_transform, _services.world, DockingPlan.DOCK_INNER_MPS, "DOCKING"))
	var lock: StationAirlock = _ships.airlock()
	if lock == null:
		return done
	if bool(entry.get("through", false)):
		return lock.doors.is_shut()
	var depth: float = _depth(entry, lock)
	var reach: Vector2 = entry["reach"]
	if depth + reach.x > -lock.ask_ahead_m:
		_ships.ask_doors(entry)
	if depth - reach.y > lock.clear_m:  # its tail is past the doors' plane
		entry["through"] = true
		_ships.let_doors_go(entry)
	return false


## An undocking ship lets the doors go once it lies wholly ahead of their plane.
func undock_step(entry: Dictionary) -> void:
	var lock: StationAirlock = _ships.airlock()
	if lock == null or not lock.doors.has_ask(entry.get("airlock_key", 0)):
		return
	if _depth(entry, lock) + (entry["reach"] as Vector2).y < -lock.clear_m:
		_ships.let_doors_go(entry)


## A ship is inside the station while its origin is in the docking bay's black void: unavailable to everyone outside.
func shelter(entry: Dictionary) -> void:
	var lock: StationAirlock = _ships.airlock()
	var c: Combatant = entry["combatant"]
	c.ship.inside_station = lock != null and lock.holds(_ships.station().global_transform.affine_inverse() * c.ship.global_position)


## The bay is too low for some craft's spread wings (the Centauri shuttle): one that folds for it has them up before the
## mouth on its way in and spreads them once it is clear on its way out. `at_once` for one that starts inside.
func fold_step(entry: Dictionary, at_once: bool = false) -> void:
	if not entry.has("fold"):
		var ship: Ship = (entry["combatant"] as Combatant).ship
		entry["fold"] = WingFoldNode.attach(ship) if ship.spec != null and WingFold.folds_for_station(ship.spec.asset_id) else null
	var fold: WingFoldNode = entry["fold"]
	if fold == null or _ships.plan == null:
		return
	var state: StringName = entry["state"]
	var want: bool = false
	if entry["kind"] == &"dock":
		want = state == &"lane" and along(entry) >= -FOLD_IN_M
	elif entry["kind"] == &"undock":
		want = state == &"airlock" or (state == &"lane" and along(entry) >= -FOLD_OUT_M)
	if at_once:
		fold.snap(want)
	elif want != bool(entry.get("folded", false)):
		fold.set_folded(want)
	entry["folded"] = want


# How far the ship's origin lies past the doors' plane, into the bay; caches its hull's reach along its nose.
func _depth(entry: Dictionary, lock: StationAirlock) -> float:
	var c: Combatant = entry["combatant"]
	if not entry.has("reach"):
		entry["reach"] = StationAirlock.hull_reach(c.ship)
	return lock.depth_of(_ships.station().global_transform.affine_inverse() * c.ship.global_position)
