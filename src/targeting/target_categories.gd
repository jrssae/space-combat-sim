class_name TargetCategories
extends RefCounted
## The target menu's categories (architecture §18.19, M5-T25), pure: which category a candidate falls in for a pilot of a given
## faction at a given place, the nearest few of a category, and the target button's tap. Built from a candidate list on demand
## (the menu opening, a tap), never per tick.
##
## A contact is identified within `IDENT_RANGE_M` (the AI's sensor range) or when it broadcasts (allies, civilians and nav
## buoys carry transponders); anything else is UNKNOWN whatever it really is. An identified contact is a nav beacon
## (NAVIGATION), hostile (ENEMIES), a civilian ship or one of a neutral people (CIVILIAN), or friendly (ALLIES). OBJECTIVES
## holds no candidates: the menu fills it from the mission.

enum Category { ENEMIES, ALLIES, CIVILIAN, UNKNOWN, NAVIGATION, OBJECTIVES }

## Beyond this a contact with no transponder cannot be told apart, m (`ContactScan.SENSOR_RANGE_M`).
const IDENT_RANGE_M: float = 5000.0
## A hostile warship is bigger and told from farther. It is not asked for here: the core gives such a ship a broadcast of
## `Stealth.NAMED_M` from this near, so every reader of a contact's broadcast has it.
const CAPITAL_IDENT_M: float = 1.5 * IDENT_RANGE_M
## Contacts a category's ring shows at most besides "none" (the launch base counts among them): a ring has at most eight slices
## (Q176), so seven and NONE, or six, MORE and NONE when there are more.
const RING_SIZE: int = 7
## Contacts a group of the target menu's list holds at most (Q176).
const LIST_GROUP_MAX: int = 99
## A node that can be the player's launch base (a station, later a carrier) joins this group and carries `home_id` (the id a
## scenario's `player.home` names) and `targetable`: the target menu pins it in ALLIES while it is a candidate.
const LAUNCH_BASES: StringName = &"launch_bases"
## The first ring, clockwise from the top.
const ORDER: Array[Category] = [Category.ENEMIES, Category.ALLIES, Category.CIVILIAN, Category.UNKNOWN, Category.NAVIGATION,
		Category.OBJECTIVES]
const NAMES: Dictionary = {Category.ENEMIES: "ENEMIES", Category.ALLIES: "ALLIES", Category.CIVILIAN: "CIVILIAN",
		Category.UNKNOWN: "UNKNOWN", Category.NAVIGATION: "NAVIGATION", Category.OBJECTIVES: "OBJECTIVES"}
## Each category's colour: the one source of every HUD colour that tells what a contact is: the menu, the radar,
## the target box, the preview's title, the far capitals' marks and a speaker's callsign. Nothing else picks one, so no hull
## type has a colour of its own.
const COLORS: Dictionary = {Category.ENEMIES: Factions.HOSTILE_COLOR, Category.ALLIES: Factions.FRIENDLY_COLOR,
		Category.CIVILIAN: Factions.CIVILIAN_COLOR, Category.UNKNOWN: Factions.UNIDENTIFIED_COLOR,
		Category.NAVIGATION: Color(0.33, 0.9, 0.9), Category.OBJECTIVES: Color(1.0, 0.85, 0.29)}
## The categories a contact on the radar can be, in `Category` order (`radar_kernel::CATEGORY_*`).
const RADAR_CATEGORIES: int = 5


## Whether a contact at `range_m` with this broadcast range can be told apart.
static func is_identified(range_m: float, broadcast_range_m: float, ident_range_m: float = IDENT_RANGE_M) -> bool:
	return range_m <= ident_range_m or broadcast_range_m > 0.0


## The category of `info` for a pilot of `own_faction` at `own_position`.
static func category_of(info: TargetInfo, own_position: Vector3, own_faction: StringName,
		ident_range_m: float = IDENT_RANGE_M) -> Category:
	return _category(info, TargetingSystem.range_between(own_position, info.position), own_faction, ident_range_m)


## Every candidate by category, each list nearest first (ties by id): `{Category: Array[TargetInfo]}`, every category present.
static func sort_all(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName,
		ident_range_m: float = IDENT_RANGE_M) -> Dictionary:
	var ranges: Dictionary = {}
	var out: Dictionary = {}
	for category: Category in ORDER:
		var empty: Array[TargetInfo] = []
		out[category] = empty
	for info: TargetInfo in candidates:
		var r: float = info.range_from(own_position) if info.station else TargetingSystem.range_between(own_position, info.position)
		ranges[info.id] = r
		(out[_category(info, r, own_faction, ident_range_m)] as Array[TargetInfo]).append(info)
	for category: Category in ORDER:
		(out[category] as Array[TargetInfo]).sort_custom(func(a: TargetInfo, b: TargetInfo) -> bool:
			var pa: int = _priority(a, category)
			var pb: int = _priority(b, category)
			var ra: float = ranges[a.id]
			var rb: float = ranges[b.id]
			return pa < pb or (pa == pb and (ra < rb or (ra == rb and a.id < b.id))))
	return out


## The count of every category and its nearest `limit` candidates, nearest first (ties by id; in NAVIGATION the places that offer an
## interaction before the rest), in one pass with no full sort:
## `{"counts": {Category: int}, "nearest": {Category: Array[TargetInfo]}}`. What the menu and the tap read.
## `pinned_id` (the launch base's target id, 0 for none) comes first in its category whatever its range.
static func summarise(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName, limit: int = RING_SIZE,
		ident_range_m: float = IDENT_RANGE_M, pinned_id: int = 0) -> Dictionary:
	var counts: Dictionary = {}
	var nearest_of: Dictionary = {}
	var ranges_of: Dictionary = {}
	var priorities_of: Dictionary = {}
	for category: Category in ORDER:
		var empty: Array[TargetInfo] = []
		counts[category] = 0
		nearest_of[category] = empty
		ranges_of[category] = PackedFloat64Array()
		priorities_of[category] = PackedInt32Array()
	var hostile: Dictionary = {}  # faction -> relation to `own_faction`, looked up once per faction
	for info: TargetInfo in candidates:
		var r: float = info.range_from(own_position) if info.station else TargetingSystem.range_between(own_position, info.position)
		if not hostile.has(info.faction):
			hostile[info.faction] = Factions.relation(own_faction, info.faction)
		var category: Category = _category_for(info, r, hostile[info.faction], ident_range_m)
		counts[category] += 1
		var kept: Array[TargetInfo] = nearest_of[category]
		var ranges: PackedFloat64Array = ranges_of[category]
		var priorities: PackedInt32Array = priorities_of[category]
		var p: int = _priority(info, category, pinned_id)
		# Its place among the nearest kept so far; beyond the last of a full list it is dropped.
		var at: int = kept.size()
		while at > 0 and (p < priorities[at - 1] or (p == priorities[at - 1]
				and (r < ranges[at - 1] or (r == ranges[at - 1] and info.id < kept[at - 1].id)))):
			at -= 1
		if at >= limit:
			continue
		kept.insert(at, info)
		ranges.insert(at, r)
		priorities.insert(at, p)
		if kept.size() > limit:
			kept.pop_back()
			ranges.remove_at(limit)
			priorities.remove_at(limit)
		ranges_of[category] = ranges
		priorities_of[category] = priorities
	return {"counts": counts, "nearest": nearest_of}


## Every candidate by category, each nearest first (by id on a tie), at most `limit` a category: the target menu's list (Q176).
## Range alone orders it; nothing is pinned. One pass and one native sort a category.
static func grouped(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName, limit: int = LIST_GROUP_MAX,
		ident_range_m: float = IDENT_RANGE_M) -> Dictionary:
	var keyed: Dictionary = {}
	for category: Category in ORDER:
		keyed[category] = []
	var hostile: Dictionary = {}
	for i: int in candidates.size():
		var info: TargetInfo = candidates[i]
		var r: float = info.range_from(own_position) if info.station else TargetingSystem.range_between(own_position, info.position)
		if not hostile.has(info.faction):
			hostile[info.faction] = Factions.relation(own_faction, info.faction)
		(keyed[_category_for(info, r, hostile[info.faction], ident_range_m)] as Array).append([r, info.id, i])
	var out: Dictionary = {}
	for category: Category in ORDER:
		var rows: Array = keyed[category]
		rows.sort()
		var listed: Array[TargetInfo] = []
		for k: int in mini(rows.size(), maxi(limit, 0)):
			listed.append(candidates[int(rows[k][2])])
		out[category] = listed
	return out


## The nearest `limit` candidates of `category`, nearest first.
static func nearest(candidates: Array[TargetInfo], category: Category, own_position: Vector3, own_faction: StringName,
		limit: int = RING_SIZE, ident_range_m: float = IDENT_RANGE_M) -> Array[TargetInfo]:
	return summarise(candidates, own_position, own_faction, maxi(limit, 0), ident_range_m)["nearest"][category]


## The target button's tap: the id of the nearest enemy, or of the 2nd nearest when the nearest is already selected (the next
## tap goes back to the nearest). With no identified enemy the unknown contacts stand in, so a tap is never dead while
## something is out there. `TargetingSystem.NO_TARGET` when there is neither.
static func tap_pick(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName, selected_id: int,
		ident_range_m: float = IDENT_RANGE_M) -> int:
	var nearest_of: Dictionary = summarise(candidates, own_position, own_faction, 2, ident_range_m)["nearest"]
	var pool: Array[TargetInfo] = nearest_of[Category.ENEMIES]
	if pool.is_empty():
		pool = nearest_of[Category.UNKNOWN]
	if pool.is_empty():
		return TargetingSystem.NO_TARGET
	if pool.size() > 1 and pool[0].id == selected_id:
		return pool[1].id
	return pool[0].id


# What a crowd of nearer contacts must never push off a ring: the launch base, and the places the pilot can act on among the
# navigation targets (a bay, the gate; M7-T27). Everything else is by range alone.
static func _priority(info: TargetInfo, category: Category, pinned_id: int = 0) -> int:
	if pinned_id != 0 and info.id == pinned_id:
		return -1
	return 0 if category == Category.NAVIGATION and info.interaction_kind != &"" else 1


static func _category(info: TargetInfo, range_m: float, own_faction: StringName, ident_range_m: float) -> Category:
	return _category_for(info, range_m, Factions.relation(own_faction, info.faction), ident_range_m)


static func _category_for(info: TargetInfo, range_m: float, relation: Factions.Relation, ident_range_m: float) -> Category:
	if not is_identified(range_m, info.broadcast_range_m, ident_range_m):
		return Category.UNKNOWN
	return identified_category(relation, info.role)


## The category of an identified contact of `relation` and `role` (`Targetable.Role`): a nav beacon is NAVIGATION, a hostile
## ENEMIES, a civilian ship or one of a neutral people CIVILIAN, a friend ALLIES. The radar's kernel asks the same in the same
## order (`radar_kernel::category`).
static func identified_category(relation: Factions.Relation, role: int = Targetable.Role.SHIP) -> Category:
	if role == Targetable.Role.BEACON:
		return Category.NAVIGATION
	if relation == Factions.Relation.HOSTILE:
		return Category.ENEMIES
	if role == Targetable.Role.CIVILIAN or relation != Factions.Relation.FRIENDLY:
		return Category.CIVILIAN
	return Category.ALLIES


## The HUD colour of an identified contact of `relation` and `role`: its category's.
static func color_for(relation: Factions.Relation, role: int = Targetable.Role.SHIP) -> Color:
	return COLORS[identified_category(relation, role)]


## The radar's palette: the colour of each category a contact can be, in `Category` order.
static func radar_palette() -> PackedColorArray:
	var out := PackedColorArray()
	for category: int in RADAR_CATEGORIES:
		out.append(COLORS[category])
	return out
