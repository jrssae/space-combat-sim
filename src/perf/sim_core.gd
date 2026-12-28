class_name SimCore
extends SimCoreRows
## The native simulation core's facade (M4-T15, architecture §17.13): one `ScsSimCore` in the crate holds every simulated
## entity as a row (kind, radius, faction, flags, position, velocity, attitude, command, per-kind state), filled from the
## engine at the tick's sync points and read by every native kernel, so the contact field, the hit sweep, the flight step
## and the ram broad phase stop loading copies of their own.
##
## Two nodes under `World`: this one at physics priority -11 does `sync_in` before the AI drivers (-10) read the scan,
## and its internal `SimCoreOut` child at 2 000 000 does `sync_out` after everything (the rebase settler runs at
## 1 000 000), closing the tick's engine-call count; it is the seam where later tasks write rows back. The hit resolver
## (200) asks for the bolts again (`ensure_bolts_synced`), since they moved at 0; bodies touched since the first sync
## (a ship back from the pool, a parked or destroyed one) are read again then. A rebase shifts the node and bolt rows
## once (`rebased`); the static rows' new places come from `StaticRows` at the next sync, alone when only they changed
## (M6-T06).
##
## Threads (M4-T18): the core's per-ship passes (the brains, which `BrainBatch`, an internal child at -9, hands one batch a
## tick, and the flight step) run on `perf_threads` worker threads, set at once whenever the setting changes.
##
## The rows, their readers, the events that keep them current and the timed scan reads are in the base, `SimCoreRows`.
##
## Bolts as rows (M4-T35): the core owns its bolts. Every cannon but the player's registers with
## `ScsCannons` (`register_cannon`), and an internal `SimCoreStep` child at priority 1 (after the drivers, `Main` and the
## World's rebase at 0, before the targeting at 100 and the resolvers) steps every cannon's gate in one call, spawns each
## shot as an owned bolt row, hands the shots back to their cannons (the flash, the signal), and then steps every owned
## bolt (`step_bolts`: expiry, then `velocity * delta`). The hit resolver sweeps and spends the rows; the next tick's first
## sync drops the spent ones, as a spent node is gone by then. Beams and missiles keep their nodes and follow the owned rows in the table at each sync. A `BoltMesh` child
## draws the rows, one multimesh a look, interpolated between ticks as the nodes were.
##
## Defensive turrets (M5-T21, D61): `turrets` (`TurretRows`) binds every `TurretMount` to a mount row in the core and is
## stepped in `step_now` after the cannons, its shots owned bolt rows like theirs; the hit resolver notes each hit's shooter
## and victim here (`note_hit`, the attacker memory), a destroyed hull is forgotten there, and the turrets' pick rides in
## the AI job (`BrainBatch`), which launches for them even when no AI ship thinks.
##
## Every world attaches its core as it becomes ready (M4-T42, `WorldFrame`), so it is the one hull read: `for_tree` gives
## it to the classes that read it, or null in a tree with no world. One world per tree: a second world, while the first
## world's core is live, is refused its core (with one error).
## Console: provider `core` (`SimCoreConsole`).

const NATIVE_CLASS: StringName = &"ScsSimCore"
## The cheaper bolt read at the sync points (M4-T34); the core's own read stays the reference.
const BOLT_SYNC_CLASS: StringName = &"ScsBoltSync"
## The cannons as rows and the bolt kernel (M4-T35).
const CANNONS_CLASS: StringName = &"ScsCannons"
const NODE_NAME: StringName = &"SimCore"
const OUT_NODE_NAME: StringName = &"SimCoreOut"
const STEP_NODE_NAME: StringName = &"SimCoreStep"
const TARGETING_NODE_NAME: StringName = &"SimCoreTargeting"
const PRIORITY: int = -11
const OUT_PRIORITY: int = 2_000_000
## The cannon and bolt step: after every priority-0 node (the drivers' commands, the player's, the World's rebase), before
## the targeting (100) and the hit resolver (200).
const STEP_PRIORITY: int = 1

# The latest core attached to a tree.
static var _current: SimCore = null
# The civilian ships by body id (M5-T21): every core is told, so the turrets defend them.
static var _civilians: Dictionary[int, bool] = {}
# The civilians without a gun (`set_harmless`), given again to each core that attaches.
static var _harmless: Dictionary[int, bool] = {}
# The navigation markers' bodies (M7-T27, `set_navigation`), given again to each core that attaches.
static var _nav_bodies: Dictionary[int, bool] = {}
# The ships sheltered inside a station (M7-T62, `set_sheltered`), given again to each core that attaches.
static var _sheltered: Dictionary[int, bool] = {}
# The disabled ships (M10-T14, `set_disabled`), given again to each core that attaches.
static var _disabled: Dictionary[int, bool] = {}
# The ships broadcasting another faction's transponder (M10-T02, `Targetable.disguise_as`): body id -> the faction it shows,
# given again to each core that attaches.
static var _disguised: Dictionary[int, StringName] = {}
# The civilian craft's parts that work (`set_craft_parts`), given again to each core that attaches: body id -> the call's rest.
static var _craft: Dictionary[int, Array] = {}
## Warnings that bodies were asked about in a tree with no world (said once a run).
static var no_world_warnings: int = 0

var _out: Node = null
var _bolts_fresh: bool = false  # the bolts were read again since this tick's first sync
var _bolt_sync: Object = null  # the bolt reader (M4-T34), made on first use
var _tick_open: bool = false  # a sync_in since the last sync_out: the next sync_in closes the tick's count, as the core's does
var _refused_a_world: bool = false  # a second world was refused while this core was live (said once)
var _bolt_mesh: BoltMesh = null
# What the core's relations were built from (`refresh_relations`).
var _relations_count: int = -1
var _relations_table: FactionTable = null
var _relations_revision: int = -1


## Runs `sync_out` last in every physics tick (an internal child, so World's children stay its world objects).
class Out extends Node:
	var owner_core: SimCore = null

	func _init(p_owner: SimCore) -> void:
		owner_core = p_owner
		name = OUT_NODE_NAME
		process_physics_priority = OUT_PRIORITY

	func _physics_process(_delta: float) -> void:
		owner_core.sync_out_now()


## Runs the watched AI controllers' selection check at their priority (M4-T35; an internal child).
class Targeting extends Node:
	var owner_core: SimCore = null

	func _init(p_owner: SimCore) -> void:
		owner_core = p_owner
		name = TARGETING_NODE_NAME
		process_physics_priority = TargetingController.LATE_PRIORITY

	func _physics_process(_delta: float) -> void:
		owner_core.check_selections_now()


## Steps the cannons and the owned bolts once a tick at `STEP_PRIORITY` (M4-T35; an internal child).
class Step extends Node:
	var owner_core: SimCore = null

	func _init(p_owner: SimCore) -> void:
		owner_core = p_owner
		name = STEP_NODE_NAME
		process_physics_priority = STEP_PRIORITY

	func _physics_process(delta: float) -> void:
		owner_core.step_now(delta)


func _init() -> void:
	name = NODE_NAME
	process_physics_priority = PRIORITY


func _ready() -> void:
	core = NativeLib.instantiate(NATIVE_CLASS)
	cannons = NativeLib.instantiate(CANNONS_CLASS)
	turrets = TurretRows.new(self)
	_out = Out.new(self)
	add_child(_out, false, Node.INTERNAL_MODE_BACK)
	add_child(BrainBatch.new(), false, Node.INTERNAL_MODE_BACK)
	add_child(Step.new(self), false, Node.INTERNAL_MODE_BACK)
	add_child(Targeting.new(self), false, Node.INTERNAL_MODE_BACK)
	_bolt_mesh = BoltMesh.new(self)
	add_child(_bolt_mesh, false, Node.INTERNAL_MODE_BACK)
	_apply_threads()
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	_hook(get_tree())
	if world != null and not world.rebased.is_connected(_on_rebased):
		world.rebased.connect(_on_rebased)
	_current = self
	SimCoreConsole.register(self)
	StealthConsole.register(self)
	PulseCannon.rebind_all()
	TargetingController.rebind_all()
	for body_id: int in _civilians.keys():
		if is_instance_id_valid(body_id):
			core.set_civilian(body_id, true)
		else:
			_civilians.erase(body_id)  # a ship freed with an earlier scene (code review 2026-11-12: the set only grew)
	for body_id: int in _harmless.keys():
		if is_instance_id_valid(body_id):
			core.set_harmless(body_id, true)
		else:
			_harmless.erase(body_id)
	for body_id: int in _nav_bodies.keys():
		if is_instance_id_valid(body_id):
			core.set_navigation(body_id, true)
		else:
			_nav_bodies.erase(body_id)
	for body_id: int in _sheltered.keys():
		if is_instance_id_valid(body_id):
			core.set_sheltered(body_id, true)
		else:
			_sheltered.erase(body_id)
	for body_id: int in _disabled.keys():
		if is_instance_id_valid(body_id):
			core.set_disabled(body_id, true)
		else:
			_disabled.erase(body_id)
	for body_id: int in _disguised.keys():
		if is_instance_id_valid(body_id):
			core.set_disguise(body_id, _disguised[body_id])
		else:
			_disguised.erase(body_id)
	for body_id: int in _craft.keys():
		if is_instance_id_valid(body_id):
			core.callv(&"craft_set_parts", [body_id] + _craft[body_id])
		else:
			_craft.erase(body_id)
	core.capital_set_tuning(CapitalBrainSpec.tuning())  # the raiders' numbers among them, with no capital in play as well
	Stealth.attach(core)
	TurretMount.rebind_all()


func _exit_tree() -> void:
	_unhook()
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)
	if world != null and is_instance_valid(world) and world.rebased.is_connected(_on_rebased):
		world.rebased.disconnect(_on_rebased)
	DebugConsole.registry.unregister_owner(self)
	NativeBrains.drop_for(core)
	if _current == self:
		_current = null
	PulseCannon.rebind_all()
	TargetingController.rebind_all()
	TurretMount.rebind_all()


func _physics_process(_delta: float) -> void:
	ensure_synced()


## The core under `world`, made on first ask; null without a world, and null with
## one error when another world's core is live: one world per tree.
static func attach(p_world: Node) -> SimCore:
	if p_world == null or not is_instance_valid(p_world) or not p_world.is_inside_tree():
		return null
	var found := p_world.get_node_or_null(NodePath(NODE_NAME)) as SimCore
	if found != null:
		return found
	var live: SimCore = current()
	if live != null and live.is_inside_tree():
		if not live._refused_a_world:
			live._refused_a_world = true
			push_error("SimCore: %s is a second world while %s has the core; one world per tree, so it gets none"
					% [p_world.get_path(), live.get_parent().get_path()])
		return null
	var made := SimCore.new()
	made.world = p_world as WorldFrame
	p_world.add_child(made)
	return made


## The core the classes of `tree` read now, or null (no world in the tree, so none attached). Bodies in a tree with no
## world get no contacts, hits or rams, so the first such ask in a run warns.
static func for_tree(tree: SceneTree) -> SimCore:
	if _current != null and is_instance_valid(_current) and _current.core != null and _current.is_inside_tree() \
			and _current.get_tree() == tree:
		return _current
	if no_world_warnings == 0 and tree != null and (tree.has_group(Damageable.GROUP) or tree.has_group(Targetable.GROUP)):
		no_world_warnings += 1
		push_warning("SimCore: bodies in a tree with no world, so no core: they get no contacts, hits or rams "
				+ "(build them under a WorldFrame)")
	return null


## The latest core, whichever tree, or null.
static func current() -> SimCore:
	return _current if _current != null and is_instance_valid(_current) else null


## A body moved by script after the tick's first sync (a nav buoy's drift): its row is read again before the late systems.
static func touch_moved(body: Node) -> void:
	var sim: SimCore = current()
	if sim != null:
		sim.touch(body)


## A ship's selection changed (`TargetingController` says so on every change): the latest core notes it for its selection
## column and its selection check (M4-T35).
static func note_selection_changed(body_id: int, selected_id: int) -> void:
	if _current != null and is_instance_valid(_current) and _current.core != null:
		_current.core.note_selection(body_id, selected_id)


## Marks body `body_id` as a civilian ship (M5-T21): any turret not hostile to it defends it within 2 km.
static func set_civilian(body_id: int, on: bool) -> void:
	if on:
		_civilians[body_id] = true
	else:
		_civilians.erase(body_id)
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.set_civilian(body_id, on)


## Marks body `body_id` as a civilian without a gun, small or a liner: its enemies leave it alone (`Rows::spares`), but for raiders and a people that hunts.
static func set_harmless(body_id: int) -> void:
	_harmless[body_id] = true
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.set_harmless(body_id, true)


## Whether body `body_id` is a civilian without a gun.
static func is_harmless(body_id: int) -> bool:
	return _harmless.has(body_id)


## Whether the ships and guns of `faction` leave body `body_id` alone by themselves: `Rows::spares`, for whoever counts the enemies about.
static func spares(faction: StringName, body_id: int) -> bool:
	return _harmless.has(body_id) and not Factions.table().preys_on_civilians(faction)


## Marks body `body_id` as a navigation marker (M7-T27, `NavPoint`): a place the player targets, which avoidance flies through.
static func set_navigation(body_id: int, on: bool) -> void:
	if on:
		_nav_bodies[body_id] = true
	else:
		_nav_bodies.erase(body_id)
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.set_navigation(body_id, on)


## Marks ship `body_id` as sheltered inside a station (M7-T62, `Ship.inside_station`): out of every other ship's sight, aim and
## fire while its row flies on.
static func set_sheltered(body_id: int, on: bool) -> void:
	if on:
		_sheltered[body_id] = true
	else:
		_sheltered.erase(body_id)
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.set_sheltered(body_id, on)


## Marks ship `body_id` disabled (M10-T14, `CapitalShip` on its `CapitalDamage.disabled`) or whole again: the guns and beams
## engage it only when nothing live is in reach.
static func set_disabled(body_id: int, on: bool) -> void:
	if on:
		_disabled[body_id] = true
	else:
		_disabled.erase(body_id)
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.set_disabled(body_id, on)


## Civilian craft `body_id`'s engines and guns that still work, in its frame, and how near one a shot must land to hit it, m: what
## raiders aim at. With no engine left it is adrift, near and far.
static func set_craft_parts(body_id: int, engines: PackedVector3Array, guns: PackedVector3Array, reach_m: float) -> void:
	_craft[body_id] = [engines, guns, reach_m]
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.craft_set_parts(body_id, engines, guns, reach_m)


## Craft `body_id` shows no parts any more: raiders take it for a ship that fights, not for prey to stop.
static func clear_craft_parts(body_id: int) -> void:
	_craft.erase(body_id)
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.craft_clear_parts(body_id)


## Makes ship `body_id` broadcast `transponder` as its faction to every other side (M10-T02), or its own again with `&""`: the
## scan, the brains and the radar then take it for that faction.
static func set_disguise(body_id: int, transponder: StringName) -> void:
	if transponder.is_empty():
		_disguised.erase(body_id)
	else:
		_disguised[body_id] = transponder
	var sim: SimCore = current()
	if sim != null and sim.core != null:
		sim.core.set_disguise(body_id, transponder)


## Whether body `body_id` is broadcasting a disguise now.
static func is_disguised(body_id: int) -> bool:
	return _disguised.has(body_id)


## The faction a ship of `observer` takes body `body_id` (of `true_faction`) to be: the transponder it broadcasts while disguised.
static func seen_faction(body_id: int, true_faction: StringName, observer: StringName) -> StringName:
	if _disguised.is_empty() or not _disguised.has(body_id):
		return true_faction
	return Transponder.seen_faction(true_faction, _disguised[body_id], observer)


## Makes sure this physics frame's first sync ran; true when the core holds this frame's rows.
func ensure_synced() -> bool:
	if core == null:
		return false
	if synced_frame != Engine.get_physics_frames():
		_sync_in()
	return true


## Runs the first sync now, whatever the frame (tests, and anything that changed bodies by hand).
func sync_now() -> bool:
	if core == null:
		return false
	_sync_in()
	return true


## Makes sure the bolts (and the bodies touched since the first sync) were read again this frame: the hit resolver's
## sync point, after the bolts moved.
func ensure_bolts_synced() -> bool:
	if not ensure_synced():
		return false
	if not _bolts_fresh:
		_sync_bolts()
	else:
		core.resync_touched_now()  # a hull destroyed since the bolts were read leaves the rows for the next reader
	return true


## Reads the bolts again now, whatever the frame.
func sync_bolts_now() -> bool:
	if not ensure_synced():
		return false
	_sync_bolts()
	return true


## The cannon step and the bolt step of this tick (the `SimCoreStep` node does it at `STEP_PRIORITY`): every cannon's gate
## over the rows, each shot an owned bolt handed back to its cannon, the turrets' step (M5-T21), then every owned bolt
## expired or moved.
func step_now(delta: float) -> void:
	if core == null or not bolt_rows_on() or not ensure_synced():
		return
	var started: int = Time.get_ticks_usec()  # readout only
	var now_s: float = SimClock.now()
	var out: Array = cannons.step(core, now_s, delta)
	var shots: PackedInt64Array = out[0]
	var positions: PackedVector3Array = out[1]
	for slot: int in (out[2] as PackedInt32Array):
		var cannon: PulseCannon = _cannons_by_slot.get(slot)
		if cannon != null:
			var late: Array = cannon.step_without_row(now_s)
			shots.append_array(late[0])
			positions.append_array(late[1])
	shots_last_tick = positions.size()
	for k: int in positions.size():
		var cannon: PulseCannon = _cannons_by_slot.get(int(shots[k * 3]))
		if cannon != null:
			cannon.on_kernel_fired(int(shots[k * 3 + 1]), positions[k], int(shots[k * 3 + 2]))
	turrets.step(now_s, delta)
	if capital_guns != null and is_instance_valid(capital_guns):
		capital_guns.step_now(self, now_s, delta)
	MineField.step_all(now_s, delta)
	var fired: int = Time.get_ticks_usec()
	cannon_us = fired - started
	expired_last_tick = int(core.step_bolts(now_s, delta))
	bolt_step_us = Time.get_ticks_usec() - fired


## The watched AI controllers' selection check (the `SimCoreTargeting` node does it at their priority): the core names the
## ships whose selection the controller would clear now, and each clears it (the same signal).
func check_selections_now() -> void:
	selection_clears_last_tick = 0
	if core == null or not ensure_synced():
		return
	core.resync_touched_now()  # a target moved by script since the first sync (a drifting buoy) is read where it is now
	if _selection_controllers.is_empty():
		return
	for body_id: int in (core.selection_clears() as PackedInt64Array):
		var controller: TargetingController = _selection_controllers.get(body_id)
		if controller != null and is_instance_valid(controller):
			controller.clear_selection()
			selection_clears_last_tick += 1


## Builds the core's one relations table again when it knows a new faction, another faction table is active or the active one changed
## a relation. Whoever steps kernels that read it calls this first.
func refresh_relations() -> void:
	var count_now: int = int(core.faction_count())
	var table: FactionTable = Factions.table()
	if count_now == _relations_count and table == _relations_table and table.revision == _relations_revision:
		return
	_relations_count = count_now
	_relations_table = table
	_relations_revision = table.revision
	var names: Array = core.factions()
	var matrix := PackedByteArray()
	matrix.resize(count_now * count_now)
	var hunters := PackedByteArray()
	for a: int in count_now:
		hunters.append(1 if table.preys_on_civilians(names[a]) else 0)
		for b: int in count_now:
			matrix[a * count_now + b] = Factions.relation(names[a], names[b])
	core.set_relations(count_now, matrix)
	core.set_civilian_hunters(hunters)


## Closes the tick (the `SimCoreOut` node does it at 2 000 000).
func sync_out_now() -> void:
	if core != null:
		core.sync_out()
	if _bolt_sync != null:
		_bolt_sync.close_tick()
	_tick_open = false


## Engine calls of the last closed tick: `[sync, fallbacks]` (the sync points' reads, and the flight step's reads of the
## physics server for ships without a row; the kernels make none by construction, see `native/src/kernels.rs`).
func engine_calls() -> PackedInt64Array:
	if core == null:
		return PackedInt64Array([-1, -1])
	var calls: PackedInt64Array = core.engine_calls()
	if _bolt_sync != null:
		calls[0] += int(_bolt_sync.last_reads())
	return calls


func _sync_in() -> void:
	var started: int = Time.get_ticks_usec()  # readout only
	var tree: SceneTree = get_tree()
	if _members_dirty:
		_members_dirty = false
		core.set_members(tree.get_nodes_in_group(Targetable.GROUP), tree.get_nodes_in_group(Damageable.GROUP))
	if _statics_version != StaticRows.version:
		_statics_version = StaticRows.version
		_statics_moves = StaticRows.moves
		core.set_statics(StaticRows.ids, StaticRows.positions, StaticRows.radii, StaticRows.factions, StaticRows.kinds)
		core.set_rock_fields(StaticRows.field_rocks(), StaticRows.field_numbers())
	elif _statics_moves != StaticRows.moves:
		_statics_moves = StaticRows.moves  # the same rows, shifted (M6-T06): only their places go over
		core.move_statics(StaticRows.positions)
	var frame: int = Engine.get_physics_frames()
	var delta: float = get_physics_process_delta_time()
	var reader: Object = _bolt_reader()
	if _tick_open:
		reader.close_tick()
	_tick_open = true
	var before_core: int = Time.get_ticks_usec()
	core.set_sim_tick(SimClock.ticks)  # the beats and seeded rolls count the sim clock's ticks (M10-T11 fix)
	core.sync_in(frame, delta)
	Stealth.step(self)  # the locks on stealthy ships, before anything reads the rows
	core_sync_us = Time.get_ticks_usec() - before_core
	reader.read(core, tree.get_nodes_in_group(Projectile.GROUP), frame, delta, true, false)
	synced_frame = frame
	bolts_frame = frame
	_bolts_fresh = false
	sync_us = Time.get_ticks_usec() - started
	_window_syncs += 1
	_window_sync_us += sync_us
	_window_core_sync_us += core_sync_us
	var parts: PackedInt64Array = core.sync_parts_us()
	for i: int in parts.size():
		_window_parts_us[i] += parts[i]


func _sync_bolts() -> void:
	var started: int = Time.get_ticks_usec()  # readout only
	var delta: float = get_physics_process_delta_time()
	core.sync_bolts()
	_bolt_reader().read(core, get_tree().get_nodes_in_group(Projectile.GROUP), core.tick(), delta, false, true)
	bolts_frame = Engine.get_physics_frames()
	_bolts_fresh = true
	bolts_us = Time.get_ticks_usec() - started
	_window_bolts_us += bolts_us


func _on_rebased(offset: Vector3) -> void:
	if core != null:
		core.shift(-offset)


# The node bolts' reader (M4-T34), made on first use (the library is required, M4-T37).
func _bolt_reader() -> Object:
	if _bolt_sync == null:
		_bolt_sync = ClassDB.instantiate(BOLT_SYNC_CLASS)
	return _bolt_sync


# --- threads (M4-T18) --------------------------------------------------------------------------------------------


# Gives the core the thread count `perf_threads` asks for (0: the performance cores).
func _apply_threads() -> void:
	if core != null and core.has_method(&"set_threads"):
		core.set_threads(int(Settings.get_value(&"perf_threads")))


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"perf_threads":
		_apply_threads()


## The brain batch under this core.
func brain_batch() -> BrainBatch:
	return get_node_or_null(NodePath(BrainBatch.NODE_NAME)) as BrainBatch


## The brain host the batch launches on, or null.
func brain_host() -> Object:
	var batch: BrainBatch = brain_batch()
	return batch.host() if batch != null else null


## Bolt instances the multimesh drew in the last frame.
func drawn_bolts() -> int:
	return _bolt_mesh.instances_drawn if _bolt_mesh != null else 0
