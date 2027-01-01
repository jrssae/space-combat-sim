class_name TenderGrapple
extends RefCounted
## The tender's autopilot and its grapple. Within `TenderWelder.LINE_M` of a hull with work on it a hold of X (`AutopilotAbort`) sends the
## tender by itself to the nearest place that wants work, never through the hull (`HullWay`), and there it takes hold: from then on it moves
## and turns with the ship. On the way the hold aborts, holding on it lets go. It ends by itself when either is lost, jumps, docks, or is
## taken away. The trigger is the pilot's all along. A ship that is mended but has nobody left aboard can be grappled too, and is in tow
## then: the tender cannot push such a mass, so its pilot flies her by her own engines, in his own directions (`lead`). A ship with her crew
## aboard is only ever held to be welded, and let go once nothing is left to weld.

enum State { NONE, APPROACH, GRAPPLED }

## How far off the skin the tool stops, m: well within the welder's reach.
const GAP_M: float = 3.0
## Next to a hull it flies no faster than this, m/s: a touch at it hurts neither ship. In the open it goes up to `CRUISE_MPS`.
const TOUCH_MPS: float = 3.0
const CRUISE_MPS: float = 15.0
## From the tool's distance to the hull on that the speed may rise, and the share of its side thrusters it counts on to shed it again.
const NEAR_M: float = 12.0
const BRAKE_SHARE: float = 0.4
## A turning point this near is passed, m; the last stretch, where the nose is on the hull, m.
const PASS_M: float = 6.0
const LAST_M: float = 40.0
## It closes on its place at the distance times this, 1/s, and takes hold this near it, this slow and this square, m, m/s, rad.
const SETTLE_PER_S: float = 0.4
const TAKE_M: float = 0.6
const TAKE_MPS: float = 0.5
const TAKE_RAD: float = 0.1
## A small ship that spins faster than this is taken at the end of her spin's axis, rad/s: at her side the tender would be flung off.
const FAST_SPIN: float = 0.25
## No nearer after this long, it takes hold where it can weld, or gives up, s.
const STUCK_S: float = 12.0
## How often it looks for a shorter way, and how long the reason it ended stays on the HUD, s.
const LOOK_S: float = 0.25
const NOTICE_S: float = 4.0
## A command above this is the pilot's wish to move the ship it holds.
const PUSH: float = 0.3
## The claw takes hold, and lets go.
const GRIP_SOUND: StringName = &"claw_grip"
const RELEASE_SOUND: StringName = &"claw_release"

var services: GameServices = null
var welder: TenderWelder = null
var state: State = State.NONE
## The ship it flies to or holds, the piece of it, and its place in that piece's frame.
var body: Node3D = null
var on: Node3D = null
var pose: Transform3D = Transform3D.IDENTITY
## Why the last one ended by itself, for `NOTICE_S`.
var notice: String = ""

var _tender: Ship = null
var _way: HullWay = null
var _next: int = 0
var _offered: bool = false
var _look_in_s: float = 0.0
var _least_m: float = INF
var _stuck_s: float = 0.0
var _notice_s: float = 0.0
var _assist: bool = true
var _passing: Array[PhysicsBody3D] = []
var _asked: FlightCommand = null


## What a hold of X does with it now, an `AutopilotAbort` kind; &"" for nothing.
func offered() -> StringName:
	if state == State.APPROACH:
		return AutopilotAbort.APPROACH
	if state == State.GRAPPLED:
		return AutopilotAbort.RELEASE
	return AutopilotAbort.GRAPPLE if _offered and not _bay_is_targeted() and not services.controls_locked() else &""


## The hold of X. "" or why it did nothing.
func take_hold() -> String:
	match offered():
		AutopilotAbort.GRAPPLE:
			return start()
		AutopilotAbort.APPROACH, AutopilotAbort.RELEASE:
			end()
			return ""
	return "no hull near enough to grapple"


## Sets off for the ship at hand. "" or why not.
func start() -> String:
	var work: WeldWork = welder.work
	if not _offered or work == null:
		return "no hull near enough to grapple"
	var tool: Vector3 = WeldWork.tool_of(services.player_hull)
	var parts: CraftParts = welder.parts_of(work.ship)
	_way = HullWay.along_spin(work.ship as Ship, parts, services.ship.global_transform, tool, GAP_M) \
			if work.ship is Ship and (work.ship as Ship).angular_velocity.length() > FAST_SPIN else null
	if _way == null:
		_way = HullWay.find(work.ship, work, parts, services.ship.global_transform, tool, GAP_M)
	if _way == null:
		_say("NO CLEAR WAY TO THE DAMAGE FROM HERE")
		return "no clear way to the damage"
	_tender = services.ship
	body = work.ship
	on = _way.on
	pose = _way.pose
	state = State.APPROACH
	notice = ""
	_next = 0
	_least_m = INF
	_stuck_s = 0.0
	_assist = _tender.assist_on
	_tender.assist_on = true
	return ""


## Ends either stage; the tender keeps its velocity. `why` tells the pilot, "" when it was the pilot.
func end(why: String = "") -> void:
	_offered = false
	if state == State.NONE:
		return
	if is_instance_valid(_tender):
		for hull: PhysicsBody3D in _passing:
			if is_instance_valid(hull):
				_tender.remove_collision_exception_with(hull)
		_tender.assist_on = _assist
	_passing.clear()
	if state == State.GRAPPLED:
		_sound(RELEASE_SOUND)
	if not why.is_empty():
		_say(("AUTOPILOT OFF: %s" if state == State.APPROACH else "GRAPPLE RELEASED: %s") % why)
	state = State.NONE
	body = null
	on = null
	_tender = null
	_way = null


## Whether it, and not the pilot, moves the tender.
func has_ship() -> bool:
	return state != State.NONE


## One tick, before the welder looks where its tool is: whether it goes on, and the tender's place while it holds on.
func step(delta: float) -> void:
	_notice_s = maxf(_notice_s - delta, 0.0)
	if _notice_s <= 0.0:
		notice = ""
	if state == State.NONE:
		return
	var why: String = _over()
	if not why.is_empty():
		end(why)
	elif state == State.GRAPPLED:
		_ride()


## After the welder's look around: whether the hull at hand is one to fly to.
func look() -> void:
	var work: WeldWork = welder.work
	_offered = state == State.NONE and work != null and work.distance_m <= TenderWelder.LINE_M \
			and (WeldWork.can_be_mended(work.ship, welder.parts_of(work.ship)) or StoppedShips.can_be_towed(work.ship)) \
			and HullWay.has_place(work.ship, work, welder.parts_of(work.ship))


## The autopilot's command this tick, null while the pilot flies. Holding on, the engines rest and what the pilot `asked` is for the ship.
func step_player(delta: float, asked: FlightCommand = null) -> FlightCommand:
	if state == State.NONE or not is_instance_valid(_tender) or not is_instance_valid(on):
		return null
	_asked = asked
	return _fly(delta) if state == State.APPROACH else FlightCommand.new()


## Whether the ship it holds is in tow.
func is_towing() -> bool:
	return state == State.GRAPPLED and is_instance_valid(body) and StoppedShips.can_be_towed(body)


## Why the ship it holds does not go where the pilot pushes the tender, "" while he does not push or she is in tow.
func no_tow_text() -> String:
	if state != State.GRAPPLED or is_towing() or not is_instance_valid(body) or body is Station or not _is_pushed():
		return ""
	return "NO TOW UNTIL HER ENGINES RUN" if StoppedShips.is_given_up(body) else "NO TOW: HER CREW IS ABOARD"


func _is_pushed() -> bool:
	return _asked != null and (maxf(maxf(_asked.main_left, _asked.main_right), maxf(_asked.retro_left, _asked.retro_right)) > PUSH \
			or _asked.strafe.length() > PUSH or _asked.rot.length() > PUSH)


## What the pilot asks of the ship in tow, from the tender's axes to hers; null with none in tow.
func lead() -> FlightCommand:
	if not is_towing():
		return null
	var out := FlightCommand.new()
	if _asked == null:
		return out
	var turned: Basis = body.global_basis.orthonormalized().transposed() * _tender.global_basis.orthonormalized()
	var push := Vector3(_asked.strafe.x, _asked.strafe.y, 0.5 * (_asked.retro_left + _asked.retro_right - _asked.main_left - _asked.main_right))
	push = (turned * push).clampf(-1.0, 1.0)
	out.main_left = maxf(-push.z, 0.0)
	out.main_right = out.main_left
	out.retro_left = maxf(push.z, 0.0)
	out.retro_right = out.retro_left
	out.strafe = Vector2(push.x, push.y)
	out.rot = ((turned * (_asked.rot * FlightModel.AXIS_SIGN)) * FlightModel.AXIS_SIGN).clampf(-1.0, 1.0)
	out.brake = _asked.brake
	return out


func state_text() -> String:
	return ["none", "approach", "grappled"][state]


# Whether the target is a docking bay or port: there the hold docks. At a whole ship or any other part of it, it grapples.
func _bay_is_targeted() -> bool:
	var target: Targetable = services.interactions.selected() if services.interactions != null else null
	return target != null and target.interaction != null and target.interaction.kind == NavPoint.KIND_DOCK


# Why it cannot go on, "" while it can.
func _over() -> String:
	if services.ship != _tender or not is_instance_valid(_tender) or not services.player_alive:
		return "ANOTHER SHIP"
	if services.controls_locked() or VortexTransits.carries(services.world, _tender):
		return "THE CONTROLS ARE HELD"
	if not is_instance_valid(body) or not is_instance_valid(on) or not on.is_inside_tree() or ShiftableRegistry.is_out(body):
		return "THE SHIP IS GONE"
	if body is Station:
		return "" if (body as Station).has_power() else "THE STATION IS LOST"
	var hull: Damageable = Damageable.of(body)
	if hull == null or hull.hull.destroyed or body is CapitalShip and (body as CapitalShip).is_hulk():
		return "THE SHIP IS LOST"
	var fades: PhaseTransit = PhaseTransit.of(services.world)
	if VortexTransits.carries(services.world, body) or fades != null and body is CapitalShip and fades.is_covered(body as CapitalShip):
		return "THE SHIP JUMPS"
	var craft: Combatant = services.ships.combatant_of(body) if body is Ship else null
	if craft != null and craft.driver != null and craft.driver.in_passage and welder.waiting_ship() != body:
		return "THE SHIP DOCKS OR JUMPS"
	if WeldWork.can_be_mended(body, welder.parts_of(body)) or StoppedShips.can_be_towed(body):
		return ""
	if state == State.APPROACH:
		return "NOTHING LEFT TO WELD"
	# A ship without a crew is in tow as soon as her engines are seen to run.
	return "" if StoppedShips.is_given_up(body) else "HER CREW FLIES HER"


# The velocity and the turn of the piece of hull it goes with, at the World point `at`.
func _velocity_at(at: Vector3) -> Vector3:
	var hull: RigidBody3D = body as RigidBody3D
	if hull == null:
		return services.world.rest_velocity()
	var v: Vector3 = hull.linear_velocity + hull.angular_velocity.cross(at - _middle_of_turn(hull))
	var rotor := on as CapitalRotor
	return v + _own_spin(rotor).cross(at - rotor.global_position) if rotor != null else v


func _spin() -> Vector3:
	var hull: RigidBody3D = body as RigidBody3D
	return (hull.angular_velocity if hull != null else Vector3.ZERO) + _own_spin(on as CapitalRotor)


# What it takes to stay with a piece that turns, at the World point `at` with `velocity` against it, m/s^2: without it the tender trails.
func _turning_accel(at: Vector3, velocity: Vector3) -> Vector3:
	var spin: Vector3 = _spin()
	var middle: Vector3 = _middle_of_turn(body as RigidBody3D) if on == body and body is RigidBody3D else on.global_position
	return spin.cross(spin.cross(at - middle) + 2.0 * velocity)


# What a free hull turns about, and what its velocity is that of: its center of mass, which can lie well off its origin.
static func _middle_of_turn(hull: RigidBody3D) -> Vector3:
	return hull.global_transform * hull.center_of_mass


static func _own_spin(rotor: CapitalRotor) -> Vector3:
	return rotor.global_basis.orthonormalized() * rotor.axis * rotor.spin_rad_s if rotor != null else Vector3.ZERO


# On to the next point of the way, slow by the hull and into every turn, the nose on the hull at the end.
func _fly(delta: float) -> FlightCommand:
	var able: ShipCapability = _tender.capability()
	var frame: Transform3D = on.global_transform.orthonormalized()
	var at: Vector3 = _tender.global_position
	_look_in_s -= delta
	var last: int = _way.points.size() - 1
	if _next < last and (at.distance_to(_point(_next)) < PASS_M \
			or not _way.steady and _look_in_s <= 0.0 and HullWay.is_clear(body, at, _point(_next + 1))):
		_next += 1
	if _look_in_s <= 0.0:
		_look_in_s = LOOK_S
	var to: Vector3 = _point(_next) - at
	var gap: float = to.length()
	var turns: bool = not _way.steady or _next == last  # whether the way goes round with her here
	var velocity: Vector3 = _tender.linear_velocity - (_velocity_at(at) if turns else (body as RigidBody3D).linear_velocity)
	var place: Basis = frame.basis * pose.basis
	if _next == last and gap < TAKE_M and velocity.length() < TAKE_MPS and PilotSteering.angle_to(_tender.global_basis, -place.z) < TAKE_RAD:
		_grapple()
		return FlightCommand.new()
	if _is_stuck(gap, delta):
		if welder.in_reach() and welder.work.ship == body and HullWay.is_still(welder.work, welder.parts_of(body)):
			on = welder.work.piece
			_grapple()
		else:
			end("NO WAY TO THE HULL")
		return FlightCommand.new()
	var brake: float = BRAKE_SHARE * minf(able.a_retro, minf(able.a_rcs.x, able.a_rcs.y))
	var hull_m: float = welder.work.distance_m if welder.work != null else INF
	var speed: float = minf(CRUISE_MPS, minf(_shed_from(gap, brake), _shed_from(hull_m - NEAR_M, brake)))
	if _next == last:
		speed = minf(speed, gap * SETTLE_PER_S)
	var course: Vector3 = to / maxf(gap, 1e-3)
	var cmd := FlightCommand.new()
	var home: bool = _next == last and gap < LAST_M
	cmd.rot = PilotSteering.face_tracking(_tender.global_basis, -place.z if home else course, _spin() if turns else Vector3.ZERO, able.rate_max_rad)
	if home:
		cmd.rot.z = PilotSteering.align_roll(_tender.global_basis, place.y, able.rate_max_rad)
	var turning: Vector3 = _turning_accel(at, velocity) * PilotSteering.HORIZON_S if turns else Vector3.ZERO
	PilotSteering.apply_seek(cmd, DockAutopilot.fine_seek(velocity, course * speed + turning, _tender.global_basis, able))
	return cmd


# Turning point `i` of its way, World.
func _point(i: int) -> Vector3:
	if _way.steady and i < _way.points.size() - 1:
		return _middle_of_turn(body as RigidBody3D) + _way.points[i]
	return on.global_transform.orthonormalized() * _way.points[i]


# The speed it can still shed down to the safe one over `distance`.
static func _shed_from(distance: float, brake: float) -> float:
	return sqrt(TOUCH_MPS * TOUCH_MPS + 2.0 * brake * maxf(distance, 0.0))


# Whether it has come no nearer for a while.
func _is_stuck(gap: float, delta: float) -> bool:
	var left: float = gap
	for i: int in range(_next + 1, _way.points.size()):
		left += _way.points[i - 1].distance_to(_way.points[i])
	_stuck_s = 0.0 if left < _least_m - 0.5 else _stuck_s + delta
	if _stuck_s == 0.0:
		_least_m = left
	return _stuck_s > STUCK_S


# Takes hold as it lies: from now on it and the ship pass through each other, so neither pushes the other.
func _grapple() -> void:
	state = State.GRAPPLED
	_sound(GRIP_SOUND)
	pose = on.global_transform.orthonormalized().affine_inverse() * _tender.global_transform
	_passing.clear()
	if body is PhysicsBody3D:
		_passing.append(body as PhysicsBody3D)
	if body is CapitalShip:
		_passing.append_array((body as CapitalShip).rotors)
	for hull: PhysicsBody3D in _passing:
		_tender.add_collision_exception_with(hull)
	_ride()


func _ride() -> void:
	var place: Transform3D = on.global_transform.orthonormalized() * pose
	_tender.global_transform = Transform3D(place.basis.orthonormalized(), place.origin)
	_tender.linear_velocity = _velocity_at(place.origin)
	_tender.angular_velocity = _spin()


func _sound(sound_name: StringName) -> void:
	if services.audio != null:
		services.audio.play_ui(sound_name)


func _say(line: String) -> void:
	notice = line
	_notice_s = NOTICE_S
