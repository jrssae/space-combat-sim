class_name DockingLane
extends RefCounted
## The docking bay's lane and the way round the station to it (`DockingPlan`, `DockKeepOut`), made on first use for the station
## in play, and the lane's geometry: its axis, the side a fighter waits on, the wingmen's waiting points, the corridor a ship
## must be in to be taken along it, and the drum's turn the ships match at the mouth.

## A ship leaves the bay only with nothing big in its way for this long past the mouth, s.
const WAY_OUT_S: float = 15.0
## The fighters' holding places: how far the middle of their shell is turned from the lane's line toward `below`, and the shell's half width,
## degrees. The difference keeps the line itself free for who comes out of the bay.
const HOLD_TILT_DEG: float = 55.0
const HOLD_CAP_DEG: float = 45.0
## A fighter comes to its holding place from this far outside the shell, m: straight across it, the way led through others' places.
const HOLD_FROM_M: float = 350.0
## Fighters flying home together keep to this many ways round the station, so far apart.
const WAYS: int = 8
const WAY_APART_M: float = 50.0

var plan: DockingPlan = null
var keep_out: DockKeepOut = null

var _services: GameServices = null
var _tuning: DockingTuning = null


func _init(services: GameServices, tuning: DockingTuning) -> void:
	_services = services
	_tuning = tuning


## The station in play, or null.
func station() -> Station:
	if _services == null or _services.far_props == null:
		return null
	var s: Station = _services.far_props.station
	return s if s != null and is_instance_valid(s) and s.hardpoints != null else null


## A new station is in play: the plan is made again on first use.
func forget() -> void:
	plan = null
	keep_out = null


## The lane's plan and the way round the station, made on first use; "" or why there is none.
func ready_plan() -> String:
	var s: Station = station()
	if s == null:
		return "no station in this scenario"
	if not s.has_power():
		return "%s has no power" % Station.DISPLAY_NAME  # a hulk or a wreck takes nobody in
	if plan == null or not plan.valid:
		plan = DockingPlan.build(s.hardpoints, s.drum_origin)
		keep_out = null
	if not plan.valid:
		return plan.error
	if keep_out == null:
		keep_out = DockKeepOut.build(_tuning.boxes, plan.mouth - axis() * _tuning.join_out_m, _tuning.clear_m, _tuning.via_m)
	return ""


## The lane's direction into the bay, World (the approach cue judges a bay's approach by it); zero with no lane.
func lane_axis() -> Vector3:
	if not ready_plan().is_empty():
		return Vector3.ZERO
	return (station().global_basis * axis()).normalized()


## The lane's direction into the bay, in the station's frame.
func axis() -> Vector3:
	return (plan.mouth - (plan.dock_in[0]["at"] as Vector3)).normalized()


## Away from the spine, square to the lane, in the station's frame: where a fighter waits beside the lane.
func below() -> Vector3:
	var a: Vector3 = axis()
	return (Vector3.DOWN - a * Vector3.DOWN.dot(a)).normalized()


## Where a hull too big for the bay starts free flight, in the station's frame; a capital reaching `reach_m` from its origin
## that much farther out (`DockingTuning.capital_start`).
func outside_pose(reach_m: float = 0.0) -> Transform3D:
	var at: Vector3 = _tuning.capital_start(reach_m)
	return DockingBayLaunch.outside_pose(plan.mouth, axis(), Vector3.UP, at.x, at.y, at.z)


## Whether a ship that leaves the bay now meets no big ship and no wreck past the mouth.
func is_way_out_open(s: Station) -> bool:
	var out: Vector3 = -(s.global_basis * axis()).normalized()
	return DockLookout.is_open(s.get_tree(), s, s.global_transform * plan.mouth, _services.world.anchored_velocity() + out * DockingPlan.DOCK_CRUISE_MPS,
			WAY_OUT_S)


## Holding place number `place` of a fighter off the bow, in the station's frame. The places lie on a shell round the lane's first point,
## below its line, so each has its own straight way to the lane past nobody else's place, whoever goes first.
func entry_point(place: int) -> Vector3:
	var around: Array[Vector3] = hold_directions(_tuning.hold_radius_m, _tuning.hold_spacing_m)
	var way: Vector3 = around[place % around.size()]
	var out: Vector3 = -axis()
	var radius: float = _tuning.hold_radius_m + _tuning.hold_spacing_m * floorf(float(place) / float(around.size()))
	return (plan.dock_in[0]["at"] as Vector3) + (out * way.x + below() * way.y + out.cross(below()) * way.z) * radius


## The directions of the holding places on a shell of `radius` with `spacing` between them, the middle one first: x out along the lane's
## line, y below it, z to its side.
static func hold_directions(radius: float, spacing: float) -> Array[Vector3]:
	var tilt: float = deg_to_rad(HOLD_TILT_DEG)
	var middle := Vector3(cos(tilt), sin(tilt), 0.0)
	var toward := Vector3(-sin(tilt), cos(tilt), 0.0)
	var out: Array[Vector3] = [middle]
	var step: float = 2.0 * asin(0.5 * spacing / radius)
	var angle: float = step
	while angle <= deg_to_rad(HOLD_CAP_DEG):
		# As many as fit with a straight `spacing` between neighbors.
		var count: int = floori(PI / asin(minf(0.5 * spacing / (radius * sin(angle)), 1.0)))
		for i: int in count:
			var turn: float = TAU * float(i) / float(count)
			out.append(middle * cos(angle) + (toward * cos(turn) + Vector3.BACK * sin(turn)) * sin(angle))
		angle += step
	return out


## The way round the station from `from` to just outside a fighter's holding place, in the station's frame: from there it is straight on to
## `entry_point`, past nobody else's.
func way_to_entry(from: Vector3, place: int) -> PackedVector3Array:
	# The next places' ways turn the station's corners farther out, so a whole wing does not press through one point.
	var out_m: float = _tuning.via_m + WAY_APART_M * float(place % WAYS)
	var at: Vector3 = entry_point(place)
	var outside: Vector3 = at + at.direction_to(plan.dock_in[0]["at"]) * -HOLD_FROM_M
	return DockKeepOut.build(_tuning.boxes, outside, _tuning.clear_m, out_m).way(from)


## Near the lane's line outside the mouth and slow enough to be taken along it.
func in_corridor(ship: Ship, s: Station, local: Vector3) -> bool:
	var a: Vector3 = axis()
	var along: float = (local - plan.mouth).dot(a)
	if along > -30.0 or along < -(_tuning.join_out_m + 300.0) or DockAutopilot.off_axis_m(local, plan.mouth, a) > _tuning.corridor_m:
		return false
	var velocity: Vector3 = s.global_basis.inverse() * (ship.linear_velocity - _services.world.anchored_velocity())
	var across: Vector3 = velocity - a * velocity.dot(a)
	return velocity.length() <= _tuning.join_max_mps and across.length() <= 0.3 * _tuning.join_max_mps


## The drum's turn, World, rad/s (zero while it is held still).
func spin_world(s: Station) -> Vector3:
	return s.global_basis * plan.spin if s.spinning else Vector3.ZERO


## The bay's four square ups, World: the opening's sides about its axis (`DockingPlan.up` and `across`), turning with the drum.
func square_ups(s: Station) -> Array[Vector3]:
	var b: Basis = drum_basis(s)
	var up: Vector3 = (b * plan.up).normalized()
	var across: Vector3 = (b * plan.across).normalized()
	return [up, across, -up, -across] as Array[Vector3]


## The opening's up, World: the top of a hull lying square in the tunnel.
func opening_up(s: Station) -> Vector3:
	return plan.up_in(drum_basis(s))


## The drum's basis, World (the station's while it has no drum body).
static func drum_basis(s: Station) -> Basis:
	return s.drum_body.global_basis.orthonormalized() if s.drum_body != null else s.global_basis.orthonormalized()


## The square ups the player's hull may lie at: only the drum's top or bottom for a hull that fits the mouth only level.
func player_ups(s: Station) -> Array[Vector3]:
	var ups: Array[Vector3] = square_ups(s)
	return [ups[0], ups[2]] as Array[Vector3] if DockingBayFit.level_only(_services.player_type()) else ups
