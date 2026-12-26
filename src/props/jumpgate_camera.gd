class_name JumpgateCamera
extends RefCounted
## The player's gate jump as seen by the camera: the run-in, hold and arrival takes (`GateShotDirector`) and the key light that
## follows the ships through them. Scene glue for `JumpgateHost`, which drives it from its own tick so the order of a jump's
## steps stays in one place.

## The way out's takes start this long before the ship comes out of the ring (the reviewer: catch the core's white burst).
const SHOT_LEAD_S: float = 0.2
## A capital's run-in is filmed for its last this many seconds.
const HULL_SHOTS_S: float = 16.0
## A wingman this close in time to the mouth is entering: the hold frames it beside the last, from well off (Q161).
const HOLD_ENTERING_S: float = 2.2
## The mains of the wingmen a hold take watches glow at least this much (0..1) while they coast in.
const HOLD_ENGINE_GLOW: float = 0.7
## Within this of the mouth the next wingman and the ones behind it are framed together.
const HOLD_PAIR_M: float = 400.0
## A take watching a wingman stops following it this deep in the funnel and holds there, so its ring flash reads as a disc.
const HOLD_FOLLOW_DEPTH_M: float = 300.0

var services: GameServices = null
## The gate the jump goes through (the host keeps it current).
var jump_gate: Jumpgate = null
## When the run-in expects the ship at the mouth, s after its start; -1 before the first.
var run_in_eta_s: float = -1.0
## When the run-in's shots, started on its final run, expected the ship at the mouth, s after; the takes are cut from it.
var shot_eta_s: float = -1.0
## The jump's camera takes: short, picked from the pools per jump, cut on the predicted arrival.
var shots: GateShotDirector = GateShotDirector.new()
## The run-in waits for its final run before its shots start.
var run_shots_due: bool = false
## Where the gate's arrival places the player's ship (the host's `arrival_pose`).
var arrival_pose: Callable = Callable()

var _jump: GateJump = null
var _wing_jump: GateWingJump = null
var _capability: Callable = Callable()  # the player's ship thrust and braking (the host's `ship_capability`)
var _key_light: CinematicKeyLight = CinematicKeyLight.new()
## The hold's wingmen carry the key light too while a take watches them (the reviewer: they read as silhouettes otherwise).
var _wing_lights: Array[CinematicKeyLight] = [CinematicKeyLight.new(_wing_light_settings()),
		CinematicKeyLight.new(_wing_light_settings())]
var _player_pose: Variant = null  # the player's pose while last in sight, for the shots
var _watched: Combatant = null  # the wingman the hold's take watches
var _watched_pose: Variant = null
var _glowing: Array[Node3D] = []  # the wingmen whose mains glow for the hold's take
var _watched_last: Combatant = null  # and the last of them, for a take framing them all
var _watched_last_pose: Variant = null


func _init(jump: GateJump, wing_jump: GateWingJump, capability: Callable) -> void:
	_jump = jump
	_wing_jump = wing_jump
	_capability = capability


## Points the takes at this scene's poses; `services` is set first.
func wire() -> void:
	# A cut never lands on nearly the angle on screen: the takes are placed against the view.
	shots.actor_pose = actor_pose
	shots.origin_to_local = origin_to_local
	shots.camera_now = func() -> Variant:
		var rig: CameraRig = services.camera_rig if services != null else null
		# The free autopilot camera counts too; the pilot's camera in free flight is exempt.
		return rig.view_before_cut(services.autopilot_look_point() != null) if rig != null else null


## Cuts every tie to the scene when the host leaves the tree: the takes hold Callables bound to this camera, so without it the
## camera and the old battle's services would keep each other alive.
func release() -> void:
	services = null
	shots = GateShotDirector.new()


## Sizes the takes that ride with the player's ship to its hull: a capital fills them as a fighter does.
func fit_shots() -> void:
	var ship: Ship = services.ship
	shots.pool.player_scale = maxf(ship.bounding_radius() / GateShotPool.CAPITAL_SHOT_RADIUS_M, 1.0) if ship.flown_body() != ship else 1.0


func _ship_capability() -> ShipCapability:
	return _capability.call()


# The run-in's shots start once the ship is on its straight final run, from the pilot's free look; a run that never
# straightens still gets its mouth takes.
func start_run_shots() -> void:
	if not run_shots_due or _jump.state != GateJump.State.RUN_IN:
		return
	var ship: Ship = services.ship
	var to_gate: Basis = jump_gate.global_basis.inverse()
	var velocity: Vector3 = to_gate * (ship.linear_velocity - services.world.anchored_velocity())
	var eta: float = predicted_arrival_s()
	if not GateAutopilot.on_final_run(jump_gate.local_of(ship.global_position), velocity, to_gate * GateFacing.jump_axis(ship.flown_body()),
			ship.angular_velocity.length(), jump_gate.departure_point, jump_gate.departure_forward) and eta > shots.pool.cut_lead_s:
		return
	if ship.flown_body() != ship and eta > HULL_SHOTS_S:
		return  # a capital's run takes up to a minute: the shots film its end
	run_shots_due = false
	shot_eta_s = eta
	shots.begin(shot_context(eta), play)


## Ends the jump's camera takes now, the ones still to come included: the one call a skip or an abort makes.
func stop_shots() -> void:
	shots.stop(func() -> void:
		if services.camera_rig.is_playing_shot():
			services.camera_rig.stop_shot())


# The cinematic key light on the player's ship: on during the gate's shots only.
func set_key_light(on: bool) -> void:
	if not on:
		_key_light.detach()
		return
	var to_sun: Vector3 = services.space_environment.key_star.global_basis.z if services.space_environment != null else Vector3.ZERO
	if services.ship.flown_body() == services.ship:  # it lights a fighter's hull, lost on a capital's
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
func aim_wing_lights() -> void:
	var camera: Camera3D = services.camera_rig.cinematic_camera
	for light: CinematicKeyLight in _wing_lights:
		var ship: Node3D = light.subject()
		if ship != null and camera != null:
			light.update((camera.global_position - ship.global_position).normalized() + Vector3.UP * 0.3)


# The wingmen a hold take watches are lit (none: off): the key light, and their mains glowing while they coast in, so they
# read against the bright funnel.
func light_wingmen(members: Array) -> void:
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
	aim_wing_lights()


static func _set_glow(ship: Node3D, floor_level: float) -> void:
	var plumes: ThrusterVisuals = ThrusterVisuals.of(ship)
	if plumes != null:
		plumes.main_glow_floor = floor_level


func play(shot: CinematicShot) -> void:
	if shot != null and String(shot.id).begins_with("gate_%s_" % GateShotPool.HOLD):
		_watched = _wing_jump.lead()  # each hold take watches the wingman nearest the mouth at its cut
		_watched_pose = null
		_watched_last = _wing_jump.last()
		_watched_last_pose = null
		light_wingmen([_watched, _watched_last])
	if shot != null:
		services.camera_rig.play_shot(shot, actor_pose, origin_to_local)


# What the run-in's takes read: the gate, the ship's run-in as predicted, and what a camera must keep clear of.
func shot_context(arrival_s: float) -> Dictionary:
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	var mouth: Vector3 = jump_gate.global_transform * Vector3(0.0, 0.0, jump_gate.fit.mouth_z_m)
	var open_in: float = jump_gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	var activates_in: float = open_in - GateShotForming.departure_opening_s()  # already activating: when it began (< 0)
	if not jump_gate.vortex.is_active():
		open_in = GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S
		activates_in = INF  # asked for just in time as the run-in nears the mouth
	return {
		"gate": jump_gate, "ship": services.ship, "axis": axis, "arrival_s": arrival_s, "gate_actor": _gate_key(),
		"to_plane_m": (mouth - services.ship.global_position).dot(axis), "open_in_s": open_in, "capability": _ship_capability(),
		"speed_mps": (services.ship.linear_velocity - services.world.anchored_velocity()).dot(axis),
		"space": services.world.get_world_3d().direct_space_state,
		"planet": services.flight_reference.body_near(jump_gate.global_position) if services.flight_reference != null else null,
		"seed_extra": roundi(SimClock.now() * 10.0), "start_pose": services.ship.global_transform, "activates_in_s": activates_in,
	}


# What the way back's takes read: where the gate places the ship, how it comes out, its hull and the sun, and what a camera keeps clear of.
func arrival_context() -> Dictionary:
	var body: RigidBody3D = services.ship.flown_body()
	return {
		"gate": jump_gate, "ship": services.ship, "gate_actor": _gate_key(),
		"arrival_pose": arrival_pose.call(), "clear_m": jump_gate.vortex.fit.depth_m + _half_length_m(),
		"slowed_pose": slowed_pose(),
		"half_m": (body as CapitalShip).half_extents() if body is CapitalShip else Vector3.ONE * services.ship.bounding_radius(),
		"to_sun": services.space_environment.key_star.global_basis.z if services.space_environment != null else Vector3.ZERO,
		"space": services.world.get_world_3d().direct_space_state,
		"planet": services.flight_reference.body_near(jump_gate.global_position) if services.flight_reference != null else null,
		"seed_extra": roundi(SimClock.now() * 10.0),
	}


# Where the player's ship has slowed down after it came out of the gate: normal space takes its speed from the mouth on.
func slowed_pose() -> Transform3D:
	var frame: Transform3D = jump_gate.vortex.true_frame()
	return frame * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -_half_length_m() - JumpPassageRules.slow_m()))


func _half_length_m() -> float:
	return _jump.clear_m - GateJump.CLEAR_M


# When the run-in starting now brings the ship to the mouth: from its distance to the mouth's plane and its speed along the axis,
# paced as the run-in flies, no sooner than the vortex can open (from closed: the arms' activation, the flash and the unfolding).
func predicted_arrival_s() -> float:
	var axis: Vector3 = (jump_gate.global_basis * jump_gate.departure_forward).normalized()
	var mouth: Vector3 = jump_gate.global_transform * Vector3(0.0, 0.0, jump_gate.fit.mouth_z_m)
	var to_plane: float = (mouth - services.ship.global_position).dot(axis)
	var open_in: float = jump_gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE)
	if not is_finite(open_in):
		# Shut, or another opening running (an arrival that has the gate): a fresh one follows once that is over.
		var v: JumpVortex = jump_gate.vortex
		var busy_s: float = maxf(v.timing.done_at_s() - v.age_s, 0.0) if v.is_active() else 0.0
		open_in = busy_s + GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S
	var speed: float = (services.ship.linear_velocity - services.world.anchored_velocity()).dot(axis)
	return GateAutopilot.predicted_arrival_s(to_plane, open_in, speed, _ship_capability())


# What the hold's takes read: the gate, the follower the camera watches and what a camera must keep clear of.
func hold_context() -> Dictionary:
	var lead: Combatant = _wing_jump.lead()
	return {
		"gate": jump_gate, "ship": lead.ship if lead != null else services.ship, "gate_actor": _gate_key(),
		"lead_pose": lead.ship.global_transform if lead != null else jump_gate.vortex.true_frame(),
		"hold_order": _hold_order,
		"lead_pose_now": func() -> Transform3D:
			var now: Combatant = _wing_jump.lead()
			return now.ship.global_transform if now != null else jump_gate.vortex.true_frame(),
		"lead_key_now": func() -> String:
			var now: Combatant = _wing_jump.lead()
			return now.display_name if now != null else "",
		"hold_left_s": hold_left_s,
		"last_pose_now": func() -> Transform3D:
			var last: Combatant = _wing_jump.last()
			return last.ship.global_transform if last != null else jump_gate.vortex.true_frame(),
		"space": services.world.get_world_3d().direct_space_state,
		"planet": services.flight_reference.body_near(jump_gate.global_position) if services.flight_reference != null else null,
		"seed_extra": roundi(SimClock.now() * 10.0),
	}


## Seconds until the hold's last wingman is through the ring: one still outside flies to the mouth at its closing speed, then the
## gate swallows it in the group's `GateJump.SWALLOW_S` (the wing asks with the player's swallow, not the AI's
## `Jumpgate.AI_SWALLOW_S`); one in the funnel has the rest of it. INF while one outside is not closing.
func hold_left_s() -> float:
	var frame: Transform3D = jump_gate.vortex.true_frame()
	var axis: Vector3 = frame.basis.z.normalized()
	var left: float = 0.0
	for member: Combatant in _wing_jump.pending():
		var depth: float = (frame.affine_inverse() * member.ship.global_position).z
		if depth >= 0.0:
			left = maxf(left, GateJump.SWALLOW_S * (1.0 - minf(depth / maxf(jump_gate.vortex.fit.depth_m, 1.0), 1.0)))
			continue
		var closing: float = (member.ship.linear_velocity - services.world.rest_velocity()).dot(axis)
		if closing <= 1.0:
			return INF
		left = maxf(left, -depth / closing + GateJump.SWALLOW_S)
	return left


# The hold's takes in the order they suit now: the hold opens on a short insert outside the gate when that is a new angle from
# the mouth's last take (Q154), else beside the pair; then it frames the wingmen by how far the next one has to go, always from
# well off (Q161).
func _hold_order() -> PackedStringArray:
	var lead: Combatant = _wing_jump.lead()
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
	if (eta <= HOLD_ENTERING_S and previous != "exterior") or distance <= HOLD_PAIR_M:
		return PackedStringArray(["beside_pair", "long_lens"])
	if distance <= 1000.0:
		return PackedStringArray(["long_lens", "beside_pair"])
	return PackedStringArray(["wing_trail", "long_lens"])


func _gate_key() -> String:
	return "gate:" + jump_gate.display_name


func actor_pose(actor: String) -> Variant:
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
	if jump_gate != null and is_instance_valid(jump_gate):
		if actor == _gate_key():
			return jump_gate.global_transform
		if actor == GateShotPool.SLOWED_ACTOR:
			return slowed_pose()
	return null


func origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return services.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], services.world.origin.system_id))
