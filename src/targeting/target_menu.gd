class_name TargetMenu
extends RadialMenuPages
## The target menu's pages on a `RadialMenu` (architecture §18.19, M5-T25), pure. Opened with the candidate list as it is at
## that moment (the game is paused while it shows, so nothing in it goes stale): the first ring is the six categories with their
## counts, empty ones too, and last the military of a neutral people in contact (`TargetCategories.sections`); with two or more
## such peoples MORE stands in that place, the upper left, and opens the list at them. The second is the nearest of one section
## (the launch base first in ALLIES) and "none" in the down slice; each ring has one slice per entry (D90, M8-T24) and at most
## eight (Q176): seven contacts and NONE, or, when the category holds more, six, MORE and NONE. MORE
## opens `list` (`TargetList`): every contact grouped by category, nearest first, opened at the first contact the ring left
## out; back returns to the ring. `select` opens a category or the list, or returns what the pilot picked, for the owner to carry out:
##     {action: target, id, label}           a ship becomes the target
##     {action: waypoint, id, label, point}  a beacon or an objective becomes the HUD waypoint (`id` 0 for a bare place); an
##                                           objective's pick has `targets` true when what it leads to is no plain beacon and in
##                                           reach: it becomes the target as well
##     {action: clear_target} / {action: clear_waypoint}   "none"
## Every pick of a contact or an objective names the `section` it was made in.
## A capital's pick first opens its subsystem ring (M10-T18, `CapitalSubsystems`): WHOLE SHIP and the kinds it has (Q60, M10-T65:
## a kind, never one part); the pick then carries `subsystem` (a kind, "" for the whole ship). A pick closes the menu. A second-ring slot also carries its `source` (the `TargetInfo` or the objective it was built from),
## which the preview panel reads for the highlighted entry (T43).

const HEADING: String = "TACTICAL PAUSE"
const NONE_LABEL: String = "NONE"
const UNKNOWN_LABEL: String = "UNKNOWN"
const ACTION_TARGET: StringName = &"target"
const ACTION_WAYPOINT: StringName = &"waypoint"
const ACTION_CLEAR_TARGET: StringName = &"clear_target"
const ACTION_CLEAR_WAYPOINT: StringName = &"clear_waypoint"
## MORE's payload: it opens the list.
const ACTION_MORE: StringName = &"more"
const MORE_LABEL: String = "MORE"
## A ring has at most this many slices (Q176).
const RING_SLICES: int = 8
## An objective's text is cut to this on its slice; the whole text shows under the ring while it is highlighted.
const OBJECTIVE_LABEL_CHARS: int = 16
## The categories whose picks set the waypoint rather than the target.
const WAYPOINT_CATEGORIES: Array[TargetCategories.Category] = [TargetCategories.Category.NAVIGATION,
		TargetCategories.Category.OBJECTIVES]

## The section whose ring is open, or -1 on the first ring and when closed.
var category: int = -1
## How near the pilot's ship tells what a silent contact is, m (`TargetingSystem.ident_range_m`). Set by the owner.
var ident_range_m: float = TargetCategories.IDENT_RANGE_M

## Gives a ship's subsystem entries (`CapitalSubsystems.list`, nearest first) by its target id, or none for a hull that has none or
## whose make is not identified (M10-T18). Set by the owner; picking such a ship then opens its subsystem rings.
var subsystems_of: Callable = Callable()
## Gives a contact's class as the list shows it ("Starfury") by its target id, or "". Set by the owner.
var class_of: Callable = Callable()
## The "more" list; it shows while `is_listing`.
var list: TargetList = TargetList.new()

var _counts: Dictionary = {}
# The sections in order, and the first of those behind the first ring's MORE (-1 while it has none).
var _sections: Array[int] = []
var _behind_more: int = -1
# The ring stack's depth with a subsystem ring on top, 0 while there is none.
var _subsystem_depth: int = 0
# The subsystem entries and the pick they belong to while a subsystem ring is open.
var _subsystems: Array[Dictionary] = []
var _pending: Dictionary = {}
var _nearest: Dictionary = {}
var _objectives: Array[Dictionary] = []
var _own_position: Vector3 = Vector3.ZERO
var _own_faction: StringName = &""
var _candidates: Array[TargetInfo] = []
var _listing: bool = false
# A subsystem ring opened from the list goes back to the list.
var _list_under: bool = false


## "850 m", "1.9 km".
static func range_text(range_m: float) -> String:
	return "%.1f km" % (range_m / 1000.0) if range_m >= 1000.0 else "%.0f m" % range_m


## Opens on the categories. `objectives` are the mission's active objectives that name a place or an actor, in the mission's
## order: `{text, label, target_id, point (UniversePos or null), position (World-local)}`; the list holds up to
## `TargetCategories.LIST_GROUP_MAX`.
## `base_id` is the launch base's target id (0 for none): it heads its ring while it is a candidate (maintainer, 2026-11-20).
func open(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName,
		objectives: Array[Dictionary] = [], base_id: int = 0) -> void:
	read(candidates, own_position, own_faction, objectives, base_id)
	radial.open(HEADING, _first_ring(), Factions.HUD_LINE_COLOR)


## Takes what `open` shows, without showing it.
func read(candidates: Array[TargetInfo], own_position: Vector3, own_faction: StringName, objectives: Array[Dictionary],
		base_id: int) -> void:
	_own_position = own_position
	_own_faction = own_faction
	_candidates = candidates
	_listing = false
	_list_under = false
	_subsystem_depth = 0
	var summary: Dictionary = TargetCategories.summarise(candidates, own_position, own_faction, TargetCategories.RING_SIZE,
			ident_range_m, base_id)
	_counts = summary["counts"]
	_nearest = summary["nearest"]
	_objectives = objectives.slice(0, TargetCategories.LIST_GROUP_MAX)
	category = -1
	_sections = TargetCategories.sections(_counts)


## The names of the entries to pick, from the first ring on, to reach the thing called `wanted` in what the menu has read: its
## section, MORE when the section's ring has no room for it, and itself. `among_objectives` asks for the objective that leads to it.
## Empty when it is in no section.
func path_to(wanted: String, among_objectives: bool = false) -> PackedStringArray:
	for c: int in _sections:
		if (c == TargetCategories.Category.OBJECTIVES) != among_objectives:
			continue
		var members: Array = _objectives if among_objectives else _nearest[c]
		var at: int = _place_of(wanted, members)
		if at < 0 and not among_objectives:
			at = _place_of(wanted, TargetCategories.grouped(_candidates, _own_position, _own_faction, TargetCategories.LIST_GROUP_MAX, ident_range_m)[c])
			at = maxi(at, _room(c)) if at >= 0 else -1  # not on the ring: past its room
		if at < 0:
			continue
		if c >= TargetCategories.MILITARY_SECTIONS and _military_count() > 1:
			return PackedStringArray([MORE_LABEL, wanted.to_upper()])  # the first ring's own MORE opens the list on them
		var path := PackedStringArray([TargetCategories.section_name(c)])
		if at >= _room(c):
			path.append(MORE_LABEL)
		path.append(wanted.to_upper() if c != TargetCategories.Category.UNKNOWN else UNKNOWN_LABEL)
		return path
	return PackedStringArray()


static func _place_of(wanted: String, members: Array) -> int:
	return members.find_custom(func(member: Variant) -> bool:
		var called: String = str((member as Dictionary).get("label", "")) if member is Dictionary else (member as TargetInfo).display_name
		return called.to_upper() == wanted.to_upper())


func _military_count() -> int:
	return _sections.filter(func(c: int) -> bool: return c >= TargetCategories.MILITARY_SECTIONS).size()


# How many of section `c`'s members its ring shows.
func _room(c: int) -> int:
	return TargetCategories.RING_SIZE if count(c) <= TargetCategories.RING_SIZE else TargetCategories.RING_SIZE - 1


# The first ring's slices: the categories, and last, in the upper left where every ring has its MORE, the neutral peoples'
# military: a lone people's own section, or for two or more a MORE that tells how many warships it holds.
func _first_ring() -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	var military: Array[Dictionary] = []
	var warships: int = 0
	_behind_more = -1
	for c: int in _sections:
		var n: int = count(c)
		var slot: Dictionary = {"label": TargetCategories.section_name(c),
				"sub": "%d in range" % n if c == TargetCategories.Category.ENEMIES else str(n),
				"color": TargetCategories.section_color(c), "payload": c, "empty": n == 0}
		if c < TargetCategories.MILITARY_SECTIONS:
			slots.append(slot)
			continue
		if military.is_empty():
			_behind_more = c
		military.append(slot)
		warships += n
	if military.size() > 1:
		slots.append({"label": MORE_LABEL, "sub": "%d warships" % warships, "color": Factions.HUD_LINE_COLOR, "payload": ACTION_MORE})
	else:
		_behind_more = -1
		slots.append_array(military)
	return slots


func close(reason: StringName = &"close") -> void:
	super(reason)
	category = -1
	_subsystems = []
	_pending = {}
	_listing = false
	_list_under = false
	_subsystem_depth = 0


## Whether the "more" list shows (over the ring whose MORE opened it, which back returns to).
func is_listing() -> bool:
	return _listing and radial.is_open()


## Which subsystem ring is open: 0 on none, 1 on the kinds (whole ship, bridge, engines, ...).
func subsystem_level() -> int:
	return 1 if radial.is_open() and _subsystem_depth > 0 and radial.depth() >= _subsystem_depth else 0


## How many entries section `c` holds in all (the first ring's numbers).
func count(c: int) -> int:
	if c == TargetCategories.Category.OBJECTIVES:
		return _objectives.size()
	return int(_counts.get(c, 0))


## The page showing: `categories`, a category's name in lower case, or "" when closed.
func page_name() -> String:
	if not radial.is_open():
		return ""
	if is_listing():
		return "list"
	if subsystem_level() > 0:
		return "subsystems"
	return "categories" if category < 0 else TargetCategories.section_name(category).to_lower()


func point(v: Vector2) -> bool:
	return radial.point(v)


## B: from the list back to its ring, from a subsystem ring back to where it was opened from, from a category back to the
## categories, from the categories out. Returns whether the menu is still open.
func back() -> bool:
	if is_listing():
		_listing = false
		return true
	if _list_under and subsystem_level() > 0:
		radial.back()
		_subsystem_depth = 0
		_list_under = false
		_listing = true
		return true
	var still_open: bool = radial.back()
	_subsystem_depth = 0
	if radial.depth() < 2:
		category = -1
	return still_open


## A. On the first ring it opens the highlighted section and returns nothing; on MORE it opens the list; on a contact (on the
## ring or in the list) it closes the menu and returns the pick (see the class comment).
func select() -> Dictionary:
	if is_listing():
		return _select_listed()
	var entry: Dictionary = radial.select()
	if entry.is_empty():
		return {}
	if category < 0 and subsystem_level() == 0:
		if entry["payload"] is StringName:  # MORE: the list, at the first military section
			_open_list(_behind_more)
		else:
			_open_category(int(entry["payload"]))
		return {}
	var picked: Dictionary = (entry["payload"] as Dictionary).duplicate()
	if picked["action"] == ACTION_MORE:
		_open_list(category)
		return {}
	if picked["action"] == ACTION_TARGET and subsystem_level() == 0 and _open_subsystems(picked, radial.color()):
		return {}
	close(&"pick")
	return picked


func _select_listed() -> Dictionary:
	var entry: Dictionary = list.highlighted()
	if entry.is_empty():
		return {}
	radial.picks += 1
	var picked: Dictionary = (entry["payload"] as Dictionary).duplicate()
	if picked["action"] == ACTION_TARGET and _open_subsystems(picked, entry["color"]):
		_listing = false
		_list_under = true
		return {}
	close(&"pick")
	return picked


# Every contact by section, nearest first, and the objectives last; opened on section `at`'s first contact its ring left out.
func _open_list(at: int) -> void:
	var grouped: Dictionary = TargetCategories.grouped(_candidates, _own_position, _own_faction, TargetCategories.LIST_GROUP_MAX, ident_range_m)
	var groups: Array[Dictionary] = []
	for c: int in _sections:
		var color: Color = TargetCategories.section_color(c)
		var entries: Array[Dictionary] = []
		if c == TargetCategories.Category.OBJECTIVES:
			for objective: Dictionary in _objectives_by_range():
				var row: Dictionary = _objective_entry(objective, color)
				row["label"] = str(row.get("detail", row["label"]))
				row["class"] = str(objective.get("label", "")).to_upper()
				entries.append(row)
		else:
			var listed: Array[TargetInfo] = grouped[c]
			for info: TargetInfo in listed:
				var row: Dictionary = _contact_entry(info, c, color)
				var what: String = str(class_of.call(info.id)) if class_of.is_valid() and c != TargetCategories.Category.UNKNOWN else ""
				row["class"] = what.to_upper()
				entries.append(row)
		groups.append({"category": c, "label": TargetCategories.section_name(c), "color": color, "count": count(c), "entries": entries})
	list.build(groups)
	var shown: Array = []
	for slot: Dictionary in radial.slots():
		if slot.has("source"):
			shown.append(slot["source"])
	list.open_at(at, shown)
	_listing = true


func _objectives_by_range() -> Array[Dictionary]:
	var out: Array[Dictionary] = _objectives.duplicate()
	var own: Vector3 = _own_position
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return objective_range(a, own) < objective_range(b, own))
	return out


## How far `objective`'s ship or place is: to its `near` point where it has one (a station's hull), else to its `position`.
static func objective_range(objective: Dictionary, own: Vector3) -> float:
	return TargetingSystem.range_between(own, objective.get("near", objective.get("position", own)))


# A ship with subsystems opens its kinds ring instead of being targeted at once: "whole ship" first, then each kind it has
# (ring of at most eight; Q60: a kind, never one part). Returns whether a ring opened.
func _open_subsystems(picked: Dictionary, color: Color) -> bool:
	if not subsystems_of.is_valid():
		return false
	var found: Array[Dictionary] = []
	found.assign(subsystems_of.call(int(picked["id"])))
	if found.is_empty():
		return false
	_subsystems = found
	_pending = picked
	var whole: Dictionary = picked.duplicate()
	whole["subsystem"] = ""
	var entries: Array[Dictionary] = [{"label": CapitalSubsystems.WHOLE_LABEL, "sub": "", "color": color, "payload": whole}]
	for entry: Dictionary in found:
		var pick: Dictionary = picked.duplicate()
		pick["subsystem"] = entry["key"]
		var label: String = entry["name"]  # the count is the sub line's: a slice has no room for both
		entries.append({"label": label, "sub": _kind_sub(entry), "color": _state_color(entry, color), "payload": pick})
	radial.push("%s · %s" % [HEADING, str(picked["label"])], entries, color)
	_subsystem_depth = radial.depth()
	return true


# The aimed part's state for a kind of one part, how many still stand for a kind of several.
static func _kind_sub(entry: Dictionary) -> String:
	if int(entry["total"]) <= 1:
		return CapitalSubsystems.state_text(entry)
	return "%d of %d working" % [int(entry["live"]), int(entry["total"])]


static func _state_color(member: Dictionary, fallback: Color) -> Color:
	return fallback if bool(member["works"]) else Factions.UNIDENTIFIED_COLOR


func _open_category(c: int) -> void:
	category = c
	var color: Color = TargetCategories.section_color(c)
	var entries: Array[Dictionary] = []
	var members: Array = _objectives if c == TargetCategories.Category.OBJECTIVES else _nearest[c]
	var room: int = _room(c)
	for i: int in mini(members.size(), room):
		var member: Variant = members[i]
		entries.append(_objective_entry(member, color) if member is Dictionary else _contact_entry(member as TargetInfo, c, color))
	if count(c) > room:
		entries.append({"label": MORE_LABEL, "sub": "%d more" % (count(c) - room), "color": Factions.HUD_LINE_COLOR,
				"payload": {"action": ACTION_MORE}})
	var clears: StringName = ACTION_CLEAR_WAYPOINT if WAYPOINT_CATEGORIES.has(c) else ACTION_CLEAR_TARGET
	var none: Dictionary = {"label": NONE_LABEL, "sub": "", "color": Factions.UNIDENTIFIED_COLOR, "payload": {"action": clears}}
	radial.push("%s · %s" % [HEADING, TargetCategories.section_name(c)], RadialMenu.arrange(entries, none), color)


func _contact_entry(info: TargetInfo, c: int, color: Color) -> Dictionary:
	var label: String = UNKNOWN_LABEL if c == TargetCategories.Category.UNKNOWN else info.display_name.to_upper()
	var waypoint: bool = c == TargetCategories.Category.NAVIGATION and _is_plain_beacon(info)
	var action: StringName = ACTION_WAYPOINT if waypoint else ACTION_TARGET
	return {"label": label, "sub": range_text(info.range_from(_own_position)), "color": color,
			"source": info, "payload": {"action": action, "id": info.id, "label": label, "point": null, "section": c}}


func _objective_entry(objective: Dictionary, color: Color) -> Dictionary:
	var text: String = str(objective.get("text", "")).to_upper()
	var label: String = str(objective.get("label", "")).to_upper()
	var short: String = text if text.length() <= OBJECTIVE_LABEL_CHARS else text.left(OBJECTIVE_LABEL_CHARS - 1).strip_edges() + "…"
	return {"label": short, "sub": "%s  %s" % [label, range_text(objective_range(objective, _own_position))],
			"detail": text, "color": color, "source": objective,
			"payload": {"action": ACTION_WAYPOINT, "id": int(objective.get("target_id", 0)), "label": label,
					"point": objective.get("point"), "targets": _is_targeted(int(objective.get("target_id", 0))),
					"section": int(TargetCategories.Category.OBJECTIVES)}}


# Whether the thing with target id `id` is a target when it is picked: in the list of contacts, and no plain beacon.
func _is_targeted(id: int) -> bool:
	for info: TargetInfo in _candidates:
		if info.id == id and id != 0:
			return not _is_plain_beacon(info)
	return false


# A nav buoy is a waypoint; a navigation target that offers an interaction (a bay, the gate) is targeted, so X can act on it.
static func _is_plain_beacon(info: TargetInfo) -> bool:
	return info.role == Targetable.Role.BEACON and info.interaction_kind == &""
