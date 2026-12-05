class_name RamResolver
extends Node
## Ram damage (architecture §16 D32, §16.3, M3-T04): a collision hurts each hull by the velocity change it gives that hull's
## own body (`RamMath.severity`), with `HitInfo.cause` `ram`. Once per physics tick at `process_physics_priority` 210: after the
## `HitResolver` (200), before the `WingDirector` (290) and the `WaveDirector` (300), so a hull a ram destroys leaves play in
## the same tick (§15.7: the `DestructionDirector` hides it on `destroyed`) and the waves count it. Every `Ship` must run
## before it (priority below 210): `Ship.applied_force` is read here as this tick's.
##
## This node sweeps and lands the rams; the native `ScsRamTracker` (M5-T33, §18.23) reads Jolt's contacts over the core's rows
## and keeps the state between ticks. A ram is found one of two ways:
##
## - **Contact** (two rigid bodies): Jolt resolves the bounce and reports the contact (the direct body state). The tracker
##   measures a new contact's Δv over a short window: the change of the hull's velocity its own forces (`Ship.applied_force`)
##   do not explain, so thrust is never a ram. The lighter body changes more and suffers more.
## - **Swept** (two rigid bodies whose relative motion in one tick is more than half the smaller `core_radius`, where Jolt's
##   discrete step could miss the hit or push one through the other, or whose layers do not pair in Jolt at all (none today,
##   M4-T14); or a prop without a physics body, a nav buoy, at any
##   speed): shape by shape, each of one body's hit volumes is swept, relative to the other body over the coming step, against
##   each of the other's (`ConvexSweep`'s test, run in the native core since M10-T68, `ScsRamSweep`). Two ships ram when a
##   point of either is at least `RamMath.RAM_DEPTH_M` (0.3 m) deep inside the other: a pass 0.3 m clear is never a ram,
##   and shallower clips are Jolt's. A prop rams at any touch, since nothing else would notice it. Each side's Δv is the momentum split of a perfectly inelastic hit, `|v_rel| × m_other /
##   (m_self + m_other)`, through the same curve: at 600 m/s closing two Starfuries change by 300 m/s each and both are
##   destroyed. The sweep runs at tunnelling speed even while Jolt reports a contact (that is when Jolt cannot be trusted);
##   the tracker keeps it to one ram per pair per collision.
##
## Only the pairs the broad phase (`kernels::ram`) finds near each other this tick, and the pairs Jolt holds in contact, are
## looked at (M4-T03, §17.3): any other pair could neither sweep into each other nor be kept touching, so skipping it changes
## nothing.
##
## Rocks (M4-T29, §17.16) are `StaticRows` with no node: a grid of them is kept between ticks (built again only when a rock
## changes) and each ship asks it for the rocks it could reach this tick. A rock is a prop to the swept test (any touch rams,
## a sphere of its radius, a mass nothing moves), so a ship that flies into one takes its whole speed into the rock's surface;
## the part along the surface is not stopped and costs nothing (M5-T41).
##
## The hulls are the native core's rows (M4-T15, `SimCore`). The tracker pairs them and hands over the columns of just the
## hulls its pairs name (M5-T33); the resolver tests each pair from those columns and builds a hull's Dictionary only for a
## pair it sweeps. The GDScript references `RamBroadPhase` and `RamTracker` live in `tests/fixtures/`. Every world has a core
## (M4-T42); a tree with no world has nothing to resolve.
##
## God mode protects the player's hull (`Damageable.apply_hit`); the bounce is Jolt's and still happens. `HitInfo.shooter_id` is
## the other body and `faction` its faction: relations and friendly fire do not matter, a collision hurts whoever it hits.
## `settings.ram_damage` (read every tick) switches it off; ships still bounce.
##
## Rebase-safe (M3-T14): between ticks only velocities, instance ids and the open contact windows' points are kept, and `world`'s
## `rebased` moves those points with the hulls. Jolt reports contacts where its last step left the bodies, so a rebase made since
## that step (the automatic one runs at priority 0, the console's too, both before this node) is taken off the points read this
## tick. `Main` sets `world`; a resolver without one (tests with no rebase) reads the points as Jolt gives them.
##
## Console: provider `ram` (`events`, `last`, `resolve_us`). `resolve_us` is a profiling readout from the wall clock, not
## gameplay time.

## A ram reached a hull; `info.applied` is set by then.
signal ram_resolved(info: HitInfo)

const LATE_PRIORITY: int = 210
const KIND_CONTACT: String = "contact"
const KIND_TUNNEL: String = "tunnelling"
const KIND_PROP: String = "prop"
## The native class that pairs the core's hull rows for the parity tests (M4-T15), and the one that keeps the contacts,
## windows and one ram per pair per collision between ticks (M5-T33).
const PHASE_CLASS: StringName = &"ScsRamPhase"
const TRACKER_CLASS: StringName = &"ScsRamTracker"
## The native swept test (M10-T68): keeps each hull's volumes and a tree over them, and sweeps one pair per call.
const SWEEP_CLASS: StringName = &"ScsRamSweep"
## `ScsRamSweep.sweep`'s answers.
const SWEEP_HIT: int = 1
const SWEEP_NEEDS_FIRST: int = 2
const SWEEP_NEEDS_SECOND: int = 3
## Numbers per volume in the flat form the native test takes (`ram_sweep::VOLUME_LEN`).
const VOLUME_LEN: int = 31
## Room round every hull's swept box in the broad phase, metres (the kernel's own margin, `kernels::ram`).
const MARGIN_M: float = 1.0
## Room round the swept test's early rejects (M4-T34), far above the rounding of a placed volume's bounds
## (`ram_sweep::SWEEP_CULL_PAD_M`).
const SWEEP_CULL_PAD_M: float = 0.05

## Rams resolved this session (one per hull reached), the last one, and the last tick's cost in microseconds.
var events: int = 0
var last_ram: String = "none"
var resolve_us: int = 0
## Hulls gathered on the last tick, and ship and rock pairs the rocks' grid tested (work counts, M4-T29).
var hulls_last_tick: int = 0
var static_pairs_visited: int = 0
## Wall-clock microseconds of the last tick's gather of hulls (a readout only).
var gather_us: int = 0
## `settings.ram_damage` as of the last tick.
var enabled: bool = true
## Volumes the swept test has placed in another hull's frame so far (a work count, M4-T34).
var volumes_placed: int:
	get:
		return sweeper.placed()
## Throws the sparks of a ram (`Main` sets it); none without it.
var fx: FxPool = null
## Contacts, windows and one ram per pair per collision, between ticks (`TRACKER_CLASS`).
var tracker: Object = NativeLib.instantiate(TRACKER_CLASS)
## Every swept hull's volumes and the shape-by-shape test over them (`SWEEP_CLASS`).
var sweeper: Object = NativeLib.instantiate(SWEEP_CLASS)
## The World whose rebases the contact points follow (see the class notes).
var world: WorldFrame = null:
	set = set_world

# The rebases since Jolt's last step: this tick's contact points are still in the frame before them.
var _shift_since_step := Vector3.ZERO
# How many hulls the core holds this tick.
var _count: int = 0
# The hulls the tick's near pairs name, as columns (M5-T33), and the Dictionaries made of them on demand.
var _ids := PackedInt64Array()
var _hull_ids := PackedInt64Array()
var _rigid := PackedByteArray()
var _positions := PackedVector3Array()
var _velocities := PackedVector3Array()
var _bases := PackedVector3Array()  # three columns (the x, y and z axes) a hull
var _hulls: Array = []  # Dictionary or null per named hull
var _delta: float = 0.0
var _source: StringName = &"none"
var _gather_frame: int = -1
var _phase: Object = null  # the native ram phase (`PHASE_CLASS`), made on first use
var _phase_class_known: int = -1
# The rocks (M4-T29): their grid, kept until a rock changes, and a hull for each rock a ship came near (row id -> Damageable,
# never in the tree, freed with this node).
var _rocks: HitBroadPhase = HitBroadPhase.new()
var _solid: StaticRows.Solid = null
var _solid_moves: int = -1
var _rock_hulls: Dictionary = {}
# The radius each rock's hull was built for (row id -> metres): the hull's own radius is the shape's 32-bit one, which never
# equals the row's, so comparing with it built the hull again at every meeting (M10-T68).
var _rock_radii: Dictionary = {}
var _contact_native: bool = false  # the contacts read in one native call over the rows (M4-T35)


# The latest resolver in a tree (M4-T22 fix round 1: the tier's rams land through it, so `ram_resolved` hears them).
static var _current: RamResolver = null


func _init() -> void:
	process_physics_priority = LATE_PRIORITY


func _enter_tree() -> void:
	_current = self


## The latest resolver in a tree, or null.
static func current() -> RamResolver:
	return _current if _current != null and is_instance_valid(_current) and _current.is_inside_tree() else null


func _ready() -> void:
	DebugConsole.registry.register_provider(&"ram", ConsoleVars.new({
		&"events": {"get": func() -> int: return events, "doc": "Rams resolved this session, one per hull reached"},
		&"last": {"get": func() -> String: return last_ram,
				"doc": "The last ram: other -> hull, how it was found, the hull's velocity change, damage"},
		&"resolve_us": {"get": func() -> int: return resolve_us, "unit": "us",
				"doc": "Cost of the last tick's ram checks (profiling only, wall clock)"},
		&"gather_us": {"get": func() -> int: return gather_us, "unit": "us",
				"doc": "Cost of the last tick's gather of hulls (profiling only, wall clock)"},
		&"source": {"get": func() -> String: return String(_source),
				"doc": "Where the last tick's hulls came from: core (the native core's rows, M4-T15), or none with no core in the tree"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _current == self:
		_current = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for hull: Variant in _rock_hulls.values():
			(hull as Damageable).free()
		_rock_hulls.clear()
		_rock_radii.clear()


func _physics_process(delta: float) -> void:
	resolve(delta)


func set_world(value: WorldFrame) -> void:
	if world != null and world.rebased.is_connected(_on_rebased):
		world.rebased.disconnect(_on_rebased)
		world.boosted.disconnect(_on_boosted)
	world = value
	if world != null:
		world.rebased.connect(_on_rebased)
		world.boosted.connect(_on_boosted)


func _on_rebased(offset: Vector3) -> void:
	_shift_since_step += offset
	tracker.shift(offset)


# A velocity rebase is no ram: the velocities the tracker remembers move with the hulls'.
func _on_boosted(dv: Vector3) -> void:
	tracker.boost(dv)


## One tick of ram detection with time step `delta`. `_physics_process` calls it every tick: contacts are compared with the
## previous call, so a test that steps it by hand must call it every tick too.
func resolve(delta: float) -> void:
	var started_us: int = Time.get_ticks_usec()  # profiling readout only, never gameplay time
	enabled = bool(Settings.get_value(&"ram_damage"))
	if enabled:
		var sim: SimCore = _gather(delta)
		gather_us = Time.get_ticks_usec() - started_us
		hulls_last_tick = _count
		_contact_native = sim != null
		if sim != null:
			_resolve_contacts_native(sim, delta)
			_resolve_swept(sim, delta)
			_resolve_rocks(sim, delta)
		tracker.end_tick()
		sweeper.end_tick()
	else:
		tracker.reset()  # a contact that began while off is never rammed when it is switched back on
	_shift_since_step = Vector3.ZERO  # Jolt steps after this tick's scripts: its next contacts are in the frame of now
	resolve_us = Time.get_ticks_usec() - started_us


## Where the last gather came from: &"core" (the native core's rows, M4-T15), or &"none" with no core in the tree.
func source() -> StringName:
	return _source


## How the last tick's contacts reached the tracker: &"native" (one call over the core's rows, M4-T35), or &"none" with no
## core in the tree.
func contact_path() -> StringName:
	return &"native" if _contact_native else &"none"


## The broad phase alone, for the parity tests (M4-T15): the keys `_resolve_swept` walks, with `always` added.
func broad_phase_pairs(delta: float, always: PackedInt64Array) -> PackedInt64Array:
	var sim: SimCore = _gather(delta)
	return _phase.pairs(sim.core, delta, always) if sim != null else PackedInt64Array()


# The core whose rows this tick's rams are read from, synced; null with no core in the tree. Nothing of a hull is copied
# here (M5-T33): the tracker reads the rows in place and hands back only what a pair needs.
func _gather(delta: float) -> SimCore:
	_delta = delta
	var sim: SimCore = SimCore.for_tree(get_tree()) if _phase_available() else null
	if sim != null and _synced(sim):
		_source = &"core"
		_count = sim.core.hull_count()
	else:
		_source = &"none"
		sim = null
		_count = 0
	hulls_last_tick = _count
	return sim


# The core's rows as of now: the tick's sync points in play; a second gather inside one physics frame (a test stepping
# the resolver by hand) reads everything again, since anything may have moved between.
func _synced(sim: SimCore) -> bool:
	var frame: int = Engine.get_physics_frames()
	var again: bool = _gather_frame == frame
	_gather_frame = frame
	if again:
		return sim.sync_now() and sim.sync_bolts_now()
	return sim.ensure_bolts_synced()


# Whether the native ram phase and tracker answer now (the core path needs them).
func _phase_available() -> bool:
	if tracker == null:
		return false
	if _phase_class_known < 0:
		_phase_class_known = 1 if NativeLib.has_class(PHASE_CLASS) else 0
	if _phase_class_known == 0:
		return false
	if _phase == null:
		_phase = NativeLib.instantiate(PHASE_CLASS)
	return _phase != null


# Named hull `i` (of the tick's near pairs) as the swept test and the ram maths take it, made when first needed this tick.
func _hull(i: int) -> Dictionary:
	var found: Variant = _hulls[i]
	if found != null:
		return found
	var hull: Dictionary = _hull_from(_ids[i], _hull_ids[i], _rigid[i] == 1, _positions[i], _velocities[i],
			Basis(_bases[i * 3], _bases[i * 3 + 1], _bases[i * 3 + 2]))
	_hulls[i] = hull
	return hull


# A hull as the swept test and the ram maths take it. A rigid body is read before Jolt's step and moves through the tick;
# a prop has moved itself already. A prop tied to the World's anchor moves with it too (M6-T08): its row holds only its own
# motion against the anchor.
func _hull_from(body_id: int, hull_id: int, rigid: bool, position: Vector3, velocity: Vector3, basis: Basis) -> Dictionary:
	var damageable := instance_from_id(hull_id) as Damageable
	var node := instance_from_id(body_id) as Node3D
	if not rigid and world != null and node != null and node.is_in_group(WorldFrame.ANCHORED_GROUP):
		velocity += world.anchored_velocity()
	return {
		"damageable": damageable,
		"body": node,
		"id": body_id,
		"rigid": rigid,
		"basis": basis,
		"to_body": basis.transposed(),
		"mass": damageable.ram_mass() if damageable != null else 0.0,
		"velocity": velocity,
		"start": position if rigid else position - velocity * _delta,
		"end": position + velocity * _delta if rigid else position,
	}


# What body `body_id`'s own forces do to its velocity this tick (`Ship.applied_force`), so thrust is never a ram.
func _accel(body_id: int) -> Vector3:
	var capital := instance_from_id(body_id) as CapitalShip
	if capital != null:
		return capital.applied_force() / maxf(capital.mass, 1.0)  # its engines, flown by `CapitalFlight` (M10-T07)
	var ship := instance_from_id(body_id) as Ship
	if ship == null or ship.mass <= 0.0:
		return Vector3.ZERO
	return ship.applied_force() / ship.mass


# --- contacts: Jolt bounced them ---------------------------------------------------------------------------------


# Lands the contact rams. The tracker reads the contacts, velocities and accelerations in one native call over the core's
# rows (M4-T35, M5-T33) and asks back only what the rows do not hold: the acceleration of a hull the flight step did not
# fly (a ship on its own model) and the ram limits of a hull with an open window.
func _resolve_contacts_native(sim: SimCore, delta: float) -> void:
	var read: Array = tracker.contacts(sim.core, _shift_since_step, delta)
	var unknown: PackedInt64Array = read[1]
	if not unknown.is_empty():
		var accels := PackedVector3Array()
		accels.resize(unknown.size())
		for k: int in unknown.size():
			accels[k] = _accel(unknown[k])
		tracker.set_accels(accels)
	var asked: PackedInt64Array = read[2]
	if asked.is_empty():
		return
	var limits := PackedFloat64Array()
	limits.resize(asked.size() * 2)
	for k: int in asked.size():
		var asked_hull := instance_from_id(asked[k]) as Damageable
		limits[k * 2] = asked_hull.ram_safe_dv_mps
		limits[k * 2 + 1] = asked_hull.ram_lethal_dv_mps
	var landed: Array = tracker.land(limits)
	var hull_ids: PackedInt64Array = landed[0]
	if hull_ids.is_empty():
		return
	var other_ids: PackedInt64Array = landed[1]
	var dvs: PackedFloat64Array = landed[2]
	var severities: PackedFloat64Array = landed[3]
	var points: PackedVector3Array = landed[4]
	var normals: PackedVector3Array = landed[5]
	var speeds: PackedFloat64Array = landed[6]
	# A ram is rare: only now is each hull found by its body.
	var hulls: Array = sim.core.hull_columns()
	var bodies: PackedInt64Array = hulls[0]
	var nodes: PackedInt64Array = hulls[1]
	var index_of: Dictionary[int, int] = {}
	for i: int in bodies.size():
		index_of[bodies[i]] = i
	var pending: Array[Array] = []
	for r: int in hull_ids.size():
		var damageable := instance_from_id(nodes[index_of[hull_ids[r]]]) as Damageable
		if damageable == null:
			continue  # its node went since the read
		var other_at: int = index_of.get(other_ids[r], -1)
		var other_hull: Damageable = instance_from_id(nodes[other_at]) as Damageable if other_at >= 0 else null
		var other_faction: StringName = other_hull.faction if other_hull != null else &""
		var info := HitInfo.new(hull_ids[r], other_ids[r], other_faction, damageable.hull.max_hp * severities[r], points[r],
				normals[r], speeds[r], HitInfo.CAUSE_RAM)
		pending.append(_pending(damageable, info, KIND_CONTACT, dvs[r]))
	_apply_all(pending)


# --- swept: tunnelling speeds and props -------------------------------------------------------------------------


# Whether Jolt can report a contact between two rigid bodies (M4-T14). Where it cannot, the swept test decides at any speed,
# since no contact would follow it.
static func _jolt_can_touch(first_id: int, second_id: int) -> bool:
	var a := instance_from_id(first_id) as RigidBody3D
	var b := instance_from_id(second_id) as RigidBody3D
	return CollisionLayers.collide(a.collision_layer, a.collision_mask, b.collision_layer, b.collision_mask)


# The pairs near enough to meet this tick, and those in contact, in the order of a pass over every pair (a ram earlier in the
# pass can destroy a hull a later pair holds). Most pairs are two ships at Jolt's speeds: those are settled from the columns,
# and only a pair that is swept gets its hulls' Dictionaries.
func _resolve_swept(sim: SimCore, delta: float) -> void:
	var read: Array = tracker.swept_pairs(sim.core, delta)
	var firsts: PackedInt32Array = read[0]
	if firsts.is_empty():
		return
	var seconds: PackedInt32Array = read[1]
	_ids = read[2]
	_hull_ids = read[3]
	_rigid = read[4]
	_positions = read[5]
	_velocities = read[6]
	_bases = read[7]
	_hulls.clear()
	_hulls.resize(_ids.size())
	for p: int in firsts.size():
		var i: int = firsts[p]
		var j: int = seconds[p]
		var first_hull := instance_from_id(_hull_ids[i]) as Damageable
		var second_hull := instance_from_id(_hull_ids[j]) as Damageable
		if first_hull == null or second_hull == null or first_hull.hull.destroyed or second_hull.hull.destroyed:
			continue  # a hull that went earlier this tick
		var both_rigid: bool = _rigid[i] == 1 and _rigid[j] == 1
		if both_rigid:
			var relative_speed: float = (_velocities[i] - _velocities[j]).length()
			if not RamMath.is_tunnelling(relative_speed, delta, first_hull.core_radius, second_hull.core_radius) \
					and _jolt_can_touch(_ids[i], _ids[j]):
				_keep_touching(_ids[i], _ids[j])  # Jolt's speed: its contacts decide
				continue
		# A ship's Jolt contacts handle shallow clips; a prop has no body, so any touch is a ram.
		var first: Dictionary = _hull(i)
		var second: Dictionary = _hull(j)
		var hit: Dictionary = _sweep_pair(first, second, both_rigid)
		if not hit.is_empty() and tracker.swept_meeting(first["id"], second["id"]):
			_ram_swept(first, second, hit["point"], KIND_TUNNEL if both_rigid else KIND_PROP)


# A rigid pair left to Jolt this tick: the tracker keeps it met while Jolt holds it in contact.
func _keep_touching(first_id: int, second_id: int) -> void:
	tracker.keep_touching(first_id, second_id)


# The ships that fly into a rock this tick, through the rocks' grid: each rigid hull asks for the rocks its swept sphere
# could reach, and those go through the swept test as props. The hulls' columns are read only when a ship is near a rock.
func _resolve_rocks(sim: SimCore, delta: float) -> void:
	var solid: StaticRows.Solid = StaticRows.solid()
	if solid != _solid or solid.moves != _solid_moves:
		_solid = solid
		_solid_moves = solid.moves  # shifted in place (M6-T06): the grid takes the new places
		_rocks.keep(solid.positions, solid.radii)
	static_pairs_visited = 0
	if solid.ids.is_empty():
		return
	var keys: PackedInt64Array = _rocks.kept_pairs_hulls_core(sim.core, delta, MARGIN_M)
	static_pairs_visited = _rocks.visited
	if keys.is_empty():
		return
	var hulls: Array = sim.core.hull_columns()
	var bodies: PackedInt64Array = hulls[0]
	var nodes: PackedInt64Array = hulls[1]
	var positions: PackedVector3Array = hulls[3]
	var velocities: PackedVector3Array = hulls[4]
	var bases: PackedVector3Array = hulls[6]
	var rigid_rows: PackedInt32Array = hulls[7]
	var ships: Dictionary[int, Dictionary] = {}
	var rock_count: int = solid.ids.size()
	for key: int in keys:
		@warning_ignore("integer_division")
		var k: int = key / rock_count
		var i: int = rigid_rows[k]
		var ship_hull := instance_from_id(nodes[i]) as Damageable
		if ship_hull == null or ship_hull.hull.destroyed:
			continue  # a hull that went earlier this tick
		if not ships.has(i):
			ships[i] = _hull_from(bodies[i], nodes[i], true, positions[i], velocities[i],
					Basis(bases[i * 3], bases[i * 3 + 1], bases[i * 3 + 2]))
		var ship: Dictionary = ships[i]
		var rock: Dictionary = _rock(solid, key - k * rock_count)
		var hit: Dictionary = _sweep_pair(ship, rock, false)
		if not hit.is_empty() and tracker.swept_meeting(ship["id"], rock["id"]):
			_ram_swept(head_on(ship, rock, hit["point"]), rock, hit["point"], KIND_PROP)


## `ship` as it meets the sphere `rock` at `point`: its velocity cut to the part driving into the rock's surface, so the ram
## rule charges a glancing scrape by its closing speed, not the ship's whole speed (M5-T41). The rock moves only with the
## World's anchor (its `velocity`), so the closing speed is read against that (M6-T08).
static func head_on(ship: Dictionary, rock: Dictionary, point: Vector3) -> Dictionary:
	var outward: Vector3 = point - (rock["start"] as Vector3)
	if outward.length_squared() < 1e-6:
		outward = (ship["start"] as Vector3) - (rock["start"] as Vector3)
	if outward.length_squared() < 1e-6:
		return ship
	outward = outward.normalized()
	var out: Dictionary = ship.duplicate()
	var rock_v: Vector3 = rock.get("velocity", Vector3.ZERO)
	if rock_v == Vector3.ZERO:
		out["velocity"] = -outward * RamMath.closing_speed(ship["velocity"], outward)
	else:
		out["velocity"] = rock_v - outward * RamMath.closing_speed((ship["velocity"] as Vector3) - rock_v, outward)
	return out


# Rock `s` as the swept test sees a hull: a sphere at rest against the World's anchor that nothing moves or breaks. Off the
# anchor it moves with it (M6-T08), and like a prop it has moved already this tick.
func _rock(solid: StaticRows.Solid, s: int) -> Dictionary:
	var id: int = solid.ids[s]
	var radius: float = solid.radii[s]
	var hull: Damageable = _rock_hulls.get(id)
	if hull == null or _rock_radii.get(id) != radius or hull.faction != solid.factions[s]:
		if hull != null:
			hull.free()
		hull = Damageable.new()
		var sphere := CapsuleShape3D.new()
		sphere.radius = radius
		sphere.height = 2.0 * radius
		var collision: Array[Dictionary] = [{"name": "rock", "shape": sphere, "transform": Transform3D.IDENTITY}]
		hull.setup(collision, StaticRows.SOLID_HULL, solid.factions[s])
		hull.hit_by_anyone = true
		hull.invulnerable = true
		hull.ram_mass_kg = StaticRows.SOLID_MASS_KG
		_rock_hulls[id] = hull
		_rock_radii[id] = radius
	var at: Vector3 = solid.positions[s]
	var rest: Vector3 = world.rest_velocity() if world != null else Vector3.ZERO
	return {
		"damageable": hull,
		"body": null,
		"id": id,
		"rigid": false,
		"basis": Basis.IDENTITY,
		"to_body": Basis.IDENTITY,
		"mass": StaticRows.SOLID_MASS_KG,
		"velocity": rest,
		"start": at - rest * _delta,
		"end": at,
	}


# Shape by shape, whether some point of one body comes at least `RamMath.RAM_DEPTH_M` deep inside the other over this tick,
# either way round (`deep`), or touches it at all (not `deep`: a prop). The native test (`SWEEP_CLASS`) works in `second`'s
# frame at the tick's start, `first` moving relative to it in a straight line, and the first pair of volumes that rams
# decides. It keeps each hull's volumes and asks for them again when they change. {point}: World-local, between those two
# volumes (best effort, for the damage zones); empty for no ram.
func _sweep_pair(first: Dictionary, second: Dictionary, deep: bool) -> Dictionary:
	var mine: Damageable = first["damageable"]
	var theirs: Damageable = second["damageable"]
	for _attempt: int in 3:  # at most one push per hull
		var answer: int = sweeper.sweep(mine.get_instance_id(), mine.ram_version, first["basis"], first["start"], first["end"],
				theirs.get_instance_id(), theirs.ram_version, second["basis"], second["start"], second["end"], deep)
		if answer == SWEEP_HIT:
			return {"point": sweeper.point()}
		if answer == SWEEP_NEEDS_FIRST:
			_push_volumes(mine)
		elif answer == SWEEP_NEEDS_SECOND:
			_push_volumes(theirs)
		else:
			return {}
	return {}


# Hands `hull`'s volumes as they are now to the native test.
func _push_volumes(hull: Damageable) -> void:
	sweeper.push(hull.get_instance_id(), hull.ram_version, hull.bounding_radius, hull.ram_bounds, _flat_volumes(hull.ram_volumes),
			_flat_volumes(hull.ram_cores))


# `volumes` in the flat form the native test reads (`VOLUME_LEN` numbers each, `Convex.from_flat` in `ram_sweep.rs`).
static func _flat_volumes(volumes: Array[ConvexSweep.Convex]) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(volumes.size() * VOLUME_LEN)
	var k: int = 0
	for v: ConvexSweep.Convex in volumes:
		var numbers: Array = [1.0 if v.is_box else 0.0, 1.0 if v.empty else 0.0, v.centre.x, v.centre.y, v.centre.z,
				v.axes.x.x, v.axes.y.x, v.axes.z.x, v.axes.x.y, v.axes.y.y, v.axes.z.y, v.axes.x.z, v.axes.y.z, v.axes.z.z,
				v.half.x, v.half.y, v.half.z, v.p0.x, v.p0.y, v.p0.z, v.p1.x, v.p1.y, v.p1.z, v.radius, v.reach,
				v.bounds.position.x, v.bounds.position.y, v.bounds.position.z, v.bounds.size.x, v.bounds.size.y, v.bounds.size.z]
		for n: float in numbers:
			out[k] = n
			k += 1
	return out


# Both sides of a swept hit, each by its own share of the momentum split.
func _ram_swept(first: Dictionary, second: Dictionary, point: Vector3, kind: String) -> void:
	_apply_all(ram_pending(first, second, point, kind))


## Lands rams found outside the resolver (the low-attention tier's, M4-T22 fix round 1) as the resolver lands its own.
func land(pending: Array[Array]) -> void:
	_apply_all(pending)


## A ram between two hulls (`id`, `damageable`, `velocity`, `mass` each) at `point`, by the swept rule: each takes the hull
## share its own velocity change gives when the two move on together. The rams to apply, labelled with `kind`.
static func ram_pending(first: Dictionary, second: Dictionary, point: Vector3, kind: String) -> Array[Array]:
	var relative: Vector3 = (first["velocity"] as Vector3) - (second["velocity"] as Vector3)
	var speed: float = relative.length()
	var normal: Vector3 = relative / speed if speed > 1e-6 else Vector3.ZERO  # first's side faces where second came from
	var pending: Array[Array] = []
	for side: Array in [[first, second, normal], [second, first, -normal]]:
		var hull: Dictionary = side[0]
		var other: Dictionary = side[1]
		var damageable: Damageable = hull["damageable"]
		var dv: float = RamMath.split_dv(speed, hull["mass"], other["mass"])
		var damage: float = RamMath.damage(dv, damageable.ram_safe_dv_mps, damageable.ram_lethal_dv_mps, damageable.hull.max_hp)
		if damage > 0.0:
			var info := HitInfo.new(hull["id"], other["id"], (other["damageable"] as Damageable).faction, damage, point, side[2],
					speed, HitInfo.CAUSE_RAM)
			pending.append(_pending(damageable, info, kind, dv))
	return pending


# --- shared ------------------------------------------------------------------------------------------------------


# A ram to apply, labelled now: applying one can send a raider back to the pool, and a parked raider has lost its name.
static func _pending(damageable: Damageable, info: HitInfo, kind: String, dv: float) -> Array:
	return [damageable, info, "%s -> %s: %s, dv %.1f m/s" % [HitResolver.name_of(info.shooter_id),
			HitResolver.name_of(info.target_id), kind, dv]]


func _apply_all(pending: Array[Array]) -> void:
	for ram: Array in pending:
		var damageable: Damageable = ram[0]
		var info: HitInfo = ram[1]
		events += 1
		damageable.apply_hit(info)
		if fx != null:
			fx.burst(FxSpecs.RAM, info.point, info.normal, _body_velocity(damageable.body()))
		last_ram = "%s, %.1f of %.1f applied" % [ram[2], info.applied, info.damage]
		ram_resolved.emit(info)


static func _prop_velocity(body: Node3D) -> Vector3:
	var buoy := body as NavBuoy
	var own: Vector3 = buoy.velocity if buoy != null else Vector3.ZERO
	var world: WorldFrame = WorldFrame.of(body) if body != null and body.is_in_group(WorldFrame.ANCHORED_GROUP) else null
	return own + world.anchored_velocity() if world != null else own


static func _body_velocity(body: Node3D) -> Vector3:
	var rigid := body as RigidBody3D
	return rigid.linear_velocity if rigid != null else _prop_velocity(body)
