class_name TargetCategories
extends RefCounted
## The target menu's categories (architecture §18.19, M5-T25), pure: which category a candidate falls in for a pilot of a given
## faction at a given place, the nearest few of a category, and the target button's tap. Built from a candidate list on demand
## (the menu opening, a tap), never per tick.
##
## A contact is identified within `IDENT_RANGE_M` (the AI's sensor range) or when it broadcasts (allies, civilians and nav
## buoys carry transponders); anything else is UNKNOWN whatever it really is. An identified contact is a nav beacon
## (NAVIGATION), hostile (ENEMIES), friendly (ALLIES), a neutral people's warship or fighter (MILITARY), or another neutral or
## civilian ship (CIVILIAN). OBJECTIVES holds no candidates: the menu fills it from the mission.
##
## The menu files contacts in sections: each category is one, but MILITARY is one for each people.

enum Category { ENEMIES, ALLIES, CIVILIAN, UNKNOWN, NAVIGATION, MILITARY, OBJECTIVES }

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
## A people's military section is this plus its place in the faction table; every other section is its `Category`.
const MILITARY_SECTIONS: int = 100
## The sections that always show, clockwise from the top; the military ones join after ALLIES (`sections`).
const ORDER: Array[Category] = [Category.ENEMIES, Category.ALLIES, Category.CIVILIAN, Category.UNKNOWN, Category.NAVIGATION,
		Category.OBJECTIVES]
const NAMES: Dictionary = {Category.ENEMIES: "ENEMIES", Category.ALLIES: "ALLIES", Category.CIVILIAN: "CIVILIAN",
		Category.UNKNOWN: "UNKNOWN", Category.NAVIGATION: "NAVIGATION", Category.MILITARY: "MILITARY",
		Category.OBJECTIVES: "OBJECTIVES"}
## Each category's colour: the one source of every HUD colour that tells what a contact is: the menu, the radar,
## the target box, the preview's title, the far capitals' marks and a speaker's callsign. Nothing else picks one, so no hull
## type has a colour of its own.
const COLORS: Dictionary = {Category.ENEMIES: Factions.HOSTILE_COLOR, Category.ALLIES: Factions.FRIENDLY_COLOR,
		Category.CIVILIAN: Factions.CIVILIAN_COLOR, Category.UNKNOWN: Factions.UNIDENTIFIED_COLOR,
		Category.NAVIGATION: Color(0.33, 0.9, 0.9), Category.MILITARY: Factions.MILITARY_COLOR,
		Category.OBJECTIVES: Factions.HUD_LINE_COLOR}  # as the HUD's list and the waypoint's mark
## The categories a contact on the radar can be, in `Category` order (`radar_kernel::CATEGORY_*`).
const RADAR_CATEGORIES: int = 6
## How the radar's kernel is told a neutral people from the other neutrals, after `Factions.Relation`'s three
## (`radar_kernel::RELATION_PEOPLE`).
const RADAR_NEUTRAL_PEOPLE: int = 3


## Whether a contact at `range_m` with this broadcast range can be told apart.
static func is_identified(range_m: float, broadcast_range_m: float, ident_range_m: float = IDENT_RANGE_M) -> bool:
	return range_m <= ident_range_m or broadcast_range_m > 0.0


## The category of `info` for a pilot of `own_faction` at `own_position`.
static func category_of(info: TargetInfo, own_position: Vector3, own_faction: StringName,
		ident_range_m: float = IDENT_RANGE_M) -> Category:
	return _category(info, TargetingSystem.range_between(own_position, info.position), own_faction, ident_range_m)


## Whether `faction` comes from a people with a military of its own: one the faction table lists, other than `neutral`.
static func is_people(faction: StringName) -> bool:
	var people: StringName = Factions.people(faction)
	return people != Factions.NEUTRAL and Factions.is_known(people)


## The section a contact of `category` and `faction` is filed in.
static func section_of(category: Category, faction: StringName) -> int:
	if category != Category.MILITARY:
		return category
	return MILITARY_SECTIONS + Factions.table().ids().find(Factions.people(faction))


## A section's heading: its category's name, or whose military it is ("NARN MILITARY").
static func section_name(section: int) -> String:
	if section < MILITARY_SECTIONS:
		return NAMES[section]
	var people: String = String(Factions.table().ids()[section - MILITARY_SECTIONS])
	return "%s %s" % [people.replace("_", " ").to_upper(), NAMES[Category.MILITARY]]


## A section's color: its category's.
static func section_color(section: int) -> Color:
	return COLORS[Category.MILITARY if section >= MILITARY_SECTIONS else section]


## The sections to show, in order: `ORDER`, with the military sections among `found`'s keys after ALLIES, in the faction
## table's order.
static func sections(found: Dictionary) -> Array[int]:
	var military: Array[int] = []
	for section: int in found:
		if section >= MILITARY_SECTIONS:
			military.append(section)
	military.sort()
	var out: Array[int] = []
	for category: Category in ORDER:
		out.append(category)
		if category == Category.ALLIES:
			out.append_array(military)
	return out


## Every candidate by section, each list nearest first (ties by id): `{section: Array[TargetInfo]}`, every category of `ORDER`
## present, and a military section for each people with a candidate in it.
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
		var section: int = section_of(_category(info, r, own_faction, ident_range_m), info.faction)
		if not out.has(section):
			var empty: Array[TargetInfo] = []
			out[section] = empty
		(out[section] as Array[TargetInfo]).append(info)
	for section: int in out:
		(out[section] as Array[TargetInfo]).sort_custom(func(a: TargetInfo, b: TargetInfo) -> bool:
			var pa: int = _priority(a, section)
			var pb: int = _priority(b, section)
			var ra: float = ranges[a.id]
			var rb: float = ranges[b.id]
			return pa < pb or (pa == pb and (ra < rb or (ra == rb and a.id < b.id))))
	return out


## The count of every section and its nearest `limit` candidates, nearest first (ties by id; in NAVIGATION the places that offer an
## interaction before the rest), in one pass with no full sort:
## `{"counts": {section: int}, "nearest": {section: Array[TargetInfo]}}`. What the menu and the tap read.
## `pinned_id` (the launch base's target id, 0 for none) comes first in its section whatever its range.
static func summarise(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName, limit: int = RING_SIZE,
		ident_range_m: float = IDENT_RANGE_M, pinned_id: int = 0) -> Dictionary:
	var counts: Dictionary = {}
	var nearest_of: Dictionary = {}
	var ranges_of: Dictionary = {}
	var priorities_of: Dictionary = {}
	var begin := func(section: int) -> void:
		var empty: Array[TargetInfo] = []
		counts[section] = 0
		nearest_of[section] = empty
		ranges_of[section] = PackedFloat64Array()
		priorities_of[section] = PackedInt32Array()
	for category: Category in ORDER:
		begin.call(category)
	var hostile: Dictionary = {}  # faction -> relation to `own_faction`, looked up once per faction
	var military: Dictionary = {}  # faction -> its military section
	for info: TargetInfo in candidates:
		var r: float = info.range_from(own_position) if info.station else TargetingSystem.range_between(own_position, info.position)
		if not hostile.has(info.faction):
			hostile[info.faction] = Factions.relation(own_faction, info.faction)
		var category: Category = _category_for(info, r, hostile[info.faction], ident_range_m)
		var section: int = category
		if category == Category.MILITARY:
			if not military.has(info.faction):
				military[info.faction] = section_of(category, info.faction)
				if not counts.has(military[info.faction]):
					begin.call(military[info.faction])
			section = military[info.faction]
		counts[section] += 1
		var kept: Array[TargetInfo] = nearest_of[section]
		var ranges: PackedFloat64Array = ranges_of[section]
		var priorities: PackedInt32Array = priorities_of[section]
		var p: int = _priority(info, section, pinned_id)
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
		ranges_of[section] = ranges
		priorities_of[section] = priorities
	return {"counts": counts, "nearest": nearest_of}


## Every candidate by section, each nearest first (by id on a tie), at most `limit` a section: the target menu's list (Q176).
## Range alone orders it; nothing is pinned. One pass and one native sort a section.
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
		var section: int = section_of(_category_for(info, r, hostile[info.faction], ident_range_m), info.faction)
		if not keyed.has(section):
			keyed[section] = []
		(keyed[section] as Array).append([r, info.id, i])
	var out: Dictionary = {}
	for section: int in keyed:
		var rows: Array = keyed[section]
		rows.sort()
		var listed: Array[TargetInfo] = []
		for k: int in mini(rows.size(), maxi(limit, 0)):
			listed.append(candidates[int(rows[k][2])])
		out[section] = listed
	return out


## The nearest `limit` candidates of `section` (a category, or a people's military), nearest first.
static func nearest(candidates: Array[TargetInfo], section: int, own_position: Vector3, own_faction: StringName,
		limit: int = RING_SIZE, ident_range_m: float = IDENT_RANGE_M) -> Array[TargetInfo]:
	var found: Dictionary = summarise(candidates, own_position, own_faction, maxi(limit, 0), ident_range_m)["nearest"]
	var none: Array[TargetInfo] = []
	return found.get(section, none)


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
static func _priority(info: TargetInfo, section: int, pinned_id: int = 0) -> int:
	if pinned_id != 0 and info.id == pinned_id:
		return -1
	return 0 if section == Category.NAVIGATION and info.interaction_kind != &"" else 1


static func _category(info: TargetInfo, range_m: float, own_faction: StringName, ident_range_m: float) -> Category:
	return _category_for(info, range_m, Factions.relation(own_faction, info.faction), ident_range_m)


static func _category_for(info: TargetInfo, range_m: float, relation: Factions.Relation, ident_range_m: float) -> Category:
	if not is_identified(range_m, info.broadcast_range_m, ident_range_m):
		return Category.UNKNOWN
	return identified_category(relation, info.role, info.faction, info.station)


## The category of an identified contact of `relation`, `role` (`Targetable.Role`) and `faction`: a nav beacon is NAVIGATION,
## a hostile ENEMIES, a civilian ship CIVILIAN, a friend ALLIES, a neutral people's warship or fighter MILITARY. Any other
## neutral (a station, a ship of no people) is CIVILIAN. The radar's kernel asks the same in the same order
## (`radar_kernel::category`).
static func identified_category(relation: Factions.Relation, role: int = Targetable.Role.SHIP, faction: StringName = &"",
		station: bool = false) -> Category:
	if role == Targetable.Role.BEACON:
		return Category.NAVIGATION
	if relation == Factions.Relation.HOSTILE:
		return Category.ENEMIES
	if role == Targetable.Role.CIVILIAN:
		return Category.CIVILIAN
	if relation == Factions.Relation.FRIENDLY:
		return Category.ALLIES
	return Category.MILITARY if not station and is_people(faction) else Category.CIVILIAN


## The HUD color of an identified contact of `relation`, `role` and `faction`: its category's.
static func color_for(relation: Factions.Relation, role: int = Targetable.Role.SHIP, faction: StringName = &"",
		station: bool = false) -> Color:
	return COLORS[identified_category(relation, role, faction, station)]


## The radar's palette: the colour of each category a contact can be, in `Category` order.
static func radar_palette() -> PackedColorArray:
	var out := PackedColorArray()
	for category: int in RADAR_CATEGORIES:
		out.append(COLORS[category])
	return out
