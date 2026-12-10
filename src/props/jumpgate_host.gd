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
## Console: commands `gate`, `vortex` and `transit` (`TransitConsole`, M6-T22), providers `gate` and `vortex` (they exist in every
## flight scene; with no gate `gate` says so). `vortex` opens stand-alone jump points ahead of the player from its own small `JumpPointPool`, to look at.

const NODE_NAME: StringName = &"JumpgateHost"
## Q3: the gate is about 50 km from the station on its orbit; used only when the star-system data cannot say.
const FALLBACK_DISTANCE_M: float = 50000.0
## Where the hidden ship waits while away: behind the gate on its axis, out of every path.
const PARK_BEHIND_M: float = 3000.0
## The way out's takes start this long before the ship comes out of the ring (the reviewer: catch the core's white burst).
const SHOT_LEAD_S: float = 0.2
## A wingman this close in time to the mouth is entering: the hold follows it in.
const HOLD_ENTERING_S: float = 2.2
## The mains of the wingmen a hold take watches glow at least this much (0..1) while they coast in.
const HOLD_ENGINE_GLOW: float = 0.7
## Within this of the mouth the next wingman and the ones behind it are framed together.
const HOLD_PAIR_M: float = 400.0
## A take watching a wingman stops following it this deep in the funnel and holds there, so its ring flash reads as a disc.
const HOLD_FOLLOW_DEPTH_M: float = 300.0
## `gate approach` puts the player this far in front of the gate, facing it (inside the prompt's 10 km), unless it names a
## distance (`gate approach 1.8`, km: inside the 2 km a jump may be asked from, M7-T28).
const APPROACH_M: float = 6000.0
## Lit layer of the flash and the fade: over the HUD and the letterbox (39), under the console.
const FADE_LAYER: int = 60
const ACTIONS: Array[StringName] = [&"status", &"open", &"close", &"jump", &"cancel", &"target", &"approach", &"view", &"shots",
		&"trap"]
## `gate trap` puts a ship this deep in the gate's funnel, to test that jump points kill (M8-T17).
const TRAP_DEPTH_M: float = 500.0
const DIRECTIONS: Array[StringName] = [&"arrival", &"departure"]
## `gate view <name>`: held camera poses on the gate for captures, in the gate's frame (-Z its front, +Y its top): the camera's
## offset, the aim's offset, the field of view and the roll (degrees, the picture turned clockwise). `reference` matches `references/jumpgate/jumpgate.png` (the maintainer's
## acceptance view for T19), fitted with the mouth's aspect to where the four rails' ends, the vortex's visible edge and its dark
## throat sit in the still: 1.5 km in front of the mouth, below and to the side, looking about 20 degrees off the axis with a 60
## degree field, so perspective turns the parallel rails into four converging spokes round the funnel.
const VIEWS: Dictionary = {
	&"front": [Vector3(0.0, 0.0, -6000.0), Vector3(0.0, 0.0, 600.0), 55.0],
	&"three_quarter": [Vector3(3200.0, 1600.0, -4400.0), Vector3(0.0, 0.0, 600.0), 55.0],
	&"close": [Vector3(650.0, 420.0, -1500.0), Vector3(0.0, 0.0, 600.0), 60.0],
	&"tip": [Vector3(1590.0, 300.0, -600.0), Vector3(1200.0, 0.0, 100.0), 45.0],
	&"run_in": [Vector3(0.0, 60.0, -1500.0), Vector3(0.0, 0.0, 1200.0), 65.0],
	&"side": [Vector3(5200.0, 400.0, 600.0), Vector3(0.0, 0.0, 600.0), 50.0],
	&"behind": [Vector3(1500.0, -1300.0, 4600.0), Vector3(0.0, 0.0, 700.0), 55.0],
	&"reference": [Vector3(-469.0, -433.0, -1485.0), Vector3(-45.0, 80.0, 364.0), 59.8, 0.0],
}
const VIEW_NAMES: Array[StringName] = [&"front", &"three_quarter", &"close", &"tip", &"run_in", &"side", &"behind", &"reference",
		&"off"]
## `gate open` and `vortex open` hold the vortex open this long, to look at it.
const CONSOLE_HOLD_S: float = 20.0
const VORTEX_ACTIONS: Array[StringName] = [&"status", &"open", &"close", &"view", &"lod", &"collapse"]
## `vortex view`: the camera in front of the newest open point, off its axis, this many mouth radii away.
const POINT_VIEW: Vector3 = Vector3(1.2, 0.8, -4.5)
## `vortex open`: the mouth's radius when none is given, and the point's distance ahead of the player in mouth radii (plus a
## margin), so the whole funnel is in view.
const CONSOLE_POINT_RADIUS_M: float = 300.0
const CONSOLE_POINT_AHEAD: float = 4.0
const CONSOLE_POINT_MARGIN_M: float = 300.0

var services: GameServices = null
var gates: Array[Jumpgate] = []
## The player's jump.
var jump: GateJump = GateJump.new()
## The gate the jump goes through (null while none runs).
var jump_gate: Jumpgate = null

var _went_through: bool = false
var _placed: bool = false
var _assist_before: bool = true
var _capability: ShipCapability = null
var _capability_ship: Ship = null
var _lights_before: Variant = null  # the running lights before the ship came back out lit, or null
var _key_light: CinematicKeyLight = CinematicKeyLight.new()
## The hold's wingmen carry the key light too while a take watches them (the reviewer: they read as silhouettes otherwise).
var _wing_lights: Array[CinematicKeyLight] = [CinematicKeyLight.new(_wing_light_settings()),
		CinematicKeyLight.new(_wing_light_settings())]
var _fade: ColorRect = null
var _flash_colour: Color = JumpVortex.DEFAULT_FLASH
## The stand-alone points `vortex open` shows.
var console_points: JumpPointPool = null

var _transit_console: TransitConsole = null
var _player_pose: Variant = null  # the player's pose while last in sight, for the shots
var _view_gate: Jumpgate = null
## The player's wingmen at the jump: through with the player, or clear of the vortex (M8-T17).
var wing_jump: GateWingJump = GateWingJump.new()
var _hold_cut: bool = false  # the hold's first take was cut at the ring flash itself
var _run_shots_due: bool = false  # the run-in waits for its final run before its shots start (Q135)
var _watched: Combatant = null  # the wingman the hold's take watches
var _watched_pose: Variant = null
var _glowing: Array[Node3D] = []  # the wingmen whose mains glow for the hold's take
var _watched_last: Combatant = null  # and the last of them, for a take framing them all
var _watched_last_pose: Variant = null
var _view_point: JumpVortex = null
## When the run-in expects the ship at the mouth, s after its start (M8-T18); -1 before the first.
var run_in_eta_s: float = -1.0
## When the run-in's shots, started on its final run (Q135), expected the ship at the mouth, s after; the takes are cut from it.
var shot_eta_s: float = -1.0
## The jump's camera takes: short, picked from the pools per jump, cut on the predicted arrival (M8-T29).
var shots: GateShotDirector = GateShotDirector.new()


func _ready() -> void:
	# A cut never lands on nearly the angle on screen (maintainer, 2026-12-03): the takes are placed against the view.
	shots.actor_pose = _actor_pose
	shots.origin_to_local = _origin_to_local
	shots.camera_now = func() -> Variant:
		var rig: CameraRig = services.camera_rig if services != null else null
		# The free autopilot camera counts too (Q136); the pilot's camera in free flight is exempt.
		return rig.view_before_cut(services.autopilot_look_point() != null) if rig != null else null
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
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	JumpVortex.forced_level = -1  # a capture's forced detail ends with its scene


func _process(_delta: float) -> void:
	var flash: float = jump.flash_level
	var black: float = jump.black_level
	_fade.visible = flash > 0.0 or black > 0.0
	_fade.color = Color(_flash_colour.r * flash, _flash_colour.g * flash, _flash_colour.b * flash, maxf(flash, black))


## Spawns a scenario's `jumpgate` prop (`ScenarioLoader._jumpgate`): at its position, else on its rail where the ephemeris has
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


## The first gate of the scene, or null.
func gate() -> Jumpgate:
	return gates[0] if not gates.is_empty() else null


## The gate the player has targeted, or null.
func targeted_gate() -> Jumpgate:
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
	var g: Jumpgate = through if through != null else targeted_gate()
	if g == null:
		return "no gate targeted"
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
		_capability = ShipCapability.from_spec(services.ship.spec, services.ship.get_layout())
		_capability_ship = services.ship
	return _capability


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
	_handle(jump.start(GateJump.line_up_timeout_for(speed, ship_capability().a_main)))
	return ""


## Whether the pilot may abort the jump now (M8-T32): while it lines up and runs in, until the ship is in the vortex's funnel.
func abort_offered() -> bool:
	if not jump.is_active() or services == null or not services.player_alive:
		return false
	if jump.state != GateJump.State.LINE_UP and jump.state != GateJump.State.RUN_IN:
		return false
	var transits: VortexTransits = VortexTransits.of(services.world)
	return transits == null or not transits.is_passing(services.ship)


## The pilot's abort (`AutopilotAbort`): the jump ends where the ship is, with its velocity; its shots stop and the controls come
## back. "" or why not.
func abort() -> String:
	if not abort_offered():
		return "no jump to abort, or the ship is in the vortex"
	cancel_jump("aborted by the pilot")
	return ""


## Whether A may skip the way in now (Q136): while the jump lines up and runs in, until the ship is in the vortex's funnel.
func skip_offered() -> bool:
	return abort_offered()


## A's skip of the way in (Q136), with no shot on screen or over a run-in shot (Q137): straight through the gate, the black, then
## the arrival out of the same gate as after the ring (hyperspace left out until it exists). Followers already in the funnel come
## along; the rest stay and rejoin after.
func skip() -> void:
	if not skip_offered():
		return
	jump_gate.cancel_departure(services.ship)
	_handle(jump.skip_through())


## Ends a jump under way (the console, a respawn); the ship is put back in sight at the arrival if it was away.
func cancel_jump(why: String = "cancelled") -> void:
	_handle(jump.cancel(why))


## One tick of the player's jump (`Main` calls it after the control lock): the autopilot's command while it flies, a coasting
## command while the jump otherwise holds the ship, null while no jump runs.
func step_player(delta: float) -> FlightCommand:
	if not jump.is_active() or jump_gate == null:
		return null
	if not is_instance_valid(jump_gate):
		cancel_jump("the gate is gone")
		return null
	var ship: Ship = services.ship
	var local: Vector3 = jump_gate.local_of(ship.global_position)
	var closing_mps: float = (ship.linear_velocity - services.world.rest_velocity()).dot(jump_gate.global_basis * jump_gate.departure_forward)
	jump.hold_wanted = _hold_wanted()
	var events: PackedStringArray = jump.step(delta, local, jump_gate.departure_point, services.player_alive, _went_through, _placed,
			closing_mps)
	_went_through = false
	_placed = false
	_handle(events)
	_start_run_shots()
	if jump.is_active():
		wing_jump.step()
	_set_key_light(jump.is_active() and services.camera_rig.is_playing_shot())
	if jump.is_active():
		shots.tick(delta, _play)
		_aim_wing_lights()
		if (jump.state == GateJump.State.ARRIVING or jump.state == GateJump.State.CLEARING) and ship.visible:
			var transits: VortexTransits = VortexTransits.of(services.world)
			if transits == null or transits.emerges_in_s(ship) <= SHOT_LEAD_S or not transits.is_passing(ship):
				shots.on_placed(_play)  # the way out's takes start just before the ship comes out, to catch the white core
	if not jump.is_active():
		return null
	var transits_now: VortexTransits = VortexTransits.of(services.world)
	if not jump.autopilot_on() or transits_now != null and transits_now.is_passing(ship):
		return FlightCommand.new()  # in the funnel the gate carries it
	var capability: ShipCapability = ship_capability()
	var velocity: Vector3 = ship.linear_velocity - services.world.anchored_velocity()  # against the gate's rest
	if jump.state == GateJump.State.LINE_UP:
		var target: Vector3 = jump_gate.global_transform * GateAutopilot.line_up_target(local, jump_gate.departure_point)
		var arrive: float = GateAutopilot.line_up_arrival(local, jump_gate.global_basis.inverse() * velocity,
				jump_gate.departure_point, jump_gate.departure_forward)
		return GateAutopilot.line_up(ship.global_position, velocity, ship.global_basis, target, capability, arrive)
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	var damageable: Damageable = Damageable.of(ship)
	var up: Vector3 = GateAutopilot.roll_up(jump_gate.global_basis.y, jump_gate.fit.mouth_radius_m,
			damageable.bounding_radius if damageable != null else 0.0)
	return GateAutopilot.run_in(ship.global_position, velocity, ship.global_basis, jump_gate.global_position, axis,
			up, jump_gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE), capability)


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
				if jump_gate.collision_body != null:
					services.ship.add_collision_exception_with(jump_gate.collision_body)  # committed: never against the gate's arms
				wing_jump.begin(services, jump_gate)
			GateJump.EV_RUN_IN:
				jump_gate.send_departure(services.ship, _on_player_through, GateJump.SWALLOW_S)
				run_in_eta_s = _predicted_arrival_s()
				wing_jump.on_run_in(run_in_eta_s)  # followers paced to trail the player through the mouth
				shot_eta_s = -1.0
				_run_shots_due = true  # the pilot's free look until the ship is on its final run (Q135)
			GateJump.EV_THROUGH:
				_run_shots_due = false
				if not _hold_cut:
					shots.on_through(_play)  # a close shot cuts away to the gate before the ring's flash
				_park_away()
			GateJump.EV_HOLD:
				if not _hold_cut:
					shots.begin_hold(_hold_context(), _play)  # outside on the gate while the wingmen go in: no black
				_hold_cut = false
			GateJump.EV_HOLD_END:
				_light_wingmen([])
				shots.on_through(_play)  # the take on screen holds into the hard cut to black
			GateJump.EV_ASK_ARRIVAL:
				wing_jump.take_rest()  # the black hides the last of them going through
				if jump_gate.vortex.is_active() and jump_gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
					jump_gate.vortex.sweep_close_now()  # stopped in the black, it still kills what it closes on
					jump_gate.vortex.stop()  # gone in the black: the arrival opens on the pylons' glow at the cut, no dead time
				jump_gate.request_arrival(_place_player)
				shots.begin_arrival(_arrival_context(), _play)
			GateJump.EV_ARRIVED:
				pass  # the arrival shot is already framing the way out
			GateJump.EV_DONE, GateJump.EV_ABORT:
				_finish()


# The run-in's shots start once the ship is on its straight final run (Q135), from the pilot's free look; a run that never
# straightens still gets its mouth takes.
func _start_run_shots() -> void:
	if not _run_shots_due or jump.state != GateJump.State.RUN_IN:
		return
	var ship: Ship = services.ship
	var to_gate: Basis = jump_gate.global_basis.inverse()
	var velocity: Vector3 = to_gate * (ship.linear_velocity - services.world.anchored_velocity())
	var eta: float = _predicted_arrival_s()
	if not GateAutopilot.on_final_run(jump_gate.local_of(ship.global_position), velocity, to_gate * -ship.global_basis.z,
			ship.angular_velocity.length(), jump_gate.departure_point, jump_gate.departure_forward) and eta > shots.pool.cut_lead_s:
		return
	_run_shots_due = false
	shot_eta_s = eta
	shots.begin(_shot_context(eta), _play)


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
		shots.begin_hold(_hold_context(), _play)  # in the ring flash's own tick: never a frame of its white


# Out of sight while away: hidden and parked at rest behind the gate, where nothing flies.
func _park_away() -> void:
	var ship: Ship = services.ship
	ship.reset_to(Transform3D(ship.global_basis, jump_gate.global_transform * Vector3(0.0, 0.0, PARK_BEHIND_M)))
	ship.visible = false


# The gate's arrival is open: the ship comes out of it, in sight again.
func _place_player() -> void:
	if not jump.is_active() or not services.player_alive:
		return
	var ship: Ship = services.ship
	ship.reset_to(jump_gate.arrival_transform())
	ship.linear_velocity = jump_gate.arrival_velocity() + services.world.rest_velocity()
	ship.visible = true
	ship.reset_physics_interpolation()
	jump_gate.bring_through(ship, true, GateJump.BURST_OUT_S)
	wing_jump.bring_out()
	# Lit as it comes out, so it reads against the vortex (M8-T29): running lights on, the mains glowing while it coasts.
	_lights_before = ship.running_lights
	ship.running_lights = true
	var plumes: ThrusterVisuals = ship.get_node_or_null(^"ThrusterVisuals") as ThrusterVisuals
	if plumes != null:
		plumes.main_glow_floor = GateJump.ENGINE_GLOW_FLOOR
	_placed = true


func _finish() -> void:
	wing_jump.finish()
	if jump_gate != null and is_instance_valid(jump_gate) and jump_gate.collision_body != null:
		services.ship.remove_collision_exception_with(jump_gate.collision_body)
	_light_wingmen([])
	var ship: Ship = services.ship
	var plumes: ThrusterVisuals = ship.get_node_or_null(^"ThrusterVisuals") as ThrusterVisuals
	if plumes != null:
		plumes.main_glow_floor = 0.0
	if _lights_before != null:
		ship.running_lights = bool(_lights_before)
		_lights_before = null
	_set_key_light(false)
	var transits: VortexTransits = VortexTransits.of(services.world)
	if transits != null:
		transits.cancel(ship)  # an aborted jump leaves no shrunk ship behind
	if jump_gate != null and is_instance_valid(jump_gate):
		jump_gate.cancel_departure(ship)
		if services.player_alive and not ship.visible:
			_placed = true
			ship.reset_to(jump_gate.arrival_transform())
			ship.visible = true
	if services.player_alive:
		ship.assist_on = _assist_before
	stop_shots()
	services.camera_rig.snap_chase()
	services.adapter.resync_edges(services.input_source)
	_placed = false
	_run_shots_due = false
	jump_gate = null


## Ends the jump's camera takes now, the ones still to come included: the one call a skip or an abort makes (M8-T29).
func stop_shots() -> void:
	shots.stop(func() -> void:
		if services.camera_rig.is_playing_shot():
			services.camera_rig.stop_shot())


# The cinematic key light on the player's ship (M8-T29: the show always key-lit its ships): on during the gate's shots only.
func _set_key_light(on: bool) -> void:
	if not on:
		_key_light.detach()
		return
	var to_sun: Vector3 = services.space_environment.key_star.global_basis.z if services.space_environment != null else Vector3.ZERO
	_key_light.attach(services.ship, to_sun)


# The key light's settings for the hold's wingmen: its `wing` section raises it, so a coasting wingman reads against the bright
# funnel behind it (data/camera/key_light.json).
static func _wing_light_settings() -> Dictionary:
	var settings: Dictionary = CinematicKeyLight.load_settings().duplicate(true)
	var wing: Variant = settings.get("wing")
	if wing is Dictionary:
		for part: String in ["key", "rim"]:
			if (wing as Dictionary).get(part) is Dictionary and settings.get(part) is Dictionary:
				(settings[part] as Dictionary).merge((wing as Dictionary)[part], true)
	return settings


# The hold's wingmen are key-lit from the camera's side, a little above, so the side we see reads against the funnel.
func _aim_wing_lights() -> void:
	var camera: Camera3D = services.camera_rig.cinematic_camera
	for light: CinematicKeyLight in _wing_lights:
		var ship: Node3D = light.subject()
		if ship != null and camera != null:
			light.update((camera.global_position - ship.global_position).normalized() + Vector3.UP * 0.3)


# The wingmen a hold take watches are lit (none: off): the key light, and their mains glowing while they coast in, so they
# read against the bright funnel.
func _light_wingmen(members: Array) -> void:
	var to_sun: Vector3 = services.space_environment.key_star.global_basis.z if services.space_environment != null else Vector3.ZERO
	var lit: Array[Node3D] = []
	for i: int in _wing_lights.size():
		var member: Combatant = members[i] as Combatant if i < members.size() else null
		if member == null or not is_instance_valid(member) or not is_instance_valid(member.ship) or lit.has(member.ship):
			_wing_lights[i].detach()
			continue
		lit.append(member.ship)
		_wing_lights[i].attach(member.ship, to_sun)
	for ship: Node3D in _glowing:
		if is_instance_valid(ship) and not lit.has(ship):
			_set_glow(ship, 0.0)
	for ship: Node3D in lit:
		_set_glow(ship, HOLD_ENGINE_GLOW)
	_glowing = lit
	_aim_wing_lights()


static func _set_glow(ship: Node3D, floor_level: float) -> void:
	var plumes: ThrusterVisuals = ship.get_node_or_null(^"ThrusterVisuals") as ThrusterVisuals
	if plumes != null:
		plumes.main_glow_floor = floor_level


# `gate trap [raider|player]` (M8-T17): a ship at rest inside the gate's funnel, where the next opening forms, to test that jump
# points kill: open the vortex (`gate open arrival`) and the ship is destroyed as it forms.
func _trap(g: Jumpgate, who: String) -> ConsoleResult:
	var at: Vector3 = g.vortex.true_frame() * Vector3(0.0, 0.0, TRAP_DEPTH_M)
	if who == "player":
		services.ship.reset_to(Transform3D(services.ship.global_basis, at))
		return ConsoleResult.line("player %d m deep in %s's funnel: open its vortex to test the kill" % [int(TRAP_DEPTH_M), g.display_name])
	services.ensure_free(&"raider_fighter", 1)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle"}, services.world.to_universe(at), 1)
	var raider: Combatant = services.ships.acquire("TRAPPED", services.world.to_universe(at), Basis.IDENTITY, services.world.rest_velocity(),
			made["brain"] as PilotBrain, &"raider_fighter")
	if raider == null:
		return ConsoleResult.failure("no raider to spare")
	return ConsoleResult.line("raider %d m deep in %s's funnel: open its vortex to test the kill" % [int(TRAP_DEPTH_M), g.display_name])


func _play(shot: CinematicShot) -> void:
	if shot != null and String(shot.id).begins_with("gate_%s_" % GateShotPool.HOLD):
		_watched = wing_jump.lead()  # each hold take watches the wingman nearest the mouth at its cut
		_watched_pose = null
		_watched_last = wing_jump.last()
		_watched_last_pose = null
		_light_wingmen([_watched, _watched_last])
	if shot != null:
		services.camera_rig.play_shot(shot, _actor_pose, _origin_to_local)


# What the run-in's takes read (M8-T29): the gate, the ship's run-in as predicted, and what a camera must keep clear of.
func _shot_context(arrival_s: float) -> Dictionary:
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	var mouth: Vector3 = jump_gate.global_transform * Vector3(0.0, 0.0, jump_gate.fit.mouth_z_m)
	var open_in: float = jump_gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	if not jump_gate.vortex.is_active():
		open_in = GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S
	return {
		"gate": jump_gate, "ship": services.ship, "axis": axis, "arrival_s": arrival_s, "gate_actor": _gate_key(),
		"to_plane_m": (mouth - services.ship.global_position).dot(axis), "open_in_s": open_in, "capability": ship_capability(),
		"speed_mps": (services.ship.linear_velocity - services.world.anchored_velocity()).dot(axis),
		"space": services.world.get_world_3d().direct_space_state,
		"planet": services.flight_reference.body_near(jump_gate.global_position) if services.flight_reference != null else null,
		"seed_extra": roundi(SimClock.now() * 10.0),
	}


# What the way back's takes read (M8-T29): where the gate places the ship and how fast it comes out, and what a camera must
# keep clear of.
func _arrival_context() -> Dictionary:
	return {
		"gate": jump_gate, "ship": services.ship, "gate_actor": _gate_key(),
		"arrival_pose": jump_gate.arrival_transform(), "arrival_velocity": jump_gate.arrival_velocity(),
		"space": services.world.get_world_3d().direct_space_state,
		"planet": services.flight_reference.body_near(jump_gate.global_position) if services.flight_reference != null else null,
		"seed_extra": roundi(SimClock.now() * 10.0),
	}


# When the run-in starting now brings the ship to the mouth: from its distance to the mouth's plane and its speed along the axis,
# paced as the run-in flies, no sooner than the vortex can open (from closed: the arms' activation, the flash and the unfolding).
func _predicted_arrival_s() -> float:
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	var mouth: Vector3 = jump_gate.global_transform * Vector3(0.0, 0.0, jump_gate.fit.mouth_z_m)
	var to_plane: float = (mouth - services.ship.global_position).dot(axis)
	var open_in: float = jump_gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	if not jump_gate.vortex.is_active():
		open_in = GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S
	var speed: float = (services.ship.linear_velocity - services.world.anchored_velocity()).dot(axis)
	return GateAutopilot.predicted_arrival_s(to_plane, open_in, speed, ship_capability())


# What the hold's takes read (M8-T17): the gate, the follower the camera watches and what a camera must keep clear of.
func _hold_context() -> Dictionary:
	var lead: Combatant = wing_jump.lead()
	return {
		"gate": jump_gate, "ship": lead.ship if lead != null else services.ship, "gate_actor": _gate_key(),
		"lead_pose": lead.ship.global_transform if lead != null else jump_gate.vortex.true_frame(),
		"hold_order": _hold_order,
		"lead_pose_now": func() -> Transform3D:
			var now: Combatant = wing_jump.lead()
			return now.ship.global_transform if now != null else jump_gate.vortex.true_frame(),
		"space": services.world.get_world_3d().direct_space_state,
		"planet": services.flight_reference.body_near(jump_gate.global_position) if services.flight_reference != null else null,
		"seed_extra": roundi(SimClock.now() * 10.0),
	}


# The hold's takes in the order they suit now (M8-T17, the shot reviews): every hold opens on a short insert outside the gate,
# then frames the wingmen by how far the next one has to go, and follows it in as it enters.
func _hold_order() -> PackedStringArray:
	var lead: Combatant = wing_jump.lead()
	if shots.played_in(GateShotPool.HOLD) == 0 or lead == null:
		return PackedStringArray(["exterior", "beside_pair"])
	var mouth: Vector3 = jump_gate.vortex.true_frame().origin
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	var distance: float = lead.ship.global_position.distance_to(mouth)
	var closing: float = (lead.ship.linear_velocity - services.world.rest_velocity()).dot(axis)
	var eta: float = distance / closing if closing > 1.0 else INF
	var previous: String = shots.last_id()
	if (jump_gate.vortex.true_frame().affine_inverse() * lead.ship.global_position).z >= 0.0:
		return PackedStringArray(["long_lens", "beside_pair"])  # the last is already in the funnel: from outside as it goes
	if eta <= HOLD_ENTERING_S and previous != "exterior":
		return PackedStringArray(["follow_in", "beside_pair"])
	if distance <= HOLD_PAIR_M:
		return PackedStringArray(["beside_pair", "follow_in"])
	if distance <= 1000.0:
		return PackedStringArray(["long_lens", "beside_pair"])
	if distance <= 2000.0 and closing > 1.0:
		return PackedStringArray(["beside_wing", "wing_trail", "long_lens"])
	return PackedStringArray(["wing_trail", "long_lens"])


func _gate_key() -> String:
	return "gate:" + jump_gate.display_name


func _actor_pose(actor: String) -> Variant:
	if actor == GateShotPool.LAST_WINGMAN_ACTOR:
		if is_instance_valid(_watched_last) and is_instance_valid(_watched_last.ship) and (_watched_last_pose == null \
				or _watched_last.ship.visible and (jump_gate.vortex.true_frame().affine_inverse() \
				* _watched_last.ship.global_position).z < HOLD_FOLLOW_DEPTH_M):
			_watched_last_pose = _watched_last.ship.get_global_transform_interpolated()
		if _watched_last_pose == null and jump_gate != null and is_instance_valid(jump_gate):
			_watched_last_pose = jump_gate.vortex.true_frame()
		return _watched_last_pose
	if actor == GateShotPool.WINGMAN_ACTOR:
		if is_instance_valid(_watched) and is_instance_valid(_watched.ship) and (_watched_pose == null or _watched.ship.visible \
				and (jump_gate.vortex.true_frame().affine_inverse() * _watched.ship.global_position).z < HOLD_FOLLOW_DEPTH_M):
			_watched_pose = _watched.ship.get_global_transform_interpolated()
		if _watched_pose == null and jump_gate != null and is_instance_valid(jump_gate):
			_watched_pose = jump_gate.vortex.true_frame()
		return _watched_pose  # gone through the ring, the take holds where it last saw it
	if actor == "player":
		if services.ship == null:
			return null
		if services.ship.visible or _player_pose == null:
			_player_pose = services.ship.get_global_transform_interpolated()
		return _player_pose  # gone through the ring, the shot holds where it last saw the ship
	if jump_gate != null and is_instance_valid(jump_gate) and actor == _gate_key():
		return jump_gate.global_transform
	return null


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return services.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], services.world.origin.system_id))


# A mission's lock or a cinematic of its own holds the controls: no jump is offered then.
func _others_hold_controls() -> bool:
	var held: bool = services.mission != null and services.mission.api != null and services.mission.api.controls_locked
	return held or services.camera_rig.is_playing_shot()


# --- console ----------------------------------------------------------------------------------------------------------


func _register_console() -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	_transit_console = TransitConsole.new(self)
	_transit_console.register(registry)
	registry.register_command(ConsoleCommand.new(&"gate",
			"The jumpgate: status, open <arrival|departure> [hold seconds] (the vortex, after the arms' activation), close, jump (start the player's jump through it, from within 2 km, farther closing fast: state gate.reach_m), cancel (end the jump), target (select it), approach [km] (put the player 6 km in front of it, facing it, or that many km), view <front|three_quarter|close|tip|run_in|side|behind|reference|off> (hold the camera on it for captures), trap [raider|player] (a ship at rest deep in the funnel: the next opening destroys it, jump points kill), shots <approach>,<mouth>|auto|arrive:<id>|arrive:auto (open every run-in and mouth stage, or the way back out, with those takes; auto picks again)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"),
			ConsoleArg.string_optional(&"option", null),
			ConsoleArg.float_optional(&"hold_s", CONSOLE_HOLD_S, 0.0, 600.0)] as Array[ConsoleArg]), _cmd_gate, self)
	registry.register_command(ConsoleCommand.new(&"vortex",
			"A stand-alone jump point ahead of the player, a debug tool: status, open <arrival|departure> [mouth radius m] (facing the player; held by no ship, which only a jump-capable ship could open in play, M6-T23), close (every one), view [mouth radii away] (hold the camera in front of the newest open point: console, mission, encounter or bench), lod <auto|0-6> (every vortex at one detail level, for captures), collapse (destroy the newest held point's opener, so the point collapses and kills the ships in its funnel)",
			[ConsoleArg.enum_optional(&"action", VORTEX_ACTIONS, &"status"),
			ConsoleArg.string_optional(&"option", "arrival"),
			ConsoleArg.float_optional(&"radius_m", CONSOLE_POINT_RADIUS_M, 5.0, 5000.0)] as Array[ConsoleArg]), _cmd_vortex, self)
	registry.register_provider(&"vortex", ConsoleVars.new({
		&"open": {"get": _open_points, "doc": "Stand-alone jump points showing now (console, mission, encounter and bench points)"},
		&"lod": {"get": func() -> int: return _newest_point().lod_level if _newest_point() != null else -1,
				"doc": "The newest open point's detail level: 0 every layer, 6 the soft disc (VortexLod; -1 with none open)"},
		&"radius_px": {"get": func() -> float: return _newest_point().radius_px if _newest_point() != null else 0.0, "unit": "px",
				"doc": "The newest open point's mouth radius on screen, which picks its detail"},
		&"forced_lod": {"get": func() -> int: return JumpVortex.forced_level,
				"doc": "The detail level `vortex lod` forces on every vortex, -1 for by size on screen"},
		&"lit": {"get": _lit_points, "doc": "Open stand-alone points carrying a light (each pool lights its nearest 3)"},
		&"opened": {"get": func() -> int: return console_points.opened if console_points != null else 0,
				"doc": "Points `vortex open` has opened"},
		&"phase": {"get": func() -> String: return _console_point().phase_name() if _console_point() != null else "closed",
				"doc": "The newest console point's phase: activate, flash, grow, open, closing, end_flash or closed"},
		&"radius_m": {"get": func() -> float: return _console_point().fit.mouth_radius_m if _console_point() != null else 0.0,
				"unit": "m", "doc": "The newest console point's mouth radius"},
		&"depth_m": {"get": func() -> float: return _console_point().fit.depth_m if _console_point() != null else 0.0,
				"unit": "m", "doc": "The newest console point's depth"},
		&"opener": {"get": func() -> String: return _newest_held_point().opener.name if _newest_held_point() != null \
				and is_instance_valid(_newest_held_point().opener) else "none",
				"doc": "The ship holding the newest held point (M6-T23: only a jump-capable ship opens one; none with no held point)"},
		&"hold_range_m": {"get": func() -> float: return _newest_held_point().hold_range_m if _newest_held_point() != null else 0.0,
				"unit": "m", "doc": "How far from the newest held point's mouth its opener may be (twice its length by default)"},
		&"opener_distance_m": {"get": func() -> float: return JumpPointPool.opener_distance_m(_newest_held_point()),
				"unit": "m", "doc": "From the newest held point's opener to its mouth (-1 with none); past the hold range it collapses"},
		&"held": {"get": func() -> int:
					var n: int = 0
					for pool: JumpPointPool in _pools():
						for point: JumpVortex in pool.points():
							n += 1 if point.is_active() and point.held else 0
					return n,
				"doc": "Open points a ship holds now"},
		&"collapses": {"get": _collapses, "doc": "Points collapsed so far (opener out of range, destroyed, disabled or gone through)"},
		&"collapse_kills": {"get": _collapse_kills, "doc": "Ships destroyed in collapsing points' funnels so far"},
		&"last_collapse": {"get": func() -> String:
					var why: String = "none"
					for pool: JumpPointPool in _pools():
						if pool.last_collapse != &"":
							why = String(pool.last_collapse)
					return why,
				"doc": "Why the last point collapsed: out_of_range, opener_destroyed, opener_disabled, opener_gone or opener_through"},
		&"gate_rim_m": {"get": func() -> float: return gate().fit.mouth_radius_m if gate() != null else 0.0, "unit": "m",
				"doc": "The gate vortex's rim half height, its smaller semi-axis (from the markers)"},
		&"gate_half_width_m": {"get": func() -> float: return gate().fit.mouth_half_width_m if gate() != null else 0.0,
				"unit": "m", "doc": "The gate vortex's rim half width: the mouth is an ellipse, wider than tall"},
		&"gate_depth_m": {"get": func() -> float: return gate().fit.depth_m if gate() != null else 0.0, "unit": "m",
				"doc": "The gate vortex's depth behind its mouth (an arm's length)"},
		&"gate_mouth_z_m": {"get": func() -> float: return gate().fit.mouth_z_m if gate() != null else 0.0, "unit": "m",
				"doc": "The gate vortex's mouth along the gate's axis (its front plane)"},
	}), self)
	registry.register_provider(&"gate", ConsoleVars.new({
		&"count": {"get": func() -> int: return gates.size(), "doc": "Jumpgates in the scene"},
		&"name": {"get": func() -> String: return gate().display_name if gate() != null else "none", "doc": "The gate's name"},
		&"distance_km": {"get": _distance_km, "unit": "km", "doc": "From the player to the gate's centre (-1 with no gate)"},
		&"targeted": {"get": func() -> bool: return targeted_gate() != null, "doc": "The player has the gate targeted"},
		&"prompt": {"get": jump_offered, "doc": "The jump is offered: the HUD shows X: REQUEST JUMP and X asks for it"},
		&"reach_m": {"get": func() -> float: return request_range_m(gate()) if gate() != null else 0.0, "unit": "m",
				"doc": "How far out the gate takes the jump request now: 2 km at rest, farther closing fast (M8-T18)"},
		&"cue": {"get": func() -> String: return approach_cue(gate()).state_name() if gate() != null else "none",
				"doc": "The approach cue on the gate: ON COURSE, BRAKE, OVERSHOOT or ADJUST COURSE (M8-T18)"},
		&"shots": {"get": func() -> String: return " ".join(shots.sequence()) if not shots.played.is_empty() else "none",
				"doc": "The last jump's camera takes in order, slot/id, each under 3 s (M8-T29, data/jump/gate_shots.json)"},
		&"shot_cut_s": {"get": func() -> float: return shots.pool.cut_s(shot_eta_s) if shot_eta_s > 0.0 else -1.0, "unit": "s",
				"doc": "When the last run-in's approach takes gave way to its mouth takes, after its shots started (-1: none yet)"},
		&"run_in_eta_s": {"get": func() -> float: return run_in_eta_s, "unit": "s",
				"doc": "When the last run-in expected the ship at the mouth, after its start (-1: none yet)"},
		&"shot_eta_s": {"get": func() -> float: return shot_eta_s, "unit": "s",
				"doc": "When the run-in's shots, started on its final run (Q135), expected the ship at the mouth (-1: none yet)"},
		&"vortex": {"get": func() -> String: return gate().vortex.phase_name() if gate() != null else "none",
				"doc": "The vortex: closed, activate (the arms' lamps), flash, grow, open, closing or end_flash (its closing flash)"},
		&"vortex_kills": {"get": func() -> String: return "%d formed, %d closed" % [gate().vortex.form_kills, gate().vortex.close_kills] \
				if gate() != null else "none",
				"doc": "Ships the gate's vortex destroyed as it formed and as it closed (M8-T17: jump points kill)"},
		&"vortex_direction": {"get": func() -> String: return String(gate().vortex.direction_name()) if gate() != null else "none",
				"doc": "arrival (blue), departure (orange) or none"},
		&"vortex_age_s": {"get": func() -> float: return gate().vortex.age_s if gate() != null and gate().vortex.is_active() else 0.0,
				"unit": "s", "doc": "Sim time since the vortex began to open"},
		&"openings": {"get": func() -> int: return gate().vortex.openings if gate() != null else 0, "doc": "Openings so far"},
		&"arrived": {"get": func() -> int: return gate().arrived if gate() != null else 0, "doc": "Ships placed by an arrival"},
		&"departed": {"get": func() -> int: return gate().departed if gate() != null else 0, "doc": "Ships gone through a departure"},
		&"pending_arrivals": {"get": func() -> int: return gate().pending_arrivals() if gate() != null else 0,
				"doc": "Ships waiting for the arrival vortex to open"},
		&"departing": {"get": func() -> int: return gate().departing() if gate() != null else 0,
				"doc": "Ships the gate watches flying in to depart"},
		&"jump": {"get": jump.state_name, "doc": "The player's jump: idle, line_up, run_in, flash, away, arriving or clearing"},
		&"jump_state_s": {"get": func() -> float: return jump.state_s, "unit": "s", "doc": "Time in the jump's current state"},
		&"jumps_completed": {"get": func() -> int: return jump.completed, "doc": "Jumps the player finished"},
		&"jumps_aborted": {"get": func() -> int: return jump.aborted, "doc": "Jumps that ended early"},
		&"last_abort": {"get": func() -> String: return jump.ended_why if not jump.ended_why.is_empty() else "none",
				"doc": "Why the last jump ended early"},
	}), self)


# Holds the cinematic camera on one of `VIEWS` (no letterbox: it is for captures), or ends it with `off`.
func _view(g: Jumpgate, view: StringName) -> ConsoleResult:
	if view == &"off":
		if services.camera_rig.is_playing_shot():
			services.camera_rig.stop_shot()
		return ConsoleResult.line("gate view off")
	if not VIEWS.has(view):
		return ConsoleResult.failure("gate view <%s>" % "|".join(VIEW_NAMES))
	services.world.return_home()  # the camera near the gate: the frame on its rail (M7-T71)
	var pose: Array = VIEWS[view]
	var key: String = "gate:" + g.display_name
	var at: Vector3 = pose[0]
	var aim: Vector3 = pose[1]
	var frame: Dictionary = {"position": {"actor": key, "offset": [at.x, at.y, at.z]},
			"look_at": {"actor": key, "offset": [aim.x, aim.y, aim.z]}, "fov": pose[2],
			"roll": pose[3] if pose.size() > 3 else 0.0}
	var keys: Array = [frame.merged({"t": 0.0}), frame.merged({"t": 3600.0})]
	var made: Dictionary = CinematicShot.from_dict(StringName("gate_view_" + String(view)), {"keys": keys})
	if not bool(made["ok"]):
		return ConsoleResult.failure(String(made["error"]))
	_view_gate = g
	services.camera_rig.play_shot(made["shot"], _view_pose, _origin_to_local)
	services.letterbox.shown = false
	return ConsoleResult.line("gate view %s" % view)


func _view_pose(actor: String) -> Variant:
	if actor == "vortex" and _view_point != null and is_instance_valid(_view_point):
		return _view_point.global_transform
	if _view_gate != null and is_instance_valid(_view_gate) and actor == "gate:" + _view_gate.display_name:
		return _view_gate.global_transform
	return _actor_pose(actor)


func _cmd_vortex(args: Dictionary) -> ConsoleResult:
	if console_points == null:
		return ConsoleResult.failure("no jump points in this scene")
	match StringName(args[&"action"]):
		&"open":
			var option: String = str(args[&"option"])
			if not DIRECTIONS.has(StringName(option)):
				return ConsoleResult.failure("vortex open <arrival|departure> [radius_m]")
			var radius: float = float(args[&"radius_m"])
			var dir: JumpVortex.Direction = JumpVortex.Direction.ARRIVAL if option == "arrival" else JumpVortex.Direction.DEPARTURE
			var nose: Vector3 = -services.ship.global_basis.z
			var at: Vector3 = services.ship.global_position + nose * (radius * CONSOLE_POINT_AHEAD + CONSOLE_POINT_MARGIN_M)
			# Its way out points at the player, so the player looks into the mouth.
			var xform := Transform3D(Basis.looking_at(-nose, services.ship.global_basis.y), at)
			var fit := VortexFit.new(radius, radius * VortexFit.POINT_DEPTH_RATIO)
			console_points.open_with(xform, fit, dir, CONSOLE_HOLD_S)
			return ConsoleResult.line("%s point opening, %.0f m mouth, %.0f m ahead" % [option, radius,
					radius * CONSOLE_POINT_AHEAD + CONSOLE_POINT_MARGIN_M])
		&"close":
			for point: JumpVortex in console_points.points():
				point.close()
			return ConsoleResult.line("jump points closing")
		&"view":
			var newest: JumpVortex = _newest_point()
			if newest == null:
				return ConsoleResult.failure("no stand-alone jump point is open")
			var r: float = newest.fit.mouth_radius_m
			var at: Vector3 = POINT_VIEW * r
			var away: String = str(args[&"option"])
			if away != "arrival":  # the option's default: no distance given
				if not away.is_valid_float() or float(away) <= 0.0:
					return ConsoleResult.failure("vortex view [mouth radii away, above 0]")
				at = POINT_VIEW.normalized() * r * float(away)
			var frame: Dictionary = {"position": {"actor": "vortex", "offset": [at.x, at.y, at.z]},
					"look_at": {"actor": "vortex", "offset": [0.0, 0.0, 0.0]}, "fov": 50.0}
			var made: Dictionary = CinematicShot.from_dict(&"vortex_view", {"keys": [frame.merged({"t": 0.0}),
					frame.merged({"t": 3600.0})]})
			_view_point = newest
			services.camera_rig.play_shot(made["shot"], _view_pose, _origin_to_local)
			services.letterbox.shown = false
			return ConsoleResult.line("viewing a %.0f m point (%s) from %.0f m" % [r, newest.phase_name(), at.length()])
		&"collapse":
			var held: JumpVortex = _newest_held_point()
			if held == null:
				return ConsoleResult.failure("no open point is held by a ship")
			var damageable: Damageable = Damageable.of(held.opener) if is_instance_valid(held.opener) else null
			if damageable == null or damageable.hull.destroyed:
				return ConsoleResult.failure("its opener cannot be destroyed")
			var opener_name: String = held.opener.name
			var inside: int = VortexTransits.attach(services.world).bodies_in(held).size()
			# The collapse first, so a ship caught in the funnel (the opener too) dies by it and counts in `collapse_kills`.
			var killed: int = 0
			for pool: JumpPointPool in _pools():
				if pool.points().has(held):
					killed = pool.collapse(held, JumpCapability.DESTROYED)
			damageable.kill()
			return ConsoleResult.line("%s destroyed; its point collapses with %d ships in its funnel, %d killed by the collapse" % [
					opener_name, inside, killed])
		&"lod":
			var level: String = str(args[&"option"])
			if level == "auto" or level == "arrival":
				JumpVortex.forced_level = -1
				return ConsoleResult.line("vortex detail by size on screen")
			if not level.is_valid_int() or int(level) < 0 or int(level) >= VortexLod.LEVEL_COUNT:
				return ConsoleResult.failure("vortex lod <auto|0-%d>" % (VortexLod.LEVEL_COUNT - 1))
			JumpVortex.forced_level = int(level)
			return ConsoleResult.line("every vortex at detail level %d" % int(level))
	return ConsoleResult.line("%d stand-alone jump points open (%d opened here)" % [_open_points(), console_points.opened])


# The newest open stand-alone point in the scene (console, mission or encounters), or null.
func _newest_point() -> JumpVortex:
	var newest: JumpVortex = null
	for pool: JumpPointPool in _pools():
		for point: JumpVortex in pool.points():
			if point.is_active() and (newest == null or point.age_s < newest.age_s):
				newest = point
	return newest


# The newest open point a ship holds, in any pool, or null.
func _newest_held_point() -> JumpVortex:
	var newest: JumpVortex = null
	for pool: JumpPointPool in _pools():
		for point: JumpVortex in pool.points():
			if point.is_active() and point.held and (newest == null or point.age_s < newest.age_s):
				newest = point
	return newest


func _collapses() -> int:
	var n: int = 0
	for pool: JumpPointPool in _pools():
		n += pool.collapses
	return n


func _collapse_kills() -> int:
	var n: int = 0
	for pool: JumpPointPool in _pools():
		n += pool.collapse_kills
	return n


# The newest point `vortex open` opened, or null.
func _console_point() -> JumpVortex:
	if console_points == null:
		return null
	var newest: JumpVortex = null
	for point: JumpVortex in console_points.points():
		if point.is_active() and (newest == null or point.age_s < newest.age_s):
			newest = point
	return newest


func _open_points() -> int:
	var n: int = 0
	for pool: JumpPointPool in _pools():
		n += pool.open_count()
	return n


func _lit_points() -> int:
	var n: int = 0
	for pool: JumpPointPool in _pools():
		for point: JumpVortex in pool.points():
			n += 1 if point.is_active() and point.lit else 0
	return n


# The scene's pools of stand-alone points: the console's, the mission's, the encounters' and the bench's.
func _pools() -> Array[JumpPointPool]:
	var out: Array[JumpPointPool] = []
	for pool: JumpPointPool in [console_points, services.mission.jumps if services != null and services.mission != null else null,
			services.encounter_director.jumps if services != null and services.encounter_director != null else null,
			services.bench.jumps if services != null and services.bench != null else null]:
		if pool != null and is_instance_valid(pool):
			out.append(pool)
	return out


func _distance_km() -> float:
	if gate() == null or services == null or services.ship == null:
		return -1.0
	return services.ship.global_position.distance_to(gate().global_position) / 1000.0


func _cmd_gate(args: Dictionary) -> ConsoleResult:
	var action: StringName = StringName(args[&"action"])
	var g: Jumpgate = gate()
	if g == null and action != &"status":
		return ConsoleResult.failure("no jumpgate in this scenario")
	match action:
		&"open":
			var option: Variant = args.get(&"option")
			if option == null or not DIRECTIONS.has(StringName(str(option))):
				return ConsoleResult.failure("gate open <arrival|departure>")
			var dir: JumpVortex.Direction = JumpVortex.Direction.ARRIVAL if StringName(str(option)) == &"arrival" \
					else JumpVortex.Direction.DEPARTURE
			if not g.open_vortex(dir, float(args.get(&"hold_s", CONSOLE_HOLD_S))):
				return ConsoleResult.failure("the vortex is %s for %s; one direction per opening" % [g.vortex.phase_name(),
						g.vortex.direction_name()])
			return ConsoleResult.line("%s vortex opening" % option)
		&"view":
			return _view(g, StringName(str(args.get(&"option", ""))))
		&"trap":
			return _trap(g, str(args.get(&"option", "raider")) if args.get(&"option") != null else "raider")
		&"shots":
			var option: String = str(args.get(&"option", "")) if args.get(&"option") != null else ""
			if option.begins_with("arrive:"):
				var arrive: String = option.trim_prefix("arrive:")
				if arrive != "auto" and not shots.pool.ids(GateShotPool.ARRIVAL_OPEN).has(arrive) \
						and not shots.pool.ids(GateShotPool.ARRIVAL_OUT).has(arrive):
					return ConsoleResult.failure("arrival takes: %s; %s; auto" % [", ".join(shots.pool.ids(GateShotPool.ARRIVAL_OPEN)),
							", ".join(shots.pool.ids(GateShotPool.ARRIVAL_OUT))])
				shots.pinned_arrival = "" if arrive == "auto" else arrive
				return ConsoleResult.line("arrival shot: %s" % (arrive if arrive != "auto" else "picked per jump"))
			var names: PackedStringArray = option.split(",", false) if option != "auto" else PackedStringArray()
			if option != "auto" and names.size() != 2:
				return ConsoleResult.failure("gate shots <approach>,<mouth>|auto; %s" % shots.pin("?", "?"))
			var why: String = shots.pin(names[0], names[1]) if names.size() == 2 else shots.pin("", "")
			if not why.is_empty():
				return ConsoleResult.failure(why)
			return ConsoleResult.line("run-in opens with: %s" % (" then ".join(names) if names.size() == 2 else "picked per jump"))
		&"close":
			g.vortex.close()
			return ConsoleResult.line("vortex closing (%s)" % g.vortex.phase_name())
		&"jump":
			services.ship.targeting.select_id(g.targetable.get_instance_id())
			var why: String = start_jump(g)
			return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("jump started (%s)" % jump.state_name())
		&"cancel":
			if not jump.is_active():
				return ConsoleResult.failure("no jump under way")
			cancel_jump()
			return ConsoleResult.line("jump cancelled")
		&"target":
			if not services.ship.targeting.select_id(g.targetable.get_instance_id()):
				return ConsoleResult.failure("the gate is not in the target list yet")
			return ConsoleResult.line("%s targeted" % g.display_name)
		&"approach":
			var option: String = str(args.get(&"option", ""))
			var approach_m: float = clampf(option.to_float() * 1000.0, 200.0, 100000.0) if option.is_valid_float() else APPROACH_M
			var refused: String = services.world.return_home()  # the gate's rail first (M7-T71)
			if not refused.is_empty():
				return ConsoleResult.failure("gate approach: " + refused)
			var at: Vector3 = g.global_transform * Vector3(0.0, 0.0, -approach_m)
			services.ship.reset_to(Transform3D(Basis.looking_at(g.global_position - at, g.global_basis.y), at))
			services.camera_rig.snap_chase()
			return ConsoleResult.line("player %.1f km in front of %s" % [approach_m / 1000.0, g.display_name])
	if g == null:
		return ConsoleResult.line("no jumpgate in this scenario")
	return ConsoleResult.line("%s %.1f km; vortex %s (%s); jump %s; %d arrived, %d departed" % [g.display_name, _distance_km(),
			g.vortex.phase_name(), g.vortex.direction_name(), jump.state_name(), g.arrived, g.departed])
