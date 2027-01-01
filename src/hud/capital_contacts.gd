class_name CapitalContacts
extends RefCounted
## The capital ships the HUD may mark this frame (M8-T08): every capital targetable in play, a tier-parked one where its row flies,
## as `{id, position, radius_m, label, faction, role, unknown, told_m}` (World-local; `id` is the targetable's, as the selection's). Capitals are few, so
## a walk of their own group is cheap; `CapitalMarksLayout` decides which get a marker. A hostile stealthy one is not there past
## the sensors, and `unknown` (with no class to read) until it is near enough to tell or locked; `told_m` is
## how near that is, 0 for a ship that keeps no secret.


## The capitals of `tree` within `max_range_m` of `own_body`, not its own.
static func gather(tree: SceneTree, own_body: Node3D, max_range_m: float,
		sensor_range_m: float = TargetingSystem.SENSOR_RANGE_M, ident_range_m: float = TargetCategories.IDENT_RANGE_M) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if tree == null or own_body == null or not own_body.is_inside_tree():
		return out
	var own: Vector3 = own_body.global_position
	for node: Node in tree.get_nodes_in_group(Targetable.CAPITAL_GROUP):
		var t := node as Targetable
		var body := t.get_parent() as Node3D if t != null else null
		if body == null or not t.is_inside_tree() or own_body.is_ancestor_of(t):
			continue
		var tiered: bool = body.has_meta(TierDirector.TIER_META)
		if not tiered and not t.is_active():
			continue  # parked in its pool, docked or destroyed
		var at: Vector3 = TierDirector.flying_position(body) if tiered else body.global_position
		var range_m: float = at.distance_to(own)
		if range_m > max_range_m:
			continue
		var heard_m: float = t.broadcast_to(own_body.get_instance_id())
		var silent: bool = heard_m < t.broadcast_range_m
		if silent and range_m > sensor_range_m:
			continue
		var unknown: bool = silent and not TargetCategories.is_identified(range_m, heard_m, ident_range_m)
		var told_m: float = 0.0
		if Stealth.level_of(body.get_instance_id()) != Stealth.Level.NONE:
			told_m = ident_range_m if Stealth.hides(body.get_instance_id()) else Stealth.sight_of(own_body.get_instance_id())
		var hull: Damageable = Damageable.of(body)
		out.append({"id": t.get_instance_id(), "position": at, "radius_m": hull.bounding_radius if hull != null else 0.0,
				"label": TargetMenu.UNKNOWN_LABEL if unknown else t.class_label if not t.class_label.is_empty() else t.display_name,
				"faction": t.faction, "role": t.role, "unknown": unknown, "told_m": told_m})
	return out
