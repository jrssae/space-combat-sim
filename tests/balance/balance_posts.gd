class_name BalancePosts
extends RefCounted
## The balance fights whose side a stands still: a moored station, or a group of platforms. Lays that side out, says where its enemies come
## from, and measures how much of a group of platforms reaches its enemy. For `BalanceFightRunner`; static.

## Where the enemies come from, by seed: how far above the side's level, degrees, and this much farther round it each time.
const SLOPES_DEG: Array[float] = [0.0, 35.0, -35.0, 60.0, -60.0]
const BEARING_RAD: float = 1.3


## The row's line of side a that stands still, {} for a side of ships.
static func line_of(row: Dictionary) -> Dictionary:
	for line: Dictionary in (row.get("a", {}) as Dictionary).get("capitals", []):
		if ShipCatalog.is_station(StringName(line["type"])) or ShipCatalog.is_platform(StringName(line["type"])):
			return line
	return {}


static func is_station(line: Dictionary) -> bool:
	return not line.is_empty() and ShipCatalog.is_station(StringName(line["type"]))


static func is_platforms(line: Dictionary) -> bool:
	return not line.is_empty() and ShipCatalog.is_platform(StringName(line["type"]))


## Puts the side in the world around `at` as the game lays it out: one station, or the platforms in their mesh.
static func spawn(world: WorldFrame, line: Dictionary, faction: StringName, at: Vector3) -> Array[CapitalShip]:
	if is_platforms(line):
		var entry: Dictionary = {"type": line["type"], "faction": String(faction), "name": "PLATFORM", "count": line["count"]}
		entry.merge(line.get("mesh", {}))
		return PlatformMesh.spawn(world, entry, world.to_universe(at))
	var post: CapitalShip = CapitalShip.create(StringName(line["type"]), faction, "POST", world.rest_velocity())
	world.spawn(post, world.to_universe(at))
	return [post]


## The way to where the seed's enemies start: a bearing and a height of its own, since these guns must answer all round.
static func toward(seed_value: int) -> Vector3:
	var slope: float = deg_to_rad(SLOPES_DEG[(seed_value - 1) % SLOPES_DEG.size()])
	return Vector3.RIGHT.rotated(Vector3.BACK, slope).rotated(Vector3.UP, BEARING_RAD * seed_value)


## Fighters that escort a carrier hold their post beside it. Against a moored station they are sent at it, as a raid is.
static func send_at(post: CapitalShip, raiders: Array[Combatant]) -> void:
	for c: Combatant in raiders:
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot != null:
			pilot.context.guard_name = ""
			pilot.context.objective_name = post.targetable.display_name


## The warships of one side that still fight, out of the runner's (`caps`).
static func in_play(caps: Array[Dictionary], side: int) -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for d: Dictionary in caps:
		if d["side"] == side and String(d["how"]).is_empty() and is_instance_valid(d["ship"]):
			out.append(d["ship"])
	return out


## How far the enemy of a group of platforms is from their middle, m, and how many of them have its near side within their guns' reach.
static func reach_of(platforms: Array[CapitalShip], foe: CapitalShip) -> Array:
	var gun: String = CapitalData.hull_entry(String(platforms[0].type_id))["weapons"].keys()[0]
	var limit: float = (load("res://assets/weapons/%s.tres" % gun) as WeaponSpec).turret_range_m + foe.half_extents().length()
	var middle: Vector3 = Vector3.ZERO
	var within: int = 0
	for ship: CapitalShip in platforms:
		middle += ship.global_position / platforms.size()
		within += 1 if ship.global_position.distance_to(foe.global_position) <= limit else 0
	return [roundi(middle.distance_to(foe.global_position)), within]


## The seconds flown with the enemy in play (`reach`, a `reach_of` each): with any platform reaching it, how many did then, and where it kept.
static func reach_line(reach: Array) -> Dictionary:
	var within: Array = reach.filter(func(r: Array) -> bool: return r[1] > 0)
	var far: Array = reach.map(func(r: Array) -> int: return r[0])
	far.sort()
	var sum: float = within.reduce(func(total: float, r: Array) -> float: return total + r[1], 0.0)
	return {"s": reach.size(), "within_s": within.size(), "platforms": snappedf(sum / maxi(within.size(), 1), 0.1),
			"median_m": far[far.size() / 2] if not far.is_empty() else -1}
