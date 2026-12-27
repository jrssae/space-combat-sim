class_name ScenarioWings
extends RefCounted
## Reads a scenario's formations and big ships: `wings` (their members join the spawns), the wing-hull rule over every wing,
## and the `capitals` placed at load. Pure, static; each reader returns its block or an error string.

const WING_KEYS: Array[StringName] = [&"name", &"faction", &"leader", &"formation", &"order", &"home", &"flight", &"press",
		&"members"]
const CAPITAL_KEYS: Array[StringName] = [&"type", &"name", &"faction", &"offset", &"forward", &"hangar", &"fighters", &"helm", &"jump_call",
		&"out_at_once", &"transponder", &"cutscene_death"]
## A capital's `fighters` when chance says how many it has aboard (its loadout's `chance_fighters`); without the key it carries them all.
const BY_CHANCE: String = "chance"
## A scenario capital's helm (`capitals[].helm`): held where it stands (its guns still free), or its brain's.
const HELM_HOLD: StringName = &"hold"
const HELM_FREE: StringName = &"free"
const CAPITAL_HELMS: Array[StringName] = [HELM_HOLD, HELM_FREE]


## `wings[]`: each wing's declaration, its members appended to `spawns`, or an error string. `leader` is "player", a spawn's
## name, or absent (the first ship leads). `faction`, when given, must be every member's. `formation` is a `Formation.NAMES`
## word, default finger_four; `order` an `AiContext.ORDER_WORDS` word, default cover for a player-led wing, else engage.
static func wings(raw: Variant, spawns: Array[Dictionary], system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: wings must be an array" % source
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for w: int in (raw as Array).size():
		var where: String = "%s: wings[%d]" % [source, w]
		var entry: Variant = (raw as Array)[w]
		if not (entry is Dictionary):
			return "%s must be an object" % where
		var wing: Dictionary = entry
		var stray: String = KeyCheck.problem(wing, WING_KEYS, where)
		if not stray.is_empty():
			return stray
		var wing_name: Variant = wing.get("name")
		if not (wing_name is String) or (wing_name as String).strip_edges().is_empty():
			return "%s.name must be a non-empty string" % where
		var key: String = (wing_name as String).strip_edges().to_lower()
		if seen.has(key):
			return "%s.name '%s' is declared twice" % [where, wing_name]
		seen[key] = true
		var faction: Variant = wing.get("faction", "")
		if not (faction is String) or (not (faction as String).is_empty() and not Factions.is_known(StringName(faction as String))):
			return "%s.faction must be a known faction, got %s" % [where, JSON.stringify(faction)]
		var shape: Variant = wing.get("formation", String(Formation.NAMES[Formation.Shape.FINGER_FOUR]))
		var shape_value: int = Formation.shape_from_name(shape as String) if shape is String else -1
		if shape_value < 0:
			return "%s.formation must be one of %s, got %s" % [where, ", ".join(PackedStringArray(Formation.NAMES)), JSON.stringify(shape)]
		var leader: Variant = wing.get("leader", "")
		if not (leader is String):
			return "%s.leader must be \"player\" or a spawn's name" % where
		var default_order: AiContext.Order = AiContext.Order.COVER_ME if leader == "player" else AiContext.Order.ENGAGE_AT_WILL
		var order_word: Variant = wing.get("order", String(AiContext.order_word(default_order)))
		var order: int = AiContext.order_from_word(order_word as String) if order_word is String else -1
		if order < 0:
			return "%s.order must be one of %s, got %s" % [where, ", ".join(PackedStringArray(AiContext.ORDER_WORDS)), JSON.stringify(order_word)]
		var wing_home: Variant = wing.get("home", "")
		if not (wing_home is String):
			return "%s.home must be a dock's id (\"babylon5\", a capital ship's name) or \"none\"" % where
		var flight: Variant = wing.get("flight", false)
		if not (flight is bool):
			return "%s.flight must be true or false" % where
		var press: Variant = wing.get("press", false)
		if not (press is bool):
			return "%s.press must be true or false" % where
		if flight and leader != "player" and not (leader as String).is_empty():
			return "%s: a wing of flights names no leader but \"player\": the first ship of each flight leads it" % where
		var members_raw: Variant = wing.get("members", [])
		if not (members_raw is Array):
			return "%s.members must be an array" % where
		var names := PackedStringArray()
		for spawn: Dictionary in spawns:
			names.append(String(spawn["name"]).to_lower())
		for i: int in (members_raw as Array).size():
			var at: String = "%s.members[%d]" % [where, i]
			var member_raw: Variant = (members_raw as Array)[i]
			if member_raw is Dictionary and not (member_raw as Dictionary).has("wing"):
				member_raw = (member_raw as Dictionary).duplicate()
				member_raw["wing"] = wing_name
			var member: Variant = ScenarioShips.spawn(member_raw, at, system)
			if member is String:
				return member
			if String((member as Dictionary)["wing"]).to_lower() != key:
				return "%s.wing must be its wing's name (%s) or left out" % [at, wing_name]
			var m: Dictionary = member
			m["invulnerable"] = false
			m["route"] = ""
			if not (faction as String).is_empty() and ShipCatalog.faction_for(m["type"]) != StringName(faction as String):
				return "%s: a %s flies for %s, not the wing's faction %s" % [at, m["type"], ShipCatalog.faction_for(m["type"]), faction]
			spawns.append(m)
			names.append(String(m["name"]).to_lower())
		if leader != "player" and not (leader as String).is_empty() and not names.has((leader as String).to_lower()):
			return "%s.leader '%s' is not a spawn of this scenario (\"player\", or the name of a spawn or member)" % [where, leader]
		out.append({"name": (wing_name as String).strip_edges(), "faction": StringName(faction as String),
				"leader": leader as String, "formation": shape_value, "order": order,
				"home": ScenarioValues.home_id(wing_home as String), "flight": flight as bool, "press": press as bool})
	return out


## The wing-hull rule: only Starfuries and Thunderbolts fly in a Starfury wing, so every wing the spawns and waves fill
## holds wing hulls only or none, and a wing the player leads holds wing hulls with the player in one. "" or an error.
static func wing_hulls(wing_list: Array[Dictionary], spawns: Array[Dictionary], waves: Array[Dictionary],
		player_type: StringName, source: String) -> String:
	var all: Array[Dictionary] = spawns.duplicate()
	for wave: Dictionary in waves:
		all.append_array(wave["spawns"] as Array[Dictionary])
	var types_by_wing: Dictionary = {}  # lowered wing name -> {"wing": [types], "other": [types]}
	for d: Dictionary in wing_list:
		if String(d["leader"]) == "player":
			types_by_wing[String(d["name"]).to_lower()] = {"wing": [] as Array[StringName], "other": [] as Array[StringName],
					"player": true}
	for spawn: Dictionary in all:
		var key: String = String(spawn.get("wing", "")).to_lower()
		if key.is_empty():
			continue
		if not types_by_wing.has(key):
			types_by_wing[key] = {"wing": [] as Array[StringName], "other": [] as Array[StringName], "player": false}
		var type: StringName = spawn["type"]
		var side: Array[StringName] = types_by_wing[key]["wing" if ShipCatalog.is_wing_hull(type) else "other"]
		if not side.has(type):
			side.append(type)
	for key: String in types_by_wing:
		var seen: Dictionary = types_by_wing[key]
		var led: bool = seen["player"]
		if led and not ShipCatalog.is_wing_hull(player_type):
			return "%s: wing %s is led by the player in a %s: only a Starfury or a Thunderbolt leads a wing (Q120)" % [source,
					key.to_upper(), player_type]
		if (led or not (seen["wing"] as Array).is_empty()) and not (seen["other"] as Array).is_empty():
			var fliers := PackedStringArray(["the player"] if led else [])
			for type: StringName in seen["wing"]:
				fliers.append(String(type))
			var others := PackedStringArray()
			for type: StringName in seen["other"]:
				others.append(String(type))
			return "%s: wing %s mixes %s with %s: only Starfuries and Thunderbolts fly in a Starfury wing (Q120)" % [source,
					key.to_upper(), ", ".join(others), ", ".join(fliers)]
	return ""


## `capitals[]`: capital ships placed at load and held where they stand (the ship line-up), or an error string.
static func capitals(raw: Variant, source: String) -> Variant:
	if not (raw is Array):
		return "%s: capitals must be an array" % source
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: capitals[%d]" % [source, i]
		if not ((raw as Array)[i] is Dictionary):
			return "%s must be an object" % where
		var entry: Dictionary = (raw as Array)[i]
		if entry.has("standin"):
			return "%s: the standin option is gone: a capital is always its type's own ship; remove the key" % where
		var stray: String = KeyCheck.problem(entry, CAPITAL_KEYS, where)
		if not stray.is_empty():
			return stray
		var type: Variant = entry.get("type")
		if not (type is String) or ShipCatalog.entry_text(StringName(type as String), "role") != "capital":
			return "%s: type must be a capital in the catalogue, got %s" % [where, JSON.stringify(type)]
		var faction: Variant = entry.get("faction", String(ShipCatalog.data().faction(StringName(type as String))))
		if not (faction is String) or not Factions.is_known(StringName(faction as String)):
			return "%s: faction must be a known faction, got %s" % [where, JSON.stringify(faction)]
		var offset: Variant = ScenarioValues.vector3(entry.get("offset", [0.0, 0.0, 0.0]))
		var forward: Variant = ScenarioValues.vector3(entry.get("forward", [0.0, 0.0, -1.0]))
		if offset == null or forward == null or (forward as Vector3).is_zero_approx():
			return "%s: offset and forward must be [x, y, z] (numbers), forward not zero" % where
		var helm: Variant = entry.get("helm", String(HELM_HOLD))
		if not (helm is String) or not CAPITAL_HELMS.has(StringName(helm as String)):
			return "%s: helm must be one of %s, got %s" % [where, ", ".join(PackedStringArray(CAPITAL_HELMS)), JSON.stringify(helm)]
		var fighters: Variant = entry.get("fighters", FleetData.ALL_FIGHTERS)
		var most: int = FleetData.carried(StringName(type as String))
		if not (fighters is String and fighters == BY_CHANCE) and entry.has("fighters") and (not (fighters is float or fighters is int) \
				or float(fighters) != floorf(float(fighters)) or float(fighters) < 0.0 or float(fighters) > float(most)):
			return "%s: fighters must be a whole number from 0 to %d or \"%s\", got %s" % [where, most, BY_CHANCE, JSON.stringify(fighters)]
		var wrong: String = FleetData.out_problem(entry, StringName(type as String), where)
		if not wrong.is_empty():
			return wrong
		for key: String in ["jump_call", "transponder", "cutscene_death"]:
			if not entry.get(key, false) is bool:
				return "%s: %s must be true or false" % [where, key]
		out.append({"type": StringName(type as String), "name": str(entry.get("name", "")),
				"faction": StringName(faction as String),
				"offset": offset as Vector3, "forward": forward as Vector3,
				"hangar": bool(entry.get("hangar", true)), "fighters": fighters, "helm": StringName(helm as String),
				"jump_call": entry.get("jump_call"), "out_at_once": int(entry.get("out_at_once", 0)),
				"transponder": bool(entry.get("transponder", false)), "cutscene_death": bool(entry.get("cutscene_death", false))})
	return out
