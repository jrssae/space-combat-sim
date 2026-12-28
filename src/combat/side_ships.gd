class_name SideShips
extends RefCounted
## The ships of one side in play and where they are, for a look that asks "is one of them near this place": it stops at the first
## in reach, and measures none when the whole side is out of reach.

## Rounding must not leave out a ship just in reach.
const BOX_SLACK_M: float = 1.0

var faction: StringName = &""
## The places of its ships, in the order they were given.
var places: PackedVector3Array = PackedVector3Array()
## What the caller knows each ship by: its place in the caller's own list.
var ids: PackedInt32Array = PackedInt32Array()
## Distances measured so far, for the tests.
var measured: int = 0

var _box: AABB = AABB()


func _init(p_faction: StringName) -> void:
	faction = p_faction


func add(id: int, at: Vector3) -> void:
	_box = _box.expand(at) if not places.is_empty() else AABB(at, Vector3.ZERO)
	places.append(at)
	ids.append(id)


## The first of its ships within `reach_m` of `at`, as its number in `places`, or -1.
func first_near(at: Vector3, reach_m: float) -> int:
	if at.distance_to(at.clamp(_box.position, _box.end)) > reach_m + BOX_SLACK_M:
		return -1
	for i: int in places.size():
		measured += 1
		if places[i].distance_to(at) <= reach_m:
			return i
	return -1


## Whether a ship of `sides` that is an enemy of `faction` is within `reach_m` of `at`. `foes` keeps the enemies of each side asked for.
static func enemy_near(sides: Array[SideShips], foes: Dictionary[StringName, Array], faction: StringName, at: Vector3, reach_m: float) -> bool:
	if not foes.has(faction):
		foes[faction] = sides.filter(func(side: SideShips) -> bool: return Factions.is_hostile(faction, side.faction))
	for side: SideShips in foes[faction]:
		if side.first_near(at, reach_m) >= 0:
			return true
	return false


## The side of `faction` in `sides`, added when it has none yet.
static func of(sides: Array[SideShips], faction: StringName) -> SideShips:
	for side: SideShips in sides:
		if side.faction == faction:
			return side
	sides.append(SideShips.new(faction))
	return sides[-1]
