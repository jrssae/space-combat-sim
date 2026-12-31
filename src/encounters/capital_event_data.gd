class_name CapitalEventData
extends RefCounted
## Free flight's capital encounters as data (`data/encounters/<name>.json`, named by the pools file's `capital`), and the seeded draws
## that say which comes when. Pure: every draw is a hash of the seed, the event's index and what is drawn, with a word of its own, so
## the smaller encounters' schedule (`EncounterPlan`) is the same with and without them.
##
## The file: `first_s` and `gap_s` ([least, most]: the wait for the first event, and from one's end to the next), `capital_pilot` (the pace
## while the player flies a capital: its own `first_s` and `gap_s`, from one fight's end to the next fight whoever passes between them,
## `fights_per_passer`, how many fights come for each event without one, and `raid_room_s`, how long before the next fight nothing else begins
## any more), and `events`, each
## `{id, name, switch, weight, call, calls, objective, stay_s, near_m, apart_m, feud, sides}`:
## - `switch`: the free flight switch it follows (`raid` enemy encounters, `patrol` allied patrols, `traffic` civilian traffic).
## - `call`: what Babylon Control tells everyone as it begins; `{km}` is how far off it is, with its unit.
## - `calls`: what is said later, each `{on, side, after_s, by, near, text}`: `after_s` after `on` (`ONS`, `CapitalEventStory`) by `control` or by
##   `side0`'s or `side1`'s captain. `{ship}` and `{other}` are the two sides' first ships. With `near`, only when the player has been near by then,
##   or (`false`) has not.
## - `objective`: the player's part, for one in which sides fight or a ship asks for help; none for ships that only pass, stand by or trade:
##   `{text, side, on, of, until}`. `text` is what it says, `{ship}` the first ship of side `side` (0, 1, or `friend`: whichever side is the
##   player's friend or kin). It appears with the event's first call `on` (`ONS`) of side `of`, by default `call`. With `until` `near` it is
##   done when he is there, else when that side comes through.
## - `stay_s`: how long it lasts at most, before whoever is left leaves. `near_m`: the player is near within this of the first side.
## - `feud`: the two sides are at war as long as it lasts, whatever they are otherwise.
## - `sides`: one fleet, or two that fight each other `apart_m` apart: `{fleet, faction, arrive, does, after_s, share}`. `fleet` is a
##   fleet file's id or a fleet written out here without `id` and `text`; `does` is `fight`, `pass` (it steams by), `stand`, or one of the
##   acts of `CapitalEventActs`: `limp` (slowly toward Babylon 5, whoever shoots), `depart` (out through the gate at once), `check` (it stops
##   the other side's freighter, looks it over and lets it go); `share` the chance the side comes at all. More, all optional:
##   `joins` `near` (it comes when the player is near, not with the event), `hull` and `drive_s` (it comes with that share of its hull left,
##   and its jump drive needs that long), `clear_m` (civilians keep this far off it), `poses_as` (the side its transponder claims until the
##   player is near) and `beacon_m` (how far off it is heard).

const KEYS: Array[StringName] = [&"_doc", &"first_s", &"gap_s", &"capital_pilot", &"events"]
const PILOT_KEYS: Array[StringName] = [&"first_s", &"gap_s", &"fights_per_passer", &"raid_room_s"]
const EVENT_KEYS: Array[StringName] = [&"id", &"name", &"switch", &"weight", &"call", &"calls", &"objective", &"stay_s", &"near_m", &"apart_m",
		&"feud", &"sides"]
const SIDE_KEYS: Array[StringName] = [&"fleet", &"faction", &"arrive", &"does", &"after_s", &"share", &"joins", &"hull", &"drive_s", &"clear_m",
		&"poses_as", &"beacon_m"]
const CALL_KEYS: Array[StringName] = [&"on", &"side", &"after_s", &"by", &"near", &"text"]
const OBJECTIVE_KEYS: Array[StringName] = [&"text", &"side", &"on", &"of", &"until"]
const FIGHT: StringName = &"fight"
const PASS: StringName = &"pass"
const STAND: StringName = &"stand"
const LIMP: StringName = &"limp"
const DEPART: StringName = &"depart"
const CHECK: StringName = &"check"
const DOES: Array[StringName] = [FIGHT, PASS, STAND, LIMP, DEPART, CHECK]
const NEAR: StringName = &"near"
## What a call follows: the event begins; a side is at its place; the player is near the first side; its check begins and is over; and how the
## event ends for the first side: it won, it was lost, it got away, or the time ran out with the player near or never near.
const ONS: Array[StringName] = [&"start", &"here", NEAR, &"checked", &"cleared", &"won", &"lost", &"away", &"over", &"ignored"]
const SPEAKERS: Array[StringName] = [&"control", &"side0", &"side1"]
const NEAR_M: float = 6000.0
## The most one event may bring, both sides together.
const MAX_CAPITALS: int = 3
const MAX_CRAFT: int = 24
## How far apart two sides may start, m.
const APART_M: Vector2 = Vector2(6000.0, 10000.0)

# What each hash draws.
enum Salt { GAP, EVENT, RANGE, AZIMUTH, ELEVATION, SIDE, FIGHTS, SHARE = 50 }


## The checked file at `path`: `{first_s, gap_s, capital_pilot, events}` (the waits as `Vector2`), or an error string.
static func load_file(path: String) -> Variant:
	var file: Dictionary = JsonFile.load_checked(path)
	if not file["error"].is_empty():
		return file["error"]
	return read(file["data"], path)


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
	var pilot: Variant = _pilot((raw as Dictionary).get("capital_pilot", {"first_s": [first.x, first.y], "gap_s": [gap.x, gap.y]}), "%s: capital_pilot" % source)
	if pilot is String:
		return pilot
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
	return {"first_s": first, "gap_s": gap, "capital_pilot": pilot, "events": events}


static func _pilot(raw: Variant, where: String) -> Variant:
	if not raw is Dictionary:
		return "%s must be an object" % where
	var stray: String = KeyCheck.problem(raw as Dictionary, PILOT_KEYS, where)
	if not stray.is_empty():
		return stray
	var first: Variant = _span((raw as Dictionary).get("first_s"))
	var gap: Variant = _span((raw as Dictionary).get("gap_s"))
	if first == null or gap == null:
		return "%s: first_s and gap_s must each be [least, most] seconds" % where
	for key: String in ["fights_per_passer", "raid_room_s"]:
		if not ScenarioValues.is_number((raw as Dictionary).get(key, 0.0)) or float((raw as Dictionary).get(key, 0.0)) < 0.0:
			return "%s.%s must be a number, 0 or more" % [where, key]
	return {"first_s": first, "gap_s": gap, "fights_per_passer": float((raw as Dictionary).get("fights_per_passer", 0.0)),
			"raid_room_s": float((raw as Dictionary).get("raid_room_s", 0.0))}


## Whether `event` is sure to be a fight: a side that comes with it, always, fights.
static func is_fight(event: Dictionary) -> bool:
	return (event["sides"] as Array).any(func(side: Dictionary) -> bool:
		return side["does"] == FIGHT and float(side["share"]) >= 1.0 and side["joins"] != NEAR)


## Whether `event`, of whose sides `come` do, is something for the player to act on: one with a fight or a part for him. Warships that
## only pass are none, nor is a convoy that nobody is after this time.
static func is_event(event: Dictionary, come: int) -> bool:
	return is_fight(event) or not (event["objective"] as Dictionary).is_empty() and int(event["objective"]["of"]) < come


## Whether ships that only pass come before the `index`th fight of a capital's captain: with one fight in `per_passer`, never the first.
static func passes_before(seed_value: int, index: int, per_passer: float) -> bool:
	return index > 0 and unit(seed_value, index, Salt.FIGHTS) * per_passer < 1.0


## Those of `events` with a fight, or those without; all of them when there are none such.
static func of_kind(events: Array[Dictionary], fights: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = events.filter(func(e: Dictionary) -> bool: return is_fight(e) == fights)
	return out if not out.is_empty() else events


## The wait before event `index`, s, by the waits of `data` (the file, or its `capital_pilot`).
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
	var calls: Array[Dictionary] = []
	var raw_calls: Variant = entry.get("calls", [])
	if not raw_calls is Array:
		return "%s.calls must be a list" % where
	for i: int in (raw_calls as Array).size():
		var call: Variant = _call((raw_calls as Array)[i], sides.size(), "%s.calls[%d]" % [where, i])
		if call is String:
			return call
		calls.append(call)
	var objective: Variant = _objective(entry.get("objective", {}), sides.size(), "%s.objective" % where)
	if objective is String:
		return objective
	var near_m: Variant = entry.get("near_m", NEAR_M)
	if not ScenarioValues.is_number(near_m) or float(near_m) <= 0.0:
		return "%s.near_m must be a number above 0" % where
	return {"id": StringName(entry["id"] as String), "name": entry["name"], "calls": calls, "objective": objective, "near_m": float(near_m), "feud": entry.get("feud") == true, "switch": StringName(entry["switch"] as String),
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
	for key: String in ["after_s", "share", "hull", "drive_s", "clear_m", "beacon_m"]:
		if entry.has(key) and (not ScenarioValues.is_number(entry[key]) or float(entry[key]) < 0.0):
			return "%s.%s must be a number, 0 or more" % [where, key]
	var joins := StringName(str(entry.get("joins", "")))
	if joins != &"" and joins != NEAR:
		return "%s.joins must be 'near' or left out" % where
	var poses_as := StringName(str(entry.get("poses_as", "")))
	if poses_as != &"" and not Factions.is_known(poses_as):
		return "%s.poses_as must be a known faction, got '%s'" % [where, poses_as]
	return {"fleet": fleet, "faction": faction, "arrive": arrive, "does": does, "after_s": float(entry.get("after_s", 0.0)),
			"share": minf(float(entry.get("share", 1.0)), 1.0), "joins": joins, "poses_as": poses_as,
			"hull": clampf(float(entry.get("hull", 1.0)), 0.15, 1.0), "drive_s": float(entry.get("drive_s", 0.0)),
			"clear_m": float(entry.get("clear_m", 0.0)), "beacon_m": float(entry.get("beacon_m", 0.0))}


static func _objective(raw: Variant, sides: int, where: String) -> Variant:
	if not raw is Dictionary:
		return "%s must be an object" % where
	var entry: Dictionary = raw
	if entry.is_empty():
		return {}
	var stray: String = KeyCheck.problem(entry, OBJECTIVE_KEYS, where)
	if not stray.is_empty():
		return stray
	if not entry.get("text") is String or (entry["text"] as String).is_empty():
		return "%s.text must be a line of text" % where
	var side: Variant = entry.get("side", 0)
	var friend: bool = side is String and StringName(side as String) == CapitalEventObjective.FRIEND
	if not friend and (not ScenarioValues.is_number(side) or int(side) < 0 or int(side) >= sides):
		return "%s.side must be one of its sides or '%s'" % [where, CapitalEventObjective.FRIEND]
	var on := StringName(str(entry.get("on", "start")))
	if not ONS.has(on):
		return "%s.on must be one of %s" % [where, ", ".join(PackedStringArray(ONS))]
	var of: Variant = entry.get("of", 0)
	if not ScenarioValues.is_number(of) or int(of) < 0 or int(of) >= sides:
		return "%s.of must be one of its sides" % where
	var until := StringName(str(entry.get("until", "")))
	if until != &"" and until != NEAR:
		return "%s.until must be 'near' or left out" % where
	return {"text": entry["text"], "side": CapitalEventObjective.FRIEND if friend else int(side), "on": on, "of": int(of), "until": until}


static func _call(raw: Variant, sides: int, where: String) -> Variant:
	if not raw is Dictionary:
		return "%s must be an object" % where
	var entry: Dictionary = raw
	var stray: String = KeyCheck.problem(entry, CALL_KEYS, where)
	if not stray.is_empty():
		return stray
	var on := StringName(str(entry.get("on", "")))
	if not ONS.has(on):
		return "%s.on must be one of %s" % [where, ", ".join(PackedStringArray(ONS))]
	var by := StringName(str(entry.get("by", "control")))
	if not SPEAKERS.has(by) or by == &"side1" and sides < 2:
		return "%s.by must be control or the captain of one of its sides, got '%s'" % [where, by]
	if not entry.get("text") is String or (entry["text"] as String).is_empty():
		return "%s.text must be a line of text" % where
	if not entry.get("near", true) is bool:
		return "%s.near must be true or false" % where
	var side: Variant = entry.get("side", 0)
	if not ScenarioValues.is_number(side) or int(side) < 0 or int(side) >= sides:
		return "%s.side must be one of its sides" % where
	if not ScenarioValues.is_number(entry.get("after_s", 0.0)) or float(entry.get("after_s", 0.0)) < 0.0:
		return "%s.after_s must be a number, 0 or more" % where
	return {"on": on, "side": int(side), "after_s": float(entry.get("after_s", 0.0)), "by": by, "near": entry.get("near"), "text": entry["text"]}


# `[least, most]`, both above 0, as a `Vector2`; null for anything else.
static func _span(raw: Variant) -> Variant:
	if not raw is Array or (raw as Array).size() != 2 or not (raw as Array).all(ScenarioValues.is_number):
		return null
	var span := Vector2(float(raw[0]), float(raw[1]))
	return span if span.x > 0.0 and span.y >= span.x else null
