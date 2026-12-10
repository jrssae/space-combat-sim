class_name MissionTriggers
extends RefCounted
## The triggers a mission script has in play beside its objectives': the one its step waits on (`until`) and its `when`
## reactions. The API asks which actors they watch, so the snapshot keeps those up to date.

## The triggers the waiting step looks at.
var live: Array[Trigger] = []
## `when`: {trigger, action}, each dropped once it has run.
var reactions: Array[Dictionary] = []


## `condition` as a trigger: a `Trigger` as it is, or built from its JSON dictionary; null (with an error) when it is not one.
func trigger_of(condition: Variant, world: MissionWorld) -> Trigger:
	if condition is Trigger:
		return condition as Trigger
	var made: Dictionary = TriggerSpec.from_dict(condition, world.system_id)
	if not bool(made["ok"]):
		push_error("Mission: until: %s" % made["error"])
		return null
	return made["trigger"] as Trigger


## Arms `condition` and keeps `action` to run once at the first tick it holds; nothing once the mission has `ended`.
func when(condition: Variant, action: Callable, world: MissionWorld, ended: Callable) -> void:
	var trigger: Trigger = trigger_of(condition, world)
	if trigger == null or ended.call():
		return
	trigger.arm(world)
	reactions.append({"trigger": trigger, "action": action})


## Runs the `when` actions whose trigger holds now, each once, until the mission has `ended`.
func react(world: MissionWorld, ended: Callable) -> void:
	var i: int = 0
	while i < reactions.size() and not ended.call():
		var reaction: Dictionary = reactions[i]
		if (reaction["trigger"] as Trigger).check(world):
			reactions.remove_at(i)
			(reaction["action"] as Callable).call()
		else:
			i += 1


## The actor names `objective_triggers`, the live triggers and the reactions read (lower case, once each), plus `waypoint`'s.
func watched(objective_triggers: Array[Trigger], waypoint: String) -> PackedStringArray:
	var seen: Dictionary = {}
	var out := PackedStringArray()
	var triggers: Array[Trigger] = objective_triggers
	triggers.append_array(live)
	for reaction: Dictionary in reactions:
		triggers.append(reaction["trigger"])
	for trigger: Trigger in triggers:
		for actor: String in trigger.actors():
			var k: String = MissionWorld.key(actor)
			if not seen.has(k):
				seen[k] = true
				out.append(k)
	if not waypoint.is_empty() and not seen.has(MissionWorld.key(waypoint)):
		out.append(MissionWorld.key(waypoint))
	return out


## Drops every trigger in play: the mission ended, or its runner let go (a reaction's action may hold the API).
func clear() -> void:
	live.clear()
	reactions.clear()
