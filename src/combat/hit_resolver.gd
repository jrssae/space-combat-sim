class_name HitResolver
extends Node
## Swept hit detection for bolts (architecture §15.3, §15.5, D21). Once per physics tick, after every bolt has moved
## (`process_physics_priority` 200), it sweeps each bolt's flight this tick against every active `Damageable` hostile to it
## and not its shooter. With `settings.friendly_fire` (D31) every hull but the shooter's can be hit. Pure script maths
## (`SweepMath` through `HitShape`), no Jolt queries, so it is exact at any closing speed.
##
## Each bolt and target are compared in the target's body frame, using its start-of-tick pose (its body has not been
## stepped yet). A bounding-sphere test comes first, then each hit volume inflated by the bolt's hit radius; the earliest
## hit wins. The sphere test runs in `HitBroadPhase` (M4-T08, §17.7), which finds the pairs that pass it without testing every
## pair, natively when the library is loaded; the resolver sweeps only those, in the same order, so the hits are the same.
## The hulls and bolts come as columns from the native core's rows (M4-T15, `SimCore`; the bolts read again at this
## priority, since they moved at 0) and the broad phase pairs them natively from the same rows; the resolver then looks up
## only the nodes the pairs name. Every world has a core (M4-T42); a tree with no world has nothing to resolve.
## With the core owning the bolts (M4-T35), a bolt's shooter, faction, damage and tint are columns
## of the table and a hit spends the row in the core; a projectile that still has a node (a beam, a missile, the player's
## bolts) is spent through its node as before.
## Every projectile kind (bolt, beam, missile, mine) is swept alike, with its own hit radius; a beam (M4-T12) lives for one
## resolve, so its first hull along the segment takes the hit and it is retired whether it hit or not. Rocks and the mines'
## bodies (§17.16) are swept through `HitRocks`, which keeps their grid between ticks. The bolt is spent,
## `Damageable.apply_hit` runs, an `ImpactFlash` is added and `hit_resolved` is emitted for the HUD and sound; a missile's
## warhead then blasts there too (M10-T09, `BlastResolver`). Nothing is cached
## between ticks, so a `World.rebase()` changes nothing. The target's rotation during one
## tick is ignored. A big hull with a surface (the station's frame and drum, M7-T06) is swept by the core against its
## volumes: only a bolt that hits one reaches GDScript, with where it entered.
##
## Console: `HitConsole` (provider `combat`, `damage`, `heal`, `transponder` and the faction entries).

## A bolt hit a ship; `info.applied` is set by then.
signal hit_resolved(info: HitInfo)

const LATE_PRIORITY: int = 200
## What a projectile throws off the hull it strikes: a beam mirrored sparks, a bolt a spray of glowing bits, a plasma bolt a hotter one.
const SPRAY_NONE: int = 0
const SPRAY_BOLT: int = 1
const SPRAY_PLASMA: int = 2
## The white added to a strike's color where it starts, and how much hotter plasma's is.
const STRIKE_WHITE := Color(1.4, 1.4, 1.4, 0.0)
const STRIKE_PLASMA_HEAT: float = 1.25
## A spray whose reach is smaller than this on the picture is not thrown, px.
const STRIKE_LEAST_PX: float = 1.0
## A missile's warhead blasts where it strikes (M10-T09, D12.6): this row of `BlastTable`.
const MISSILE_BLAST: StringName = &"missile"

## Bolts considered and ship pairs swept on the last tick, total hits, and the last tick's cost in microseconds.
var projectiles_last_tick: int = 0
var pairs_tested: int = 0
var hits_total: int = 0
## Bolts that stopped on a big hull of their own side without harm (the station, M7-T07).
var friendly_stops: int = 0
## Mines a shot set off this session (M7-T64).
var mines_struck: int = 0
var last_hit: String:
	get = _describe_last_hit
# The last hit, described only when read (M5-T32: no string built per hit).
var _last_hit: HitInfo = null
var _last_hit_rock: bool = false
var resolve_us: int = 0
## Projectile and hull pairs the broad phase put to the bounding-sphere test on the last tick (the work count).
var pairs_visited: int = 0
## Hulls gathered on the last tick, and projectile and rock pairs the rocks' grid tested (work counts, M4-T29).
var hulls_last_tick: int = 0
var static_pairs_visited: int = 0
## Wall-clock microseconds of the last tick's gather of hulls and bolts (a readout only).
var gather_us: int = 0
## Finds the pairs that pass the bounding-sphere test (M4-T08), natively over the core's rows.
var broad_phase: HitBroadPhase = HitBroadPhase.new()

# This tick's hulls (columns, index j) and projectiles (columns, index i), refilled every tick from the native core's rows
# (M4-T15). Nodes are looked up only for the pairs the broad phase gives.
var _hull_count: int = 0
var _body_ids := PackedInt64Array()
var _hull_ids := PackedInt64Array()
var _starts := PackedVector3Array()
var _velocities := PackedVector3Array()
var _bases := PackedVector3Array()  # three columns (the x, y and z axes) a hull
var _damageables: Array[Damageable] = []  # per hull, looked up when first needed (null until then)
var _to_body: Dictionary = {}  # hull -> Basis, transposed when first needed
# This tick's candidate bolts (M5-T32): only those with a live pair, in launch order, from the core's `hit_bolts`. Every
# `_bolt_*` column and the four pair ranges are indexed by candidate; `_bolt_index` is the bolt's index in the core's table.
var _bolt_index := PackedInt32Array()
var _bolt_ids := PackedInt64Array()
var _bolt_count: int = 0
var _hull_keys := PackedInt32Array()  # per kept hull pair, the paired hull's slot in the hull columns
var _surface_t := PackedFloat64Array()  # per kept hull pair: where the bolt enters a big hull's surface (M7-T06), else -1
var _surface_volume := PackedInt32Array()  # per kept hull pair: the surface volume it enters first (M10-T08), else -1
var _rock_keys := PackedInt64Array()
var _beam_ids := PackedInt64Array()
var _hull_first := PackedInt32Array()
var _hull_next := PackedInt32Array()
var _rock_first := PackedInt32Array()
var _rock_next := PackedInt32Array()
var _bolt_starts := PackedVector3Array()
var _bolt_ends := PackedVector3Array()
var _bolt_radii := PackedFloat64Array()
var _beams := PackedInt32Array()
# What a hit lands with, per bolt (M4-T35), from the core's columns.
var _bolt_shooters := PackedInt64Array()
var _bolt_factions: Array = []
var _bolt_damage := PackedFloat64Array()
var _bolt_colors := PackedColorArray()
var _bolt_owned: int = 0  # rows at the front the core owns (spent in the core, not through a node)
# How far the rocks move with the World's anchor this tick, off the anchor (M6-T08); zero while the frame rides it.
var _rock_drift := Vector3.ZERO
var _sim: SimCore = null
var _delta: float = 0.0
# Provoked pairs the turrets remember this tick (M7-T29) and the clock they are asked at: none is the common case, and then
# no pair is ever asked about.
var _provoked_pairs: int = 0
var _now_s: float = 0.0
var _source: StringName = &"none"
var _gather_frame: int = -1
# The rocks and the mines' bodies: their grid and the earliest hit among them.
var _statics := HitRocks.new()
# The earliest hit `_earliest_hit` found: the hull, the time along the tick and the segment in the hull's frame.
var _best: int = -1
var _best_t: float = INF
var _best_a := Vector3.ZERO
var _best_b := Vector3.ZERO
var _best_stop: bool = false  # the best hit is a bolt stopping on a big hull it cannot hurt (M7-T07)
var _spray_reach_m: float = 0.0  # the landing bolt's own spray reach (0: by its damage)
var _best_shape: HitShape = null  # the hit volume the best hit enters, of a hull without a surface
var _best_volume: int = -1  # the big hull's volume the best hit enters (M10-T08), else -1
## `settings.friendly_fire` as of the last tick.
var friendly_fire: bool = false
## Throws the sparks of a hull hit (`Main` sets it); none without it.
var fx: FxPool = null
## The pool's handle of the last bolt's spray (a readout).
var last_strike: int = 0


func _init() -> void:
	process_physics_priority = LATE_PRIORITY


func _ready() -> void:
	HitConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	resolve(delta)


## One tick of hit detection with time step `delta`. `_physics_process` calls it; public so tests can step it.
func resolve(delta: float) -> void:
	var started_us: int = Time.get_ticks_usec()  # profiling readout only, never gameplay time
	pairs_tested = 0
	pairs_visited = 0
	friendly_fire = bool(Settings.get_value(&"friendly_fire"))
	var sim: SimCore = _gather(delta)
	if sim == null:
		hulls_last_tick = 0
		projectiles_last_tick = 0
		gather_us = Time.get_ticks_usec() - started_us
		resolve_us = gather_us
		return
	_provoked_pairs = int(sim.core.provoked_count())
	_now_s = SimClock.now()
	var keys: PackedInt64Array = broad_phase.pairs_core(sim.core, delta)
	pairs_visited = broad_phase.visited
	var rock_keys: PackedInt64Array = _rock_pairs(sim)
	var rock_count: int = _statics.size()
	var world: WorldFrame = sim.world
	_rock_drift = world.rest_velocity() * delta if world != null and is_instance_valid(world) else Vector3.ZERO
	_candidates(sim, keys, rock_keys, rock_count)
	projectiles_last_tick = _bolt_count
	gather_us = Time.get_ticks_usec() - started_us
	# Each candidate takes the earliest of its hull and rock hits. Candidates come in launch order, the order the bolt
	# nodes' group had, so an owned row and the player's node bolt reaching one hull in the same tick give the kill to the
	# one fired first.
	for c: int in _bolt_index.size():
		# A hit handler may have retired a bolt later in the list, as the per-bolt checks before the broad phase allowed.
		if not _bolt_live(c):
			continue
		var first: int = _hull_first[c]
		var next: int = _hull_next[c]
		var rock_first: int = _rock_first[c]
		var rock_next: int = _rock_next[c]
		var hull_hit: bool = next > first and _earliest_hit(c, first, next)
		var rock: int = -1
		if rock_next > rock_first:
			var end: Vector3 = _bolt_ends[c]
			# Off the World's anchor a rock moves with it: the bolt's path is taken as seen from the rocks.
			if _rock_drift != Vector3.ZERO:
				end -= _rock_drift
			rock = _statics.earliest(_bolt_starts[c], end, _bolt_factions[c], _bolt_radii[c], _bolt_index[c] * rock_count,
					_rock_keys, rock_first, rock_next, friendly_fire)
		if rock >= 0 and (not hull_hit or _statics.rock_t < _best_t):
			_land_on_rock(c, rock, delta)
		elif hull_hit:
			_land(c, delta)
	for b: int in _beams.size():
		_spend_bolt(_beams[b], _beam_ids[b])
	resolve_us = Time.get_ticks_usec() - started_us


# This tick's candidate bolts and the hulls they pair with, from the core (M5-T32): spent bolts and a bolt's pair with its own
# shooter are dropped there, so GDScript walks only bolts that may hit and reads only the hulls they may hit.
func _candidates(sim: SimCore, keys: PackedInt64Array, rock_keys: PackedInt64Array, rock_count: int) -> void:
	var c: Array = sim.core.hit_bolts(keys, rock_keys, rock_count, _delta)
	_bolt_index = c[0]
	_bolt_ids = c[1]
	_bolt_starts = c[2]
	_bolt_ends = c[3]
	_bolt_radii = c[4]
	_bolt_shooters = c[5]
	_bolt_factions = c[6]
	_bolt_damage = c[7]
	_bolt_colors = c[8]
	_hull_first = c[9]
	_hull_next = c[10]
	_rock_first = c[11]
	_rock_next = c[12]
	_hull_keys = c[13]
	_rock_keys = c[14]
	_beams = c[15]
	_beam_ids = c[16]
	_bolt_owned = int(c[17])
	_bolt_count = int(c[18])
	_body_ids = c[19]
	_hull_ids = c[20]
	_starts = c[21]
	_velocities = c[22]
	_bases = c[23]
	hulls_last_tick = int(c[24])
	_surface_t = c[25]
	_surface_volume = c[26]
	_hull_count = _body_ids.size()
	_damageables.clear()
	_damageables.resize(_hull_count)
	_to_body.clear()


## Where the last gather came from: &"core" (the native core's rows, M4-T15), or &"none" with no core in the tree.
func source() -> StringName:
	return _source


## The broad phase alone, for the parity tests (M4-T15): `[keys, visited]`, the keys as `resolve` sees them.
func broad_phase_pairs(delta: float) -> Array:
	var sim: SimCore = _gather(delta)
	if sim == null:
		return [PackedInt64Array(), 0]
	return [broad_phase.pairs_core(sim.core, delta), broad_phase.visited]


# This tick's hulls and bolts from the core's rows (the core it read, returned); none, and null, with no core in the tree.
func _gather(delta: float) -> SimCore:
	_delta = delta
	_damageables.clear()
	_to_body.clear()
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim != null and _synced(sim):
		_source = &"core"
		_hull_count = 0  # the paired hulls' columns come with the candidates
	else:
		_source = &"none"
		sim = null
		_hull_count = 0
		_bolt_index.clear()
		_bolt_ids.clear()
		_beams.clear()
		_bolt_owned = 0
		_bolt_count = 0
	_sim = sim
	_damageables.resize(_hull_count)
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


# The node of the bolt at table index `i` with id `id`, or null when it is gone or the bolt is a row the core owns.
func _bolt_node(i: int, id: int) -> Projectile:
	if i < _bolt_owned:
		return null
	return instance_from_id(id) as Projectile if is_instance_id_valid(id) else null


# Whether candidate `c` can still hit: an owned row not spent, or a node still live in the tree.
func _bolt_live(c: int) -> bool:
	var i: int = _bolt_index[c]
	if i < _bolt_owned:
		return _sim != null and bool(_sim.core.bolt_live(i))
	var bolt: Projectile = _bolt_node(i, _bolt_ids[c])
	return bolt != null and not bolt.is_spent() and not bolt.is_queued_for_deletion() and bolt.is_inside_tree()


# Retires candidate `c` after a hit.
func _spend(c: int) -> void:
	_spend_bolt(_bolt_index[c], _bolt_ids[c])


# Retires the bolt at table index `i` with id `id`: the row in the core, or the node.
func _spend_bolt(i: int, id: int) -> void:
	if i < _bolt_owned:
		if _sim != null:
			_sim.core.spend_bolt_row(i)
		return
	var bolt: Projectile = _bolt_node(i, id)
	if bolt != null:
		bolt.spend()


# Hull `j`'s `Damageable`, looked up when first needed.
func _damageable(j: int) -> Damageable:
	var found: Damageable = _damageables[j]
	if found == null:
		found = instance_from_id(_hull_ids[j]) as Damageable
		_damageables[j] = found
	return found


# Hull `j`'s basis (its body's `global_basis` at the gather) and its transpose, the latter made when first needed.
func _basis(j: int) -> Basis:
	return Basis(_bases[j * 3], _bases[j * 3 + 1], _bases[j * 3 + 2])


func _to_body_of(j: int) -> Basis:
	var found: Variant = _to_body.get(j)
	if found == null:
		found = _basis(j).transposed()
		_to_body[j] = found
	return found


# This tick's projectile and rock (or mine) pairs that pass the sphere test, as `bolt * statics + static`, ascending.
func _rock_pairs(sim: SimCore) -> PackedInt64Array:
	var keys: PackedInt64Array = _statics.pairs(sim.core)
	static_pairs_visited = _statics.visited
	return keys


# A bolt stopped by rock or mine `s`: spent, sparks, and `hit_resolved` with the row's id as the target. A rock never breaks;
# a mine goes off at the mines' next step.
func _land_on_rock(i: int, s: int, delta: float) -> void:
	var centre: Vector3 = _statics.centre(s)
	var rock_a: Vector3 = _statics.rock_a
	var rock_b: Vector3 = _statics.rock_b
	var local_point: Vector3 = rock_a + _statics.rock_t * (rock_b - rock_a)
	var relative: Vector3 = rock_b - rock_a
	var mine: bool = _statics.is_mine(s)
	var row_id: int = _statics.row_id(s)
	var info := HitInfo.new(row_id, _bolt_shooters[i], _bolt_factions[i], _bolt_damage[i], centre + local_point,
			-relative.normalized() if relative.length_squared() > 1e-12 else Vector3.ZERO,
			relative.length() / maxf(delta, 1e-6))
	_cut_lance(i, info.point)
	_spend(i)
	if mine:
		_statics.strike(s)
		mines_struck += 1
	hits_total += 1
	_last_hit = info
	_last_hit_rock = true
	if fx != null:
		_throw_sparks(info, centre, Vector3.ZERO)
	hit_resolved.emit(info)


# The earliest hit of candidate `c` among its pairs `_hull_keys[first..next)`, kept in `_best_*`; false when it hits nothing.
func _earliest_hit(c: int, first: int, next: int) -> bool:
	var best_t: float = INF
	_best = -1
	_best_stop = false
	var start: Vector3 = _bolt_starts[c]
	var p1: Vector3 = _bolt_ends[c]
	var shooter_id: int = _bolt_shooters[c]
	var bolt_faction: StringName = _bolt_factions[c]
	var hit_radius: float = _bolt_radii[c]
	for k: int in range(first, next):
		var j: int = _hull_keys[k]
		var damageable: Damageable = _damageable(j)
		# Already destroyed this tick by another bolt (or gone since the gather).
		if damageable == null or damageable.hull.destroyed or _body_ids[j] == shooter_id:
			continue
		# A big hull's own side's bolts stop on it without harm (the station, M7-T07); other friendly hulls let them through.
		var stops: bool = not damageable.can_be_hit_by(bolt_faction, friendly_fire)
		# A civilian's bolt lands on the one ship that fired on it with it selected, friend or neutral (M7-T29).
		if stops and _provoked_pairs > 0 and _sim != null and _sim.core.provoked_pair(shooter_id, _body_ids[j], _now_s):
			stops = false
		if stops and not (damageable.stops_friendly_bolts and _surface_t[k] >= 0.0):
			continue
		pairs_tested += 1
		var to_body: Basis = _to_body_of(j)
		var t0: Vector3 = _starts[j]
		var a: Vector3 = to_body * (start - t0)
		var b: Vector3 = to_body * (p1 - (t0 + _velocities[j] * _delta))
		var t: float = INF
		var struck: HitShape = null
		if _surface_t[k] >= 0.0:
			t = _surface_t[k]  # a big hull (M7-T06): the core swept its volumes and kept only a pair that hits
		else:
			if SweepMath.segment_sphere(a, b, Vector3.ZERO, damageable.bounding_radius + hit_radius) < 0.0:
				continue
			for shape: HitShape in damageable.shapes:
				var shape_t: float = shape.sweep(a, b, hit_radius)
				if shape_t >= 0.0 and shape_t < t:
					t = shape_t
					struck = shape
		if t < best_t:
			best_t = t
			_best = j
			_best_t = t
			_best_a = a
			_best_b = b
			_best_stop = stops
			_best_shape = struck
			_best_volume = _surface_volume[k] if _surface_t[k] >= 0.0 else -1
	return _best >= 0


func _land(i: int, delta: float) -> void:
	var j: int = _best
	var damageable: Damageable = _damageable(j)
	var basis: Basis = _basis(j)
	var t: float = _best_t
	var a: Vector3 = _best_a
	var b: Vector3 = _best_b
	var move: Vector3 = _velocities[j] * _delta
	var t0: Vector3 = _starts[j]
	var local_point: Vector3 = a + t * (b - a)
	var relative: Vector3 = basis * (b - a)
	var shooter_id: int = _bolt_shooters[i]
	var info := HitInfo.new(_body_ids[j], shooter_id, _bolt_factions[i], _bolt_damage[i],
			t0 + move * t + basis * local_point,
			-relative.normalized() if relative.length_squared() > 1e-12 else Vector3.ZERO,
			relative.length() / maxf(delta, 1e-6))
	info.volume = _best_volume
	info.shot = _bolt_ids[i]
	var warhead: StringName = _warhead(i)
	var spray: int = _spray_of(i)
	_cut_lance(i, info.point)
	_spend(i)
	if _best_stop:
		friendly_stops += 1
		_flash_at(j, local_point, i)
		return
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim != null:
		sim.note_hit(info.target_id, shooter_id)  # the turrets' attacker memory, in the sweep's order (M5-T21)
	Transponder.note_hit(shooter_id, damageable)  # a disguised shooter that hit its own side's friend is found out (M10-T02)
	_apply(damageable, info)
	_flash_at(j, local_point, i)
	var away: Vector3 = _surface_normal(j, local_point, info.normal)
	if fx != null:
		if spray == SPRAY_NONE:
			_throw_sparks(info, t0 + move * t, move / maxf(delta, 1e-6))
		elif warhead.is_empty():  # a warhead's blast throws its own
			_throw_strike(info, away, _skin_velocity(j, info.point), _bolt_colors[i], spray == SPRAY_PLASMA)
	hit_resolved.emit(info)
	if not warhead.is_empty():
		var blast: BlastSpec = BlastTable.spec(warhead)
		var director: DestructionDirector = DestructionDirector.current()
		if director != null:
			director.draw_blast(blast, info.point)
		BlastResolver.set_off(blast, info.point, info.faction, shooter_id)  # on top of the impact (D12.6)


# A fighter's lance (M10-T58) is drawn no farther than `at`, where candidate `c` struck.
func _cut_lance(c: int, at: Vector3) -> void:
	if _beams.is_empty() or _sim == null or not _beam_ids.has(_bolt_ids[c]):
		return
	var draw: BeamDraw = BeamDraw.of(_sim.world)
	if draw != null:
		draw.stop_lance(_bolt_ids[c], at)


# The blast row of candidate `c`'s warhead, which blasts where it strikes (M10-T09): a missile node's, or a capital launcher's
# missile or torpedo on the core's rows (M10-T14); `&""` for a plain bolt.
func _warhead(c: int) -> StringName:
	var bolt: Projectile = _bolt_node(_bolt_index[c], _bolt_ids[c])
	if bolt != null:
		return MISSILE_BLAST if bolt.kind == Projectile.KIND_MISSILE else &""
	return CapitalGuns.warhead_blast(_bolt_ids[c])


# The bolt's flash where it struck, sized to its damage, riding with the hull. A destroyed hull is hidden and the explosion replaces the flash; a
# flash on a parked ship would never be processed.
func _flash_at(j: int, local_point: Vector3, i: int) -> void:
	var body := instance_from_id(_body_ids[j]) as Node3D
	if body != null and body.is_visible_in_tree():
		var flash := ImpactFlash.create(_bolt_colors[i], 0, ImpactFlash.size_for(_bolt_damage[i]))
		flash.position = local_point
		body.add_child(flash)
		flash.reset_physics_interpolation()


# What candidate `c` throws off a hull, its own reach in `_spray_reach_m`: read before it is spent.
func _spray_of(c: int) -> int:
	var made: int = int(_sim.core.bolt_kind_look(_bolt_index[c])) if _sim != null else SimCore.KIND_BEAM
	if (made & 0xFF) == SimCore.KIND_BEAM:
		return SPRAY_NONE
	var bolt: Projectile = _bolt_node(_bolt_index[c], _bolt_ids[c])
	_spray_reach_m = bolt.spray_reach_m if bolt != null else BoltMesh.spray_reach_m(made >> 8)
	return SPRAY_PLASMA if (bolt.plasma if bolt != null else BoltMesh.is_plasma(made >> 8)) else SPRAY_BOLT


# How fast hull `j`'s skin moves at `at`, World frame: with its ship's flight and turn, a rotating section's with its own turn on top.
func _skin_velocity(j: int, at: Vector3) -> Vector3:
	var body := instance_from_id(_body_ids[j]) as Node3D
	var rotor := body as CapitalRotor
	var ship := (rotor.capital if rotor != null else body) as RigidBody3D
	if ship == null:
		return _velocities[j] + Station.drum_turn_at(body, at)
	var origin: Vector3 = ship.global_position
	var velocity: Vector3 = ship.linear_velocity
	var turn: Vector3 = ship.angular_velocity
	var row: Array = TierDirector.row_pose(ship) if ship.has_meta(TierDirector.TIER_META) else []
	if not row.is_empty():  # it flies on far from where its node is parked
		origin = (row[0] as Transform3D).origin
		velocity = row[1]
		turn = row[2]
	var skin: Vector3 = velocity + turn.cross(at - origin)
	return skin if rotor == null else skin + (_basis(j) * rotor.axis * rotor.spin_rad_s).cross(at - _starts[j])


# The way out of hull `j` where it was struck, World frame: off the volume the bolt entered, else back along the bolt.
func _surface_normal(j: int, local_point: Vector3, back: Vector3) -> Vector3:
	var out := Vector3.ZERO
	if _best_volume >= 0:
		out = _sim.core.surface_normal(_body_ids[j], _best_volume, local_point)
	elif _best_shape != null:
		out = _best_shape.normal_at(local_point)
	return _basis(j) * out if out != Vector3.ZERO else back


# How large `reach` meters at `at` is on the picture, px; without end with no camera.
func _reach_px(reach: float, at: Vector3) -> float:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return INF
	return reach * ExplosionLod.pixels_per_radian(ExplosionLod.picture_lines(get_viewport()), camera.fov) / maxf(camera.global_position.distance_to(at), 0.001)


# A bolt's bits fly off the hull along `away` in the bolt's color, cooling, as far and as many as its weapon or its damage says.
func _throw_strike(info: HitInfo, away: Vector3, hull_velocity: Vector3, color: Color, plasma: bool) -> void:
	var reach: float = _spray_reach_m if _spray_reach_m > 0.0 else FxSpecs.hit_reach_m(info.damage, plasma)
	if _reach_px(reach, info.point) < STRIKE_LEAST_PX:
		return  # too far to see: it would only take an emitter from a hit near by
	last_strike = fx.burst(FxSpecs.strike_for(reach), info.point, away, hull_velocity, 0.0, reach, FxSpecs.strike_share(reach, plasma))
	fx.heat(last_strike, color * (STRIKE_PLASMA_HEAT if plasma else 1.0) + STRIKE_WHITE * (0.6 if plasma else 1.0))


# Sparks fly back off the hull, mirrored about the surface (taken as radial from the centre).
func _throw_sparks(info: HitInfo, hull_centre: Vector3, hull_velocity: Vector3) -> void:
	fx.burst(FxSpecs.HIT, info.point, FxSpecs.hit_direction(-info.normal, info.point - hull_centre), hull_velocity)


func _apply(damageable: Damageable, info: HitInfo) -> void:
	hits_total += 1
	damageable.apply_hit(info)
	_last_hit = info
	_last_hit_rock = false


## Lands a hit the console made (no shooter) as a bolt's would be heard: counted, applied and announced.
func apply_console_hit(damageable: Damageable, info: HitInfo) -> void:
	_apply(damageable, info)
	hit_resolved.emit(info)


func _describe_last_hit() -> String:
	if _last_hit == null:
		return "none"
	return "%s -> %s, %.1f of %.1f applied" % [name_of(_last_hit.shooter_id), name_of(_last_hit.target_id),
			0.0 if _last_hit_rock else _last_hit.applied, _last_hit.damage]


## The display name of the body with this instance id (its `Targetable`'s, else the node name), "static <id>" for a row with
## no node (a rock), or "nobody".
static func name_of(body_id: int) -> String:
	if body_id == 0 or not is_instance_id_valid(body_id):
		return "static %d" % body_id if body_id != 0 and StaticRows.has(body_id) else "nobody"
	var body := instance_from_id(body_id) as Node
	if body == null:
		return "nobody"
	for child: Node in body.get_children():
		if child is Targetable and not (child as Targetable).display_name.is_empty():
			return (child as Targetable).display_name
	return String(body.name)
