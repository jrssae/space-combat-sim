class_name FleetSandbox
extends RefCounted
## The fleet sandbox's choice: the player's fleet, the enemy's, how far apart they start, how they come in and
## whether a fleet standing in formation has laid its minefields. `fill` writes a
## choice into the sandbox's scenario as read, so the menu and the file make the same fight. Pure.
##
## The player flies for its own fleet, beside it and clear of it (`player_start`). The two sides are always enemies: a pair of
## factions at peace gets a relation for this fight, and the same fleet on both sides flies the enemy's under another flag, since a
## faction never fights itself.

const SCENARIO: StringName = &"fleet_sandbox"
const RANGES_M: Array[float] = [8000.0, 15000.0, 25000.0]
const ARRIVALS: Array[StringName] = [FleetData.PLACED, FleetData.JUMP]
const KEYS: Array[StringName] = [&"own", &"enemy", &"range_m", &"arrive", &"mines"]
## The other flag of a fleet that meets itself: EarthForce and its renegades change places, everyone else meets raiders.
const RIVALS: Dictionary[StringName, StringName] = {&"earth_alliance": &"renegades", &"renegades": &"earth_alliance", &"raiders": &"narn"}
## When each side's jump point opens, s into the fight.
const OWN_JUMP_S: float = 2.0
const ENEMY_JUMP_S: float = 8.0
## The room between the player's hull and its fleet, or its fleet's jump point, m.
const CLEAR_M: float = 300.0


## The scenario file's own fight.
static func defaults() -> Dictionary:
	return {"own": &"ea_line", "enemy": &"ea_renegades", "range_m": RANGES_M[0], "arrive": FleetData.PLACED, "mines": true}


## Why `choice` is no choice, or "".
static func problem(choice: Variant) -> String:
	if not choice is Dictionary:
		return "a fleet choice must be an object"
	var stray: String = KeyCheck.problem(choice as Dictionary, KEYS, "fleets")
	if not stray.is_empty():
		return stray
	for side: String in ["own", "enemy"]:
		if not FleetData.exists(StringName(str((choice as Dictionary).get(side, "")))):
			return "fleets.%s: no fleet '%s' (%s)" % [side, (choice as Dictionary).get(side, ""), ", ".join(PackedStringArray(FleetData.ids()))]
	if not RANGES_M.has(float((choice as Dictionary).get("range_m", 0.0))):
		return "fleets.range_m must be one of %s" % [RANGES_M]
	if not ARRIVALS.has(StringName(str((choice as Dictionary).get("arrive", "")))):
		return "fleets.arrive must be one of %s" % ", ".join(PackedStringArray(ARRIVALS))
	if not (choice as Dictionary).get("mines", true) is bool:
		return "fleets.mines must be true or false"
	return ""


## Whether either fleet of `choice` would lay mines.
static func has_mines(choice: Dictionary) -> bool:
	var own: Dictionary = FleetData.load_fleet(StringName(choice["own"]))
	var enemy: Dictionary = FleetData.load_fleet(StringName(choice["enemy"]))
	var arrive := StringName(choice["arrive"])
	return FleetMines.has_any(own, own["faction"], arrive) \
			or FleetMines.has_any(enemy, enemy_faction(own["faction"], enemy["faction"]), arrive)


## The flag the enemy's fleet flies when the player's flies `own`.
static func enemy_faction(own: StringName, enemy: StringName) -> StringName:
	return enemy if enemy != own else RIVALS.get(own, Factions.RAIDERS)


## The scenario `fleets` lines of `choice`, as the file would write them: the player's side at the origin facing -z, the enemy ahead,
## both under way toward each other.
static func lines(choice: Dictionary) -> Array[Dictionary]:
	var own: Dictionary = FleetData.load_fleet(StringName(choice["own"]))
	var enemy: Dictionary = FleetData.load_fleet(StringName(choice["enemy"]))
	var jump: bool = StringName(choice["arrive"]) == FleetData.JUMP
	var out: Array[Dictionary] = [
		{"fleet": String(choice["own"]), "faction": String(own["faction"]), "at": [0.0, 0.0, 0.0], "forward": [0.0, 0.0, -1.0],
				"arrive": String(choice["arrive"]), "at_s": OWN_JUMP_S if jump else 0.0, "closing": true},
		{"fleet": String(choice["enemy"]), "faction": String(enemy_faction(own["faction"], enemy["faction"])),
				"at": [0.0, 0.0, -float(choice["range_m"])], "forward": [0.0, 0.0, 1.0],
				"arrive": String(choice["arrive"]), "at_s": ENEMY_JUMP_S if jump else 0.0, "closing": true},
	]
	if not bool(choice.get("mines", true)):
		for line: Dictionary in out:
			line["mines"] = false
	return out


## Writes `choice` into `scenario` (`ScenarioLoader.load`'s result) for a player in `hull`. "" or why not.
static func fill(scenario: Dictionary, choice: Dictionary, hull: StringName) -> String:
	var why: String = problem(choice)
	if not why.is_empty():
		return why
	var player: Dictionary = scenario["player"]
	var system: StringName = scenario["system_id"]
	var read: Variant = ScenarioFleets.read(lines(choice), system, "fleet sandbox")
	if read is String:
		return read
	var fleets: Array[Dictionary] = read
	scenario["fleets"] = fleets
	player["faction"] = fleets[0]["faction"]
	var start: Vector3 = player_start(fleets[0]["fleet"], StringName(choice["arrive"]), hull)
	player["position"] = UniversePos.new(start.x, start.y, start.z, system)
	var relations: Array[Dictionary] = scenario["relations"].duplicate()
	relations.append({"a": fleets[0]["faction"], "b": fleets[1]["faction"], "relation": Factions.Relation.HOSTILE, "open": true})
	scenario["relations"] = relations
	return ""


## Where the player in `hull` starts, in its fleet's frame (the fleet faces -z): behind the rearmost ship with the fleet before it, or
## beside the jump point the fleet comes out of.
static func player_start(fleet: Dictionary, arrive: StringName, hull: StringName) -> Vector3:
	var half: Vector3 = 0.5 * FleetData.size_of(hull)
	var box := AABB()
	for each: AABB in FleetData.boxes(fleet):
		box = box.merge(each)
	if arrive != FleetData.JUMP:
		return Vector3(0.25 * box.size.x, half.y + CLEAR_M, box.end.z + half.z + CLEAR_M)
	var plan: Dictionary = fleet_point(fleet)
	if plan.is_empty():
		return Vector3(0.25 * box.size.x, half.y + CLEAR_M, box.end.z + half.z + CLEAR_M)
	var mouth: Vector3 = plan["mouth"]
	return mouth + Vector3((plan["fit"] as VortexFit).mouth_half_width_m + half.length() + CLEAR_M, 0.0, half.z)


## The jump point `fleet` comes out of (`FleetLanes.plan`), or {} when none of its ships opens one.
static func fleet_point(fleet: Dictionary) -> Dictionary:
	var types: Array[StringName] = []
	var places := PackedVector3Array()
	for entry: Dictionary in fleet["capitals"]:
		types.append(entry["type"])
		places.append(entry["offset"])
	var lead: int = FleetData.opener(types)
	if lead < 0 or FleetData.size_of(types[lead]) == Vector3.ZERO:
		return {}
	return FleetLanes.plan(types, places, FleetLanes.order(places, lead), fleet["wings"])
