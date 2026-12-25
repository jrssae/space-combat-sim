class_name CapitalEventData
extends RefCounted
## Free flight's capital encounters as data (`data/encounters/<name>.json`, named by the pools file's `capital`), and the seeded draws
## that say which comes when. Pure: every draw is a hash of the seed, the event's index and what is drawn, with a word of its own, so
## the smaller encounters' schedule (`EncounterPlan`) is the same with and without them.
##
## The file: `first_s` and `gap_s` ([least, most]: the wait for the first event, and from one's end to the next), and `events`, each
## `{id, name, switch, weight, call, stay_s, apart_m, sides}`:
## - `switch`: the free flight switch it follows (`raid` enemy encounters, `patrol` allied patrols, `traffic` civilian traffic).
## - `call`: what Babylon Control tells everyone as it begins; `{km}` is how far off it is.
## - `stay_s`: how long it lasts at most, before whoever is left leaves.
## - `sides`: one fleet, or two that fight each other `apart_m` apart: `{fleet, faction, arrive, does, after_s, share}`. `fleet` is a
##   fleet file's id or a fleet written out here without `id` and `text`; `does` is `fight`, `pass` (it steams by) or `stand`;
##   `share` the chance the side comes at all.

const KEYS: Array[StringName] = [&"_doc", &"first_s", &"gap_s", &"events"]
const EVENT_KEYS: Array[StringName] = [&"id", &"name", &"switch", &"weight", &"call", &"stay_s", &"apart_m", &"sides"]
const SIDE_KEYS: Array[StringName] = [&"fleet", &"faction", &"arrive", &"does", &"after_s", &"share"]
const FIGHT: StringName = &"fight"
const PASS: StringName = &"pass"
const STAND: StringName = &"stand"
const DOES: Array[StringName] = [FIGHT, PASS, STAND]
## The most one event may bring, both sides together.
const MAX_CAPITALS: int = 3
const MAX_CRAFT: int = 24
## How far apart two sides may start, m.
const APART_M: Vector2 = Vector2(6000.0, 10000.0)

# What each hash draws.
enum Salt { GAP, EVENT, RANGE, AZIMUTH, ELEVATION, SIDE, SHARE = 50 }


## The checked file at `path`: `{first_s, gap_s, events}` (the waits as `Vector2`), or an error string.
static func load_file(path: String) -> Variant:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return "%s: invalid JSON at line %d: %s" % [path, json.get_error_line(), json.get_error_message()]
	return read(json.data, path)


static func read(raw: Variant, source: String = "capital encounters") -> Variant:
	if not raw is Dictionary:
		return "%s: must be an object" % source
	var stray: String = KeyCheck.problem(raw as Dictionary, KEYS, source)
	if not stray.is_empty():
		return stray
	var first: Variant = _span((raw as Dictionary).get("first_s"))
	var gap: Variant = _span((raw as Dictionary).get("gap_s"))
	if first == null or gap == null:
		return "%s: first_s and gap_s must each be [least, most] seconds" % source
	var list: Variant = (raw as Dictionary).get("events")
	if not list is Array or (list as Array).is_empty():
		return "%s: events must list at least one" % source
	var events: Array[Dictionary] = []
	for i: int in (list as Array).size():
		var event: Variant = _event((list as Array)[i], "%s: events[%d]" % [source, i])
		if event is String:
			return event
		if events.any(func(e: Dictionary) -> bool: return e["id"] == event["id"]):
			return "%s: two events are called '%s'" % [source, event["id"]]
		events.append(event)
	return {"first_s": first, "gap_s": gap, "events": events}


## The wait before event `index`, s.
static func wait_s(data: Dictionary, seed_value: int, index: int) -> float:
	var span: Vector2 = data["first_s"] if index == 0 else data["gap_s"]
	return lerpf(span.x, span.y, unit(seed_value, index, Salt.GAP))


## Which of `events` comes `index`th, by weight; never `last` again while there is another. {} for no events.
static func pick(events: Array[Dictionary], seed_value: int, index: int, last: StringName = &"") -> Dictionary:
	var open: Array[Dictionary] = events.filter(func(e: Dictionary) -> bool: return e["id"] != last)
	if open.is_empty():
		open = events
	var total: float = 0.0
	for event: Dictionary in open:
		total += float(event["weight"])
	var at: float = unit(seed_value, index, Salt.EVENT) * total
	for event: Dictionary in open:
		at -= float(event["weight"])
		if at < 0.0:
			return event
	return open[-1] if not open.is_empty() else {}


## The sides of `event` that come the `index`th time.
static func sides_of(event: Dictionary, seed_value: int, index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i: int in (event["sides"] as Array).size():
		var side: Dictionary = event["sides"][i]
		if unit(seed_value, index, Salt.SHARE + i) < float(side["share"]):
			out.append(side)
	return out


## 0..1 from the seed, the event and what is drawn.
static func unit(seed_value: int, index: int, salt: int) -> float:
	return float(hash([seed_value, "capital", index, salt])) / 4294967296.0


static func _event(raw: Variant, where: String) -> Variant:
	if not raw is Dictionary:
		return "%s must be an object" % where
	var entry: Dictionary = raw
	var stray: String = KeyCheck.problem(entry, EVENT_KEYS, where)
	if not stray.is_empty():
		return stray
	for key: String in ["id", "name"]:
		if not entry.get(key) is String or (entry[key] as String).is_empty():
			return "%s.%s must be a non-empty string" % [where, key]
	if not EncounterPlan.KINDS.has(StringName(str(entry.get("switch", "")))):
		return "%s.switch must be one of %s" % [where, ", ".join(PackedStringArray(EncounterPlan.KINDS))]
	for key: String in ["weight", "stay_s"]:
		if not ScenarioValues.is_number(entry.get(key)) or float(entry[key]) <= 0.0:
			return "%s.%s must be a number above 0" % [where, key]
	if not entry.get("call", "") is String:
		return "%s.call must be a line of text" % where
	var raw_sides: Variant = entry.get("sides")
	if not raw_sides is Array or (raw_sides as Array).is_empty() or (raw_sides as Array).size() > 2:
		return "%s.sides must list one side or two" % where
	var apart: Variant = entry.get("apart_m", APART_M.x)
	if not ScenarioValues.is_number(apart) or float(apart) < APART_M.x or float(apart) > APART_M.y:
		return "%s.apart_m must be a number from %d to %d" % [where, int(APART_M.x), int(APART_M.y)]
	var sides: Array[Dictionary] = []
	var capitals: int = 0
	var craft: int = 0
	for i: int in (raw_sides as Array).size():
		var side: Variant = _side((raw_sides as Array)[i], StringName(entry["id"] as String), "%s.sides[%d]" % [where, i])
		if side is String:
			return side
		capitals += (side["fleet"]["capitals"] as Array).size()
		craft += FleetData.craft_count(side["fleet"])
		sides.append(side)
	if capitals < 1 or capitals > MAX_CAPITALS:
		return "%s: %d capitals, from 1 to %d" % [where, capitals, MAX_CAPITALS]
	if craft > MAX_CRAFT:
		return "%s: %d small craft, at most %d" % [where, craft, MAX_CRAFT]
	return {"id": StringName(entry["id"] as String), "name": entry["name"], "switch": StringName(entry["switch"] as String),
			"weight": float(entry["weight"]), "call": entry.get("call", ""), "stay_s": float(entry["stay_s"]), "apart_m": float(apart),
			"sides": sides}


static func _side(raw: Variant, event: StringName, where: String) -> Variant:
	if not raw is Dictionary:
		return "%s must be an object" % where
	var entry: Dictionary = raw
	var stray: String = KeyCheck.problem(entry, SIDE_KEYS, where)
	if not stray.is_empty():
		return stray
	var asked: Variant = entry.get("fleet")
	var fleet: Variant = FleetData.load_fleet(StringName(asked as String)) if asked is String else "fleet must be an id or a fleet"
	if asked is Dictionary:
		fleet = FleetData.from_data((asked as Dictionary).merged({"id": String(event), "text": "-"}), where)
	if fleet is String:
		return "%s: %s" % [where, fleet]
	var faction := StringName(str(entry.get("faction", fleet["faction"])))
	if not Factions.is_known(faction):
		return "%s.faction must be a known faction, got '%s'" % [where, faction]
	var arrive := StringName(str(entry.get("arrive", FleetData.JUMP)))
	if not FleetData.ARRIVALS.has(arrive):
		return "%s.arrive must be one of %s" % [where, ", ".join(PackedStringArray(FleetData.ARRIVALS))]
	var does := StringName(str(entry.get("does", FIGHT)))
	if not DOES.has(does):
		return "%s.does must be one of %s" % [where, ", ".join(PackedStringArray(DOES))]
	for key: String in ["after_s", "share"]:
		if entry.has(key) and (not ScenarioValues.is_number(entry[key]) or float(entry[key]) < 0.0):
			return "%s.%s must be a number, 0 or more" % [where, key]
	return {"fleet": fleet, "faction": faction, "arrive": arrive, "does": does, "after_s": float(entry.get("after_s", 0.0)),
			"share": minf(float(entry.get("share", 1.0)), 1.0)}


# `[least, most]`, both above 0, as a `Vector2`; null for anything else.
static func _span(raw: Variant) -> Variant:
	if not raw is Array or (raw as Array).size() != 2 or not (raw as Array).all(ScenarioValues.is_number):
		return null
	var span := Vector2(float(raw[0]), float(raw[1]))
	return span if span.x > 0.0 and span.y >= span.x else null
