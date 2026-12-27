class_name WorldFrame
extends Node3D
## The `World` node: the local Jolt and render space, and the single place that maps it to universe coordinates
## (architecture §10, §14.1). Every world object is spawned under it from a `UniversePos`, so that large-world
## support (rebasing now, moving frames and tidal gravity later) never has to re-parent scenes or audit raw
## `Vector3` positions.
##
## The node itself stays at the identity transform; only its children move. `origin` is the universe position of
## local (0, 0, 0). A rebase by `offset` moves every `world_shiftable` object by `-offset` and adds `offset` to
## `origin`, so `to_universe(local)` of any object is unchanged.
##
## Group `world_shiftable` is for objects that are direct children of this node, or `top_level` nodes (which do not
## follow their parent). Never put a node in it whose parent is also in it: it would be shifted twice. A rebase walks the
## group's nodes in play, which `ShiftableRegistry` keeps as they enter and leave the tree (M6-T21): a node its pool or the
## tier parks (`ShiftableRegistry.set_out`) is not walked, and its pool or the tier places it when it comes back.
##
## The automatic position rebase (§14.1) keeps `focus` (the player) within `auto_rebase_distance_m` of the local origin, so
## float32 positions stay fine-grained however far the player flies (maintainer Q13: at 900 km a float32 coordinate steps in
## 6.25 cm). A bare `WorldFrame` keeps it off (0); the main scene sets 5 000 m (M3-T14). It runs in this node's
## `_physics_process` at priority 0: after the AI drivers (-10), the console and `Main`, before every node below `World` (ships,
## bolts, props, effects) and the late systems (targeting 100, hits 200, rams 210, wings 290, waves 300). Commands built before
## it are levels and rates, so they stay valid; everything after it sees the new frame. Systems that keep a place between ticks
## keep a `UniversePos` (or rebuild it from the live nodes each tick); the few that must keep a World-local point listen to
## `rebased` and shift it (`RamResolver`).
##
## Physics interpolation and the velocity rebase: see `FrameRebases`, which keeps their bookkeeping. The free-falling frame
## (D64): see `FrameAnchor`, which keeps what the frame falls with. The console's moves of the focus are `FrameTravel`'s, the
## console's commands `WorldConsole`'s.
##
## The native core: every world attaches its `SimCore` as it becomes ready, so every hull read in it is the core's.

signal rebased(offset: Vector3)
## A velocity rebase took `dv` off every local velocity: whoever keeps one outside a shiftable node takes it off too.
signal boosted(dv: Vector3)
## The frame is off its anchor and moved this tick: everything tied to the anchor moved by `shift` in local coordinates.
signal drifted(shift: Vector3)
## The console carried the focus to a new anchor and the rest of the world shifted round it (M7-T66): whatever follows the
## focus and was shifted with the world (a chase camera) goes back to it.
signal focus_carried

const SHIFTABLE_GROUP := &"world_shiftable"
## Shiftable nodes that stand still against the anchor (a buoy, a gate, a rock field): they move with it while the frame is
## off it. Same rule as `world_shiftable`: never a node whose parent is in it too.
const ANCHORED_GROUP := &"world_anchored"
## Shiftable nodes that stand still against whatever the frame falls with now (the battle's mines), where the anchored ones ride
## the rail the world was laid out on.
const FALLING_GROUP := &"world_falling"
## The method a shiftable node has when it keeps its own velocity: `frame_boost(dv: Vector3)` takes `dv` off it.
## Meta on a shiftable node its pool has parked out of play (hidden, not processing, out of Jolt): a rebase leaves it where
## it is, since the pool places it when it comes back (M6-T06, L4).
const PARKED_META := &"_scs_pool_parked"
const BOOST_METHOD := &"frame_boost"
## Physics priority of the end-of-tick interpolation reset after a rebase: after every other node of the tick.
const SETTLE_PRIORITY: int = 1_000_000
## The tick's gravity sample: before every mover, the low-attention tier's step (-12) included (M6-T04).
const SAMPLE_PRIORITY: int = -100
## The anchor's own step: last in the tick, after the core's `sync_out`, so the frame moves with Jolt (D64).
const FRAME_STEP_PRIORITY: int = SimCore.OUT_PRIORITY + 1

## Universe position of the local origin (64-bit), measured from the frame's anchor (M6-T04).
var origin: UniversePos = UniversePos.new()
## Velocity of the local frame against its anchor, m/s, as [x, y, z] (64-bit; the core integrates it). Zero while the frame
## rides its anchor; a boost moves it, and so does the frame's own fall while it is off the anchor.
var origin_velocity: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
## Automatic position rebase: when `focus` is farther than this many metres from the local origin, rebase onto it.
## 0 disables it (the default, which bare-World tests rely on); `main.tscn` sets 5 000 m.
@export var auto_rebase_distance_m: float = 0.0
## Automatic velocity rebase (Q8): when `focus` is faster than this against the frame, boost onto it; when it is under half
## of this against the anchor, boost back onto the anchor. 0 disables it (the default, a bare World).
@export var auto_boost_speed_mps: float = 0.0
## The object the automatic rebases follow (the player ship once it exists). Only read when one of them is on.
var focus: Node3D = null
## Rebases so far (automatic and `rebase` alike), and the wall-clock cost of the last one in microseconds (a profiling
## readout, never gameplay time; 0 before the first). The cost covers the shift, the `rebased` handlers and the end-of-tick
## interpolation reset.
var rebases: int = 0
var last_rebase_us: int = 0
## What the frame falls with, and the rebases' bookkeeping: made with the World, since a bare World reads them before `_ready`.
var anchor := FrameAnchor.new()
var rebases_state := FrameRebases.new()

var star_system: StarSystem:
	get: return anchor.star_system
var anchor_name: StringName:
	get: return anchor.anchor_name
var anchor_offset: PackedFloat64Array:
	get: return anchor.anchor_offset
var epoch_s: float:
	get: return anchor.epoch_s
	set(value): anchor.epoch_s = value
var boost_sum: PackedFloat64Array:
	get: return rebases_state.boost_sum
var boosts: int:
	get: return rebases_state.boosts
var last_boost_us: int:
	get: return rebases_state.last_boost_us
var last_settle_resets: int:
	get: return rebases_state.settle_resets

## The rule that destroys a ship on a planet's surface or below its atmosphere's top (M6-T08, D67).
var impact: PlanetImpact = null
var _settler: Settler = null
var _sim: SimCore = null
# The last sample found a pull near the local space: only then does anything read the residual.
var _gravity_active: bool = false
# The shiftable nodes in play (M6-T21).
var _registry: ShiftableRegistry = null
# The core stepped the local origin at the end of the last tick and `origin` has not taken it yet.
var _origin_stepped: bool = false


## Runs `WorldFrame._settle` last in every physics tick (an internal child, so World's children stay its world objects).
class Settler extends Node:
	var world: WorldFrame = null

	func _init(p_world: WorldFrame) -> void:
		world = p_world
		name = "RebaseSettler"
		process_physics_priority = SETTLE_PRIORITY
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _physics_process(_delta: float) -> void:
		world.rebases_state.settled_frame = Engine.get_physics_frames()
		if world.rebases_state.settle_pending:
			world._settle()


## Runs one of the frame's two slots of the tick: the gravity sample first, the anchor's step last (D64).
class FrameSlot extends Node:
	var world: WorldFrame = null
	var sample: bool = false

	func _init(p_world: WorldFrame, p_sample: bool) -> void:
		world = p_world
		sample = p_sample
		name = "FrameSample" if sample else "FrameStep"
		process_physics_priority = SAMPLE_PRIORITY if sample else FRAME_STEP_PRIORITY

	func _physics_process(delta: float) -> void:
		if sample:
			world.sample_gravity(world.system_time())
		else:
			world._take_boosts()
			world.step_anchor(delta)


func _ready() -> void:
	_settler = Settler.new(self)
	add_child(_settler, false, Node.INTERNAL_MODE_BACK)
	add_child(FrameSlot.new(self, true), false, Node.INTERNAL_MODE_BACK)
	add_child(FrameSlot.new(self, false), false, Node.INTERNAL_MODE_BACK)
	impact = PlanetImpact.new(self)
	add_child(impact, false, Node.INTERNAL_MODE_BACK)
	_sim = SimCore.attach(self)  # every world simulates on the native core (M4-T42), pools or none
	anchor.attach(_sim)
	_registry = ShiftableRegistry.of_tree(get_tree())
	get_tree().physics_frame.connect(adopt_origin)
	WorldConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _registry != null:
		_registry.forget_world(self)
	if get_tree().physics_frame.is_connected(adopt_origin):
		get_tree().physics_frame.disconnect(adopt_origin)


func _physics_process(_delta: float) -> void:
	if focus == null or not is_instance_valid(focus):
		return
	if auto_rebase_distance_m > 0.0:
		var focus_pos: Vector3 = focus.global_position
		if focus_pos.length() > auto_rebase_distance_m:
			rebase(focus_pos)
	if auto_boost_speed_mps > 0.0:
		_auto_boost()


## The shader warm-up (M9-T22) finds the world's batches built, the far dots, the far hulls and the beams, which are otherwise made
## when first needed.
func prepare_warmup() -> void:
	FarDots.attach(self)
	FarHulls.attach(self).prepare_all()
	BeamDraw.attach(self)


## The World `node` lives in (itself or an ancestor), or null outside one.
static func of(node: Node) -> WorldFrame:
	var at: Node = node
	while at != null and not at is WorldFrame:
		at = at.get_parent()
	return at as WorldFrame


## Local `World` coordinates of a universe position (the milestone doc calls this `to_local`). Only meaningful for
## positions near the origin (see `UniversePos.offset_to`). Named `universe_to_local` because `Node3D.to_local` is a
## native method: GDScript refuses an override with a different signature.
func universe_to_local(u: UniversePos) -> Vector3:
	return origin.offset_to(u)


## Universe position of a local `World` coordinate, summed in 64-bit. Inverse of `universe_to_local`.
func to_universe(local: Vector3) -> UniversePos:
	return origin.plus_local(local)


## Adds `node` at universe position `at` with orientation `basis`, and makes it shiftable. The transform is set
## before the node enters the tree so a physics body is created where it belongs rather than teleported. `parent`
## (default: World itself) may be any container below World, e.g. Main's `Targets`; it must already be in the tree.
func spawn(node: Node3D, at: UniversePos, basis: Basis = Basis.IDENTITY, parent: Node3D = null) -> void:
	assert(node.get_parent() == null, "spawn: %s already has a parent" % node.name)
	var world_local := Transform3D(basis, universe_to_local(at))
	if parent == null or parent == self:
		node.transform = world_local
		parent = self
	else:
		assert(is_ancestor_of(parent), "spawn: parent %s is not inside World" % parent.name)
		var parent_in_world: Transform3D = global_transform.affine_inverse() * parent.global_transform
		node.transform = parent_in_world.affine_inverse() * world_local
	node.add_to_group(SHIFTABLE_GROUP)
	parent.add_child(node)
	node.reset_physics_interpolation()
	if node is CapitalShip:
		FarHulls.attach(self).expect(node as CapitalShip)


## Re-centres the local space: every shiftable node in play moves by `-offset` (parked ones wait for their pool or the tier
## to place them) and `origin` moves by `+offset`, so no object's universe position changes. Velocities are untouched
## (the frame does not move, only its origin label).
## `rebased` is emitted last, with everything already shifted. Inside a physics tick the interpolation reset waits for the
## end of the tick (class notes); outside one it happens here.
func rebase(offset: Vector3) -> void:
	var started_us: int = Time.get_ticks_usec()  # profiling readout only, never gameplay time
	adopt_origin()  # between ticks: the core's point is a step ahead, and the new origin is pushed over it below
	var shift: Vector3 = -offset
	var kept: Dictionary[Node3D, bool] = rebases_state.keep_shifted()
	var shifted: Array[Node3D] = rebases_state.shifted
	# Parked ones are not in play (M6-T21): a tier row moves with the core and promotion places the body (M4-T21); a pool's
	# `acquire` or launch places its node (M6-T06, L4).
	for node: Node3D in _in_play():
		node.global_translate(shift)
		if not kept.has(node):
			shifted.append(node)
	ContactScan.shift_statics(shift, self)  # this world's scan rows with no node move with its nodes (M4-T09)
	origin = origin.plus_local(offset)
	_push_origin()
	rebases += 1
	rebased.emit(offset)
	last_rebase_us = Time.get_ticks_usec() - started_us
	if Engine.is_in_physics_frame() and rebases_state.settled_frame != Engine.get_physics_frames():
		rebases_state.settle_pending = true
	else:
		_settle()


# The end-of-tick interpolation reset after a rebase (`FrameRebases.settle`); its cost is added to `last_rebase_us`.
func _settle() -> void:
	var started_us: int = Time.get_ticks_usec()  # profiling readout only
	rebases_state.settle()
	last_rebase_us += Time.get_ticks_usec() - started_us


## Asks for a velocity rebase: the frame gains `dv` against its anchor and every local velocity loses it, so no universe
## position or velocity changes and nothing needs an interpolation reset. It is taken in the frame's last slot of the tick
## (the next tick's when called between ticks); several asked in one tick add up. The frame is off its anchor afterwards.
func boost(dv: Vector3) -> void:
	rebases_state.boost(dv)


## Asks for the velocity rebase back onto the anchor, taken in the frame's last slot like `boost`: the frame's own velocity
## goes back into every local velocity and the frame rides its anchor again. Nothing to do while it rides.
func boost_to_anchor() -> void:
	rebases_state.boost_to_anchor(riding())


## Takes a velocity rebase of `dv` now. Only the frame's last slot is the right moment (hence `boost`): there every mover
## that steps itself has flown this tick in the old frame, and Jolt and the frame's own step are still to come, in the new
## one. Anywhere else those movers and the bodies would change frames a tick apart, `dv` times a tick out of place.
## `boosted` is emitted last.
func apply_boost(dv: Vector3) -> void:
	if dv == Vector3.ZERO or not dv.is_finite():
		return
	if not _has_core():
		push_warning("WorldFrame: %s has no core, so no velocity rebase" % name)
		return
	boost_now(dv)


## Takes the velocity rebase back onto the anchor now (see `apply_boost` for when).
func apply_boost_to_anchor() -> void:
	if riding():
		return
	var started_us: int = Time.get_ticks_usec()  # profiling readout only
	_boost_nodes(_sim.core.boost_to_anchor(SimClock.tick_s()), started_us)


# The velocity rebases asked for during the tick, taken as one.
func _take_boosts() -> void:
	var state: FrameRebases = rebases_state
	if state.return_asked:
		state.return_asked = false
		apply_boost_to_anchor()
	elif state.boost_asked != Vector3.ZERO:
		var dv: Vector3 = state.boost_asked
		state.boost_asked = Vector3.ZERO
		apply_boost(dv)


## Takes a velocity rebase of `dv` now, whatever the moment (`FrameTravel`'s carry, between ticks).
func boost_now(dv: Vector3) -> void:
	var started_us: int = Time.get_ticks_usec()  # profiling readout only, never gameplay time
	_sim.core.boost(dv)
	_boost_nodes(dv, started_us)


## Whether the frame rides its anchor: no velocity of its own, `origin` moved only by position rebases.
func riding() -> bool:
	return not _has_core() or _sim.core.frame_riding()


## The anchor's velocity in the local frame, m/s: what "at rest" means here. Zero while the frame rides.
func rest_velocity() -> Vector3:
	return -Vector3(origin_velocity[0], origin_velocity[1], origin_velocity[2])


## `velocity` (of `world`'s frame, a body's `linear_velocity`) against that world's rest: the way the native brains read every speed, so
## whoever hands them one takes it through here. As it is without a world.
static func against_rest(world: WorldFrame, velocity: Vector3) -> Vector3:
	return velocity - world.rest_velocity() if world != null else velocity


## The anchor's acceleration in the local frame, m/s^2 (M6-T08): what a ship at rest against it falls with beyond the pull at
## its own place. Zero while the frame rides.
func rest_accel() -> Vector3:
	if not _has_core() or (riding() and origin_velocity[0] == 0.0 and origin_velocity[1] == 0.0 \
			and origin_velocity[2] == 0.0):
		return Vector3.ZERO
	var rest: PackedVector3Array = _sim.core.frame_rest_state()
	return rest[1]


## The body that pulls hardest at a local position, for the HUD's reference (`FrameAnchor.reference_body`).
func reference_body(local_pos: Vector3) -> Dictionary:
	return anchor.reference_body(local_pos)


## The ships and capitals that hit a body this tick, as `[body id, body index, ...]` (the core checks every row).
func impacts() -> PackedInt64Array:
	return anchor.impacts()


## A body or place's centre and velocity in the local frame (six numbers, 64-bit), empty when it cannot be placed.
func body_state(id: StringName) -> PackedFloat64Array:
	return anchor.body_state(id)


## What the boosts since `mark` (an earlier copy of `boost_sum`) took off every local velocity.
func boost_since(mark: PackedFloat64Array) -> Vector3:
	return rebases_state.boost_since(mark)


# The rule of Q8 (`FrameRebases.auto_boost`) for the focus.
func _auto_boost() -> void:
	var body := focus as RigidBody3D
	if body == null or not _has_core():
		return
	rebases_state.auto_boost(body.linear_velocity, rest_velocity(), riding(), auto_boost_speed_mps)


# The nodes' part of a boost the core has already taken: bodies, the nodes that keep a velocity, then the listeners.
func _boost_nodes(dv: Vector3, started_us: int) -> void:
	rebases_state.boost_nodes(_in_play(), dv)
	origin_velocity = _sim.core.frame_origin_velocity()
	rebases_state.boosts += 1
	boosted.emit(dv)
	rebases_state.last_boost_us = Time.get_ticks_usec() - started_us


# The frame moved by `moved` (metres, 64-bit) against its anchor this tick: what is tied to the anchor moves the other way.
func _drift_anchored(moved: PackedFloat64Array) -> void:
	var shift: Vector3 = anchor.carry(moved)
	if shift == Vector3.ZERO:
		return
	anchor.drift_nodes(self, moved, ANCHORED_GROUP)
	ContactScan.shift_statics(shift, self)
	drifted.emit(shift)


# This world's shiftable nodes in play (`ShiftableRegistry`): walk the keys, never change them.
func _in_play() -> Dictionary:
	if _registry == null:
		_registry = ShiftableRegistry.of_tree(get_tree())
	return _registry.in_play(self)


## Shiftable nodes a rebase walks now (the console's read-out).
func shiftables_in_play() -> int:
	return _registry.in_play(self).size() if _registry != null else 0


## Acceleration, m/s^2, that the environment applies at a local position: gravity, as the frame's residual (D66; the only
## pull since M6-T07). A GDScript mover adds `mass * environment_accel(position)` every physics tick; the flight batch packs
## zero and the core adds the residual itself, as it does for the tier's rows and the bolts.
func environment_accel(local_pos: Vector3) -> Vector3:
	return gravity_residual(local_pos)


## What the frame's fall leaves at a local position this tick: the pull there less the anchor's. Zero with no star system
## or far from every body.
func gravity_residual(local_pos: Vector3) -> Vector3:
	if not _gravity_active:
		return Vector3.ZERO
	return _sim.core.frame_residual(local_pos)


## Whether the tick's sample found anything pulling near the local space.
func gravity_active() -> bool:
	return _gravity_active


## Falls with place `place`'s rail (the station's orbit): nothing integrates, the ephemeris gives its state at each tick's
## time. `offset` is where the scenario's origin stands from the place (`anchor_offset`). The world is laid out on it: the
## anchor-tied things ride this rail from now on, wherever the console moves the frame (M7-T66). False, with a warning,
## when the system or the place cannot be used.
func anchor_on_rail(system: StarSystem, place: StringName, offset: PackedFloat64Array = PackedFloat64Array()) -> bool:
	anchor.home_on(place, offset)
	return ride_rail(system, place, anchor.home_offset)


## The system time now (M6-T09): the scenario's epoch plus the sim clock.
func system_time() -> float:
	return anchor.epoch_s + SimClock.now()


## Falls with a free-falling test particle: `state` is its position then velocity (six numbers, m and m/s, game axes)
## against `body`'s centre now. The world is laid out on it: the anchor-tied things stand still against it. False, with a
## warning, when the system, the body or the state cannot be used.
func anchor_in_orbit(system: StarSystem, body: StringName, state: PackedFloat64Array) -> bool:
	anchor.home_none()
	return fall_in_orbit(system, body, state)


## Puts the frame on `place`'s rail, the scenario's origin `offset` from it, and samples the pull there; false if it cannot.
func ride_rail(system: StarSystem, place: StringName, offset: PackedFloat64Array) -> bool:
	if not anchor.rail(self, system, place, offset):
		return false
	_anchored()
	return true


## Puts the frame on a free-falling particle with `state` against `body`, and samples the pull there; false if it cannot.
func fall_in_orbit(system: StarSystem, body: StringName, state: PackedFloat64Array) -> bool:
	if not anchor.orbit(self, system, body, state, system_time()):
		return false
	_anchored()
	return true


## Puts the focus on a circular orbit `altitude_m` over `body` (`FrameTravel.orbit_focus`). "" or why it was refused.
func orbit_focus(system: StarSystem, body: StringName, altitude_m: float, around_deg: float = 0.0) -> String:
	return FrameTravel.orbit_focus(self, system, body, altitude_m, around_deg)


## Where the sub-solar point of `body` stands round its orbit plane, degrees from +X (`FrameTravel.sunward_deg`).
func sunward_deg(system: StarSystem, body: StringName) -> float:
	return FrameTravel.sunward_deg(self, system, body)


## Whether the frame is on the rail the world was laid out on, so the anchor-tied things stand where the scenario put them
## (M7-T67): false after the console moved it to a body's orbit or another rail.
func on_home_rail() -> bool:
	return anchor.on_home_rail()


## Whether the frame rides a rail, a place's or a body's own (`frame drop`), rather than a free-falling particle.
func on_rail() -> bool:
	return anchor.on_rail()


## Puts the frame back on the rail the world was laid out on when the console moved it elsewhere (M7-T71). Every command
## that moves the player into the scenario's home region calls it first, so the pull, the reference and the velocities
## follow the new place. "" (also with nothing to do) or why it could not.
func return_home() -> String:
	if anchor.star_system == null or anchor.home_id == &"" or anchor.on_home_rail():
		return ""
	return FrameTravel.rail_focus(self, anchor.star_system, anchor.home_id)


## The velocity in the local frame of what is tied to the anchor (a buoy, the gate, the station): the anchor's, or, while
## the frame falls with something else, that of the rail they ride (M7-T66).
func anchored_velocity() -> Vector3:
	return anchor.home_velocity if anchor.tracks_home else rest_velocity()


## The frame's origin at `at` on its new anchor, with no velocity of its own and no boost asked (`FrameTravel`'s carry).
func restart_origin(at: UniversePos) -> void:
	origin = at
	_sim.core.frame_set_origin_velocity(0.0, 0.0, 0.0)
	origin_velocity = PackedFloat64Array([0.0, 0.0, 0.0])
	rebases_state.boost_asked = Vector3.ZERO
	rebases_state.return_asked = false
	_push_origin()


## No star system: nothing pulls (a bare World's state).
func clear_anchor() -> void:
	anchor.clear()
	_gravity_active = false
	if _has_core():
		_sim.core.frame_clear()


## The tick's gravity sample at sim time `time_s`; the first slot of the tick calls it.
func sample_gravity(time_s: float) -> void:
	_gravity_active = _sim.core.frame_sample(time_s) if anchor.star_system != null and _has_core() else false
	_follow_home()


# While the frame falls with something other than the rail the world was laid out on, what is tied to the anchor rides that
# rail instead (M7-T66): it moves as the rail moves against the anchor since the last sample.
func _follow_home() -> void:
	if not anchor.tracks_home or not _has_core():
		return
	var home: PackedFloat64Array = body_state(anchor.home_id)
	if home.size() >= 6:
		anchor.follow(home, origin, _drift_anchored)
		_sim.core.frame_set_home_velocity(home[3], home[4], home[5])


## The frame's step; the last slot of the tick calls it. The anchor moves on its orbit, and off the anchor the local origin
## moves too, in the core's 64 bits. `origin` takes the new place when the next tick starts (`adopt_origin`), with the bodies.
func step_anchor(dt: float) -> void:
	if not _has_core():
		return
	var free: bool = not _sim.core.frame_riding()
	# The tick of the way back still owes the frame one kick; after it the velocity reads zero again.
	var settling: bool = free or origin_velocity[0] != 0.0 or origin_velocity[1] != 0.0 or origin_velocity[2] != 0.0
	if free:
		_push_origin()
	if settling or anchor.star_system != null:
		_sim.core.frame_step(dt)
	if settling:
		origin_velocity = _sim.core.frame_origin_velocity()
	_origin_stepped = free


## The start of a tick, before any node's `_physics_process`: Jolt's step is in the bodies now, so the frame's own step of
## the last tick is taken here too. `origin` moves to the core's point and what is tied to the anchor moves the other way.
## Any earlier and the frames drawn between the ticks would hold a new origin beside the bodies' old places.
func adopt_origin() -> void:
	if not _origin_stepped:
		return
	_origin_stepped = false
	if not _has_core():
		return
	# The core measures from the place itself; `origin` from the scenario's origin beside it.
	var raw: PackedFloat64Array = _sim.core.frame_origin()
	var offset: PackedFloat64Array = anchor.anchor_offset
	var at := PackedFloat64Array([raw[0] - offset[0], raw[1] - offset[1], raw[2] - offset[2]])
	var moved := PackedFloat64Array([at[0] - origin.x, at[1] - origin.y, at[2] - origin.z])
	origin = UniversePos.new(at[0], at[1], at[2], origin.system_id)
	anchor.drift_nodes(self, moved, FALLING_GROUP)
	_drift_anchored(moved)


## The anchor against the centre of the body it circles: position then velocity (six numbers, m and m/s, game axes, 64-bit);
## empty with none.
func anchor_state() -> PackedFloat64Array:
	return anchor.anchor_state()


## What the frame falls with, for the console: `none`, `rail <place>` or `orbit <body>`.
func anchor_text() -> String:
	return anchor.anchor_text()


func _has_core() -> bool:
	return _sim != null and is_instance_valid(_sim) and _sim.core != null


# The frame is on its new anchor: the core takes the origin from it, and the pull there is sampled.
func _anchored() -> void:
	_push_origin()
	sample_gravity(system_time())


func _push_origin() -> void:
	if _has_core():
		var offset: PackedFloat64Array = anchor.anchor_offset
		_sim.core.frame_set_origin(origin.x + offset[0], origin.y + offset[1], origin.z + offset[2])
