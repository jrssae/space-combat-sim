class_name ScenarioFleets
extends RefCounted
## Reads a scenario's `fleets`: which fleet files come into the scene, for whom, where, how and when. Pure; `FleetSpawner` brings
## them in.

const KEYS: Array[StringName] = [&"fleet", &"faction", &"at", &"forward", &"arrive", &"at_s", &"helm", &"closing", &"mines", &"jump_call", &"transponder"]


## `fleets[]`, each as `FleetSpawner.add` takes it, or an error string.
static func read(raw: Variant, system: StringName, source: String) -> Variant:
	if not raw is Array:
		return "%s: fleets must be an array" % source
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: fleets[%d]" % [source, i]
		if not (raw as Array)[i] is Dictionary:
			return "%s must be an object" % where
		var entry: Dictionary = (raw as Array)[i]
		var stray: String = KeyCheck.problem(entry, KEYS, where)
		if not stray.is_empty():
			return stray
		var fleet: Variant = FleetData.load_fleet(StringName(str(entry.get("fleet", ""))))
		if fleet is String:
			return "%s: %s" % [where, fleet]
		var faction: Variant = entry.get("faction", String((fleet as Dictionary)["faction"]))
		if not faction is String or not Factions.is_known(StringName(faction as String)):
			return "%s.faction must be a known faction, got %s" % [where, JSON.stringify(faction)]
		var at: Variant = ScenarioValues.universe_pos(entry.get("at"), system)
		if at == null:
			return "%s.at must be [x, y, z] (numbers)" % where
		var forward: Variant = ScenarioValues.vector3(entry.get("forward", [0.0, 0.0, -1.0]))
		if forward == null or (forward as Vector3).is_zero_approx():
			return "%s.forward must be [x, y, z] (numbers), not zero" % where
		var arrive: Variant = entry.get("arrive", String(FleetData.PLACED))
		if not arrive is String or not FleetData.ARRIVALS.has(StringName(arrive as String)):
			return "%s.arrive must be one of %s, got %s" % [where, ", ".join(PackedStringArray(FleetData.ARRIVALS)), JSON.stringify(arrive)]
		var at_s: Variant = entry.get("at_s", 0.0)
		if not ScenarioValues.is_number(at_s) or float(at_s) < 0.0:
			return "%s.at_s must be a number of seconds, 0 or more" % where
		var helm: Variant = entry.get("helm", String(ScenarioWings.HELM_FREE))
		if not helm is String or not ScenarioWings.CAPITAL_HELMS.has(StringName(helm as String)):
			return "%s.helm must be one of %s, got %s" % [where, ", ".join(PackedStringArray(ScenarioWings.CAPITAL_HELMS)), JSON.stringify(helm)]
		var closing: Variant = entry.get("closing", false)
		if not closing is bool:
			return "%s.closing must be true or false" % where
		var mines: Variant = entry.get("mines", true)
		if not mines is bool:
			return "%s.mines must be true or false" % where
		for key: String in ["jump_call", "transponder"]:
			if not entry.get(key, false) is bool:
				return "%s.%s must be true or false" % [where, key]
		out.append({"fleet": fleet, "faction": StringName(faction as String), "at": at as UniversePos, "forward": forward as Vector3,
				"arrive": StringName(arrive as String), "at_s": float(at_s), "helm": StringName(helm as String),
				"closing": closing as bool, "mines": mines as bool, "jump_call": entry.get("jump_call"),
				"transponder": bool(entry.get("transponder", false))})
	return out
