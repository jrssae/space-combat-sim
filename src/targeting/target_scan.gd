class_name TargetScan
extends RefCounted
## What a ship could target now, read from the live targetables and the tier's rows: the lists and picks the `TargetingController`
## asks for. Each call is handed the tree, the ship's body, its position and its sensor range.

# A `TargetInfo` for every targetable this ship could list now (in play, not its own).
static func infos(tree: SceneTree, body: RigidBody3D, ship_pos: Vector3, sensor_range_m: float) -> Array[TargetInfo]:
	var infos: Array[TargetInfo] = []
	for node: Node in tree.get_nodes_in_group(Targetable.GROUP):
		var targetable := node as Targetable
		if targetable == null or body.is_ancestor_of(targetable) or not targetable.is_active():
			continue
		var info: TargetInfo = targetable.to_target_info()
		info.broadcast_range_m = targetable.broadcast_to(body.get_instance_id())
		infos.append(info)
	var rows: TierTargets = tier_rows(tree, body, ship_pos, sensor_range_m)
	for k: int in rows.size():
		infos.append(rows.info(k))
	return infos


# The target with this id if this ship could select it now (in play or in the tier, not its own, within reach), else null.
static func selectable(tree: SceneTree, body: RigidBody3D, target_id: int, ship_pos: Vector3, sensor_range_m: float) -> TargetInfo:
	if target_id == TargetingSystem.NO_TARGET or not is_instance_id_valid(target_id):
		return null
	var target := instance_from_id(target_id) as Targetable
	if target == null or body.is_ancestor_of(target):
		return null
	var at: Vector3 = target.global_position
	var broadcast: float = target.broadcast_to(body.get_instance_id())
	var row: TargetInfo = null
	if not target.is_active():
		row = TierTargets.info_of(tree, target_id)
		if row == null:
			return null
		at = row.position
	if TargetingSystem.range_between(ship_pos, at) > maxf(sensor_range_m, broadcast):
		return null
	var info: TargetInfo = row if row != null else target.to_target_info()
	info.broadcast_range_m = broadcast
	return info


# Target `target_id`'s display name (a tier ship's parked targetable keeps its name), or "" once it is gone.
static func name_of(target_id: int) -> String:
	var target := instance_from_id(target_id) as Targetable if is_instance_id_valid(target_id) else null
	return target.display_name if target != null else ""


# The target with this id as it is now (a live targetable, or a tier ship's row), or null when it is neither.
static func live_info(tree: SceneTree, target_id: int) -> TargetInfo:
	var target := instance_from_id(target_id) as Targetable if is_instance_id_valid(target_id) else null
	if target == null or not target.is_inside_tree():
		return null
	# Behind a pause (the target menu, the pause menu) nothing processes, yet the target is still there to read.
	if target.is_active() or (tree.paused and target.is_visible_in_tree()):
		return target.to_target_info()
	return TierTargets.info_of(tree, target_id)


# The tier ships this ship could list now.
static func tier_rows(tree: SceneTree, body: RigidBody3D, ship_pos: Vector3, sensor_range_m: float) -> TierTargets:
	return TierTargets.gather(tree, ship_pos, body.get_instance_id(), sensor_range_m)


# The nearest targetable hostile to this ship within its reach, ties to the lower id, or null. The same pick as the head of
# `TargetingSystem.cycle_order`, without building a list.
static func nearest_hostile(tree: SceneTree, body: RigidBody3D, ship_pos: Vector3, own_faction: StringName, sensor_range_m: float) -> TargetInfo:
	var hostile: Dictionary = {}  # faction -> hostile to this ship, looked up once per faction
	var best: Targetable = null
	var best_id: int = 0
	var best_range: float = INF
	for node: Node in tree.get_nodes_in_group(Targetable.GROUP):
		var targetable := node as Targetable
		if targetable == null or targetable.role == Targetable.Role.BEACON or body.is_ancestor_of(targetable) or not targetable.is_active():
			continue
		var faction: StringName = targetable.faction_seen_by(own_faction)
		if not hostile.has(faction):
			hostile[faction] = Factions.is_hostile(own_faction, faction)
		if not hostile[faction]:
			continue
		var r: float = TargetingSystem.range_between(ship_pos, targetable.global_position)
		if r > maxf(sensor_range_m, targetable.broadcast_to(body.get_instance_id())):
			continue
		if best_id == 0 or r < best_range or (r == best_range and targetable.get_instance_id() < best_id):
			best = targetable
			best_id = targetable.get_instance_id()
			best_range = r
	var rows: TierTargets = tier_rows(tree, body, ship_pos, sensor_range_m)
	var best_row: int = -1
	for k: int in rows.size():
		var faction: StringName = rows.factions[k]
		if not hostile.has(faction):
			hostile[faction] = Factions.is_hostile(own_faction, faction)
		if not hostile[faction]:
			continue
		var r: float = TargetingSystem.range_between(ship_pos, rows.positions[k])
		if best_id == 0 or r < best_range or (r == best_range and rows.ids[k] < best_id):
			best_row = k
			best_id = rows.ids[k]
			best_range = r
	if best_row >= 0:
		return rows.info(best_row)
	return best.to_target_info() if best != null else null
