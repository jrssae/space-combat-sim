class_name TargetingController
extends Node
## The ship's targeting computer (architecture §3, §6.3): a thin node around the pure `TargetingSystem`. Every
## physics tick it drops a selection that left its reach or play; `apply(cmd)` handles the `target_nearest` / `target_ahead`
## edges. The player's controller (`keeps_candidates`) also rebuilds its whole candidate list from group `targetable` every
## tick, for the HUD and the radar; other ships build theirs only when asked (M4-T02). Lists are built from the live nodes,
## so nothing survives a `World.rebase()` stale.
##
## It lives under the ship but is handed the ship's body explicitly (`setup(body)`) rather than reaching up the tree:
## it reads the body's position, `linear_velocity` and forward axis (`-global_basis.z`). Targetables under that body
## (the ship's own marker, later) are never candidates.
##
## Console (§6.4, §15.1 D27): only the player's controller registers (`setup(body, true)`): provider `targeting`
## (`selected` writable by display name or `none`, `range_m`, `closing_mps`, `candidates`), so
## `set targeting.selected "NAV BRAVO"` works without a dedicated command.
##
## Inactive targetables (`Targetable.is_active()`: hidden, or their owner not processing) are never candidates, and a
## selection that turns inactive is cleared on the next refresh, emitting `target_changed`.
##
## Tier ships (M4-T23): a ship in the low-attention tier is parked, so its targetable is not active; its row in the core
## stands in for it (`TierTargets`): candidates, the nearest hostile, a selection and its readout read the row, by the same
## marker id, so a selection survives the ship's promotion and demotion. A controller whose own ship is in the tier reads
## its own position from its row too.
##
## On the core (M4-T35): an AI ship's controller (one that does not keep candidates) hands its
## check to the core, which runs every watched ship's in one pass over the rows at this priority and names the ships whose
## selection must clear; this node then stops ticking itself and only clears (`clear_selection`, the same signal).

## The selection changed: a target id (`Targetable` instance id), or `TargetingSystem.NO_TARGET` when it cleared.
signal target_changed(id: int)

## Runs after the ship and the props (default priority 0) so the candidates reflect this tick's kinematic moves.
const LATE_PRIORITY: int = 100

var system: TargetingSystem = TargetingSystem.new()
## Whether every tick rebuilds the whole candidate list (M4-T02): the player's does, since the HUD and the radar read it every
## frame. Other ships only check their selection each tick and build a list when something asks for one, so their ticks
## cost nothing per targetable (with every ship gathering, targeting was two thirds of a 100-ship tick).
var keeps_candidates: bool = true
## The selection has been identified (M5-T25, `TargetCategories.is_identified`): it came within the identification range or
## broadcasts. Once identified it stays so while it is selected, so a target that opens the range does not lose its name.
## Kept for a controller that keeps its candidates (the player's).
var selection_identified: bool = false
## The selected capital's subsystem kind (`CapitalSubsystems` key, M10-T18, Q17; by kind since M10-T65, Q60): "" for the whole
## ship. Cleared whenever the selection changes.
var subsystem_key: String = ""
## The part of that kind aimed at now: the nearest one still standing (Q60); "" when none is.
var subsystem_part: String = ""

var _body: RigidBody3D = null
# The list was not built since the last refresh (M4-T34, built on read): the next reader builds it.
var _stale: bool = false
# What the last refresh's list held within reach, light (M4-T34, on read; from the core's rows since M4-T44): each target's
# id, position and broadcast range, so the selection and `select_id` answer as from the list the refresh used to build.
# Valid until a command gathers anew.
var _snap_ids := PackedInt64Array()
var _snap_positions := PackedVector3Array()
var _snap_reach := PackedFloat64Array()
var _snap_valid: bool = false
# Every controller in a tree, so the core can rebind them when its selection check comes or goes (M4-T35); the core this
# one's check runs on, or null.
static var _live: Array[TargetingController] = []
var _sim: SimCore = null


func _init() -> void:
	process_physics_priority = LATE_PRIORITY


func _enter_tree() -> void:
	_live.append(self)
	if _body != null:
		_bind()


func _exit_tree() -> void:
	_live.erase(self)
	_unbind()
	DebugConsole.registry.unregister_owner(self)


func _register_console() -> void:
	TargetingConsole.register(self)


## The body whose position, velocity and nose the targeting works from (the player ship, or an AI's ship), and
## whether this is the player's controller, which registers the `targeting` console provider.
func setup(body: RigidBody3D, register_console: bool = false) -> void:
	_body = body
	if register_console:
		_register_console()
	refresh()
	_bind()


## Sets the sensor range (`TargetingSystem.sensor_range_m`) and tells the core's check, which took the range when it bound.
func set_sensor_range_m(value: float) -> void:
	system.sensor_range_m = value
	if _sim != null and _body != null:
		_sim.watch_selection(self, _body.get_instance_id(), value)


## Binds every controller to the core's selection check, or back to its own tick, as the core and the setting stand.
static func rebind_all() -> void:
	for controller: TargetingController in _live:
		if is_instance_valid(controller) and controller._body != null:
			controller._bind()


# Hands the check to the core when it runs them and this controller only checks its selection; else ticks itself.
func _bind() -> void:
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	var wanted: bool = sim != null and not keeps_candidates and _has_body()
	if not wanted:
		_unbind()
		return
	if _sim == sim:
		return
	_unbind()
	_sim = sim
	sim.watch_selection(self, _body.get_instance_id(), system.sensor_range_m)
	set_physics_process(false)


func _unbind() -> void:
	if _sim != null and is_instance_valid(_sim) and _body != null:
		_sim.unwatch_selection(_body.get_instance_id())
	_sim = null
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	refresh()


## Clears a selection that is gone or out of reach (emits `target_changed` then), and rebuilds the candidates now when the
## controller keeps them.
func refresh() -> void:
	var before: int = system.selected_id()
	if not keeps_candidates:
		_check_selection()
	else:
		_snapshot()
		_note_identified()
	_emit_if_changed(before)


## Applies this tick's combat command: `target_prev` steps back through the targets, `target_ahead` picks the one nearest the
## nose, `target_nearest` toggles between the nearest and the 2nd nearest enemy (M5-T25). All act on candidates gathered
## now, so it does not matter whether the caller runs before this node.
func apply(cmd: CombatCommand) -> void:
	if cmd != null and cmd.subsystem_next and _has_body():
		cycle_subsystem()
	if cmd == null or not (cmd.target_prev or cmd.target_ahead or cmd.target_nearest) or not _has_body():
		return
	var before: int = system.selected_id()
	_gather()
	if cmd.target_nearest:
		var at: Vector3 = _ship_position()
		var pick: int = TargetCategories.tap_pick(system.in_range(at), at, system.own_faction, system.selected_id(), system.ident_range_m)
		if pick != TargetingSystem.NO_TARGET:
			system.select_id(pick, at)
	if cmd.target_prev:
		system.select_prev(_ship_position())
	if cmd.target_ahead:
		system.select_ahead(_ship_position(), _ship_forward())
	_emit_if_changed(before)


## Readout of the selected target from the live ship and target state, or null when nothing is selected.
func selected_readout() -> TargetReadout:
	if not _has_body() or not system.has_selection():
		return null
	var info: TargetInfo = TargetScan.live_info(get_tree(), system.selected_id())
	if info == null:
		return null
	var readout: TargetReadout = TargetingSystem.compute_readout(info, _ship_position(), _body.linear_velocity, _ship_forward())
	readout.lock = Stealth.lock_state(_body.get_instance_id(), info.id)
	_note_subsystem(readout)
	return readout


## Where the selected target, or the part picked on it, is (World); null with none, or without a lock on a stealthy enemy.
func aim_point() -> Variant:
	var readout: TargetReadout = selected_readout()
	return readout.aim_position() if readout != null and readout.is_locked() else null


## The selected target as a capital whose subsystems the pilot may pick: identified, locked if it is a stealthy enemy, and with its
## damage model; else null. The kind picked before a lock is lost is held for when it is back.
func selected_capital() -> CapitalShip:
	if not system.has_selection() or not selection_identified:
		return null
	var marker := instance_from_id(system.selected_id()) as Targetable if is_instance_id_valid(system.selected_id()) else null
	var cap := marker.get_parent() as CapitalShip if marker != null else null
	if cap == null or cap.damage == null:
		return null
	return cap if Stealth.lock_state(body_id(), marker.get_instance_id())[Stealth.Lock.LOCKED] != 0 else null


## The subsystem kinds of the selected capital, each aimed at its standing part nearest the player; empty when it is not one (or
## not identified).
func subsystem_entries() -> Array[Dictionary]:
	var cap: CapitalShip = selected_capital()
	if cap == null or not _has_body():
		return []
	return CapitalSubsystems.list(cap.damage, cap.global_transform.affine_inverse() * _ship_position())


## Aims at subsystem kind `key` of the selected capital ("" the whole ship). Returns whether the selection holds it.
func select_subsystem(key: String) -> bool:
	subsystem_part = ""
	if key.is_empty():
		subsystem_key = ""
		return true
	if CapitalSubsystems.find(subsystem_entries(), key).is_empty():
		return false
	subsystem_key = key
	return true


## The next subsystem kind of the selected capital (the whole ship between the last and the first); `step` -1 goes back.
func cycle_subsystem(step: int = 1) -> void:
	var entries: Array[Dictionary] = subsystem_entries()
	if not entries.is_empty():
		subsystem_key = CapitalSubsystems.cycled(entries, subsystem_key, step)
		subsystem_part = ""


# Names the picked kind on `readout` and where the guns lead: the part aimed at, on the capital now. A kind with nothing left
# standing still shows (destroyed) but gives the aim back to the whole ship (Q60). Nothing for an unidentified target, whose
# parts the pilot cannot tell apart.
func _note_subsystem(readout: TargetReadout) -> void:
	if subsystem_key.is_empty():
		return
	var cap: CapitalShip = selected_capital()
	if cap == null:
		return
	var entry: Dictionary = CapitalSubsystems.find(subsystem_entries(), subsystem_key)
	if entry.is_empty():
		subsystem_key = ""
		subsystem_part = ""
		return
	subsystem_part = entry["part"]
	readout.subsystem = entry
	if bool(entry["works"]):
		readout.aim_offset = cap.global_transform * (entry["point"] as Vector3) - cap.global_position


## Line of sight from the ship to the selected target, World frame, m; zero when nothing is selected. Read live from
## the target node, so it is current even in a tick where this node has not refreshed yet (the ship's brake uses it
## to face the target, §5.5).
func selected_offset() -> Vector3:
	if not _has_body() or not system.has_selection():
		return Vector3.ZERO
	var target := instance_from_id(system.selected_id()) as Targetable
	if target == null or not target.is_inside_tree():
		return Vector3.ZERO
	if not target.is_active():
		var row: TargetInfo = TierTargets.info_of(get_tree(), system.selected_id())
		if row != null:
			return row.position - _ship_position()
	return target.global_position - _ship_position()


## `TargetingSystem.NO_TARGET` (0) when nothing is selected.
func selected_id() -> int:
	return system.selected_id()


## Display name of the selection, or "" when nothing is selected.
func selected_name() -> String:
	if keeps_candidates and _snap_valid:
		return TargetScan.name_of(system.selected_id()) if _snap_ids.has(system.selected_id()) else ""
	var target: TargetInfo = system.selected()
	return target.display_name if target != null else ""


## Selectable targets: in sensor range, nearest first. As of the last refresh when the controller keeps its candidates,
## gathered now when it does not.
func candidates() -> Array[TargetInfo]:
	if not _has_body():
		return []
	if not keeps_candidates:
		var before: int = system.selected_id()
		_gather()
		_emit_if_changed(before)
	else:
		_ensure_list()
	return system.in_range(_ship_position())


## Selects the nearest in-range target hostile to this ship's faction (the AI's choice); clears the selection when there
## is none. Returns whether a hostile is selected.
func select_nearest_hostile() -> bool:
	if not _has_body():
		return false
	var before: int = system.selected_id()
	var found: bool = false
	if keeps_candidates:
		_gather()
		var order: Array[TargetInfo] = system.cycle_order(_ship_position())
		found = not order.is_empty() and Factions.is_hostile(system.own_faction, order[0].faction)
		if found:
			system.select_id(order[0].id, _ship_position())
		else:
			system.clear()
	else:
		var nearest: TargetInfo = TargetScan.nearest_hostile(get_tree(), _body, _ship_position(), system.own_faction, system.sensor_range_m)
		found = nearest != null
		if found:
			_select_alone(nearest)
		else:
			system.clear()
	_emit_if_changed(before)
	return found


## Selects the in-range target with this display name (case-insensitive). Returns false if there is none.
func select_by_name(display_name: String) -> bool:
	if not _has_body():
		return false
	var before: int = system.selected_id()
	_gather()
	var target: TargetInfo = system.find_by_name(display_name, _ship_position())
	if target != null:
		system.select_id(target.id, _ship_position())
	_emit_if_changed(before)
	return target != null


## Selects the in-range target with this id (a `Targetable` instance id: an AI brain's choice), from the candidates of the
## last refresh (on read, from what that refresh's list held), gathering them again only when it is not among them; a
## controller that does not keep its candidates checks that one target alone. Returns whether it is selected.
func select_id(target_id: int) -> bool:
	if not _has_body():
		return false
	var before: int = system.selected_id()
	if before != target_id:
		if not keeps_candidates:
			var target: TargetInfo = TargetScan.selectable(get_tree(), _body, target_id, _ship_position(), system.sensor_range_m)
			if target != null:
				_select_alone(target)
			else:
				_check_selection()
		elif not (_snap_select(target_id) if _snap_valid else system.select_id(target_id, _ship_position())):
			_gather()
			system.select_id(target_id, _ship_position())
	_emit_if_changed(before)
	return system.selected_id() == target_id


## Lets go of `target` if it is the one selected: the gate or bay the ship has just come through, which auto-track would turn it about to.
func let_go_of(target: Targetable) -> void:
	if is_instance_valid(target) and system.selected_id() == target.get_instance_id():
		clear_selection()


func clear_selection() -> void:
	var before: int = system.selected_id()
	system.clear()
	_emit_if_changed(before)


func _gather() -> void:
	if not _has_body() or not is_inside_tree():
		return
	_stale = false
	_snap_valid = false
	system.update(TargetScan.infos(get_tree(), _body, _ship_position(), system.sensor_range_m), _ship_position())


# The refresh on read (M4-T34): notes what the list would hold within reach (in play or in the tier, not its own) from the
# core's rows, as the radar reads them (M4-T44), and clears the selection as `TargetingSystem.update` would over that list;
# the full list waits for its first reader. It reads only rows the core synced this tick; before the tick's first sync (a
# core attached during the tick) there is no snapshot: the selection is checked alone, as an AI ship's is, and every
# reader gathers afresh.
func _snapshot() -> void:
	if not _has_body() or not is_inside_tree():
		return
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim == null or sim.core == null or sim.synced_frame != Engine.get_physics_frames():
		_snap_valid = false
		_stale = true
		_check_selection()
		return
	if int(sim.core.touched_count()) > 0:
		sim.core.resync_touched_now()  # a body moved, parked or changed since the sync is read as it is now
	var contacts: Array = sim.core.radar_contacts(_ship_position(), _body.get_instance_id(), system.sensor_range_m)
	_snap_ids = contacts[0]
	_snap_positions = contacts[1]
	_snap_reach = contacts[3]
	_snap_valid = true
	_stale = true
	if system.has_selection() and not _snap_in_reach(_snap_ids.find(system.selected_id())):
		system.clear()


# Whether snapshot entry `k` is listed and within reach of the ship now (`TargetingSystem.in_range`'s test).
func _snap_in_reach(k: int) -> bool:
	return k >= 0 and TargetingSystem.range_between(_ship_position(), _snap_positions[k]) \
			<= maxf(system.sensor_range_m, _snap_reach[k])


# `TargetingSystem.select_id` over what the last refresh's list held; true when the target was there and within reach.
func _snap_select(target_id: int) -> bool:
	if not _snap_in_reach(_snap_ids.find(target_id)):
		return false
	system.select_listed(target_id)
	return true


# Builds the kept list now if no one has since the last refresh (M4-T34), leaving the selection as the refresh left it;
# true when it did.
func _ensure_list() -> bool:
	if not (keeps_candidates and _stale) or not _has_body() or not is_inside_tree():
		return false
	_stale = false
	system.set_candidates(TargetScan.infos(get_tree(), _body, _ship_position(), system.sensor_range_m))
	return true


# Clears a selection this ship could no longer select, without gathering anything.
func _check_selection() -> void:
	if system.has_selection() and _has_body() and is_inside_tree() and TargetScan.selectable(get_tree(), _body, system.selected_id(), _ship_position(), system.sensor_range_m) == null:
		system.clear()


# Selects a target `TargetScan.selectable` passed, holding it as the only candidate (a controller that does not keep the list).
func _select_alone(target: TargetInfo) -> void:
	var only: Array[TargetInfo] = [target]
	system.update(only, _ship_position())
	system.select_id(target.id, _ship_position())


# Marks the selection identified once it is close enough or broadcasts; it then stays so until the selection changes.
func _note_identified() -> void:
	if selection_identified or not system.has_selection() or not _has_body():
		return
	var target := instance_from_id(system.selected_id()) as Targetable
	if target != null:
		selection_identified = TargetCategories.is_identified(selected_offset().length(),
				target.broadcast_to(_body.get_instance_id()), system.ident_range_m)


func _emit_if_changed(before: int) -> void:
	if system.selected_id() != before:
		subsystem_key = ""
		subsystem_part = ""
		selection_identified = false
		_note_identified()
		if _body != null:
			SimCore.note_selection_changed(_body.get_instance_id(), system.selected_id())  # the core's column (M4-T35)
		target_changed.emit(system.selected_id())


## The body this ship targets from, 0 while it has none.
func body_id() -> int:
	return _body.get_instance_id() if _has_body() else 0


func _has_body() -> bool:
	return _body != null and is_instance_valid(_body) and _body.is_inside_tree()


# Where this ship is: its body, or its row while it flies in the low-attention tier (M4-T23).
func _ship_position() -> Vector3:
	if _body.has_meta(TierDirector.TIER_META):
		var sim: SimCore = SimCore.for_tree(get_tree())
		if sim != null and sim.core != null:
			var row: Vector4 = sim.core.tier_position(_body.get_instance_id())
			if row.w > 0.0:
				return Vector3(row.x, row.y, row.z)
	return _body.global_position


func _ship_forward() -> Vector3:
	return -_body.global_basis.z


## Where this ship is, for the console's ranges.
func ship_position() -> Vector3:
	return _ship_position()
