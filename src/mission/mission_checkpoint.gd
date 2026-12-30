class_name MissionCheckpoint
extends RefCounted
## What a checkpoint keeps of a mission's world, and how a restart puts it back. A restart skips the steps before the checkpoint
## on a fresh world, so what those steps set up is there; this then puts right what the skip cannot know: where the mission's own
## ships were, the routes they had left, who was lost, the objectives' states, the counted losses and the time.
##
## The kept data is JSON-safe (numbers, strings, arrays and dictionaries), so `CheckpointStore` can write it to disk:
## `{time_s, objectives: {id: state}, ships: {name: [x, y, z, nose x, y, z]}, routes: {name: {points, cruise_mps, flown}},
## lost: [names], facts: {name: count}, order}`, the places in meters from the scenario's origin.
##
## Only the ships and buoys the scenario places are kept (`MissionStage.cast`): a step that begins at a checkpoint brings its own
## ships in. Everybody starts at rest, with a whole hull and full magazines, so no restart begins in a hopeless state.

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
	var ships: Dictionary = kept.get("ships", {})
	for actor: String in ships:
		var at: Array = ships[actor]
		if at.size() == 6 and stage.pose_of(actor) != null:
			stage.put(actor, UniversePos.new(float(at[0]), float(at[1]), float(at[2]), stage.system_id),
					Vector3(float(at[3]), float(at[4]), float(at[5])))
	var routes: Dictionary = kept.get("routes", {})
	for actor: String in routes:
		var route: Dictionary = routes[actor]
		var points: Array = (route["points"] as Array).map(func(p: Array) -> Vector3: return JsonFile.vec3(p))
		if stage.fly(actor, points, float(route["cruise_mps"]), bool(route.get("paced", false))).is_empty() and bool(route["flown"]):
			stage.finish_route(actor)
	var facts: Dictionary = kept.get("facts", {})
	for fact: String in facts:
		stage.facts.set_count(StringName(fact), int(facts[fact]))
	var flight: Wing = stage.wings.player_wing() if stage.wings != null else null
	if flight != null and kept.has("order"):
		flight.order = int(kept["order"]) as AiContext.Order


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
