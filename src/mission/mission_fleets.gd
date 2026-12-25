class_name MissionFleets
extends RefCounted
## A mission's whole fleets: `MissionApi.spawn_fleet` and `send_fleet_away`, done by the scene's `FleetSpawner`. Static.


## Brings in the fleet of `entry`, a scenario's `fleets` line plus `anchor`; "" or why not.
static func spawn(stage: MissionStage, entry: Dictionary) -> String:
	var spawner: FleetSpawner = _spawner(stage)
	if spawner == null:
		return "no fleets in this scene"
	var line: Dictionary = entry.duplicate()
	var anchor: String = str(line.get("anchor", "origin"))
	line.erase("anchor")
	if anchor != "origin" and anchor != "player":
		return "anchor must be \"origin\" or \"player\""
	var read: Variant = ScenarioFleets.read([line], stage.system_id, "spawn_fleet")
	if read is String:
		return read
	var one: Dictionary = (read as Array[Dictionary])[0]
	if anchor == "player" and stage.player != null and stage.player.ship != null:
		var at: UniversePos = one["at"]
		one["at"] = stage.world.to_universe(stage.player.ship.global_position).plus_local(Vector3(at.x, at.y, at.z))
	spawner.add(one)
	return ""


## Sends the fleet called `fleet_name` (its file's id, or its name) away; "" or why not.
static func send_away(stage: MissionStage, fleet_name: String) -> String:
	var spawner: FleetSpawner = _spawner(stage)
	var group: FleetGroup = spawner.find(fleet_name) if spawner != null else null
	return "no fleet '%s' in the scene" % fleet_name if group == null else spawner.leave(group)


static func _spawner(stage: MissionStage) -> FleetSpawner:
	return stage.world.get_node_or_null(NodePath(FleetSpawner.NODE_NAME)) as FleetSpawner if stage.world != null else null
