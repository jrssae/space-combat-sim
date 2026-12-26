class_name TrafficPlaces
extends RefCounted
## Where the station's traffic flies (`StationTraffic`): the routes between the gate and the lanes, the run's points, the
## void an undocking ship waits in, and the spots the console puts the player to watch a docking or a freighter. Every
## method is given the station, the gate and the plan it needs; nothing is kept.
##
## Arrivals come out of the scene's jumpgate when it has one, and departures leave through it; without one they start
## and end a few kilometres out.

const TRANSIT_CRUISE_MPS: float = 120.0
## Without a gate: how far beyond a lane's first point a ship starts, and how far out a leaving ship is let go, metres.
const START_OUT_M: float = 2500.0
const LEAVE_OUT_M: float = 12000.0
## The run's ends kept clear when ships are put on it (the gate's vortex, the station's lanes), metres.
const RUN_END_M: float = 3000.0
## Arrivals keep this far to one side of the run's line and departures to the other, so they never meet head on (metres).
const RUN_SIDE_M: float = 600.0
## An arrival from the gate's side slows into a point this far out on its lane's axis before it takes the lane, so it comes
## onto the lane straight and slow (at 120 m/s across the axis it overshot and rammed the drum beside the mouth).
const ENTRY_OUT_M: float = 3000.0
const ENTRY_HOLD_S: float = 1.0
## Arrivals for the docking bay queue at their own points along its axis, this far apart, and take the lane one at a time.
const QUEUE_SPACING_M: float = 700.0
## The run's last stretch follows the gate's axis from this far out. An arrival makes for its own side there: it comes out at 200 m/s,
## and one told to be on its side nearer in flew past, turned round and came back into the next one out of the gate. A departure
## from farther off turns in there on its own side and closes on the axis gently down to the gate's departure point: it reaches
## the line-up with little drift across the axis and little way to go across it, which a heavy hull's RCS could not brake or
## cover in time.
const AXIS_RUN_M: float = 8000.0
## An undocking ship waits in the void behind the inner doors at most this long for them to open, seconds.
const UNDOCK_WAIT_S: float = 600.0
## `traffic freighter show`: the Saturn starts this far short of the hold point backing in at this speed (m, m/s), and the player
## watches from toward the bay, on the left (the side whose pods come off first) and above, looking a little toward the bay
## from the hold point (m).
const SHOW_BACK_M: float = 300.0
const SHOW_BACK_MPS: float = 8.0
const VIEW_TOWARD_M: float = 190.0
const VIEW_SIDE_M: float = -85.0
const VIEW_UP_M: float = 35.0
const VIEW_LOOK_M: float = 20.0
## `dock show` puts the player this far out of the docking bay's mouth, to its side and above the lane, looking at a point
## `DOCK_VIEW_LOOK_M` out of the mouth, metres.
const DOCK_VIEW_OUT_M: float = 220.0
const DOCK_VIEW_SIDE_M: float = 65.0
const DOCK_VIEW_UP_M: float = 30.0
const DOCK_VIEW_LOOK_M: float = 20.0
## Its nose points this far below that point, degrees, so the mouth shows in the canopy's clear pane between the struts.
const DOCK_VIEW_BELOW_DEG: float = 24.0


## The way in from the gate's side, kept to its legs: out of the gate onto the arrivals' side when `from_gate`, then slowing into
## the entry point on `lane`'s axis (`slot` places along it), where the lane takes over.
static func transit_route(s: Station, gate: Jumpgate, world: WorldFrame, lane: Array[Dictionary], from_gate: bool,
		slot: int) -> Route:
	var xform: Transform3D = s.global_transform
	var out_m: float = ENTRY_OUT_M + QUEUE_SPACING_M * float(slot)
	var inward: Vector3 = ((lane[1]["at"] as Vector3) - (lane[0]["at"] as Vector3)).normalized()
	var transit := Route.new()
	transit.name = "TO THE STATION"
	transit.pace = Route.PACE_NONE
	transit.lane = true
	transit.cruise_mps = TRANSIT_CRUISE_MPS
	if from_gate and gate != null:
		transit.add_lane(world.to_universe(axis_point(s, gate, 1.0, AXIS_RUN_M)))
	transit.add_lane(world.to_universe(xform * ((lane[0]["at"] as Vector3) - inward * out_m)), ENTRY_HOLD_S)
	return transit


## The way out through the gate for a ship of `capability` at `from` (World): onto the departures' side of the gate's axis `AXIS_RUN_M`
## out first, unless it is already nearer the gate than that, then the gate's own departure route, at `outbound_mps`.
static func departure_route(s: Station, gate: Jumpgate, world: WorldFrame, from: Vector3, capability: ShipCapability = null) -> Route:
	var through: Route = gate.departure_route(world, TRANSIT_CRUISE_MPS)
	var route := Route.new()
	route.name = through.name
	route.pace = Route.PACE_NONE
	route.cruise_mps = outbound_mps(s, gate, from, capability) if capability != null else TRANSIT_CRUISE_MPS
	if _turns_in(s, gate, from):
		route.add(world.to_universe(axis_point(s, gate, -1.0, AXIS_RUN_M)))
	for i: int in through.count():
		route.add(through.waypoint(i).position)
	return route


## The speed a ship of `capability` at `from` (World) leaves through the gate at: the traffic's cruise, but slow enough to turn onto the
## gate's axis on the way in (`turn_in_mps`). At the others' cruise a heavy freighter drifts on across the axis and past the mouth.
static func outbound_mps(s: Station, gate: Jumpgate, from: Vector3, capability: ShipCapability) -> float:
	if not _turns_in(s, gate, from):
		return TRANSIT_CRUISE_MPS  # it comes in beside the axis already
	var way: Vector3 = (axis_point(s, gate, -1.0, AXIS_RUN_M) - from).normalized()
	return minf(TRANSIT_CRUISE_MPS, turn_in_mps(capability, way.cross(_toward(s, gate)).length(), AXIS_RUN_M - gate.departure_point.length()))


## The fastest a ship of `capability` flies whose side thrusters take its way across an axis off it (`across`, as a share of its speed)
## before it has gone `room_m` along the axis.
static func turn_in_mps(capability: ShipCapability, across: float, room_m: float) -> float:
	return sqrt(minf(capability.a_rcs.x, capability.a_rcs.y) * room_m / maxf(across, 0.001))


# Whether a ship at `from` is so far out that it turns in onto the gate's axis on its way.
static func _turns_in(s: Station, gate: Jumpgate, from: Vector3) -> bool:
	return (from - gate.global_position).dot(_toward(s, gate)) > AXIS_RUN_M


## A point `out_m` from the gate toward the station, on the arrivals' (`side` 1) or the departures' (-1) side of the axis.
static func axis_point(s: Station, gate: Jumpgate, side: float, out_m: float) -> Vector3:
	return gate.global_position + _toward(s, gate) * out_m + run_side(s, gate) * side


static func _toward(s: Station, gate: Jumpgate) -> Vector3:
	return (s.global_position - gate.global_position).normalized()


## The arrivals' offset from the run's line (the departures take its opposite).
static func run_side(s: Station, gate: Jumpgate) -> Vector3:
	var along: Vector3 = (gate.global_position - s.global_position).normalized()
	var side: Vector3 = along.cross(Vector3.UP)
	if side.length_squared() < 1e-6:
		side = along.cross(Vector3.RIGHT)
	return side.normalized() * RUN_SIDE_M


## A point of the run from `lane`'s first point to the gate, `along` 0 at the station's end and 1 at the gate's, its ends kept clear,
## on the arrivals' (`side` 1) or the departures' (-1) side. The run comes onto the gate's axis `AXIS_RUN_M` out.
static func run_point(s: Station, gate: Jumpgate, lane: Array[Dictionary], along: float, side: float) -> Vector3:
	var a: Vector3 = s.global_transform * (lane[0]["at"] as Vector3)
	var k: Vector3 = axis_point(s, gate, 0.0, AXIS_RUN_M)
	var length: float = run_length(s, gate, lane)
	var d: float = lerpf(minf(RUN_END_M, length * 0.5), maxf(length - RUN_END_M, length * 0.5), clampf(along, 0.0, 1.0))
	var first: float = a.distance_to(k)
	var on: Vector3 = a + (k - a).normalized() * d if d < first else k - _toward(s, gate) * (d - first)
	return on + run_side(s, gate) * side


static func run_length(s: Station, gate: Jumpgate, lane: Array[Dictionary]) -> float:
	return (s.global_transform * (lane[0]["at"] as Vector3)).distance_to(axis_point(s, gate, 0.0, AXIS_RUN_M)) + AXIS_RUN_M


## A lane-style route (World points) from `from` to `to` with a hold there: a leg of its own, so the ship flies it straight.
static func leg_route(world: WorldFrame, route_name: String, from: Vector3, to: Vector3, hold_s: float, cruise_mps: float) -> Route:
	var route := Route.new()
	route.name = route_name
	route.pace = Route.PACE_NONE
	route.lane = true
	route.cruise_mps = cruise_mps
	route.add_lane(world.to_universe(from))
	route.add_lane(world.to_universe(to), hold_s)
	return route


## The docking lane's direction into the bay, station frame.
static func lane_axis(plan: DockingPlan) -> Vector3:
	return (plan.mouth - (plan.dock_in[0]["at"] as Vector3)).normalized()


static func lane_route(s: Station, world: WorldFrame, kind: StringName, lane: Array[Dictionary]) -> Route:
	var cruise: float = DockingPlan.FREIGHTER_CRUISE_MPS if kind == &"freighter" else DockingPlan.DOCK_CRUISE_MPS
	return DockingPlan.route_of(lane, s.global_transform, world, cruise, String(kind).to_upper())


## Where an undocking ship starts: lying square to the opening in the bay behind the inner doors as the drum has turned it.
static func void_start(s: Station, plan: DockingPlan) -> Transform3D:
	var out_dir: Vector3 = ((plan.dock_out[0]["at"] as Vector3) - plan.airlock).normalized()
	return Transform3D(Basis.looking_at(s.global_basis * out_dir, plan.up_in(DockingLane.drum_basis(s))), s.global_transform * plan.airlock)


## It waits there, turning with the drum, until the doors open.
static func void_wait(s: Station, plan: DockingPlan, world: WorldFrame) -> Route:
	var wait: Array[Dictionary] = [{"at": plan.airlock, "hold_s": UNDOCK_WAIT_S, "face": Vector3.ZERO, "spin": plan.spin,
			"roll": plan.roll}]
	return DockingPlan.route_of(wait, s.global_transform, world, DockingPlan.DOCK_CRUISE_MPS, "UNDOCKING")


## Puts the player beside the docking lane just outside the mouth, looking at it: a docking ship comes past and flies in. "" or
## why not.
static func view_docking_bay(services: GameServices, s: Station, plan: DockingPlan) -> String:
	if not services.player_alive:
		return "no player to move"
	services.world.return_home()  # the station's rail first
	var axis: Vector3 = lane_axis(plan)
	var side: Vector3 = axis.cross(Vector3.UP).normalized()
	var at: Vector3 = s.to_global(plan.mouth - axis * DOCK_VIEW_OUT_M + side * DOCK_VIEW_SIDE_M + Vector3.UP * DOCK_VIEW_UP_M)
	var look: Vector3 = s.to_global(plan.mouth - axis * DOCK_VIEW_LOOK_M)
	var facing: Basis = Basis.looking_at((look - at).normalized(), s.global_basis.y)
	services.ship.reset_to(Transform3D(facing.rotated(facing.x, -deg_to_rad(DOCK_VIEW_BELOW_DEG)), at))
	services.ship.linear_velocity = services.world.rest_velocity()
	services.ship.angular_velocity = Vector3.ZERO
	return ""


## Puts the player beside the freighters' lane, toward the bay from the hold point, looking at a held Saturn's cargo: the cargo pods come
## past on their way out and back. "" or why not.
static func view_cargo_bay(services: GameServices, s: Station, plan: DockingPlan) -> String:
	if s == null or not services.player_alive:
		return "no player to move"
	services.world.return_home()  # the station's rail first
	var hold: Vector3 = s.hardpoints.cargo_bay["cargo_bay_hold"]
	var toward: Vector3 = -plan.away
	var at: Vector3 = s.to_global(hold + toward * VIEW_TOWARD_M + Vector3(VIEW_SIDE_M, VIEW_UP_M, 0.0))
	var look: Vector3 = s.to_global(hold + toward * VIEW_LOOK_M)
	services.ship.reset_to(Transform3D(Basis.looking_at((look - at).normalized(), s.global_basis.y), at))
	services.ship.linear_velocity = services.world.rest_velocity()
	services.ship.angular_velocity = Vector3.ZERO
	return ""
