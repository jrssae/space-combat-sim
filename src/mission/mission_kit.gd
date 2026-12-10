class_name MissionKit
extends RefCounted
## Small helpers mission scripts share, so each script holds only what is its own: a place in the scenario, a run of numbered
## names, a line of ships across a heading, a ship riding in on a carrier, and a wave spawned along such a line. Static and
## stateless; every world change still goes through `m`, so a skipped step behaves as the API says.
##
##     var names: PackedStringArray = MissionKit.names("RAIDER", 1, 4)          # RAIDER 1 .. RAIDER 4
##     MissionKit.spawn_wave(m, MissionKit.carried(RAIDER, "RAIDER CARRIER"), names, Vector3(0, 0, -9000), Vector3.RIGHT,
##             150.0, "player")
##     await m.until(TriggerSpec.near_point("player", MissionKit.at(m, Vector3(0, 0, -2000)), 1000.0))


## The point `point` (metres from the scenario's origin) as a place in the mission's star system, for a trigger or `m.gather`.
static func at(m: MissionApi, point: Vector3) -> UniversePos:
	return UniversePos.new(point.x, point.y, point.z, m.world.system_id)


## `count` names numbered on from `first`: `names("RAIDER", 7, 3)` is RAIDER 7, RAIDER 8, RAIDER 9.
static func names(prefix: String, first: int, count: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i: int in count:
		out.append("%s %d" % [prefix, first + i])
	return out


## `count` points `spacing_m` apart along `side`, centred on `centre`: where a wave's ships appear side by side.
static func line_up(centre: Vector3, side: Vector3, spacing_m: float, count: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in count:
		out.append(centre + side * spacing_m * (i - (count - 1) * 0.5))
	return out


## A copy of the spawn entry `template` that rides in docked on a carrier named `carrier_name`: the carrier jumps in, launches
## it, and as a named actor can be asked for destroyed.
static func carried(template: Dictionary, carrier_name: String) -> Dictionary:
	var out: Dictionary = template.duplicate(true)
	out["carrier"] = {"arrival": "docked", "name": carrier_name}
	return out


## Spawns one ship of `template` per name in `wave_names`, lined up across `side` at `centre` (`line_up`), and sends each at
## `target` when one is given. `template` is a spawn entry without `name` and `offset`; it is copied for each ship.
static func spawn_wave(m: MissionApi, template: Dictionary, wave_names: PackedStringArray, centre: Vector3, side: Vector3,
		spacing_m: float, target: String = "") -> void:
	var points: PackedVector3Array = line_up(centre, side, spacing_m, wave_names.size())
	for i: int in wave_names.size():
		var spawn: Dictionary = template.duplicate(true)
		spawn["name"] = wave_names[i]
		spawn["offset"] = [points[i].x, points[i].y, points[i].z]
		m.spawn(spawn)
		if not target.is_empty():
			m.send(wave_names[i], target)
