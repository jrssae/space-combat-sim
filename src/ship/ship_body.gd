class_name ShipBody
extends RigidBody3D
## The flight body under every `Ship` (architecture §3, §4, §5): the state the flight paths read each tick and the cold methods
## that change it. `Ship` (the class everyone names) extends it and keeps the per-tick code (`_physics_process`, `batch_gather`,
## the command's preparation), the build, the looks and the console. A field or method belongs here when the flight batch, the
## rows or the hit volumes read or change it (the volumes' shapes are built by `ShipHitVolumes`); nothing here calls a `Ship`
## method.
##
## Reaction mass: every tick the flow the model reports is drawn from a `FuelTank` (sized by `ShipSpec.fuel_capacity_kg`,
## never drawn down while `settings.fuel_unlimited` is on), and when the tank is empty the model is told to cut all thrust.
##
## Contacts: Jolt keeps up to `CONTACTS_REPORTED` contact points (`contact_monitor` is off: the ram phase reads them from the
## physics server by body RID), and the ship keeps the World-frame sum of the forces it applied on its last tick
## (`applied_force`), so the `RamResolver` can tell the velocity change a collision caused from what the ship's own thrust did.
##
## The flight batch (§17.9): every ship but the player's is `batched`, so `FlightBatch` (under `World`, priority -1) runs its
## model, governor and force application in one native call per tick for all of them; the ship's `_physics_process` then only
## takes the command edges and leaves the forces to the batch. The player's ship and a ship whose `batched` is off fly the
## GDScript path. On the batched path `get_flight_output()` fills its `FlightOutput` from the batch's row on demand (levels, RCS
## shares, forces, flags; the per-nozzle `nozzle_forces` stay empty) and `applied_force()` reads the batch's sum.
##
## Commands from the core's rows: a native AI pilot's command is written into the core and the flight batch flies it from
## there (`use_row_command`), so the driver does not hand the ship a command every think. Any command set from GDScript
## (`set_flight_command`) takes the ship back; a ship on its own model reads the row's command into `_flight`.

## Assist was switched on or off (by `set_assist`, the console, or a `toggle_assist` edge).
signal assist_toggled(on: bool)

## Used when the hardpoints are missing (the chase camera still needs somewhere to sit); matches §8.
const DEFAULT_CHASE_OFFSET: Vector3 = Vector3(0.0, 2.5, 9.0)
## Contact points Jolt reports per tick: a few, enough for two or three bodies touching at once (`RamResolver`).
const CONTACTS_REPORTED: int = 8

## Ship type: mass, inertia, thrust, rates, gains and the asset id. The scene sets the Starfury; `setup` replaces it.
@export var spec: ShipSpec

## The frame the ship flies in: environment acceleration and the universe position (console). May be null (then the
## environment is empty and `universe_position` reads none).
var world: WorldFrame = null

## Flight assist (§5.5). Starts from `Settings.assist_default`; assigning it is `set_assist`.
var assist_on: bool:
	get = get_assist, set = set_assist

## AI ships: flight assist is always on, and nothing can switch it off (the toggle edge and `set_assist(false)` are
## ignored). Assigning true switches it on.
var force_assist: bool = false:
	set(value):
		force_assist = value
		if value:
			set_assist(true)

## Built lean: the AI ship's set of nodes, see `Ship`'s notes. Set before the ship enters the tree (`ShipAssembly` does it for
## AI ships); the player's ship never is.
var lean: bool = false

var _assist_on: bool = true
## Whether this ship flies in the native flight batch when it can: on for every ship but the player's, whose `_ready`
## switches it off. Changing it joins or leaves the batch at once.
var batched: bool = true:
	set(value):
		batched = value
		if is_inside_tree():
			if value:
				_join_batch()
			else:
				_leave_batch()
var _hardpoints: Hardpoints = Hardpoints.new()
var _layout: ThrusterLayout = ThrusterLayout.new()
var _model: FlightModel = null
# What the ship flies by: `spec`, or its copy with the load aboard (`set_load`); and what it can do so loaded, once asked for.
var _flown_spec: ShipSpec = null
var _able: ShipCapability = null
var _output: FlightOutput = FlightOutput.new()
var _fuel: FuelTank = FuelTank.new()
var _flight: FlightCommand = FlightCommand.new()
var _flight_fresh: bool = false
var _combat: CombatCommand = CombatCommand.new()
var _combat_fresh: bool = false
var _muzzles: Array[Node3D] = []
## The cargo boxes that are off the hull, by name (`CargoHull` sets them); a hull as built has them all.
var boxes_off := PackedStringArray()
# The hit volumes' shapes in Jolt.
var _hit_volumes: ShipHitVolumes = ShipHitVolumes.new()
var _applied_force: Vector3 = Vector3.ZERO
## The ship's slot in its flight batch's native step (-1 for none); the batch sets it.
var batch_slot: int = -1
# The batch this ship joined, the physics frame its last batch row went stale in (the ship flew itself, or it was teleported),
# whether the last path flown was the batch's (the assist state follows a change of path), and the batch tick `_output` was
# last filled from.
var _batch: FlightBatch = null
var _stale_tick: int = -1
var _native_last: bool = false
var _output_tick: int = -1
# The physics frame the batch applied this ship's forces in (so the ship never applies them again that tick), and the frame
# `_prepare_command` last ran in (so a fallback after a refused step never prepares the command twice).
var _flown_tick: int = -1
var _prepared_tick: int = -1
# The ship flies its command from the core's row.
var _row_command: bool = false
## A disabled hulk: its assist is off for good; `set_hulk` clears its command and the tier director takes its pilot, so it
## coasts on its last motion until something commands it again. The pool clears it on reuse.
var hulk: bool = false
## Its main engines are shot out (`CraftParts`), whoever flies it: it has its retros and its RCS left, and its crew brakes it with them.
var adrift: bool = false
## Held in a Cobra bay's launch clamp: the clamp, not the ship, moves it, so its plumes, RCS puffs and engine sounds stay cold
## whatever its flight model asks for (`get_flight_output` reports idle). The launch clears it at the ejection.
var clamped: bool = false:
	set(value):
		clamped = value
		if value:
			_clamped_output = _idle_output()  # sized for the nozzles, every level zero
var _clamped_output: FlightOutput = FlightOutput.new()
## A mission watches this ship: it stays out of the low-attention tier, so the mission sees where it is and that it lives.
## The pool clears it on parking.
var tier_exempt: bool = false
# The flight batch flies this ship and owns its tick: the ship's `_physics_process` is off until the batch gives it back.
var _batch_owned: bool = false

@onready var hull: MeshInstance3D = $Hull
@onready var cockpit_interior: MeshInstance3D = $CockpitInterior
@onready var thrusters: Node3D = $Thrusters
@onready var guns: Node3D = $Guns
@onready var targeting: TargetingController = $Targeting
@onready var cockpit_anchor: Marker3D = $CockpitAnchor


# --- rows and assist -----------------------------------------------------------------------------------------------


## From now on the ship flies the command its native pilot keeps in the core's row: the driver calls it once, right after
## handing the ship that pilot's first command.
func use_row_command() -> void:
	_row_command = true
	if _batch != null and is_instance_valid(_batch):
		_batch.set_row_flight(self, true)
		if _combat_fresh or _flight_fresh:
			_batch.mark_gather(self)  # the hand-over's commands land through one gather


## Whether the ship flies its command from the core's row.
func is_row_commanded() -> bool:
	return _row_command


## Clears the row flag and leaves the core alone: the driver calls it before handing over a command its row already holds,
## so the hand-over does not release that row (a ship whose flag outlived its row, under a core made again).
func forget_row_command() -> void:
	_row_command = false
	if _batch != null and is_instance_valid(_batch):
		_batch.set_row_flight(self, false)


## The flight command the ship holds (what its own model flies, and what the batch gathers).
func flight_command() -> FlightCommand:
	return _flight


## Takes the ship off its row's command (a new pilot, or a command set from GDScript): the core forgets it.
func release_row_command() -> void:
	if not _row_command:
		return
	_row_command = false
	if _batch != null and is_instance_valid(_batch):
		_batch.set_row_flight(self, false)
	var sim: SimCore = SimCore.current()
	if sim != null and sim.core != null:
		sim.core.release_command(get_instance_id())


## Copies the row's command into `_flight`, for a tick the flight batch does not fly from the row (the ship's own model,
## or the batch's step without the core).
func pull_row_command() -> void:
	var sim: SimCore = SimCore.current()
	if sim == null or sim.core == null:
		return
	var row: PackedFloat64Array = sim.core.row_command(get_instance_id())
	if row.size() < 12:
		return
	_flight.main_left = row[1]
	_flight.main_right = row[2]
	_flight.retro_left = row[3]
	_flight.retro_right = row[4]
	_flight.strafe = Vector2(row[5], row[6])
	_flight.rot = Vector3(row[7], row[8], row[9])
	_flight.brake = row[10] != 0.0


func get_assist() -> bool:
	return _assist_on


## Switches flight assist; a change clears the assist's smoothed pod-yaw command and emits `assist_toggled`.
func set_assist(on: bool) -> void:
	if on == _assist_on or (force_assist and not on):
		return
	_assist_on = on
	if _model != null:
		_model.reset_assist()
	if _batch != null:
		_batch.reset_assist(self)
		_batch.flags_changed(self)
	assist_toggled.emit(on)


## The assist's smoothed pod-yaw command as the path that flew the last tick holds it.
func assist_state() -> float:
	if _native_last and _batch != null and is_instance_valid(_batch):
		return _batch.assist_state(self)
	return _model.assist.pod_yaw_smoothed if _model != null else 0.0


## Sets the assist's smoothed pod-yaw command on both paths, so whichever flies next carries on from it.
func set_assist_state(value: float) -> void:
	if _model != null:
		_model.assist.pod_yaw_smoothed = value
	if _batch != null and is_instance_valid(_batch):
		_batch.set_assist_state(self, value)


# --- tier and teleports -------------------------------------------------------------------------------------------


## Teleports to a World-local pose at rest (respawn): at rest against the World's anchor, spin zeroed, assist state cleared,
## tank refilled, no interpolation smear.
func reset_to(xform: Transform3D) -> void:
	transform = xform
	linear_velocity = world.rest_velocity() if world != null and is_instance_valid(world) else Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_fuel.refuel()
	if _model != null:
		_model.reset_assist()
		_output = _idle_output()
	if _batch != null:
		_batch.reset_assist(self)
	_mark_batch_row_stale()
	_output_tick = -1
	reset_physics_interpolation()


## Parks the body for the low-attention tier: hidden and not processing, so it leaves Jolt, the scan and every per-ship
## pass, while its name, pilot, hull and commands stay. The tier row carries its motion from here.
func park_for_tier() -> void:
	ShiftableRegistry.set_out(self, &"_scs_tier_row", true)
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED


## Brings the body back from its tier row exactly where the row left it: the pose, the velocities and the assist's state;
## the row command, when it flies one, is still in the core.
func unpark_from_tier(xform: Transform3D, velocity: Vector3, spin: Vector3, pod_yaw: float) -> void:
	ShiftableRegistry.set_out(self, &"_scs_tier_row", false)
	process_mode = Node.PROCESS_MODE_INHERIT
	visible = true
	global_transform = xform
	linear_velocity = velocity
	angular_velocity = spin
	set_assist_state(pod_yaw)
	_mark_batch_row_stale()
	_output_tick = -1
	reset_physics_interpolation()


## Whether the body is parked for the tier now.
func is_tier_parked() -> bool:
	return has_meta(&"_scs_tier_row")


# --- the flight batch ----------------------------------------------------------------------------------------------


## World-frame sum of the forces the ship applied on its last physics tick (nozzles, RCS, the assist's speed cap and the
## environment), N. Jolt adds `applied_force() / mass * delta` to the velocity in the coming step; anything beyond that
## came from a contact.
func applied_force() -> Vector3:
	if _in_batch_row():
		return _batch.out_vectors[_batch.row_of(batch_slot) * FlightBatch.OUT_VECTORS + FlightBatch.Out.FORCE]
	return _applied_force


## The ship's whole mass (kg) and inertia with what it carries, from now on: the body, both flight paths and `capability` follow.
func set_load(total_kg: float, total_inertia: Vector3) -> void:
	mass = total_kg
	inertia = total_inertia
	_fly_by(spec.loaded(total_kg, total_inertia))


## `spec` with the mass and inertia the ship has now: what every plan of its flight reads.
func flown_spec() -> ShipSpec:
	return _flown_spec if _flown_spec != null else spec


## What the ship can do with the load it has now. One object per ship, read again when the load changes: hold it, never change it.
func capability() -> ShipCapability:
	if _able == null:
		_able = ShipCapability.from_spec(flown_spec(), _layout)
	return _able


# Flies by `flown` from now on; a build gives its model the spec itself.
func _fly_by(flown: ShipSpec, built: bool = false) -> void:
	if flown == _flown_spec and not built:
		return
	_flown_spec = flown
	if _model != null:
		_model.set_load(flown)
	if _batch != null and is_instance_valid(_batch) and not built:
		_batch.load_changed(self)
	if _able != null:
		_able.read(flown, _layout)


## Which path flew the last physics tick: `native` (the flight batch) or `gdscript` (the ship's own model).
func flight_path() -> StringName:
	return &"native" if _in_batch_row() else &"gdscript"


## Whether the flight batch owns this ship's tick: the batch flies it and the ship's `_physics_process` is off until the
## ship leaves the batch.
func set_batch_owned(owned: bool) -> void:
	if owned == _batch_owned:
		return
	_batch_owned = owned
	set_physics_process(not owned)


func is_batch_owned() -> bool:
	return _batch_owned


## The batch draws this tick's reaction mass for a batched ship (only when the tank is finite). True when the tank ran dry
## or was refilled by it (the row flight's propellant flag follows).
func batch_draw_fuel(flow_kg_s: float, delta: float) -> bool:
	var was_empty: bool = _fuel.is_empty()
	_fuel.unlimited = false
	_fuel.draw(flow_kg_s, delta)
	return _fuel.is_empty() != was_empty


## The assist flag the batch flies a row ship with: the assist on and not a hulk.
func batch_assist_flag() -> bool:
	return _assist_on and not hulk


## What of its drive can fire: nothing on an empty tank, all but the main engines once those are shot out.
func batch_drive(fuel_unlimited: bool = false) -> FlightModel.Drive:
	if _fuel.is_empty() and not fuel_unlimited:
		return FlightModel.Drive.DRY
	return FlightModel.Drive.THRUSTERS if adrift else FlightModel.Drive.FULL


## Its engines are out (true) or run again.
func set_adrift(on: bool) -> void:
	if on == adrift:
		return
	adrift = on
	if _batch != null and is_instance_valid(_batch):
		_batch.flags_changed(self)


## The batch flies this ship from its row from now on: it owns the ship's tick and carries the assist state on.
func batch_row_flight_started(batch: FlightBatch) -> void:
	_batch = batch
	if not _native_last:
		if _model != null:
			batch.set_assist_state(self, _model.assist.pod_yaw_smoothed)
		_native_last = true
	set_batch_owned(true)


## The reaction-mass tank, with `unlimited` brought in line with `settings.fuel_unlimited` as of now. Never null.
func get_fuel_tank() -> FuelTank:
	_fuel.unlimited = bool(Settings.get_value(&"fuel_unlimited"))
	return _fuel


## What the flight model produced on the last physics tick (all zero before the first one). Never null. On the batched
## path it is filled from the batch's row when first asked after a tick. Idle while `clamped`.
func get_flight_output() -> FlightOutput:
	if clamped:
		return _clamped_output
	if _in_batch_row() and _output_tick != _batch.tick:
		_fill_output_from_batch()
		_output_tick = _batch.tick
	return _output


## The model's output as the ship's own path last left it, clamped or not: what the console reads.
func model_output() -> FlightOutput:
	return _output


## What the engines show while `clamped`: a scripted cinematic flight lights them as it moves; null for idle.
func set_clamped_command(command: FlightCommand) -> void:
	_clamped_output = _idle_output() if command == null or _model == null \
			else _model.compute(command, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, _assist_on, 0.0)


# Zero demand at rest with no time step: right-sized level arrays for visuals before the first tick, no state change.
func _idle_output() -> FlightOutput:
	if _model == null:
		return FlightOutput.new()
	return _model.compute(FlightCommand.new(), Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, _assist_on, 0.0)


# A teleport after this frame's step leaves that step's row behind; one before it is flown from the new pose.
func _mark_batch_row_stale() -> void:
	if _batch != null and is_instance_valid(_batch) and _batch.tick == Engine.get_physics_frames():
		_stale_tick = _batch.tick


# Whether the batch's outputs hold a row for this ship from its latest step.
func _in_batch_row() -> bool:
	return _batch != null and _batch.tick >= 0 and _stale_tick != _batch.tick and _batch.row_of(batch_slot) >= 0


# Joins the world's batch when this ship can fly in it, re-registering a rebuilt ship; otherwise (or on another world) leaves.
func _join_batch() -> void:
	var eligible: bool = batched and _model != null and world != null and is_instance_valid(world) and is_inside_tree()
	var batch: FlightBatch = FlightBatch.attach(world) if eligible else null
	if batch != _batch:
		_leave_batch()
	if batch == null:
		return
	_batch = batch
	batch.join(self)


func _leave_batch() -> void:
	set_batch_owned(false)
	if _batch == null:
		return
	if is_instance_valid(_batch):
		if _native_last and _model != null:
			_model.assist.pod_yaw_smoothed = _batch.assist_state(self)
		_batch.leave(self)
	_native_last = false
	_stale_tick = -1
	_batch = null


# `_output` from the batch's row: the levels per group and per pod, the RCS shares, the body-frame forces and torques, the
# flags and the flow. The per-nozzle list stays empty: nothing reads it for a batched ship.
func _fill_output_from_batch() -> void:
	_fill_output(_batch.row_of(batch_slot), _batch.out_vectors, _batch.out_scalars)


# `_output` from row `row` of a native flight step's outputs (`ov` its vectors, `os` its scalars).
func _fill_output(row: int, ov: PackedVector3Array, os: PackedFloat64Array) -> void:
	var v: int = row * FlightBatch.OUT_VECTORS
	var s: int = row * FlightBatch.OUT_SCALARS
	var out: FlightOutput = _output
	out.nozzle_forces.clear()
	if out.group_levels.size() != 4:
		out.group_levels.resize(4)
	for g: int in 4:
		out.group_levels[g] = os[s + g]  # in place: no array per ship per read
	var pods: int = _layout.pod_count()
	if out.main_levels.size() != pods:
		out.main_levels.resize(pods)
		out.retro_levels.resize(pods)
	for pod: int in pods:
		var right: bool = _layout.pod_is_right[pod] != 0
		out.main_levels[pod] = os[s + (ThrusterLayout.Group.R_MAIN if right else ThrusterLayout.Group.L_MAIN)]
		out.retro_levels[pod] = os[s + (ThrusterLayout.Group.R_RETRO if right else ThrusterLayout.Group.L_RETRO)]
	out.pod_force_b = ov[v + FlightBatch.Out.POD_FORCE]
	out.pod_torque_b = ov[v + FlightBatch.Out.POD_TORQUE]
	out.rcs_force_b = ov[v + FlightBatch.Out.RCS_FORCE]
	out.rcs_torque_b = ov[v + FlightBatch.Out.RCS_TORQUE]
	out.force_b = out.pod_force_b + out.rcs_force_b
	out.torque_b = out.pod_torque_b + out.rcs_torque_b
	out.rcs_force_level = ov[v + FlightBatch.Out.RCS_FORCE_LEVEL]
	out.rcs_torque_level = ov[v + FlightBatch.Out.RCS_TORQUE_LEVEL]
	out.rate_target_b = ov[v + FlightBatch.Out.RATE_TARGET]
	out.trim = os[s + FlightBatch.OutScalar.TRIM]
	out.pod_yaw_cmd = os[s + FlightBatch.OutScalar.POD_YAW_CMD]
	out.mass_flow_kg_s = os[s + FlightBatch.OutScalar.MASS_FLOW]
	out.face_error_rad = os[s + FlightBatch.OutScalar.FACE_ERROR]
	out.braking = os[s + FlightBatch.OutScalar.BRAKING] != 0.0
	out.facing = os[s + FlightBatch.OutScalar.FACING] != 0.0
	out.tracking = os[s + FlightBatch.OutScalar.TRACKING] != 0.0
	out.propellant_empty = os[s + FlightBatch.OutScalar.PROPELLANT_EMPTY] != 0.0
	out.assist_on = _assist_on


# --- hardpoints and hit volumes ------------------------------------------------------------------------------------


## The pod nozzles the flight model drives (also the cosmetic RCS nozzles, for glow).
func get_layout() -> ThrusterLayout:
	return _layout


## The parsed hardpoints (nozzle radii, RCS tags and anything else visuals need). Check `valid`.
func get_hardpoints() -> Hardpoints:
	return _hardpoints


## One Marker3D per gun muzzle under `Guns`, in hardpoints order (left, right); -Z points down the barrel.
func get_muzzles() -> Array[Node3D]:
	return _muzzles.duplicate()


## The muzzles' transforms in the ship's frame, in hardpoints order, as data: what the cannon kernel fires from and the
## frame's flashes can be placed by (`global_transform * local`), without a marker node per muzzle.
func get_muzzle_transforms() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for entry: Dictionary in _hardpoints.muzzles:
		out.append(entry["transform"])
	return out


## Ship-local chase camera offset, for `CameraRig.setup` (the hardpoints' `chase_anchor`).
func get_chase_offset() -> Vector3:
	return _hardpoints.chase_anchor if _hardpoints.valid else DEFAULT_CHASE_OFFSET


## Moves the hit volumes whose names begin with `prefix` by `turn` (the hull's frame) from where they were built: a shuttle's
## wings fold up for a bay, and what it collides with folds with them.
func turn_collision(prefix: String, turn: Transform3D) -> void:
	_hit_volumes.turn(self, _hardpoints, lean, prefix, turn)


## Takes the hit volumes at `off` (their places in the hardpoints' list) out of the body, and puts every other one in.
func take_off_volumes(off: PackedInt32Array) -> void:
	_hit_volumes.set_off(self, off)


# §5.4: no gravity, no damping on the body *and* REPLACE so the project defaults are not combined in, never asleep
# (a coasting ship must keep coasting), no CCD. Set here as well as in the scene so an edited scene cannot break it.
# Contacts are reported for the ram damage.
func _apply_newtonian_body() -> void:
	gravity_scale = 0.0
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.0
	can_sleep = false
	continuous_cd = false
	# Nothing connects body_entered; the direct state's contact list (the ram resolver's) needs only the count.
	contact_monitor = false
	max_contacts_reported = CONTACTS_REPORTED
	if collision_layer == 1 and collision_mask == 1:  # layers a caller already chose before the ship entered the tree stay
		_apply_collision_layers()


# AI ships (the lean ones) sit on the fighter layer; every other ship keeps the default layer and collides with everything.
func _apply_collision_layers() -> void:
	var kind: StringName = &"fighter" if lean else &"player"
	collision_layer = CollisionLayers.layer_of(kind)
	collision_mask = CollisionLayers.mask_of(kind)


# A lean ship needs no first-person interior and no camera anchor; the empty plume holder goes too (`ShipAssembly` puts its
# plumes on the body).
func _strip_for_lean() -> void:
	var unused: Array[Node] = [cockpit_interior, cockpit_anchor]
	if thrusters != null and thrusters.get_child_count() == 0:
		unused.append(thrusters)
		thrusters = null
	for node: Node in unused:
		if node != null:
			remove_child(node)
			node.free()
	cockpit_interior = null
	cockpit_anchor = null


# Freed at once rather than queued: a rebuild must not leave the old shapes in the body for the rest of the frame.
func _clear_built() -> void:
	_hit_volumes.clear(self)
	boxes_off = PackedStringArray()
	for marker: Node3D in _muzzles:
		marker.get_parent().remove_child(marker)
		marker.free()
	_muzzles.clear()


func _build_muzzles() -> void:
	if lean:
		return  # the muzzles are data: the cannon fires from the transforms, the pool flashes them
	for entry: Dictionary in _hardpoints.muzzles:
		var marker := Marker3D.new()
		marker.name = ("Muzzle_" + str(entry["name"])).to_pascal_case().validate_node_name()
		marker.transform = entry["transform"]
		guns.add_child(marker)
		_muzzles.append(marker)
