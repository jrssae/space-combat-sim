class_name TransitConsole
extends RefCounted
## The console's `transit` command (M6-T22): brings a ship out of a jump vortex's funnel, or sends one down it, to look at and to
## capture: a fighter (a pooled raider, no pilot, so it coasts) or a capital (a Hyperion) through the scene's gate or
## out of a ship-made point ahead of the player, optionally followed by a cinematic camera (`follow`) for captures and play-tests.
## Registered by `JumpgateHost`, which owns the scene's gates and console points.
##
## A debug tool (M6-T23): a capital opens its own point (it may), but a fighter's `arrive point` opens one held by nothing, which
## no fighter could in play. `carrier` shows the real way: a strike carrier opens a point ahead of the player and two fighters
## come out with it (`CarrierJumps`), stands off after its fighters are out and then jumps back
## (`carrier recall` sends it home); `docked` brings it in with six fighters on its cradles, which it launches once clear of its
## point.

const ACTIONS: Array[StringName] = [&"arrive", &"depart", &"carrier", &"docked", &"status"]
## Fighters `carrier` brings out beside the carrier, and `docked` brings in on its cradles.
const BESIDE_FIGHTERS: int = 2
const DOCKED_FIGHTERS: int = 6
const WHERES: Array[StringName] = [&"gate", &"point"]
const KINDS: Array[StringName] = [&"fighter", &"capital"]
const CAMERAS: Array[StringName] = [&"none", &"follow"]
## A departing ship starts this far in front of the gate's mouth on its axis, flying in at the gate's arrival speed.
const DEPART_FROM_M: float = 1700.0
## A point opened ahead of the player sits this far ahead.
const POINT_AHEAD_M: float = 2500.0
const CAPITAL_TYPE: StringName = &"ea_hyperion"
## The follow shots are framed for a hull of this length; a longer one is watched from as many times farther off, m.
const SHOT_HULL_M: float = 50.0

var host: JumpgateHost = null
var _made: int = 0
var _followed: Node3D = null  # the ship the `follow` camera watches
var _last_pose: Variant = null


func _init(p_host: JumpgateHost) -> void:
	host = p_host


func register(registry: ConsoleRegistry) -> void:
	registry.register_command(ConsoleCommand.new(&"transit",
			"Ships through a jump vortex's funnel (M6-T22), a debug tool: arrive <gate|point> [fighter|capital] [none|follow] (out of the gate's black ring once it opens, or out of a point opened 2.5 km ahead of the player: a capital opens and holds its own, a fighter's is held by nothing, which no fighter could do in play, M6-T23), depart gate [fighter|capital] [none|follow] (one flies in from 1.7 km in front of the gate and down its funnel), carrier [-] [-] [none|follow] (a strike carrier opens a point 2.5 km ahead, two fighters come out with it, then it jumps back; follow watches the second fighter), status; follow holds a cinematic camera on it",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"),
			ConsoleArg.enum_optional(&"where", WHERES, &"gate"),
			ConsoleArg.enum_optional(&"kind", KINDS, &"fighter"),
			ConsoleArg.enum_optional(&"camera", CAMERAS, &"none")] as Array[ConsoleArg]), _cmd, host)


func _cmd(args: Dictionary) -> ConsoleResult:
	var services: GameServices = host.services
	var transits: VortexTransits = VortexTransits.attach(services.world)
	var action: StringName = StringName(args[&"action"])
	if action == &"status":
		return ConsoleResult.line("%d ships in a funnel, %d arrived, %d departed" % [transits.count(), transits.arrivals_done,
				transits.departures_done])
	var where: StringName = StringName(args[&"where"])
	var capital: bool = StringName(args[&"kind"]) == &"capital"
	var follow: bool = StringName(args.get(&"camera", &"none")) == &"follow"
	var gate: Jumpgate = host.gate()
	if where == &"gate" and gate == null:
		return ConsoleResult.failure("no jumpgate in this scenario")
	if action == &"carrier" or action == &"docked":
		return _carrier(follow, action == &"docked")
	if action == &"depart" and where != &"gate":
		return ConsoleResult.failure("transit depart gate [fighter|capital]: only the gate takes departures from the console")
	if action == &"arrive" and where == &"gate":
		gate.traffic.ask_arrival(func() -> void:
			var xform: Transform3D = gate.arrival_transform()
			var body: RigidBody3D = _make(capital, xform, gate.arrival_velocity() + services.world.rest_velocity())
			if body != null:
				gate.bring_through(body, true)
				_followed = body
				if follow:
					_play(_arrival_shot(_shot_scale(body))), false, "transit")
		return ConsoleResult.line("a %s comes out of the gate once its vortex is open" % ("capital" if capital else "fighter"))
	if action == &"arrive":
		var nose: Vector3 = -services.ship.global_basis.z
		var at: Vector3 = services.ship.global_position + nose * POINT_AHEAD_M
		var out_dir: Vector3 = (services.ship.global_basis.x - nose).normalized()  # across the player's view, a little toward it
		var body: RigidBody3D = _make(capital, Transform3D(Basis.looking_at(out_dir, services.ship.global_basis.y), at),
				out_dir * 40.0 + services.world.rest_velocity())
		if body == null:
			return ConsoleResult.failure("no free ship to bring in")
		# A capital opens and holds its own point; a fighter's is a debug point nothing holds (M6-T23).
		var opener: Node3D = body if JumpCapability.can_open(body) else null
		var point: JumpVortex = host.console_points.open_for(services.world.to_universe(at), out_dir, JumpCapability.widest_of(body),
				JumpVortex.Direction.ARRIVAL, true, opener)
		if point == null or not transits.begin_arrival(body, point, at, body.linear_velocity, true):
			return ConsoleResult.failure("no point to bring it through")
		_followed = body
		if follow:
			_play(_arrival_shot(_shot_scale(body)))
		return ConsoleResult.line("a %s comes out of a %.0f m point 2.5 km ahead" % ["capital" if capital else "fighter",
				point.fit.mouth_radius_m])
	var into: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var start: Vector3 = gate.global_transform * Vector3(0.0, 0.0, -DEPART_FROM_M)
	var body: RigidBody3D = _make(capital, Transform3D(Basis.looking_at(into, gate.global_basis.y), start),
			into * Jumpgate.ARRIVAL_SPEED_MPS + services.world.rest_velocity())
	if body == null:
		return ConsoleResult.failure("no free ship to send")
	gate.traffic.ask_departure([body] as Array[Node3D], _leave, {}, "transit")
	_followed = body
	if follow:
		_play(_departure_shot(_shot_scale(body)))
	return ConsoleResult.line("a %s flies in to depart through the gate" % ("capital" if capital else "fighter"))


# The raiders' carrier opens a point 2.5 km ahead of the player, across its view, and pilotless raiders come with it: two out of
# its point beside it, or six docked on its cradles.
func _carrier(follow: bool, docked: bool) -> ConsoleResult:
	var services: GameServices = host.services
	var count: int = DOCKED_FIGHTERS if docked else BESIDE_FIGHTERS
	services.ensure_free(ShipPool.DEFAULT_TYPE, count)  # free flight with encounters off builds no raiders
	if services.ships.free_count(ShipPool.DEFAULT_TYPE) < count:
		return ConsoleResult.failure("no %d free raiders to bring in" % count)
	var nose: Vector3 = -services.ship.global_basis.z
	var at: Vector3 = services.ship.global_position + nose * POINT_AHEAD_M
	var out_dir: Vector3 = (services.ship.global_basis.x - nose).normalized()
	var carriers: CarrierJumps = CarrierJumps.attach(services.world)
	carriers.ensure_free(CarrierJumps.class_for(Factions.RAIDERS))  # a console hitch, not play
	var run: CarrierRun = carriers.run_for(host.console_points, services.world.to_universe(at), out_dir, Factions.RAIDERS,
			{"arrival": String(CarrierTactics.ARRIVAL_DOCKED if docked else CarrierTactics.ARRIVAL_BESIDE)})
	if run == null:
		return ConsoleResult.failure("no carrier could open a point")
	for k: int in count:
		var body: RigidBody3D = _make(false, Transform3D(Basis.looking_at(out_dir, services.ship.global_basis.y), at),
				run.exit_velocity)
		if body != null:
			carriers.bring_through(run, body, run.exit_velocity)
			_followed = body
	if follow:
		_play(_arrival_shot(1.0))
	return ConsoleResult.line("%s opens a %.0f m point 2.5 km ahead; %d fighters come %s" % [
			run.carrier.targetable.display_name, run.arrival.fit.mouth_radius_m, count,
			"in docked on its cradles" if docked else "out with it"])


# A fighter from the raider pool with no pilot (it coasts), or a capital holding its velocity, its hangar empty, at `xform`.
func _make(capital: bool, xform: Transform3D, velocity: Vector3) -> RigidBody3D:
	var services: GameServices = host.services
	_made += 1
	var at: UniversePos = services.world.to_universe(xform.origin)
	if capital:
		var cap: CapitalShip = CapitalShip.create(CAPITAL_TYPE, Factions.EARTH_ALLIANCE, "TRANSIT %d" % _made, velocity)
		if cap == null:
			return null
		services.world.spawn(cap, at, xform.basis)
		cap.set_course(Vector3.ZERO, velocity)
		BenchShips.empty_hangar(cap)
		return cap
	services.ensure_free(ShipPool.DEFAULT_TYPE, 1)
	if services.ships.free_count(ShipPool.DEFAULT_TYPE) == 0:
		return null
	var placed: Combatant = services.ships.acquire(services.ships.next_name(), at, xform.basis, velocity, null)
	return placed.ship if placed != null else null


# The `follow` camera: `shot` on the rig, its actor the followed ship (`ship`), no letterbox.
func _play(shot: CinematicShot) -> void:
	if shot == null:
		return
	var services: GameServices = host.services
	services.camera_rig.play_shot(shot, _pose, _to_local)
	services.letterbox.shown = false


func _to_local(offset: PackedFloat64Array) -> Vector3:
	var world: WorldFrame = host.services.world
	return world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], world.origin.system_id))


func _pose(actor: String) -> Variant:
	if actor != "ship":
		return null
	if _followed != null and is_instance_valid(_followed) and _followed.is_visible_in_tree():
		_last_pose = _followed.get_global_transform_interpolated()
	return _last_pose  # gone through the ring, the camera holds where it last saw the ship


# How much farther off a follow shot stands for `body` than for a fighter.
static func _shot_scale(body: RigidBody3D) -> float:
	return maxf((body as CapitalBody).length_m() / SHOT_HULL_M, 1.0) if body is CapitalBody else 1.0


# Behind and above the ship all the way in, at a fixed distance, so it is seen shrinking as the funnel narrows round it, down to
# the ring's flash.
func _departure_shot(k: float) -> CinematicShot:
	return _shot(&"transit_departure", [
		{"t": 0.0, "position": {"actor": "ship", "offset": [16.0 * k, 7.0 * k, 50.0 * k]}, "look_at": {"actor": "ship", "offset": [0.0, 0.0, -30.0 * k]}, "fov": 50},
		{"t": 60.0, "position": {"actor": "ship", "offset": [16.0 * k, 7.0 * k, 50.0 * k]}, "look_at": {"actor": "ship", "offset": [0.0, 0.0, -30.0 * k]}, "fov": 50},
	])


# Ahead of the ship, looking back at it as it comes out of the ring's flash and grows on its way out, then drawing back.
func _arrival_shot(k: float) -> CinematicShot:
	return _shot(&"transit_arrival", [
		{"t": 0.0, "position": {"actor": "ship", "offset": [12.0 * k, 5.0 * k, -55.0 * k]}, "look_at": {"actor": "ship"}, "fov": 50},
		{"t": 4.5, "position": {"actor": "ship", "offset": [13.0 * k, 5.5 * k, -60.0 * k]}, "look_at": {"actor": "ship"}, "fov": 50},
		{"t": 8.0, "position": {"actor": "ship", "offset": [25.0 * k, 10.0 * k, -110.0 * k]}, "look_at": {"actor": "ship"}, "fov": 50},
		{"t": 60.0, "position": {"actor": "ship", "offset": [25.0 * k, 10.0 * k, -110.0 * k]}, "look_at": {"actor": "ship"}, "fov": 50},
	])


func _shot(id: StringName, keys: Array) -> CinematicShot:
	var made: Dictionary = CinematicShot.from_dict(id, {"keys": keys})
	if not bool(made["ok"]):
		push_warning("TransitConsole: %s" % made["error"])
		return null
	return made["shot"]


# Out of play once through: a pooled fighter back to its pool, a capital parked.
func _leave(body: Node3D) -> void:
	var services: GameServices = host.services
	var cap := body as CapitalBody
	if cap != null:
		cap.leave_play()
		return
	for c: Combatant in services.ships.alive():
		if c.ship == body:
			services.ships.release(c)
			return
