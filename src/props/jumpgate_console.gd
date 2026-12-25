class_name JumpgateConsole
extends RefCounted
## The jumpgate host's console (architecture §6.4): commands `gate` and `vortex`, providers `gate` and `vortex` (they exist in
## every flight scene; with no gate `gate` says so). `vortex` opens stand-alone jump points ahead of the player from the host's
## own small `JumpPointPool`, to look at. The commands are owned by the host, so its exit unregisters them.

## `gate approach` puts the player this far in front of the gate, facing it (inside the prompt's 10 km), unless it names a
## distance.
const APPROACH_M: float = 6000.0
const ACTIONS: Array[StringName] = [&"status", &"open", &"close", &"jump", &"cancel", &"target", &"approach", &"view", &"shots",
		&"trap"]
## `gate trap` puts a ship this deep in the gate's funnel, to test that jump points kill.
const TRAP_DEPTH_M: float = 500.0
const DIRECTIONS: Array[StringName] = [&"arrival", &"departure"]
## `gate view <name>`: held camera poses on the gate for captures, in the gate's frame (-Z its front, +Y its top): the camera's
## offset, the aim's offset, the field of view and the roll (degrees, the picture turned clockwise). `reference` matches `references/jumpgate/jumpgate.png` (the
## acceptance view), fitted with the mouth's aspect to where the four rails' ends, the vortex's visible edge and its dark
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

var host: JumpgateHost = null
var _view_gate: Jumpgate = null
var _view_point: JumpVortex = null


func _init(owner: JumpgateHost) -> void:
	host = owner


## Registers the host's commands and providers; the host keeps the returned console for its `_cmd_gate`.
static func register(owner: JumpgateHost) -> JumpgateConsole:
	var console := JumpgateConsole.new(owner)
	console._register()
	return console


func _register() -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	registry.register_command(ConsoleCommand.new(&"gate",
			"The jumpgate: status, open <arrival|departure> [hold seconds] (the vortex, after the arms' activation), close, jump (start the player's jump through it, from within 2 km, farther closing fast: state gate.reach_m), cancel (end the jump), target (select it), approach [km] (put the player 6 km in front of it, facing it, or that many km), view <front|three_quarter|close|tip|run_in|side|behind|reference|off> (hold the camera on it for captures), trap [raider|player] (a ship at rest deep in the funnel: the next opening destroys it, jump points kill), shots <approach>,<mouth>[,<entry>]|auto|arrive:<id>|arrive:auto|hold:<id>,<id>...|hold:auto (open every run-in and mouth stage, the mouth's second take, or the way back out with those takes, or play the wingmen's hold in that order; auto picks again)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"),
			ConsoleArg.string_optional(&"option", null),
			ConsoleArg.float_optional(&"hold_s", CONSOLE_HOLD_S, 0.0, 600.0)] as Array[ConsoleArg]), run_gate, host)
	registry.register_command(ConsoleCommand.new(&"vortex",
			"A stand-alone jump point ahead of the player, a debug tool: status, open <arrival|departure> [mouth radius m] (facing the player; held by no ship, which only a jump-capable ship could open in play, M6-T23), close (every one), view [mouth radii away] (hold the camera in front of the newest open point: console, mission, encounter or bench), lod <auto|0-6> (every vortex at one detail level, for captures), collapse (destroy the newest held point's opener, so the point collapses and kills the ships in its funnel)",
			[ConsoleArg.enum_optional(&"action", VORTEX_ACTIONS, &"status"),
			ConsoleArg.string_optional(&"option", "arrival"),
			ConsoleArg.float_optional(&"radius_m", CONSOLE_POINT_RADIUS_M, 5.0, 5000.0)] as Array[ConsoleArg]), run_vortex, host)
	registry.register_provider(&"vortex", ConsoleVars.new({
		&"open": {"get": _open_points, "doc": "Stand-alone jump points showing now (console, mission, encounter and bench points)"},
		&"lod": {"get": func() -> int: return _newest_point().lod_level if _newest_point() != null else -1,
				"doc": "The newest open point's detail level: 0 every layer, 6 the soft disc (VortexLod; -1 with none open)"},
		&"radius_px": {"get": func() -> float: return _newest_point().radius_px if _newest_point() != null else 0.0, "unit": "px",
				"doc": "The newest open point's mouth radius on screen, which picks its detail"},
		&"forced_lod": {"get": func() -> int: return JumpVortex.forced_level,
				"doc": "The detail level `vortex lod` forces on every vortex, -1 for by size on screen"},
		&"lit": {"get": _lit_points, "doc": "Open stand-alone points carrying a light (each pool lights its nearest 3)"},
		&"opened": {"get": func() -> int: return host.console_points.opened if host.console_points != null else 0,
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
		&"gate_rim_m": {"get": func() -> float: return host.gate().fit.mouth_radius_m if host.gate() != null else 0.0, "unit": "m",
				"doc": "The gate vortex's rim half height, its smaller semi-axis (from the markers)"},
		&"gate_half_width_m": {"get": func() -> float: return host.gate().fit.mouth_half_width_m if host.gate() != null else 0.0,
				"unit": "m", "doc": "The gate vortex's rim half width: the mouth is an ellipse, wider than tall"},
		&"gate_depth_m": {"get": func() -> float: return host.gate().fit.depth_m if host.gate() != null else 0.0, "unit": "m",
				"doc": "The gate vortex's depth behind its mouth (an arm's length)"},
		&"gate_mouth_z_m": {"get": func() -> float: return host.gate().fit.mouth_z_m if host.gate() != null else 0.0, "unit": "m",
				"doc": "The gate vortex's mouth along the gate's axis (its front plane)"},
	}), self)
	registry.register_provider(&"gate", ConsoleVars.new({
		&"count": {"get": func() -> int: return host.gates.size(), "doc": "Jumpgates in the scene"},
		&"name": {"get": func() -> String: return host.gate().display_name if host.gate() != null else "none", "doc": "The gate's name"},
		&"distance_km": {"get": _distance_km, "unit": "km", "doc": "From the player to the gate's centre (-1 with no gate)"},
		&"targeted": {"get": func() -> bool: return host.targeted_gate() != null, "doc": "The player has the gate targeted"},
		&"prompt": {"get": host.jump_offered, "doc": "The jump is offered: the HUD shows X: REQUEST JUMP and X asks for it"},
		&"hull_refusal": {"get": func() -> String: return host.hull_refusal(host.gate()),
				"doc": "Why the player's hull may never go through the gate (empty: it may)"},
		&"reach_m": {"get": func() -> float: return host.request_range_m(host.gate()) if host.gate() != null else 0.0, "unit": "m",
				"doc": "How far out the gate takes the jump request now: 2 km at rest, farther closing fast (M8-T18)"},
		&"cue": {"get": func() -> String: return host.approach_cue(host.gate()).state_name() if host.gate() != null else "none",
				"doc": "The approach cue on the gate: ON COURSE, BRAKE, OVERSHOOT or ADJUST COURSE (M8-T18)"},
		&"shots": {"get": func() -> String: return " ".join(host.shots.sequence()) if not host.shots.played.is_empty() else "none",
				"doc": "The last jump's camera takes in order, slot/id, each under 3 s (M8-T29, data/jump/gate_shots.json)"},
		&"shot_cut_s": {"get": func() -> float: return host.shots.pool.cut_s(host.shot_eta_s) if host.shot_eta_s > 0.0 else -1.0, "unit": "s",
				"doc": "When the last run-in's approach takes gave way to its mouth takes, after its shots started (-1: none yet)"},
		&"run_in_eta_s": {"get": func() -> float: return host.run_in_eta_s, "unit": "s",
				"doc": "When the last run-in expected the ship at the mouth, after its start (-1: none yet)"},
		&"shot_eta_s": {"get": func() -> float: return host.shot_eta_s, "unit": "s",
				"doc": "When the run-in's shots, started on its final run (Q135), expected the ship at the mouth (-1: none yet)"},
		&"vortex": {"get": func() -> String: return host.gate().vortex.phase_name() if host.gate() != null else "none",
				"doc": "The vortex: closed, activate (the arms' lamps), flash, grow, open, closing or end_flash (its closing flash)"},
		&"vortex_kills": {"get": func() -> String: return "%d formed, %d closed" % [host.gate().vortex.form_kills, host.gate().vortex.close_kills] \
				if host.gate() != null else "none",
				"doc": "Ships the gate's vortex destroyed as it formed and as it closed (M8-T17: jump points kill)"},
		&"vortex_direction": {"get": func() -> String: return String(host.gate().vortex.direction_name()) if host.gate() != null else "none",
				"doc": "arrival (blue), departure (orange) or none"},
		&"vortex_age_s": {"get": func() -> float: return host.gate().vortex.age_s if host.gate() != null and host.gate().vortex.is_active() else 0.0,
				"unit": "s", "doc": "Sim time since the vortex began to open"},
		&"openings": {"get": func() -> int: return host.gate().vortex.openings if host.gate() != null else 0, "doc": "Openings so far"},
		&"arrived": {"get": func() -> int: return host.gate().arrived if host.gate() != null else 0, "doc": "Ships placed by an arrival"},
		&"departed": {"get": func() -> int: return host.gate().departed if host.gate() != null else 0, "doc": "Ships gone through a departure"},
		&"pending_arrivals": {"get": func() -> int: return host.gate().pending_arrivals() if host.gate() != null else 0,
				"doc": "Ships waiting for the arrival vortex to open"},
		&"departing": {"get": func() -> int: return host.gate().departing() if host.gate() != null else 0,
				"doc": "Ships the gate watches flying in to depart"},
		&"jump": {"get": host.jump.state_name, "doc": "The player's jump: idle, line_up, run_in, flash, away, arriving or clearing"},
		&"jump_state_s": {"get": func() -> float: return host.jump.state_s, "unit": "s", "doc": "Time in the jump's current state"},
		&"jumps_completed": {"get": func() -> int: return host.jump.completed, "doc": "Jumps the player finished"},
		&"jumps_aborted": {"get": func() -> int: return host.jump.aborted, "doc": "Jumps that ended early"},
		&"last_abort": {"get": func() -> String: return host.jump.ended_why if not host.jump.ended_why.is_empty() else "none",
				"doc": "Why the last jump ended early"},
	}), self)


# Holds the cinematic camera on one of `VIEWS` (no letterbox: it is for captures), or ends it with `off`.
func _view(g: Jumpgate, view: StringName) -> ConsoleResult:
	if view == &"off":
		if host.services.camera_rig.is_playing_shot():
			host.services.camera_rig.stop_shot()
		return ConsoleResult.line("gate view off")
	if not VIEWS.has(view):
		return ConsoleResult.failure("gate view <%s>" % "|".join(VIEW_NAMES))
	host.services.world.return_home()  # the camera near the gate: the frame on its rail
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
	host.services.camera_rig.play_shot(made["shot"], _view_pose, host.camera.origin_to_local)
	host.services.letterbox.shown = false
	return ConsoleResult.line("gate view %s" % view)


func _view_pose(actor: String) -> Variant:
	if actor == "vortex" and _view_point != null and is_instance_valid(_view_point):
		return _view_point.global_transform
	if _view_gate != null and is_instance_valid(_view_gate) and actor == "gate:" + _view_gate.display_name:
		return _view_gate.global_transform
	return host.camera.actor_pose(actor)


func run_vortex(args: Dictionary) -> ConsoleResult:
	if host.console_points == null:
		return ConsoleResult.failure("no jump points in this scene")
	match StringName(args[&"action"]):
		&"open":
			var option: String = str(args[&"option"])
			if not DIRECTIONS.has(StringName(option)):
				return ConsoleResult.failure("vortex open <arrival|departure> [radius_m]")
			var radius: float = float(args[&"radius_m"])
			var dir: JumpVortex.Direction = JumpVortex.Direction.ARRIVAL if option == "arrival" else JumpVortex.Direction.DEPARTURE
			var nose: Vector3 = -host.services.ship.global_basis.z
			var at: Vector3 = host.services.ship.global_position + nose * (radius * CONSOLE_POINT_AHEAD + CONSOLE_POINT_MARGIN_M)
			# Its way out points at the player, so the player looks into the mouth.
			var xform := Transform3D(Basis.looking_at(-nose, host.services.ship.global_basis.y), at)
			var fit := VortexFit.new(radius, radius * VortexFit.POINT_DEPTH_RATIO)
			host.console_points.open_with(xform, fit, dir, CONSOLE_HOLD_S)
			return ConsoleResult.line("%s point opening, %.0f m mouth, %.0f m ahead" % [option, radius,
					radius * CONSOLE_POINT_AHEAD + CONSOLE_POINT_MARGIN_M])
		&"close":
			for point: JumpVortex in host.console_points.points():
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
			host.services.camera_rig.play_shot(made["shot"], _view_pose, host.camera.origin_to_local)
			host.services.letterbox.shown = false
			return ConsoleResult.line("viewing a %.0f m point (%s) from %.0f m" % [r, newest.phase_name(), at.length()])
		&"collapse":
			var held: JumpVortex = _newest_held_point()
			if held == null:
				return ConsoleResult.failure("no open point is held by a ship")
			var damageable: Damageable = Damageable.of(held.opener) if is_instance_valid(held.opener) else null
			if damageable == null or damageable.hull.destroyed:
				return ConsoleResult.failure("its opener cannot be destroyed")
			var opener_name: String = held.opener.name
			var inside: int = VortexTransits.attach(host.services.world).bodies_in(held).size()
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
	return ConsoleResult.line("%d stand-alone jump points open (%d opened here)" % [_open_points(), host.console_points.opened])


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
	if host.console_points == null:
		return null
	var newest: JumpVortex = null
	for point: JumpVortex in host.console_points.points():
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
	for pool: JumpPointPool in [host.console_points, host.services.mission.jumps if host.services != null and host.services.mission != null else null,
			host.services.encounter_director.jumps if host.services != null and host.services.encounter_director != null else null,
			host.services.bench.jumps if host.services != null and host.services.bench != null else null]:
		if pool != null and is_instance_valid(pool):
			out.append(pool)
	return out


func _distance_km() -> float:
	if host.gate() == null or host.services == null or host.services.ship == null:
		return -1.0
	return host.services.ship.global_position.distance_to(host.gate().global_position) / 1000.0


# `gate trap [raider|player]`: a ship at rest inside the gate's funnel, where the next opening forms, to test that jump
# points kill: open the vortex (`gate open arrival`) and the ship is destroyed as it forms.
func _trap(g: Jumpgate, who: String) -> ConsoleResult:
	var at: Vector3 = g.vortex.true_frame() * Vector3(0.0, 0.0, TRAP_DEPTH_M)
	if who == "player":
		host.services.ship.reset_to(Transform3D(host.services.ship.global_basis, at))
		return ConsoleResult.line("player %d m deep in %s's funnel: open its vortex to test the kill" % [int(TRAP_DEPTH_M), g.display_name])
	host.services.ensure_free(&"raider_fighter", 1)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle"}, host.services.world.to_universe(at), 1)
	var raider: Combatant = host.services.ships.acquire("TRAPPED", host.services.world.to_universe(at), Basis.IDENTITY, host.services.world.rest_velocity(),
			made["brain"] as PilotBrain, &"raider_fighter")
	if raider == null:
		return ConsoleResult.failure("no raider to spare")
	return ConsoleResult.line("raider %d m deep in %s's funnel: open its vortex to test the kill" % [int(TRAP_DEPTH_M), g.display_name])


func run_gate(args: Dictionary) -> ConsoleResult:
	var action: StringName = StringName(args[&"action"])
	var g: Jumpgate = host.gate()
	if g == null and action != &"status":
		return ConsoleResult.failure("no jumpgate in this scenario")
	match action:
		&"open":
			var option: Variant = args.get(&"option")
			if option == null or not DIRECTIONS.has(StringName(str(option))):
				return ConsoleResult.failure("gate open <arrival|departure>")
			var dir: JumpVortex.Direction = JumpVortex.Direction.ARRIVAL if StringName(str(option)) == &"arrival" \
					else JumpVortex.Direction.DEPARTURE
			if g.is_shut():
				return ConsoleResult.failure("the gate is out of action for %.0f s" % g.out_left_s())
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
				if arrive != "auto" and not host.shots.pool.ids(GateShotPool.ARRIVAL_OPEN).has(arrive) \
						and not host.shots.pool.ids(GateShotPool.ARRIVAL_OUT).has(arrive):
					return ConsoleResult.failure("arrival takes: %s; %s; auto" % [", ".join(host.shots.pool.ids(GateShotPool.ARRIVAL_OPEN)),
							", ".join(host.shots.pool.ids(GateShotPool.ARRIVAL_OUT))])
				host.shots.pinned_arrival = "" if arrive == "auto" else arrive
				return ConsoleResult.line("arrival shot: %s" % (arrive if arrive != "auto" else "picked per jump"))
			if option.begins_with("hold:"):
				var held: String = option.trim_prefix("hold:")
				var order: PackedStringArray = held.split(",", false) if held != "auto" else PackedStringArray()
				var bad: String = host.shots.pin_hold(order)
				if not bad.is_empty():
					return ConsoleResult.failure("%s; auto" % bad)
				return ConsoleResult.line("hold shots: %s" % (", ".join(order) if not order.is_empty() else "the wingmen's order"))
			var names: PackedStringArray = option.split(",", false) if option != "auto" else PackedStringArray()
			if option != "auto" and (names.size() < 2 or names.size() > 3):
				return ConsoleResult.failure("gate shots <approach>,<mouth>[,<entry>]|auto; %s" % host.shots.pin("?", "?"))
			var why: String = host.shots.pin(names[0], names[1], names[2] if names.size() == 3 else "") if names.size() >= 2 \
					else host.shots.pin("", "")
			if not why.is_empty():
				return ConsoleResult.failure(why)
			return ConsoleResult.line("run-in opens with: %s" % (" then ".join(names) if names.size() >= 2 else "picked per jump"))
		&"close":
			g.vortex.close()
			return ConsoleResult.line("vortex closing (%s)" % g.vortex.phase_name())
		&"jump":
			host.services.ship.targeting.select_id(g.targetable.get_instance_id())
			var why: String = host.start_jump(g)
			return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("jump started (%s)" % host.jump.state_name())
		&"cancel":
			if not host.jump.is_active():
				return ConsoleResult.failure("no jump under way")
			host.cancel_jump()
			return ConsoleResult.line("jump cancelled")
		&"target":
			if not host.services.ship.targeting.select_id(g.targetable.get_instance_id()):
				return ConsoleResult.failure("the gate is not in the target list yet")
			return ConsoleResult.line("%s targeted" % g.display_name)
		&"approach":
			var option: String = str(args.get(&"option", ""))
			var approach_m: float = clampf(option.to_float() * 1000.0, 200.0, 100000.0) if option.is_valid_float() else APPROACH_M
			var refused: String = host.services.world.return_home()  # the gate's rail first
			if not refused.is_empty():
				return ConsoleResult.failure("gate approach: " + refused)
			var at: Vector3 = g.global_transform * Vector3(0.0, 0.0, -approach_m)
			var pose := Transform3D(Basis.looking_at(g.global_position - at, g.global_basis.y), at)
			host.services.ship.reset_to(pose)
			NavGoto.bring_wing(host.services, pose, host.services.ship.linear_velocity)  # the wing comes along
			host.services.camera_rig.snap_chase()
			return ConsoleResult.line("player %.1f km in front of %s" % [approach_m / 1000.0, g.display_name])
	if g == null:
		return ConsoleResult.line("no jumpgate in this scenario")
	return ConsoleResult.line("%s %.1f km; vortex %s (%s); jump %s; %d arrived, %d departed" % [g.display_name, _distance_km(),
			g.vortex.phase_name(), g.vortex.direction_name(), host.jump.state_name(), g.arrived, g.departed])
