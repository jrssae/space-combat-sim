class_name SimCoreRows
extends Node
## The rows half of `SimCore` (the class every caller names): the row kinds and flags, the readouts, the row and bolt readers,
## the cannon registry, the scan's timed reads and the tree's events. `SimCore` adds the tick (the sync points, the steps)
## and the marks.
##
## The core's state from events: a body's activity is checked again only when it is
## touched (hidden, shown, destroyed: the events this facade already watched), its hull column follows `Damageable.damaged`
## and `restored`, its selection column every change a `TargetingController` makes (`note_selection_changed`); the columns are written to the rows at the
## sync points, so the rows hold what a read at the sync would. The AI targeting controllers' selection check runs on the
## core at their priority (`SimCoreTargeting`), and the ram resolver's contact read in one native call.

## Floats per bolt instance in a multimesh buffer, and the look of a bolt no multimesh draws.
const BOLT_INSTANCE_FLOATS: int = 12
const LOOK_NONE: int = 255

## Row kinds: `BodyKind`'s values, then the projectile kinds the core adds.
const KIND_SHIP: int = 0
const KIND_CAPITAL: int = 1
const KIND_TURRET: int = 2
const KIND_MISSILE: int = 3
const KIND_MINE: int = 4
const KIND_STATIC: int = 5
const KIND_PROP: int = 6
const KIND_BOLT: int = 7
const KIND_BEAM: int = 8
## An interceptor battery's pulse: it meets hostile missiles and bolts, never a hull.
const KIND_INTERCEPT: int = 9
## Row flags (`ScsSimCore`) GDScript reads: a rigid body, a hull, an active hull, a low-attention tier row.
const FLAG_RIGID: int = 1
const FLAG_HULL: int = 2
const FLAG_HULL_ACTIVE: int = 4
const FLAG_TIER: int = 16

## The native core (`ScsSimCore`); null until `_ready`.
var core: Object = null
## The world whose rows these are.
var world: WorldFrame = null
## Physics frames of the last `sync_in` and of the last bolt sync (-1 before the first).
var synced_frame: int = -1
var bolts_frame: int = -1
## Wall-clock microseconds of the last `sync_in` and of the last bolt sync (readouts only, never gameplay time).
var sync_us: int = 0
var bolts_us: int = 0
## Wall-clock microseconds of the last tick's native `sync_in` call alone, and of the last `snapshot` and `select` calls
## (readouts only).
var core_sync_us: int = 0
var snapshot_us: int = 0
var select_us: int = 0
## Markers and hulls that left the tree since the core was made (a scan built from the core checks its bodies when this
## changed).
var removals: int = 0
## The cannons as rows (`ScsCannons`); null without the class.
var cannons: Object = null
## Wall-clock microseconds of the last tick's cannon step and bolt step (readouts only), and the shots and expiries it made.
var cannon_us: int = 0
var bolt_step_us: int = 0
var shots_last_tick: int = 0
var expired_last_tick: int = 0

var _tree: SceneTree = null
var _members_dirty: bool = true
# The readouts summed since `reset_window` (a bench's measured window): first syncs, their time, the native call's share,
# the bolt syncs' time, and the snapshot and select calls with their time.
var _window_syncs: int = 0
var _window_sync_us: int = 0
var _window_core_sync_us: int = 0
var _window_bolts_us: int = 0
var _window_snapshots: int = 0
var _window_snapshot_us: int = 0
var _window_selects: int = 0
var _window_parts_us: PackedInt64Array = PackedInt64Array([0, 0, 0, 0, 0])
var _window_select_us: int = 0
var _statics_version: int = -1
var _statics_moves: int = -1
var _cannons_by_slot: Dictionary[int, PulseCannon] = {}
var _selection_controllers: Dictionary[int, TargetingController] = {}
## Selections the core's check cleared in the last tick (a readout).
var selection_clears_last_tick: int = 0
## The defensive turrets on the core.
var turrets: TurretRows = null
## The capital turrets and launchers, stepped with the turrets; set by `CapitalGuns` when its rows are made.
var capital_guns: CapitalGuns = null


## A bolt of `shooter_id` hit `victim_id` (the hit resolver, in the sweep's order): the turrets' attacker memory.
func note_hit(victim_id: int, shooter_id: int) -> void:
	if core != null and turrets != null and turrets.count() > 0:
		core.note_attackers(PackedInt64Array([victim_id]), PackedInt64Array([shooter_id]), SimClock.now())


## Turrets mounted on this core.
func turret_count() -> int:
	return turrets.count() if turrets != null else 0


## Whether this core owns its bolts now.
func bolt_rows_on() -> bool:
	return core != null and cannons != null


## Runs `controller`'s selection check on the core from now on: the ship's body and the controller's sensor range.
func watch_selection(controller: TargetingController, body_id: int, sensor_range_m: float) -> void:
	if core != null:
		_selection_controllers[body_id] = controller
		core.watch_selection(body_id, sensor_range_m)


func unwatch_selection(body_id: int) -> void:
	_selection_controllers.erase(body_id)
	if core != null:
		core.unwatch_selection(body_id)

## AI targeting controllers whose selection check runs on the core.
func watched_selections() -> int:
	return _selection_controllers.size()


## Asks the core to read `body`'s row again at the next sync point: for code that changes its faction, name, kind,
## radius, place or activity on a body that stays in play (a pool ship hidden and shown again is noticed by itself).
func touch(body: Node) -> void:
	if core != null and body != null:
		core.touch(body.get_instance_id())


## Forgets every body's attributes, so the next sync reads them all again (`ContactScan.invalidate`).
func forget_attributes() -> void:
	if core != null:
		core.forget_attributes()
	_members_dirty = true


## Rows in the core now (bodies, statics and late rows), -1 without a core.
func rows() -> int:
	return int(core.row_count()) if core != null else -1


## The handle of the row `body_id` has now, 0 for none; the row a handle points at, -1 for none.
func handle_of(body_id: int) -> int:
	return int(core.handle_of(body_id)) if core != null else 0


func row_of(handle: int) -> int:
	return int(core.row_of(handle)) if core != null else -1


## A row's name and position, by handle.
func row_name(handle: int) -> String:
	return String(core.row_name(core.row_of(handle))) if core != null else ""


func row_position(handle: int) -> Vector3:
	return core.row_position(core.row_of(handle)) if core != null else Vector3.INF


## The ships with a node within `radius_m` of `centre`, nearest first, from the rows as of the tick's last sync (the
## engine voices' query): `[body_ids, squared_distances]`; both empty without the core.
func ships_near(centre: Vector3, radius_m: float) -> Array:
	if core == null:
		return [PackedInt64Array(), PackedFloat64Array()]
	return core.ships_near(centre, radius_m)


## Every node row's body id and position, the bolts' positions and the static rows' positions, as the core holds them.
func body_ids() -> PackedInt64Array:
	return core.body_ids() if core != null else PackedInt64Array()


func body_positions() -> PackedVector3Array:
	return core.body_positions() if core != null else PackedVector3Array()


func bolt_positions() -> PackedVector3Array:
	return core.bolt_positions() if core != null else PackedVector3Array()


func static_positions() -> PackedVector3Array:
	return core.static_positions() if core != null else PackedVector3Array()


# --- bolts as rows -----------------------------------------------------------------------------------------------


## Registers `cannon` with the kernel: its ship's body, its muzzles in the ship's frame, its weapon and faction. Returns the
## slot, or -1.
func register_cannon(cannon: PulseCannon, body_id: int, muzzles: PackedVector3Array, weapon: WeaponSpec,
		faction: StringName) -> int:
	if cannons == null:
		return -1
	var slot: int = int(cannons.register(body_id, muzzles, weapon.shot_interval_s, weapon.capacitor_capacity,
			weapon.capacitor_cost_per_shot, weapon.capacitor_recharge_per_s, weapon.aim_speed_mps(), weapon.convergence_range_m,
			weapon.aim_lifetime_s(), weapon.damage, weapon.hit_radius_m, weapon.bolt_color, BoltMesh.look_for(weapon), faction))
	if slot >= 0:
		_cannons_by_slot[slot] = cannon
		if weapon.is_lance():
			cannons.set_lance(slot, weapon.beam_range_m)  # beam pulses, not bolts
	return slot


func unregister_cannon(slot: int) -> void:
	_cannons_by_slot.erase(slot)
	if cannons != null:
		cannons.unregister(slot)


## Cannons firing through the kernel now.
func cannon_count() -> int:
	return _cannons_by_slot.size()


## Adds an owned bolt (a stand-in's gun shot) and returns its id (negative); -1 when the core does not own the bolts.
func add_bolt(at: Vector3, velocity: Vector3, faction: StringName, shooter_id: int, weapon: WeaponSpec, now_s: float,
		kind: int = KIND_BOLT) -> int:
	if not bolt_rows_on():
		return -1
	return int(core.add_bolt(at, velocity, faction, shooter_id, kind, weapon.hit_radius_m, weapon.damage, weapon.bolt_color,
			BoltMesh.look_for(weapon), weapon.lifetime_s, now_s))


## Owned bolt `id` takes `hits` interceptor pulses to shoot down (Q81's toughness: tests and scripted shots; a capital gun's
## shots take their weapon's at fire time); false when there is none.
func set_bolt_hits(id: int, hits: int) -> bool:
	return core != null and bool(core.set_bolt_hits(id, hits))


## The interceptor pulses owned bolt `id` still takes, 0 when it is gone.
func bolt_hits(id: int) -> int:
	return int(core.bolt_hits(id)) if core != null else 0


## Spends the owned bolt `id` (an interceptor shot it down); false when there is none.
func spend_bolt(id: int) -> bool:
	return core != null and bool(core.spend_bolt(id))


## Owned bolt rows now.
func owned_bolts() -> int:
	return int(core.owned_bolts()) if core != null else 0


## Which path the classes take now: &"native" with the core's native class, else &"none" (the game refuses to start then).
func path() -> StringName:
	return &"native" if core != null else &"none"


## The scan's rows (`ScsSimCore.snapshot`), timed for the readouts.
func snapshot_rows() -> Array:
	var started: int = Time.get_ticks_usec()  # readout only
	var rows: Array = core.snapshot()
	snapshot_us = Time.get_ticks_usec() - started
	_window_snapshots += 1
	_window_snapshot_us += snapshot_us
	return rows


## The broadcast scan's rows (`ScsSimCore.select`), timed for the readouts.
func select_rows(marker_ids: PackedInt64Array) -> Array:
	var started: int = Time.get_ticks_usec()  # readout only
	var rows: Array = core.select(marker_ids)
	select_us = Time.get_ticks_usec() - started
	_window_selects += 1
	_window_select_us += select_us
	return rows


## Starts the window's sums over (a bench's measured window).
func reset_window() -> void:
	_window_syncs = 0
	_window_sync_us = 0
	_window_core_sync_us = 0
	_window_bolts_us = 0
	_window_snapshots = 0
	_window_snapshot_us = 0
	_window_selects = 0
	_window_select_us = 0
	_window_parts_us.fill(0)


## The sync points' and the snapshots' cost since `reset_window`, mean microseconds a tick (wall clock, readouts), and how
## many snapshot and select calls a tick there were.
func window_summary() -> Dictionary:
	var ticks: float = float(maxi(_window_syncs, 1))
	return {"ticks": _window_syncs, "sync_us": float(_window_sync_us) / ticks,
			"core_sync_us": float(_window_core_sync_us) / ticks, "bolts_us": float(_window_bolts_us) / ticks,
			"snapshot_us": float(_window_snapshot_us) / ticks, "snapshots_per_tick": float(_window_snapshots) / ticks,
			"select_us": float(_window_select_us) / ticks, "selects_per_tick": float(_window_selects) / ticks,
			"sync_parts_us": {"tier_step": float(_window_parts_us[0]) / ticks, "bodies": float(_window_parts_us[1]) / ticks,
					"statics": float(_window_parts_us[2]) / ticks, "tier_rows": float(_window_parts_us[3]) / ticks,
					"lookups": float(_window_parts_us[4]) / ticks}}


# --- the tree's changes ------------------------------------------------------------------------------------------


func _hook(tree: SceneTree) -> void:
	_tree = tree
	_members_dirty = true
	_statics_version = -1
	tree.node_added.connect(_on_node_added)
	tree.node_removed.connect(_on_node_removed)
	for group: StringName in [Targetable.GROUP, Damageable.GROUP]:
		for node: Node in tree.get_nodes_in_group(group):
			_watch(node)


func _unhook() -> void:
	if _tree != null and is_instance_valid(_tree):
		if _tree.node_added.is_connected(_on_node_added):
			_tree.node_added.disconnect(_on_node_added)
		if _tree.node_removed.is_connected(_on_node_removed):
			_tree.node_removed.disconnect(_on_node_removed)
	_tree = null


# A marker or hull joined the tree: the members change, and its body is watched for being hidden, shown or destroyed.
func _on_node_added(node: Node) -> void:
	if node is Targetable or node is Damageable:
		_members_dirty = true
		_watch(node)


func _on_node_removed(node: Node) -> void:
	if node is Targetable or node is Damageable:
		_members_dirty = true
		removals += 1


# Reads a body's row again whenever it is hidden or shown (the pool parks and reuses ships that way) or its hull goes; with
# the event columns the hull's points and the ship's selection reach the core's columns from their events too.
func _watch(node: Node) -> void:
	var body := node.get_parent() as Node3D
	if body != null and not body.has_meta(&"_scs_core_watch"):
		body.set_meta(&"_scs_core_watch", true)
		body.visibility_changed.connect(_on_body_touched.bind(body.get_instance_id()))
	var marker := node as Node3D
	if marker != null and body != null and not marker.has_meta(&"_scs_core_watch"):
		marker.set_meta(&"_scs_core_watch", true)
		marker.visibility_changed.connect(_on_body_touched.bind(body.get_instance_id()))  # a marker hidden on its own
	var hull := node as Damageable
	if hull != null and body != null and not hull.has_meta(&"_scs_core_watch"):
		hull.set_meta(&"_scs_core_watch", true)
		var body_id: int = body.get_instance_id()
		hull.destroyed.connect(_on_hull_destroyed.bind(body_id))
		hull.damaged.connect(_on_hull_damaged.bind(hull, body_id))
		hull.hits_landed.connect(_on_hull_hits_landed.bind(hull, body_id))
		hull.restored.connect(_on_hull_restored.bind(hull, body_id))


func _on_hull_damaged(_info: HitInfo, _applied: float, hull: Damageable, body_id: int) -> void:
	if core != null:
		core.note_hull(body_id, hull.hull.hp, hull.hull.max_hp)


# A tick's beam hits: the hull column as a hit's `damaged` leaves it.
func _on_hull_hits_landed(summary: HitSummary, hull: Damageable, body_id: int) -> void:
	if core != null and summary.applied > 0.0:
		core.note_hull(body_id, hull.hull.hp, hull.hull.max_hp)


func _on_hull_restored(hull: Damageable, body_id: int) -> void:
	if core != null:
		core.note_hull(body_id, hull.hull.hp, hull.hull.max_hp)
		core.touch(body_id)  # a restored hull is active again, as the per-tick read of its destroyed flag would find


func _on_body_touched(body_id: int) -> void:
	if core != null:
		core.touch(body_id)


func _on_hull_destroyed(_info: HitInfo, body_id: int) -> void:
	if core != null:
		core.touch(body_id)
		core.forget_attacker(body_id)  # a ship back from the pool is someone new to the turrets
