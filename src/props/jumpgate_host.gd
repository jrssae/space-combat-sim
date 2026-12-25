class_name JumpgateHost
extends Node
## The flight scene's jumpgates and the player's jump (M6-T14, D69): places the scenario's `jumpgate` props from the star-system
## data, offers the jump when the gate is targeted within `GateJumpPrompt.RANGE_M`, and carries out `GateJump`'s events: the
## controls held, `GateAutopilot` flying, the departure and arrival shots (`CinematicShot`): whatever view was on, an outside shot
## of the ship flying into the funnel, shrinking down to the black ring and vanishing in its white flash, a fade to black, then
## the blue arrival opening, the ring's flash and the ship growing as it flies out of the funnel (M6-T22); the ship hidden while
## away and brought back out of the ring by the gate's arrival. A thin adapter: the rules are in `GateJump`, `GateJumpPrompt`,
## `GateAutopilot` and `VortexTiming`.
##
## Console: commands `gate`, `vortex` (`JumpgateConsole`) and `transit` (`TransitConsole`); the camera takes are `JumpgateCamera`'s.

const NODE_NAME: StringName = &"JumpgateHost"
## Q3: the gate is about 50 km from the station on its orbit; used only when the star-system data cannot say.
const FALLBACK_DISTANCE_M: float = 50000.0
## Where the hidden ship waits while away: behind the gate on its axis, out of every path.
const PARK_BEHIND_M: float = 3000.0
## The abort, and its prompt with it, ends this long before the ship reaches the mouth (Q152, Q154), s.
const ABORT_QUIET_S: float = 1.0
## Lit layer of the flash and the fade: over the HUD and the letterbox (39), under the console.
const FADE_LAYER: int = 60
## A capital's line-up and run-in are each given the time of this many turns end for end on top of a fighter's.
const TURNS_TO_LINE_UP: float = 8.0
## A capital this far past the plane with no vortex round it has missed it.
const PASSED_M: float = 300.0

var services: GameServices = null
var gates: Array[Jumpgate] = []
## The player's jump.
var jump: GateJump = GateJump.new()
## The gate the jump goes through (null while none runs).
var jump_gate: Jumpgate = null:
	set(value):
		jump_gate = value
		camera.jump_gate = value

var _went_through: bool = false
var _placed: bool = false
var _assist_before: bool = true
var _capability: ShipCapability = null
var _capability_ship: Ship = null
var _fit: GateFit = null
var _fit_ship: Ship = null
var _lights_before: Variant = null  # the running lights before the ship came back out lit, or null
var _fade: ColorRect = null
var _flash_colour: Color = JumpVortex.DEFAULT_FLASH
## Black over the screen for another jump than a gate's (`OwnJumpPoint`), 0..1.
var cover: float = 0.0
## The stand-alone points `vortex open` shows.
var console_points: JumpPointPool = null

var _transit_console: TransitConsole = null
var _console: JumpgateConsole = null
## The player's wingmen at the jump: through with the player, or clear of the vortex.
var wing_jump: GateWingJump = GateWingJump.new()
## The jump's camera takes and key lights.
var camera: JumpgateCamera = JumpgateCamera.new(jump, wing_jump, ship_capability)
var _hold_cut: bool = false  # the hold's first take was cut at the ring flash itself
## The jump's camera takes: short, picked from the pools per jump, cut on the predicted arrival.
var shots: GateShotDirector:
	get: return camera.shots
## When the run-in expects the ship at the mouth, s after its start; -1 before the first.
var run_in_eta_s: float:
	get: return camera.run_in_eta_s
## When the run-in's shots, started on its final run, expected the ship at the mouth, s after; the takes are cut from it.
var shot_eta_s: float:
	get: return camera.shot_eta_s


func _ready() -> void:
	camera.services = services
	camera.arrival_pose = arrival_pose
	camera.wire()
	if services != null and services.world != null:
		VortexTransits.attach(services.world)  # its `transit` provider in every flight scene
	if services != null and services.effects != null:
		console_points = JumpPointPool.new()
		console_points.name = "ConsoleJumpPoints"
		console_points.world = services.world
		services.effects.add_child(console_points)
		console_points.prepare(4)  # room for a console carrier's arrival and departure points (M6-T23)
	var layer := CanvasLayer.new()
	layer.name = "JumpFade"
	layer.layer = FADE_LAYER
	add_child(layer)
	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade.visible = false
	layer.add_child(_fade)
	_transit_console = TransitConsole.new(self)
	_transit_console.register(DebugConsole.registry)
	_console = JumpgateConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	camera.release()
	JumpVortex.forced_level = -1  # a capture's forced detail ends with its scene


func _process(_delta: float) -> void:
	var flash: float = jump.flash_level
	var black: float = maxf(jump.black_level, cover)
	_fade.visible = flash > 0.0 or black > 0.0
	_fade.color = Color(_flash_colour.r * flash, _flash_colour.g * flash, _flash_colour.b * flash, maxf(flash, black))


## Spawns a scenario's `jumpgate` prop (`ScenarioPlaces._jumpgate`): at its position, else on its rail where the ephemeris has
## it at the scenario's start (M6-T09; `frame` is `ScenarioFrame.resolve`'s result), its front toward its station unless the
## entry gives `facing`. Only with no frame does it stand `bearing` from its station at the data's distance. Returns the gate,
## or null when its rail is beyond its broadcast range from the scenario's origin (a scenario on another orbit).
func place(entry: Dictionary, system: StarSystem, frame: Dictionary = {}) -> Jumpgate:
	var at: UniversePos = entry["position"] as UniversePos
	var facing: Vector3 = entry["facing"]
	var on_rail: PackedFloat64Array = ScenarioFrame.place_in_scene(frame, system, entry["place"], float(frame.get("epoch_s", 0.0))) \
			if at == null else PackedFloat64Array()
	if on_rail.size() == 3:
		var rail := Vector3(on_rail[0], on_rail[1], on_rail[2])  # the rail's numbers fit 32 bits here: within 1 000 km
		if rail.length() > Jumpgate.BROADCAST_RANGE_M:
			push_warning("JumpgateHost: %s is %.0f km from the scenario's origin; not placed" % [entry["place"], rail.length() / 1000.0])
			return null
		at = UniversePos.new(on_rail[0], on_rail[1], on_rail[2], services.world.origin.system_id)
		var station: PackedFloat64Array = ScenarioFrame.place_in_scene(frame, system, entry["from"], float(frame["epoch_s"]))
		if not bool(entry.get("facing_given", false)) and station.size() == 3:
			facing = (Vector3(station[0], station[1], station[2]) - rail).normalized()
	if at == null:
		var distance: float = FALLBACK_DISTANCE_M
		if system != null and system.is_valid() and system.has_id(entry["place"]) and system.has_id(entry["from"]):
			distance = system.distance_m(entry["place"], entry["from"], 0.0)
		else:
			push_warning("JumpgateHost: the star system cannot place %s from %s; %.0f km from the station" % [entry["place"],
					entry["from"], FALLBACK_DISTANCE_M / 1000.0])
		at = (entry["station"] as UniversePos).plus_local((entry["bearing"] as Vector3) * distance)
	var up: Vector3 = Vector3.UP if absf(facing.normalized().dot(Vector3.UP)) < 0.99 else Vector3.BACK
	var gate: Jumpgate = Jumpgate.create(String(entry["name"]))
	services.world.spawn(gate, at, Basis.looking_at(facing, up), services.targets)
	gates.append(gate)
	return gate


## The fit of the player's hull (cached for the ship), null for a fighter: it passes any gate.
func hull_fit() -> GateFit:
	if _fit_ship != services.ship:
		var capital := services.ship.flown_body() as CapitalShip
		set_hull_fit(GateFit.of_capital(capital) if capital != null else null)
	return _fit


## Takes `fit` for the player's ship now (tests: a made-up hull).
func set_hull_fit(fit: GateFit) -> void:
	_fit = fit
	_fit_ship = services.ship


## Why the player's hull may not go through `through` (the selected gate by default), "" when it may or there is none.
func hull_refusal(through: Jumpgate = null) -> String:
	var g: Jumpgate = through if through != null else selected_gate()
	if g == null or services.ship == null or hull_fit() == null:
		return ""
	return hull_fit().refusal(g.fit)


## The first gate of the scene, or null.
func gate() -> Jumpgate:
	return gates[0] if not gates.is_empty() else null


## The gate the player has targeted and may go through, or null.
func targeted_gate() -> Jumpgate:
	var g: Jumpgate = selected_gate()
	return g if g != null and hull_refusal(g).is_empty() else null


## The gate the player has targeted, whether the hull passes it or not, or null.
func selected_gate() -> Jumpgate:
	if services == null or services.ship == null:
		return null
	var selected: int = services.ship.targeting.selected_id()
	for g: Jumpgate in gates:
		if selected != 0 and g.targetable.get_instance_id() == selected:
			return g
	return null


## Whether X asks for a jump now (`GateJumpPrompt`).
func jump_offered() -> bool:
	var g: Jumpgate = targeted_gate()
	if g == null:
		return false
	return GateJumpPrompt.offered(services.ship.global_position.distance_to(g.global_position), true, services.player_alive,
			not _others_hold_controls(), not jump.is_active())


## The HUD's prompt line ("" when no jump is offered).
func prompt_line() -> String:
	return GateJumpPrompt.TEXT if jump_offered() else ""


## The jump holds the player's controls.
func locks_controls() -> bool:
	return jump.is_active()


## Why the player cannot ask `through` (the targeted gate by default) for a jump now, or "" when the gate takes the request
## (M7-T28): a gate answers only a ship within `request_range_m` of its mouth, which grows with the closing speed (M8-T18). The one rule for every way of asking
## (the hold of X, the console); the HUD shows the answer after the gate's name.
func jump_refusal(through: Jumpgate = null) -> String:
	var g: Jumpgate = through if through != null else selected_gate()
	if g == null:
		return "no gate targeted"
	if not hull_refusal(g).is_empty():
		return hull_refusal(g)
	if not services.player_alive:
		return "the player's ship is lost"
	if jump.is_active():
		return "a jump is under way (%s)" % jump.state_name()
	return GateJumpRequest.refusal(services.ship.global_position.distance_to(g.global_position), request_range_m(g))


## How far out `through` (the targeted gate by default) takes the player's request now: 2 km at rest, farther closing fast
## (`GateJumpRequest.range_m`, at the ship's own braking).
func request_range_m(through: Jumpgate = null) -> float:
	var g: Jumpgate = through if through != null else targeted_gate()
	if g == null or services == null or services.ship == null or not is_instance_valid(services.ship):
		return GateJumpRequest.range_m()
	return GateJumpRequest.range_m(closing_mps(g), ship_capability().a_main)


## The player's speed toward `g`'s centre against the gate's rest, m/s (negative opening).
func closing_mps(g: Jumpgate) -> float:
	var ship: Ship = services.ship
	var to: Vector3 = g.global_position - ship.global_position
	return (ship.linear_velocity - services.world.anchored_velocity()).dot(to.normalized()) if to.length() > 1e-3 else 0.0


## The approach cue on `g` (M8-T18): against its rest, its live request range, the ship's brake.
func approach_cue(g: Jumpgate) -> ApproachCue:
	var ship: Ship = services.ship
	return ApproachCue.between(ship.global_position, ship.linear_velocity, g.global_position, services.world.anchored_velocity(),
			request_range_m(g), ship_capability().a_retro)


## The player's ship's thrust and braking (cached for the ship).
func ship_capability() -> ShipCapability:
	if _capability == null or _capability_ship != services.ship:
		_capability = GateDepartureOrder.capability_of(services.ship)
		_capability_ship = services.ship
	return _capability


# The point of the ship that is flown along the gate's axis: a fighter's origin, the middle of a capital's cross-section.
func _center() -> Vector3:
	var fit: GateFit = hull_fit()
	return services.ship.global_transform * fit.middle if fit != null else services.ship.global_position


## Where the gate's arrival places the player's ship: the middle of its cross-section on the gate's axis.
func arrival_pose() -> Transform3D:
	var fit: GateFit = hull_fit()
	return jump_gate.arrival_transform() * Transform3D(Basis.IDENTITY, -fit.middle if fit != null else Vector3.ZERO)


## Whether `start_jump(through)` would start a jump now.
func can_request_jump(through: Jumpgate = null) -> bool:
	return jump_refusal(through).is_empty()


## Starts the player's jump through `through` (the targeted gate by default). Returns "" or why it cannot start (`jump_refusal`).
func start_jump(through: Jumpgate = null) -> String:
	var g: Jumpgate = through if through != null else targeted_gate()
	var why: String = jump_refusal(g)
	if not why.is_empty():
		return why
	jump_gate = g
	jump.arrival_z = g.fit.mouth_z_m
	_went_through = false
	_placed = false
	_flash_colour = g.vortex.flash_colour
	var speed: float = (services.ship.linear_velocity - services.world.anchored_velocity()).length()
	var turn_s: float = 0.0
	if hull_fit() != null:
		turn_s = TURNS_TO_LINE_UP * GateFacing.turn_s(PI, ship_capability())
	jump.set_hull(services.ship.bow_reach_m(), turn_s)
	_handle(jump.start(GateJump.line_up_timeout_for(speed, ship_capability().a_main) + turn_s))
	return ""


## Whether the pilot may abort the jump now (M8-T32): while it lines up and runs in, until `ABORT_QUIET_S` before the ship reaches
## the mouth (Q154: the abort ends with its prompt, and a hold under way then lapses). Never again after that: not in the funnel,
## nor in the tick its passage ends at the ring (Q147), before the jump moves on to the flash.
func abort_offered() -> bool:
	if not jump.is_active() or services == null or not services.player_alive or _went_through:
		return false
	if jump.state != GateJump.State.LINE_UP and jump.state != GateJump.State.RUN_IN:
		return false
	var transits: VortexTransits = VortexTransits.of(services.world)
	return (transits == null or not transits.is_passing(services.ship.flown_body())) and not _past_abort_point()


# Whether the ship is in its last `ABORT_QUIET_S` before its center reaches the mouth's plane, closing on it (Q152, Q154: there it
# already looks in the vortex; no prompt and no abort).
func _past_abort_point() -> bool:
	if jump_gate == null or not is_instance_valid(jump_gate):
		return false
	var ship: Ship = services.ship
	var short_m: float = -jump_gate.local_of(_center()).z
	var closing_mps: float = (ship.linear_velocity - services.world.rest_velocity()).dot(jump_gate.global_basis * jump_gate.departure_forward)
	return closing_mps > 0.0 and short_m <= closing_mps * ABORT_QUIET_S


## The pilot's abort (`AutopilotAbort`): the jump ends where the ship is, with its velocity; its shots stop and the controls come
## back. "" or why not.
func abort() -> String:
	if not abort_offered():
		return "no jump to abort, or the ship is within a second of the mouth"
	cancel_jump("aborted by the pilot")
	return ""


## Whether A may skip the way in now (Q136): while the jump, cleared by the gate, lines up and runs in; it ends with the abort.
func skip_offered() -> bool:
	return abort_offered() and not jump.waiting  # not past the others in line


## A's skip of the way in (Q136), with no shot on screen or over a run-in shot (Q137): straight through the gate, the black, then
## the arrival out of the same gate as after the ring (hyperspace left out until it exists). Followers already in the funnel come
## along; the rest stay and rejoin after.
func skip() -> void:
	if not skip_offered():
		return
	jump_gate.cancel_departure(services.ship.flown_body())
	_handle(jump.skip_through())


## Ends a jump under way (the console, a respawn); the ship is put back in sight at the arrival if it was away.
func cancel_jump(why: String = "cancelled") -> void:
	_handle(jump.cancel(why))


## One tick of the player's jump (`Main` calls it after the control lock): the autopilot's command while it flies, a coasting
## command while the jump otherwise holds the ship, null while no jump runs.
func step_player(delta: float) -> FlightCommand:
	if not jump.is_active() or jump_gate == null:
		return null
	if not GatePlayerLine.why_off(jump_gate, services.ship.flown_body(), jump.state).is_empty():
		cancel_jump(GatePlayerLine.why_off(jump_gate, services.ship.flown_body(), jump.state))
		return null
	var ship: Ship = services.ship
	var body: RigidBody3D = ship.flown_body()
	var center: Vector3 = _center()
	var local: Vector3 = jump_gate.local_of(center)
	var closing_mps: float = (ship.linear_velocity - services.world.rest_velocity()).dot(jump_gate.global_basis * jump_gate.departure_forward)
	jump.hold_wanted = _hold_wanted()
	jump.waiting = GatePlayerLine.holds(jump_gate, body)
	if jump.for_hull:
		_read_hull(local)
	var events: PackedStringArray = jump.step(delta, local, jump_gate.departure_point, services.player_alive, _went_through, _placed,
			closing_mps)
	_went_through = false
	_placed = false
	_handle(events)
	camera.start_run_shots()
	if jump.is_active():
		wing_jump.step()
	camera.set_key_light(jump.is_active() and services.camera_rig.is_playing_shot())
	if jump.is_active():
		shots.tick(delta, camera.play)
		camera.aim_wing_lights()
		if (jump.state == GateJump.State.ARRIVING or jump.state == GateJump.State.CLEARING) and ship.visible:
			var transits: VortexTransits = VortexTransits.of(services.world)
			# With no transits the ship is already out: no wait for it to emerge.
			var emerge_s: float = transits.emerges_in_s(body) if transits != null else 0.0
			if transits == null or emerge_s <= JumpgateCamera.SHOT_LEAD_S or not transits.is_passing(body):
				# The way out's takes start just before the ship comes out, to catch the white core, and end as control returns.
				var out_s: float = (emerge_s if emerge_s < INF else 0.0) + GateJump.way_out_s(jump_gate.arrival_velocity().length(),
						jump.clear_m, jump.clear_s)
				shots.on_placed(camera.play, out_s)
	if not jump.is_active():
		return null
	var transits_now: VortexTransits = VortexTransits.of(services.world)
	if not jump.autopilot_on() or transits_now != null and transits_now.is_passing(body):
		return FlightCommand.new()  # in the funnel the gate carries it
	var capability: ShipCapability = ship_capability()
	var velocity: Vector3 = ship.linear_velocity - services.world.anchored_velocity()  # against the gate's rest
	if jump.waiting and jump.state == GateJump.State.LINE_UP:
		return GatePlayerLine.fly(jump_gate, ship, center, velocity, capability, jump.for_hull)
	if jump.for_hull:
		return _fly_hull(local, velocity)
	if jump.state == GateJump.State.LINE_UP:
		var target: Vector3 = jump_gate.global_transform * GateAutopilot.line_up_target(local, jump_gate.departure_point)
		var arrive: float = GateAutopilot.line_up_arrival(local, jump_gate.global_basis.inverse() * velocity,
				jump_gate.departure_point, jump_gate.departure_forward)
		return GateAutopilot.line_up(center, velocity, ship.global_basis, target, capability, arrive)
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	return GateAutopilot.run_in(center, velocity, ship.global_basis, jump_gate.global_position, axis,
			_way_up(jump_gate.global_basis.y), jump_gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE), capability, GateFacing.reverse(body))


# What a capital's jump needs to know this tick, its middle at `local`: settled on the axis with no arrival in the gate, or past
# the plane with no vortex round it.
func _read_hull(local: Vector3) -> void:
	var ship: Ship = services.ship
	var to_gate: Basis = jump_gate.global_basis.inverse()
	jump.hull_settled = GateHullRun.settled(local, to_gate * (ship.linear_velocity - services.world.anchored_velocity()),
			to_gate * ship.global_basis, ship.angular_velocity.length(), ship_capability(), ship.bow_reach_m(),
			GateFacing.reverse(ship.flown_body())) and not jump.waiting
	var transits: VortexTransits = VortexTransits.of(services.world)
	jump.went_past = local.z > PASSED_M and not _went_through and (transits == null or not transits.is_passing(ship.flown_body()))


# The capital's line-up and run-in (`GateHullRun`), its middle at `local`, `velocity` against the gate's rest.
func _fly_hull(local: Vector3, velocity: Vector3) -> FlightCommand:
	var ship: Ship = services.ship
	var to_gate: Basis = jump_gate.global_basis.inverse()
	var basis: Basis = to_gate * ship.global_basis
	var reverse: bool = GateFacing.reverse(ship.flown_body())
	if jump.state == GateJump.State.RUN_IN:
		return GateHullRun.run_in(local, to_gate * velocity, basis, _way_up(Vector3.UP), ship_capability(), reverse)
	return GateHullRun.line_up(local, to_gate * velocity, basis,
			GateHullRun.join_point(local, jump_gate.departure_point, ship.bow_reach_m()), ship_capability(), reverse)


# The way up the ship must be turned to pass the mouth, `up` or zero (`GateAutopilot.roll_up`).
func _way_up(up: Vector3) -> Vector3:
	var damageable: Damageable = Damageable.of(services.ship.flown_body())
	return GateAutopilot.roll_up(up, jump_gate.fit.mouth_radius_m, damageable.bounding_radius if damageable != null else 0.0)


## Where the camera looks while the jump flies the player (M10-T110, `AutopilotLook`), a world point: the gate on the way in, ahead
## of the ship on the way out of the arrival; null with no jump.
func autopilot_look_point() -> Variant:
	if not jump.is_active() or jump_gate == null or not is_instance_valid(jump_gate):
		return null
	if jump.state == GateJump.State.ARRIVING or jump.state == GateJump.State.CLEARING:
		return AutopilotLook.ahead_of(services.ship)
	return jump_gate.global_position


func _handle(events: PackedStringArray) -> void:
	for ev: String in events:
		match StringName(ev):
			GateJump.EV_START:
				_assist_before = services.ship.assist_on
				services.ship.assist_on = true
				camera.fit_shots()
				if jump_gate.collision_body != null:
					for body: PhysicsBody3D in services.ship.own_bodies():
						body.add_collision_exception_with(jump_gate.collision_body)  # committed: never against the gate's arms
				wing_jump.begin(services, jump_gate)
				GatePlayerLine.ask(jump_gate, services.ship.flown_body(), _on_player_through)
			GateJump.EV_RUN_IN:
				GatePlayerLine.run_in(jump_gate, services.ship.flown_body())
				camera.run_in_eta_s = camera.predicted_arrival_s()
				# The player and its followers ask the gate as one group, the followers paced to trail it through the mouth.
				wing_jump.on_run_in(run_in_eta_s, services.ship.flown_body(), _on_player_through)
				camera.shot_eta_s = -1.0
				camera.run_shots_due = true  # the pilot's free look until the ship is on its final run (Q135)
			GateJump.EV_THROUGH:
				camera.run_shots_due = false
				GatePlayerLine.gone_through(jump_gate)
				if not _hold_cut:
					shots.on_through(camera.play)  # a close shot cuts away to the gate before the ring's flash
				_park_away()
			GateJump.EV_HOLD:
				if not _hold_cut:
					shots.begin_hold(camera.hold_context(), camera.play)  # outside on the gate while the wingmen go in: no black
				_hold_cut = false
			GateJump.EV_HOLD_END:
				camera.light_wingmen([])
				shots.on_through(camera.play)  # the take on screen holds into the hard cut to black
			GateJump.EV_ASK_ARRIVAL:
				wing_jump.take_rest()  # the black hides the last of them going through
				if jump_gate.vortex.is_active() and jump_gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
					jump_gate.vortex.sweep_close_now()  # stopped in the black, it still kills what it closes on
					jump_gate.vortex.stop()  # gone in the black: the arrival opens on the pylons' glow at the cut, no dead time
				jump_gate.traffic.ask_arrival(_place_player, true, "player")  # the player in the black: no departure holds it
				shots.begin_arrival(camera.arrival_context(), camera.play)
			GateJump.EV_ARRIVED:
				pass  # the arrival shot is already framing the way out
			GateJump.EV_DONE, GateJump.EV_ABORT:
				_finish()


# The jump waits outside on the gate (M8-T17) while following wingmen are on their way through, never cutting a take before
# its second; the vortex starts to fold behind the last of them, and its closing sweep comes before the arrival opens.
func _hold_wanted() -> bool:
	if wing_jump.holding():
		return true
	if jump.state != GateJump.State.HOLD:
		return false
	shots.freeze()  # nothing more to wait for: the take on screen has its second, then the black
	return shots.take_young()


func _on_player_through(_ship: Node3D) -> void:
	_went_through = true
	if wing_jump.holding():
		_hold_cut = true
		shots.begin_hold(camera.hold_context(), camera.play)  # in the ring flash's own tick: never a frame of its white


# Out of sight while away: hidden and parked at rest behind the gate, where nothing flies.
func _park_away() -> void:
	var ship: Ship = services.ship
	ship.reset_to(Transform3D(ship.global_basis, jump_gate.global_transform * Vector3(0.0, 0.0, PARK_BEHIND_M)))
	ship.set_away(true)


# The gate's arrival is open: the ship comes out of it, in sight again.
func _place_player() -> void:
	if not jump.is_active() or not services.player_alive:
		return
	var ship: Ship = services.ship
	var body: RigidBody3D = ship.flown_body()
	ship.set_away(false)
	ship.reset_to(arrival_pose())
	body.linear_velocity = jump_gate.arrival_velocity() + services.world.rest_velocity()
	ship.reset_physics_interpolation()
	jump_gate.bring_through(body, true, GateJump.BURST_OUT_S)
	wing_jump.bring_out()
	# Lit as it comes out, so it reads against the vortex (M8-T29): running lights on, the mains glowing while it coasts.
	_lights_before = ship.running_lights
	ship.running_lights = true
	var plumes: ThrusterVisuals = ThrusterVisuals.of(ship)
	if plumes != null:
		plumes.main_glow_floor = GateJump.ENGINE_GLOW_FLOOR
	_placed = true


func _finish() -> void:
	GatePlayerLine.returned(jump_gate)
	wing_jump.finish()
	if jump_gate != null and is_instance_valid(jump_gate) and jump_gate.collision_body != null:
		for body: PhysicsBody3D in services.ship.own_bodies():
			body.remove_collision_exception_with(jump_gate.collision_body)
	camera.light_wingmen([])
	var ship: Ship = services.ship
	var plumes: ThrusterVisuals = ThrusterVisuals.of(ship)
	if plumes != null:
		plumes.main_glow_floor = 0.0
	if _lights_before != null:
		ship.running_lights = bool(_lights_before)
		_lights_before = null
	camera.set_key_light(false)
	var transits: VortexTransits = VortexTransits.of(services.world)
	if transits != null:
		transits.cancel(ship.flown_body())  # an aborted jump leaves no shrunk ship behind
	if jump_gate != null and is_instance_valid(jump_gate):
		jump_gate.cancel_departure(ship.flown_body())
		if services.player_alive and not ship.visible:
			_placed = true
			ship.set_away(false)
			ship.reset_to(arrival_pose())
	if services.player_alive:
		ship.assist_on = _assist_before
	stop_shots()
	services.camera_rig.snap_chase()
	services.adapter.resync_edges(services.input_source)
	_placed = false
	camera.run_shots_due = false
	jump_gate = null


## Ends the jump's camera takes now, the ones still to come included: the one call a skip or an abort makes (M8-T29).
func stop_shots() -> void:
	camera.stop_shots()


# Tests reach these through the host.
func _cmd_gate(args: Dictionary) -> ConsoleResult:
	return _console.run_gate(args)


func _shot_context(arrival_s: float) -> Dictionary:
	return camera.shot_context(arrival_s)


func _arrival_context() -> Dictionary:
	return camera.arrival_context()


func _predicted_arrival_s() -> float:
	return camera.predicted_arrival_s()


func _actor_pose(actor: String) -> Variant:
	return camera.actor_pose(actor)


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return camera.origin_to_local(offset)


# A mission's lock or a cinematic of its own holds the controls: no jump is offered then.
func _others_hold_controls() -> bool:
	var held: bool = services.mission != null and services.mission.api != null and services.mission.api.controls_locked
	return held or services.camera_rig.is_playing_shot() or (services.own_ship != null and services.own_ship.jump.locks_controls())
