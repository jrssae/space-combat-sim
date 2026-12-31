class_name EncounterPools
extends RefCounted
## Reads an encounters pools file (`data/encounters/<scenario>.json`): the ships to build per type, the kinds' weights, the gate
## table, the station's share and run, and how raids come in. Bad entries are dropped with a warning; a file that is not a JSON
## object gives an empty result.

## How a raid not sent through the gate by the share comes in (the pools file's `via.raid`).
const VIA_CARRIER: StringName = &"carrier"
const VIA_GATE: StringName = &"gate"


## The file's settings as {pools, weights, gate_shares, station_raid_share, raid_size, raiders_fear, defenders_chase_m, station_run, raid_via, carrier, capital}, or {} when it is
## not a JSON object.
static func parse(path: String) -> Dictionary:
	var parsed: Variant = JsonFile.read(path)
	if not (parsed is Dictionary):
		push_warning("EncounterDirector: %s is not a JSON object; no encounters" % path)
		return {}
	var file: Dictionary = parsed
	var out: Dictionary = {"weights": EncounterPlan.DEFAULT_WEIGHTS, "raid_via": VIA_CARRIER, "carrier": {}}
	var pools: Dictionary[StringName, int] = {}
	var raw_pools: Variant = file.get("pools", {})
	if raw_pools is Dictionary:
		for type: Variant in raw_pools:
			if ShipCatalog.has_type(StringName(str(type))):
				pools[StringName(str(type))] = maxi(int(raw_pools[type]), 0)
			else:
				push_warning("EncounterDirector: %s: unknown ship type '%s'" % [path, type])
	out["pools"] = pools
	var raw_weights: Variant = file.get("weights", {})
	if raw_weights is Dictionary and not (raw_weights as Dictionary).is_empty():
		var w: Dictionary = {}
		for kind: StringName in EncounterPlan.KINDS:
			w[kind] = float((raw_weights as Dictionary).get(String(kind), 0.0))
		out["weights"] = w
	out["gate_shares"] = EncounterPlan.parse_gate_shares(file.get("gate"))
	out["station_raid_share"] = clampf(float(file.get("station_raid_share", 0.0)), 0.0, 1.0)
	out["raid_size"] = RaidWaves.parse(file.get("raid_size", {}), path)
	out["raiders_fear"] = RaidFear.parse(file.get("raiders_fear", {}), path)
	out["defenders_chase_m"] = maxf(float(file.get("defenders_chase_m", 0.0)), 0.0)
	out["station_run"] = bool(file.get("station_run", false))
	var raw_via: Variant = file.get("via", {})
	if raw_via is Dictionary:
		var raid: StringName = StringName(str((raw_via as Dictionary).get("raid", VIA_CARRIER)))
		if raid == VIA_CARRIER or raid == VIA_GATE:
			out["raid_via"] = raid
		else:
			push_warning("EncounterDirector: %s: via.raid must be carrier or gate, not '%s'" % [path, raid])
	var raw_carrier: Variant = file.get("carrier", {})
	if raw_carrier is Dictionary:
		out["carrier"] = raw_carrier
	out["capital"] = str(file.get("capital", ""))  # the capital encounters' file (`CapitalEventData`), "" for none
	return out
