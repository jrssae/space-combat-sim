class_name MissionCheckpoint
extends RefCounted
## What a checkpoint keeps of a mission's world, and how a restart puts it back. A restart skips the steps before the checkpoint
## on a fresh world, so what those steps set up is there; this then puts right what the skip cannot know: where the mission's own
## ships were, the routes they had left, who was lost, the objectives' states, the counted losses and the time.
##
## The kept data is JSON-safe (numbers, strings, arrays and dictionaries), so `CheckpointStore` can write it to disk:
## `{time_s, objectives: {id: state}, ships: {name: [x, y, z, nose x, y, z]}, routes: {name: {points, cruise_mps, flown}},
## lost: [names], facts: {name: count}, order, carriers: (`MissionCarriers.keep`)}`, the places in meters from the scenario's origin.
##
## Only the ships and buoys the scenario places are kept (`MissionStage.cast`), and a raid's carrier still in play: a step that
## begins at a checkpoint brings its own ships in. The mission's own ships start at rest, with a whole hull and full magazines,
## so no restart begins in a hopeless state. A ship on an autopilot (docking, in the bay, launching, in a gate) is left where the
## skipped steps put it: at rest on the lane or on a rack it could not go on.

## The facts that outlive a restart; the others count what the steps wait for, and begin at 0 again.
const FACTS: Array[StringName] = [&"gate_jumps", &"starfuries_lost", &"civilians_lost", &"buoys_lost", &"capitals_destroyed"]


## The world of the running mission `m` now.
static func keep(m: MissionApiCore) -> Dictionary:
	var out: Dictionary = {"time_s": m.world.time_s, "objectives": {}}
	for entry: Dictionary in m.book.snapshot():
		out["objectives"][String(entry["id"])] = String(entry["state"])
	var stage: MissionStage = m.stage
	if stage == null:
		return out
	out.merge({"ships": {}, "routes": {}, "lost": [], "facts": {}})
	var origin := UniversePos.new(0.0, 0.0, 0.0, stage.system_id)
	for actor: String in stage.cast:
		if stage.on_autopilot(actor):
			continue
		var pose: Variant = stage.pose_of(actor)
		if pose == null:
			(out["lost"] as Array).append(actor)
			continue
		var combatant: Combatant = stage.combatant_of(actor)
		if combatant == null:
			continue  # a buoy still standing is where the scenario puts it
		var nose: Vector3 = -(pose as Transform3D).basis.z.normalized()
		out["ships"][actor] = _numbers(origin.offset_to(stage.world.to_universe((pose as Transform3D).origin))) + _numbers(nose)
		var route: Dictionary = _route_left(combatant, origin)
		if not route.is_empty():
			out["routes"][actor] = route
	out["carriers"] = MissionCarriers.keep(stage, origin)
	for fact: StringName in FACTS:
		out["facts"][String(fact)] = stage.facts.count_of(fact)
	var flight: Wing = stage.wings.player_wing() if stage.wings != null else null
	if flight != null and flight.order != AiContext.Order.ATTACK_MY_TARGET:  # an attack order dies with its target
		out["order"] = int(flight.order)
	return out


## Puts the world kept in `kept` back into the running mission `m`, on a world the skipped steps have just set up.
static func put_back(m: MissionApiCore, kept: Dictionary) -> void:
	m.world.time_s = maxf(float(kept.get("time_s", 0.0)), m.world.time_s)
	m.book.restore(kept.get("objectives", {}), m.world)
	var stage: MissionStage = m.stage
	if stage == null:
		return
	for actor: Variant in kept.get("lost", []):
		stage.release(String(actor))
	MissionCarriers.put_back(stage, kept.get("carriers", []), UniversePos.new(0.0, 0.0, 0.0, stage.system_id))
	var ships: Dictionary = kept.get("ships", {})
	for actor: String in ships:
		var at: Array = ships[actor]
		if stage.pose_of(actor) != null:
			stage.put(actor, UniversePos.new(float(at[0]), float(at[1]), float(at[2]), stage.system_id),
					Vector3(float(at[3]), float(at[4]), float(at[5])))
	var routes: Dictionary = kept.get("routes", {})
	for actor: String in routes:
		var route: Dictionary = routes[actor]
		var points: Array = (route["points"] as Array).map(func(p: Array) -> Vector3: return JsonFile.vec3(p))
		if stage.fly(actor, points, float(route["cruise_mps"]), bool(route["paced"])).is_empty() and bool(route["flown"]):
			stage.finish_route(actor)
	var facts: Dictionary = kept.get("facts", {})
	for fact: String in facts:
		stage.facts.set_count(StringName(fact), int(facts[fact]))
	var flight: Wing = stage.wings.player_wing() if stage.wings != null else null
	if flight != null and kept.has("order"):
		flight.order = int(kept["order"]) as AiContext.Order


## Why `checkpoint`, read from a file, is not what a mission saves, or "": one that is not whole would be put back in part.
static func problem(checkpoint: Dictionary) -> String:
	var world: Variant = checkpoint.get("world")
	if not (checkpoint.get("label") is String) or not (checkpoint.get("notes") is Dictionary) or not (world is Dictionary) \
			or not is_table(checkpoint.get("counters", {}), func(v: Variant) -> bool: return is_number(v)):
		return "the checkpoint is not whole"
	var kept: Dictionary = world
	if not is_number(kept.get("time_s")):
		return "time_s must be a number"
	var states: Array[String] = [String(ObjectiveBook.HIDDEN), String(ObjectiveBook.ACTIVE), String(ObjectiveBook.DONE), String(ObjectiveBook.FAILED)]
	var shapes: Dictionary = {"objectives": func(v: Variant) -> bool: return states.has(str(v)), "ships": is_pose,
			"routes": _is_route, "facts": is_number}
	for key: String in shapes:
		if not is_table(kept.get(key), shapes[key]):
			return "%s is not whole" % key
	if not (kept.get("lost") is Array) or not (kept["lost"] as Array).all(func(v: Variant) -> bool: return v is String):
		return "lost must be a list of names"
	if kept.has("order") and (not is_number(kept["order"]) or not AiContext.Order.values().has(int(kept["order"]))):
		return "order is no wing order"
	return MissionCarriers.problem(kept.get("carriers"))


## Whether `raw` is an object whose every value passes `fits`.
static func is_table(raw: Variant, fits: Callable) -> bool:
	return raw is Dictionary and (raw as Dictionary).values().all(fits)


static func is_number(raw: Variant) -> bool:
	return (raw is float or raw is int) and is_finite(float(raw))


## Whether `raw` is a kept place: `[x, y, z, nose x, y, z]` with a nose that points somewhere.
static func is_pose(raw: Variant) -> bool:
	return raw is Array and (raw as Array).size() == 6 and (raw as Array).all(is_number) \
			and Vector3(float(raw[3]), float(raw[4]), float(raw[5])).length() > 0.5


static func _is_route(raw: Variant) -> bool:
	if not (raw is Dictionary) or not ((raw as Dictionary).get("points") is Array):
		return false
	var route: Dictionary = raw
	return not (route["points"] as Array).is_empty() and (route["points"] as Array).all(JsonFile.is_vec3) \
			and is_number(route.get("cruise_mps")) and float(route["cruise_mps"]) > 0.0 and route.get("flown") is bool \
			and route.get("paced") is bool


# What `combatant` has left to fly of the route it leads: from the waypoint it flies to, its last one alone once flown.
static func _route_left(combatant: Combatant, origin: UniversePos) -> Dictionary:
	var path: BehaviourFollowPath = MissionPilots.path_of(combatant)
	var route: Route = MissionPilots.route_of(combatant)
	if path == null or route == null or route.count() == 0 or route.loop:
		return {}
	var flown: bool = path.phase == BehaviourFollowPath.Phase.DONE
	var points: Array = []
	for i: int in range(route.count() - 1 if flown else clampi(path.index, 0, route.count() - 1), route.count()):
		points.append(_numbers(origin.offset_to(route.waypoint(i).position)))
	return {"points": points, "cruise_mps": route.cruise_mps, "paced": route.pace == Route.PACE_PLAYER, "flown": flown}


static func _numbers(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
