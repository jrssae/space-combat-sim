class_name RepairCraft
extends Node3D
## One craft of Babylon 5's repair crews for big ships: a construction tender or a maintenance bot that flies a set way (`BotRoute`) in the
## frame of the node it hangs from, the station or the ship it works on, and welds (`WeldArc`) where it stops. Like the station's
## own bots it has no body and no marker: nothing targets, shoots, or rams it. `RepairCrew` tells it where to go.

enum State { INSIDE, COMING, MOVING, WORKING, LEAVING, HOME }

const SPEC: String = "res://assets/ships/%s.tres"
const TENDER: String = "ea_construction_tender"
const BOT: String = "maintenance_bot"
const TENDER_TOOL := Vector3(0.0, 0.79, -5.0)
const BOT_TOOL := Vector3(0.0, 0.0, -2.3)
const ACCEL_MPS2: float = 30.0
## What a curve may pull, m/s^2.
const CURVE_MPS2: float = 60.0
## How quickly the nose follows, 1/s.
const TURN_RATE: float = 3.0
const DRAW_RANGE_M: float = 15000.0
const LOOK_AHEAD_M: float = 4.0
## The change of speed, m/s^2, and of turn, rad/s^2, that a tender's nozzles show as full thrust.
const FULL_THRUST_MPS2: float = 20.0
const FULL_TURN_RADPS2: float = 2.0

var is_tender: bool = true
var state: State = State.INSIDE
var speed_mps: float = 0.0
var route: BotRoute = null
## How far along its way it is, and where it has to stop short, m.
var along_m: float = 0.0
var stop_m: float = INF
## Where it works or goes to, and the job there.
var spot: RepairSpots.Spot = null
var job: CapitalRepair.Job = null
## How long it has worked at this place and how long it stays, s.
var here_s: float = 0.0
var stays_s: float = 0.0
## Before its turn to leave the bay, s.
var wait_s: float = 0.0
## Moves made on the hull so far.
var moves: int = 0
var index: int = 0

var _cruise_mps: float = 0.0
var _limits := PackedFloat32Array()  # the most speed at each of the route's samples
var _end_mps: float = 0.0
var _face: Vector3 = Vector3.ZERO  # backing off a hull it keeps its nose on it, for `_face_m` of the way
var _face_m: float = 0.0
var _arc: WeldArc = null
# A bot's nozzles; a tender has a flying tender's plumes, fed by the thrust its motion would take.
var _light: MotionDriveLight = null
var _plumes: ThrusterVisuals = null
var _thrust := FlightOutput.new()
var _velocity: Vector3 = Vector3.ZERO  # its parent's frame
var _spin: Vector3 = Vector3.ZERO


static func make(p_index: int, tender: bool, services: GameServices) -> RepairCraft:
	var out := RepairCraft.new()
	out.index = p_index
	out.is_tender = tender
	out.name = "%s%d" % ["Tender" if tender else "RepairBot", p_index + 1]
	var asset: String = TENDER if tender else BOT
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = MeshAssets.for_asset(asset)
	body.visibility_range_end = DRAW_RANGE_M
	out.add_child(body)
	if tender:
		out._add_plumes(body)
	else:
		out._light = MotionDriveLight.on([body], JsonFile.object_if_any(ShipSpec.ASSET_ROOT.path_join(asset).path_join("hardpoints.json")), out)
	out._arc = WeldArc.new()
	out._arc.audio = services.audio
	out._arc.fx = services.hits.fx if services.hits != null else null
	out._arc.far_share = 0.03
	out._arc.reparent_to(out, TENDER_TOOL if tender else BOT_TOOL)
	out.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	out.visible = false
	return out


## Sends it along `corners` (its parent's frame), each rounded over up to `round_m`, at `cruise`, and through the end at `end_mps`.
## With `face` its nose stays that way for the first leg.
func fly(corners: PackedVector3Array, round_m: float, cruise: float, end_mps: float = 0.0, face: Vector3 = Vector3.ZERO) -> void:
	route = BotRoute.from_corners(corners, round_m)
	along_m = 0.0
	stop_m = INF
	_cruise_mps = cruise
	_end_mps = end_mps
	_face = face
	_face_m = corners[0].distance_to(corners[1]) if corners.size() > 1 else 0.0
	_lay_limits()
	_arc.burn(false, null)


## Turns round where it is once it has stopped; true when it flies back.
func turn_back() -> bool:
	stop_m = minf(stop_m, along_m + speed_mps * speed_mps / (2.0 * ACCEL_MPS2))
	if speed_mps > 1.0:
		return false
	var at: float = route.length_m - along_m
	route = route.reversed()
	along_m = at
	stop_m = INF
	_end_mps = 0.0
	_face_m = 0.0
	_lay_limits()
	return true


func is_there() -> bool:
	return route == null or not route.valid() or along_m >= route.length_m - 0.05


## One tick along its way.
func advance(delta: float) -> void:
	if route == null or not route.valid():
		return
	var i: int = clampi(route.along.bsearch(along_m, false), 1, route.along.size() - 1)
	var to_next: float = maxf(route.along[i] - along_m, 0.0)
	var most: float = minf(_cruise_mps, sqrt(_limits[i] * _limits[i] + 2.0 * ACCEL_MPS2 * to_next))
	if stop_m < INF:
		most = minf(most, sqrt(2.0 * ACCEL_MPS2 * maxf(stop_m - along_m, 0.0)))
	var was: Transform3D = transform
	speed_mps = minf(speed_mps + ACCEL_MPS2 * delta, most)
	along_m = minf(along_m + maxf(speed_mps, 0.4 if stop_m == INF else 0.0) * delta, route.length_m)
	position = route.point_at(along_m)
	var nose: Vector3 = _face if along_m < _face_m and _face != Vector3.ZERO \
			else route.point_at(along_m + LOOK_AHEAD_M) - route.point_at(along_m - LOOK_AHEAD_M)
	_turn_to(nose, delta)
	_burn(was, delta)


## Welds the hull at its place on `ship` (the tick's share of the work is its crew's).
func weld(ship: CapitalShip, delta: float) -> void:
	var was: Transform3D = transform
	here_s += delta
	speed_mps = 0.0
	_turn_to(-spot.out, delta)
	_burn(was, delta)
	if not _arc.is_burning():
		var at := WeldWork.new()
		at.ship = ship
		at.piece = ship
		at.point = spot.point
		at.section = job.section
		_arc.burn(true, at)


func stop_welding() -> void:
	_arc.burn(false, null)


func is_welding() -> bool:
	return _arc.is_burning()


## Hangs it from `frame` from now on, where it is.
func ride(frame: Node3D) -> void:
	if get_parent() == frame:
		return
	if get_parent() == null:
		frame.add_child(self)
	else:
		var turned: Basis = frame.global_basis.inverse() * (get_parent() as Node3D).global_basis
		reparent(frame, true)
		_velocity = turned * _velocity
		_spin = turned * _spin
	reset_physics_interpolation()


func show_at(at: Vector3, nose: Vector3) -> void:
	position = at
	basis = Basis.looking_at(nose, Vector3.UP)
	visible = true
	_velocity = Vector3.ZERO
	_spin = Vector3.ZERO
	reset_physics_interpolation()


func _add_plumes(body: MeshInstance3D) -> void:
	var spec := load(SPEC % TENDER) as ShipSpec
	_plumes = ThrusterVisuals.new()
	_plumes.name = "ThrusterVisuals"
	_plumes.take_spec(spec)
	_plumes.instanced = true
	add_child(_plumes)
	var layout := ThrusterLayout.load_file(ShipSpec.ASSET_ROOT.path_join(TENDER).path_join("hardpoints.json"))
	_thrust.main_levels.resize(layout.pod_names.size())
	_thrust.retro_levels.resize(layout.pod_names.size())
	_plumes.setup(layout, func() -> FlightOutput: return _thrust)
	_plumes.light_drive([body], spec.engine_idle_glow)


# Lights the nozzles that would have moved and turned it on from `was` as it just did.
func _burn(was: Transform3D, delta: float) -> void:
	var velocity: Vector3 = (position - was.origin) / delta
	var spin: Vector3 = (basis * was.basis.inverse()).get_rotation_quaternion().get_axis() \
			* (basis * was.basis.inverse()).get_rotation_quaternion().get_angle() / delta
	var push: Vector3 = basis.inverse() * (velocity - _velocity) / delta / FULL_THRUST_MPS2
	var turn: Vector3 = basis.inverse() * (spin - _spin) / delta / FULL_TURN_RADPS2
	_velocity = velocity
	_spin = spin
	if _light != null:
		_light.follow(-(basis.inverse() * velocity).z, delta)
	if _plumes == null:
		return
	_thrust.main_levels.fill(clampf(-push.z, 0.0, 1.0))
	_thrust.retro_levels.fill(clampf(push.z, 0.0, 1.0))
	_thrust.rcs_force_level = Vector3(push.x, push.y, 0.0).clampf(-1.0, 1.0)
	_thrust.rcs_torque_level = turn.clampf(-1.0, 1.0)


func _turn_to(nose: Vector3, delta: float) -> void:
	if nose.length_squared() < 1e-6:
		return
	var way: Vector3 = nose.normalized()
	var up: Vector3 = Vector3.UP if absf(way.y) < 0.9 else Vector3.BACK
	basis = Basis(basis.get_rotation_quaternion().slerp(Basis.looking_at(way, up).get_rotation_quaternion(), 1.0 - exp(-TURN_RATE * delta)))


# Each sample's speed: what its curve allows, and what still brakes in time for those after it.
func _lay_limits() -> void:
	var n: int = route.samples.size()
	_limits.resize(n)
	if n == 0:
		return
	_limits[n - 1] = _end_mps
	for i: int in range(n - 2, -1, -1):
		var most: float = _cruise_mps
		if i > 0:
			var before: Vector3 = route.samples[i] - route.samples[i - 1]
			var after: Vector3 = route.samples[i + 1] - route.samples[i]
			var turn: float = before.angle_to(after)
			if turn > 0.01:
				most = minf(most, sqrt(CURVE_MPS2 * minf(before.length(), after.length()) / turn))
		_limits[i] = minf(most, sqrt(_limits[i + 1] * _limits[i + 1] + 2.0 * ACCEL_MPS2 * (route.along[i + 1] - route.along[i])))
