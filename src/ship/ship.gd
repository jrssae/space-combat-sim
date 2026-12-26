class_name Ship
extends ShipBody
## A flyable ship (architecture §3, §4, §5): a thin adapter between the pure `FlightModel` and Jolt. Every physics
## tick it hands the stored `FlightCommand` and the body-frame state to the model and applies the resulting
## `FlightOutput`: each pod nozzle's force at that nozzle (so pod torque is real `r × F` physics), the RCS force and
## torque at the centre of mass, and `mass * World.environment_accel(position)` (the frame's residual, M6-T04).
##
## The class everyone names. It keeps the per-tick code, the speed reference it reads, the build, the far dot's switch and the
## running lights; the flight body's state and its cold methods are in `ShipBody`, the hull's looks (with what a far dot hides
## and the cockpit screens) in `ShipLooks`, the console in `ShipConsole`.
##
## It never reads `Input`: Main (or later an AI pilot) calls `set_flight_command` / `set_combat_command` every tick
## before this node's `_physics_process` (a parent processes before its children). Held values persist until the
## next command; edges (`toggle_assist`, `target_next`, ...) act only in the first physics tick after they were set,
## so a command that is not refreshed never repeats them.
##
## Built from data in `_ready` (or again on a later `setup`): mass and inertia from the `ShipSpec`; centre of mass, collision
## primitives, gun muzzles and the cockpit eye point from `hardpoints.json`; the meshes by `ShipLooks`. Without hardpoints the
## ship cannot fly and only coasts.
##
## Children: `Hull` (MeshInstance3D: the asset's one shared textured mesh, so every copy instances; it writes its own depth, so
## effects behind the hull are hidden, §7.2; while the cockpit interior is shown it draws the hull's OBJ with the canopy cleared),
## `CockpitInterior` (first person only), `Thrusters` and `Guns` (attach points for M1-T13; `Guns` holds one Marker3D per muzzle),
## `Targeting` (`TargetingController`), `CockpitAnchor` (Marker3D at the hardpoints' `cockpit_camera`), `RunningLights` (M3-T27), and on the
## player's ship `CockpitScreens` (M3-T29).
##
## AI ships are built lean (M4-T11, architecture §17.10, `lean`): no cockpit interior and no cockpit anchor, their collision shapes as
## shape owners of the body instead of a node each, and their plumes and markers as one multimesh each. Once its bounding radius is
## under `settings.far_ship_dot_px` on screen an AI ship is a far dot (`set_far_dot`, M7-T26): its hull, plumes, markers and guns are
## hidden and the world's `FarDots` draws it. The player's ship is built as before.
##
## Rebase-safe: nothing here caches a World position between ticks. Only the player's ship (`console_owner`) registers the
## console and passes the flag on to its `TargetingController`.

## The running lights went on or off (M3-T27).
signal running_lights_changed(on: bool)

const SCENE_PATH: String = "res://src/ship/ship.tscn"
const ASSET_ROOT: String = ShipSpec.ASSET_ROOT
## Share of the gap to this tick's measured turn rate of the lead direction that the smoothed rate closes each tick.
const TRACK_RATE_SMOOTHING: float = 0.35

## True for the ship the player flies: it registers the console providers and commands (set before the ship enters the
## tree). Every other ship leaves the console alone.
var console_owner: bool = false

## Running lights (M3-T27, architecture §7.3): the three markers, the top lamp and any lamps painted on the hull (M10-T97), on at
## spawn. The cabin glow, windows and engine glow stay on either way.
## Visual only: radar and AI contact lists never read it.
var running_lights: bool = true:
	set = set_running_lights

## The paint the textured hull is drawn in (M4-T30b): the wing's livery and this ship's number. Set at spawn by whoever names the
## ship (`set_livery`); until then the player's ship is Alpha 01 and every other ship the plain field grey.
var livery: Livery = null
var _track_prev_dir: Vector3 = Vector3.ZERO
var _track_rate_w: Vector3 = Vector3.ZERO
var _interior_visible: bool = false
# Whether the ship is drawn as a far dot.
var _far_dot: bool = false
var _hull_volumes: Damageable = null  # its hull, for `bounding_radius`
## How often `bounding_radius` had to look its hull up (a readout for the tests).
var hull_lookups: int = 0
# The hull's meshes, livery and cabin lamp.
var _looks: ShipLooks = ShipLooks.new()
## Inside a station (M7-T62: in the docking bay's black void): it flies on, but is unavailable to everyone else, off the radar and
## every target list, out of reach of shots and rams, and never a far dot. The station's traffic sets it; the pool clears it on parking.
var inside_station: bool = false:
	set(value):
		if value == inside_station:
			return
		inside_station = value
		SimCore.set_sheltered(get_instance_id(), value)
		if value:
			set_far_dot(false)  # its hull stays drawn, hidden by the station's walls

## The console's screens (M3-T29): the player's ship only, built once; null on every other ship.
var cockpit_screens: CockpitScreens = null
# What the ship's speed is read against when not the World's rest: the player's reference, set each tick by its
# `FlightReference`; its velocity in the local frame and what it falls with.
var _rest_set: bool = false
var _rest_velocity: Vector3 = Vector3.ZERO
var _rest_accel: Vector3 = Vector3.ZERO


## A ship ready for `World.spawn()`: `world.spawn(Ship.create(spec, world), start_pos, start_basis)`.
static func create(p_spec: ShipSpec, p_world: WorldFrame) -> Ship:
	var ship := (load(SCENE_PATH) as PackedScene).instantiate() as Ship
	ship.setup(p_spec, p_world)
	return ship


## Where a ship type's generated files live.
static func asset_dir(p_spec: ShipSpec) -> String:
	return ASSET_ROOT.path_join(p_spec.asset_id)


func _init() -> void:
	# The world rebases its direct children through this group; `World.spawn` adds it too.
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	_assist_on = bool(Settings.get_value(&"assist_default"))


func _ready() -> void:
	if console_owner:
		batched = false
	_apply_newtonian_body()
	if lean:
		_strip_for_lean()
	targeting.setup(self, console_owner)
	_build()
	if not lean:
		_looks.build_cabin_emitter(self, cockpit_anchor, _hardpoints.nav_lights.get("cabin_color", spec.cabin_lamp_color))
		_apply_cabin_emitter()
	if get_node_or_null(^"LodSwitcher") == null:
		var switcher := LodSwitcher.new()
		switcher.name = "LodSwitcher"
		add_child(switcher)
	set_cockpit_interior_visible(_interior_visible)
	if console_owner:
		ShipConsole.register(self)


func _notification(what: int) -> void:
	# The cabin lamp leaves play with the ship and comes back with it, like the plumes and flashes.
	if what == NOTIFICATION_DISABLED or what == NOTIFICATION_ENABLED:
		_apply_cabin_emitter()


func _exit_tree() -> void:
	release_row_command()
	set_batch_owned(false)
	_leave_batch()
	DebugConsole.registry.unregister_owner(self)
	_looks.remove_cabin_emitter(self)


## Gives the ship its type and its world. Call it before `World.spawn` (the usual order, or use `create`); called
## after `_ready` it rebuilds mass, collision, muzzles and visuals for the new spec.
func setup(p_spec: ShipSpec, p_world: WorldFrame) -> void:
	spec = p_spec
	world = p_world
	if is_node_ready():
		_build()


func _physics_process(delta: float) -> void:
	var frame: int = Engine.get_physics_frames()
	var combat_fresh: bool = _take_combat_edges()
	if _flown_tick == frame:
		# The batch applied this tick's forces before this node ran; only the combat edges are left.
		if combat_fresh:
			targeting.apply(_combat)
		return
	if _native_last:
		# Back on this node's model: it carries on from the assist state the batch held.
		if _model != null and _batch != null:
			_model.assist.pod_yaw_smoothed = _batch.assist_state(self)
		_native_last = false
	_stale_tick = frame  # this node's model flies this tick, so the batch's row is no longer the latest
	if _row_command:
		pull_row_command()
	var b: Basis = global_basis
	var to_body: Basis = b.transposed()
	if _prepared_tick != frame:
		_prepare_command(delta, to_body)

	var env_accel: Vector3 = _environment_accel()
	_applied_force = mass * env_accel
	# Speeds are read against the reference (M6-T08, D67): the brake stops the ship on it, falling as it falls.
	var rest_v: Vector3 = rest_velocity()
	var rest_a: Vector3 = rest_accel()
	var at_rest: bool = rest_v == Vector3.ZERO and rest_a == Vector3.ZERO
	var v_rel: Vector3 = linear_velocity if at_rest else linear_velocity - rest_v
	if _model != null:
		var fuel: FuelTank = get_fuel_tank()
		var env_ff: Vector3 = env_accel if at_rest else env_accel - rest_a
		_output = _model.compute(_flight, to_body * v_rel, to_body * angular_velocity, to_body * env_ff,
				_assist_on and not hulk, delta, batch_drive())
		fuel.draw(_output.mass_flow_kg_s, delta)
		# Inertia grows with speed: the same thrust gives less acceleration the faster the ship goes (SpeedGovernor).
		var gain: float = SpeedGovernor.thrust_gain(v_rel.length(), spec.speed_limit_mps)
		for nozzle: Dictionary in _output.nozzle_forces:
			var force: Vector3 = b * (nozzle["force"] as Vector3) * gain
			var at: Vector3 = nozzle["position"]
			apply_force(force, b * at)  # offset from the body origin, world orientation
			_applied_force += force
		var rcs_force: Vector3 = b * _output.rcs_force_b * gain
		apply_central_force(rcs_force)
		_applied_force += rcs_force
		apply_torque(b * _output.rcs_torque_b)
		if _assist_on and not hulk:
			var net: Vector3 = b * (_output.pod_force_b + _output.rcs_force_b) * gain
			var cap: Vector3 = SpeedGovernor.assist_cap_correction(net, v_rel, spec.assist_speed_max_mps)
			apply_central_force(cap)
			_applied_force += cap
	apply_central_force(mass * env_accel)
	# Hard ceiling: nothing takes the ship past the speed limit against its reference (Q4).
	if spec != null and spec.speed_limit_mps > 0.0 and v_rel.length() > spec.speed_limit_mps:
		linear_velocity = SpeedGovernor.clamp_against(linear_velocity, rest_v, spec.speed_limit_mps)

	if combat_fresh:
		targeting.apply(_combat)


# --- commands ----------------------------------------------------------------------------------------------------


## This tick's flight demand (pilot terms). Held until replaced; `toggle_assist` acts once. The ship overwrites its
## `face_dir_b` every tick with the line of sight to its selected target.
func set_flight_command(cmd: FlightCommand) -> void:
	if _row_command:
		release_row_command()
	_flight = cmd if cmd != null else FlightCommand.new()
	_flight_fresh = true


## This tick's combat demand. `fire` is held until replaced; the edges act once (targeting here, weapons in M1-T13).
func set_combat_command(cmd: CombatCommand) -> void:
	_combat = cmd if cmd != null else CombatCommand.new()
	_combat_fresh = true
	if _row_command and _batch != null and is_instance_valid(_batch):
		_batch.mark_gather(self)  # its edges land in a gather


## The combat command of the current tick, edges cleared once they have been seen. Weapons (M1-T13) read it in their
## own `_physics_process`, which runs after the ship's.
func get_combat_command() -> CombatCommand:
	return _combat


## Makes the ship a drifting hulk (M4-T21): its command cleared (and its row command released), no assist from now on.
func set_hulk(on: bool) -> void:
	if on == hulk:
		return
	hulk = on
	if on:
		set_flight_command(FlightCommand.new())
	if _batch != null and is_instance_valid(_batch):
		_batch.flags_changed(self)


## Switches the running lights.
func set_running_lights(on: bool) -> void:
	if on == running_lights:
		return
	running_lights = on
	var lights := get_node_or_null(^"RunningLights") as RunningLights
	if lights != null:
		lights.apply()
	TierDirector.relight(self)
	running_lights_changed.emit(on)


# --- the body it flies --------------------------------------------------------------------------------------------


## The body in the world this ship is flown as: itself, or the capital a `FlownCapital` rides. Contacts, credit and rows know the
## player's ship by it.
func flown_body() -> RigidBody3D:
	return self


## How far its hull reaches ahead of its origin beyond a fighter's, m: what is placed ahead of the player starts from there.
func bow_reach_m() -> float:
	return 0.0


## The bodies its hull is made of, for a query or a pass that must leave them out.
func own_bodies() -> Array[PhysicsBody3D]:
	return [self]


## Out of sight and out of play, where it stands, while a jump carries it (`away`), and back.
func set_away(away: bool) -> void:
	visible = not away


## Whether there is a first-person view: not in a capital.
func has_cockpit() -> bool:
	return true


## How far ahead of the hull the chase camera looks, m.
func chase_look_ahead_m() -> float:
	return CameraRig.LOOK_AHEAD_M


## How far behind the hull the chase camera stands, m, so that it looks as large as any other (`ChasePlaces`); 0 for a hull not in
## its file.
func chase_distance_m() -> float:
	return ChasePlaces.distance_m(spec.asset_id) if spec != null else 0.0


## The hull's box the chase camera keeps its distance from when `chase_distance_m` does not say (`CameraRig.fit_hull`); empty in a
## small ship, whose own chase place serves then, but for one its spec calls too wide for it.
func chase_outline() -> AABB:
	return ChaseCameraMath.outline(MeshAssets.read_manifest(spec.asset_id)) if spec != null and spec.chase_by_outline else AABB()


# --- state -------------------------------------------------------------------------------------------------------


## Nose direction, World frame (`-basis.z`).
func forward() -> Vector3:
	return -global_basis.z


## Linear velocity in body axes (+X right, +Y up, -Z forward), m/s.
func body_velocity() -> Vector3:
	return global_basis.transposed() * linear_velocity


## Angular velocity in body axes, rad/s: +X pitches the nose up, +Y yaws it left, +Z rolls left.
func body_angular_velocity() -> Vector3:
	return global_basis.transposed() * angular_velocity


## Reads this ship's speed against `velocity` (local frame) from now on, `accel` being what that reference falls with: the
## player's `FlightReference` sets it each tick. The brake, the assist's safe speed, the thrust fade and the ceiling all read
## the speed against it.
func set_reference_rest(velocity: Vector3, accel: Vector3) -> void:
	_rest_set = true
	_rest_velocity = velocity
	_rest_accel = accel
	if _batch != null and is_instance_valid(_batch):
		_batch.set_rest(self, velocity, accel)


## Back to the World's rest: the speed is read against the World's anchor.
func clear_reference_rest() -> void:
	if not _rest_set:
		return
	_rest_set = false
	_rest_velocity = Vector3.ZERO
	_rest_accel = Vector3.ZERO
	if _batch != null and is_instance_valid(_batch):
		_batch.clear_rest(self)


## Whether the ship reads its speed against a reference of its own (`set_reference_rest`).
func has_reference_rest() -> bool:
	return _rest_set


## The velocity this ship's speed is read against, local frame: its reference's, else the World's anchor's.
func rest_velocity() -> Vector3:
	if _rest_set:
		return _rest_velocity
	return world.rest_velocity() if world != null and is_instance_valid(world) else Vector3.ZERO


## What the reference falls with, local frame (the brake's feed-forward beside the pull).
func rest_accel() -> Vector3:
	if _rest_set:
		return _rest_accel
	return world.rest_accel() if world != null and is_instance_valid(world) else Vector3.ZERO


## The ship's speed against what it reads its speed against, m/s.
func speed_against_rest() -> float:
	return (linear_velocity - rest_velocity()).length()


## The flight batch's gather for this tick (M4-T10): the assist edge, the brake's facing and the auto-track's lead (as
## `_physics_process` would), the command packed at `row`, and the marks that tell `_physics_process` the batch flies this tick.
func batch_gather(batch: FlightBatch, row: int, frame: int, delta: float, fuel_unlimited: bool,
		scalars: PackedFloat64Array, vectors: PackedVector3Array, flags: PackedByteArray) -> void:
	if _batch_owned and _take_combat_edges():
		targeting.apply(_combat)  # this node's tick is off (M4-T35): the edges land here, before the World's rebase at 0
	_prepare_command(delta, global_basis.transposed())
	_fuel.unlimited = fuel_unlimited
	# The core adds the frame's residual itself (M6-T04, M6-T07): nothing else pulls, so the environment is packed as zero.
	FlightBatch.pack_command(_flight, Vector3.ZERO, _assist_on and not hulk, batch_drive(), scalars, vectors, flags, row)
	if not _native_last:
		# Onto the batch: it carries on from the assist state this node's model held.
		if _model != null:
			batch.set_assist_state(self, _model.assist.pod_yaw_smoothed)
		_native_last = true
	_batch = batch
	_flown_tick = frame
	_output_tick = -1


## The camera rig's interior callback: the cockpit interior is drawn in first person only.
func set_cockpit_interior_visible(shown: bool) -> void:
	_interior_visible = shown and cockpit_interior != null
	if is_node_ready():
		if cockpit_interior != null:
			cockpit_interior.visible = _interior_visible
		_apply_hull_visuals()
		_apply_cabin_emitter()
		if cockpit_screens != null:
			cockpit_screens.set_shown(shown)


func is_cockpit_interior_visible() -> bool:
	return _interior_visible


# The hull for what the camera sees (`ShipLooks.apply_hull_visuals`).
func _apply_hull_visuals() -> void:
	if not is_node_ready():
		return
	_looks.apply_hull_visuals(hull, _interior_visible, _far_dot)
	if not running_lights:
		RunningLights.dress_hull(self)  # the hull was just drawn as built


# The cabin lamp competes for a slot only in the cockpit camera; a disabled ship (the player dead, a parked ship) gives none.
func _apply_cabin_emitter() -> void:
	_looks.apply_cabin_emitter(self, _interior_visible and process_mode != Node.PROCESS_MODE_DISABLED)


## The hull's textured mesh as loaded (null before the assets are generated).
func hull_mesh() -> Mesh:
	return _looks.hull_mesh


## The mesh the ship is drawn as in the low-attention tier: its far mesh when its asset has one, else its hull (`ShipLooks.tier_mesh`).
func tier_mesh() -> Mesh:
	return _looks.tier_mesh()


## Its far mesh's manifest entry, which says where it takes over from the hull; empty for a hull with none.
func far_lod() -> Dictionary:
	return _looks.far_lod


## Paints the hull in `p_livery` (its wing's colours and pattern and its number); null gives back the plain livery, or none for a
## hull without a livery table.
func set_livery(p_livery: Livery) -> void:
	livery = _looks.set_livery(spec, p_livery, hull)


## Paints the hull's accent in this ship's own colour (`ShipLooks.apply_band_livery`).
func apply_band_livery() -> void:
	_looks.apply_band_livery(hull, spec, display_name())


## Draws the ship as a far dot (M4-T11): its hull, plumes, markers, guns and turrets hidden, and a point in the world's `FarDots`
## instead; off shows them again. Its `LodSwitcher` decides from the camera's distance.
func set_far_dot(on: bool) -> void:
	if on == _far_dot:
		return
	_far_dot = on
	ShipLooks.apply_far_interpolation(self, on)
	_apply_hull_visuals()
	ShipLooks.show_far_dot(self, world, on)


## Whether the ship is drawn as a far dot now.
func is_far_dot() -> bool:
	return _far_dot


## The radius of a sphere that holds the hull, m (its hit volumes' bound, 10 m before the hull is built).
func bounding_radius() -> float:
	# The hull is looked up once; the radius is read off it each time, so it follows every change of the hit volumes.
	if not is_instance_valid(_hull_volumes) or _hull_volumes.get_parent() != self:
		_hull_volumes = Damageable.of(self)
		hull_lookups += 1
	return _hull_volumes.bounding_radius if _hull_volumes != null and _hull_volumes.bounding_radius > 0.0 else 10.0


## The name other ships read on this one's targeting marker.
func display_name() -> String:
	var marker := get_node_or_null(^"Targetable") as Targetable
	return marker.display_name if marker != null else String(name)


# --- build -------------------------------------------------------------------------------------------------------


func _build() -> void:
	_clear_built()
	if spec == null:
		push_warning("Ship: no ShipSpec; the ship cannot fly")
		_hardpoints = Hardpoints.new()
		_layout = ThrusterLayout.new()
		_model = null
		_flown_spec = null
		_output = FlightOutput.new()
		_fuel = FuelTank.new()
		return
	mass = spec.mass
	inertia = spec.inertia
	_fuel = FuelTank.new(spec.fuel_capacity_kg)
	_hardpoints = Hardpoints.load_file(spec.hardpoints_path())
	_layout = _hardpoints.thruster_layout()
	_model = null
	if not _hardpoints.valid:
		push_warning("Ship: %s; the ship cannot fly" % _hardpoints.error)
	elif not _layout.valid:
		push_warning("Ship: %s; the ship cannot fly" % _layout.error)
	else:
		_model = FlightModel.new(spec, _layout)
	_fly_by(spec, true)
	if _hardpoints.valid:
		center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		center_of_mass = _hardpoints.center_of_mass
		if cockpit_anchor != null:
			cockpit_anchor.transform = _hardpoints.cockpit_camera
		_looks.place_cabin_emitter(cockpit_anchor, _hardpoints.nav_lights.get("cabin_color", spec.cabin_lamp_color))
		_hit_volumes.build(self, _hardpoints, lean)
		_build_muzzles()
	livery = _looks.load_visuals(spec, hull, cockpit_interior, livery, console_owner, display_name())
	CapitalShadows.dress_craft(self)
	_apply_hull_visuals()
	_build_running_lights()
	if console_owner:
		cockpit_screens = _looks.build_cockpit_screens(self, cockpit_screens, _hardpoints, cockpit_interior, spec.asset_id,
				_interior_visible)
	_output = _idle_output()
	_output_tick = -1
	_join_batch()


# One node with three markers per ship, built once: a rebuild only places them again.
func _build_running_lights() -> void:
	var lights := get_node_or_null(^"RunningLights") as RunningLights
	if lights == null:
		lights = RunningLights.new()
		lights.name = "RunningLights"
		lights.instanced = lean
		add_child(lights)
	lights.setup(self)


# A combat command that was not refreshed since the last tick keeps `fire` and `fire_held` but loses its edges. Returns whether this
# tick's command is new.
func _take_combat_edges() -> bool:
	var fresh: bool = _combat_fresh
	_combat_fresh = false
	if not fresh and (_combat.fire_pressed or _combat.fire_tapped or _combat.weapon_next or _combat.target_next or _combat.target_ahead or _combat.subsystem_next):
		var held := CombatCommand.new()
		held.fire = _combat.fire
		held.fire_held = _combat.fire_held
		_combat = held
	return fresh


# Fills `track_dir_b` (the lead point of the selected target) and `track_rate_b` (how fast that direction is turning, from the
# change since the last tick, lightly smoothed) while auto-track is on.
func _update_tracking(delta: float, to_body: Basis) -> void:
	var offset: Vector3 = _lead_offset() if _flight.autotrack else Vector3.ZERO
	if offset.is_zero_approx() or delta <= 0.0:
		_flight.track_dir_b = Vector3.ZERO
		_flight.track_rate_b = Vector3.ZERO
		_track_prev_dir = Vector3.ZERO
		_track_rate_w = Vector3.ZERO
		return
	var dir: Vector3 = offset.normalized()
	if not _track_prev_dir.is_zero_approx():
		# Small-angle rotation vector between the two directions, per second.
		_track_rate_w = _track_rate_w.lerp(_track_prev_dir.cross(dir) / delta, TRACK_RATE_SMOOTHING)
	_track_prev_dir = dir
	_flight.track_dir_b = to_body * offset
	_flight.track_rate_b = to_body * _track_rate_w


# World-frame offset from the ship to the lead point of the selected target (the same solution as the HUD's lead reticle:
# where a bolt fired now meets it), or to the target itself when there is no intercept in range. Zero without a target or a lock
# on a stealthy one.
func _lead_offset() -> Vector3:
	var readout: TargetReadout = targeting.selected_readout()
	if readout == null or spec == null or not readout.is_locked():
		return Vector3.ZERO
	var weapon: WeaponSpec = spec.weapon if spec.weapon != null else WeaponSpec.new()
	var muzzle_centre: Vector3 = global_position
	if not _muzzles.is_empty():
		muzzle_centre = Vector3.ZERO
		for muzzle: Node3D in _muzzles:
			muzzle_centre += muzzle.global_position
		muzzle_centre /= float(_muzzles.size())
	elif not _hardpoints.muzzles.is_empty():
		muzzle_centre = Vector3.ZERO
		var xf: Transform3D = global_transform
		for entry: Dictionary in _hardpoints.muzzles:
			muzzle_centre += xf * (entry["transform"] as Transform3D).origin  # a marker's global position, without the marker
		muzzle_centre /= float(_hardpoints.muzzles.size())
	var lead: Dictionary = InterceptMath.solve(muzzle_centre, linear_velocity, readout.aim_position(), readout.velocity,
			weapon.aim_speed_mps(), weapon.aim_lifetime_s())
	return (lead["lead_point"] as Vector3) - global_position


func _environment_accel() -> Vector3:
	if world == null or not is_instance_valid(world):
		return Vector3.ZERO
	return world.environment_accel(position)


# The command as the model reads it this tick, on either path: the assist edge taken, the brake's facing and the auto-track's
# lead written in the body frame `to_body`. Once per tick, whichever path calls first.
func _prepare_command(delta: float, to_body: Basis) -> void:
	if _flight_fresh and _flight.toggle_assist:
		set_assist(not _assist_on)
	_flight_fresh = false
	if _model != null:
		_flight.face_dir_b = to_body * targeting.selected_offset()  # what the brake faces (§5.5); zero = no target
		_update_tracking(delta, to_body)
	_prepared_tick = Engine.get_physics_frames()
