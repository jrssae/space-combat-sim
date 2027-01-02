class_name HangarRules
extends RefCounted
## What a capital carrier's hangar decides (M10-T17, D12.10, Q73; the recovery of Q25 to Q30): when it launches a wing, when the
## next one, and when its craft come home. Pure: numbers in, a decision out; `CapitalHangar` does it. The numbers are data
## (`capitals.json`, `carrier_launch`: its `defaults` under a hull's own entry).

const DEFAULTS: Dictionary = {
	"takes_craft": true,  # false: its bays are lit and their doors work, but nothing docks or launches there
	"wings": [12],  # fighters launched at a time, first wing first
	"wave": 0,  # or waves of this many, as many as its loadout's fighters fill (0: by `wings`)
	"next_wing_threat": 1.5,  # the next wing goes once the threat is this many times what the last one met
	"warship_weight": 6.0,  # a hostile warship counts as this many fighters
	"next_wing_losses": 0.25,  # or once the wings out have lost this share of their fighters
	"calm_s": 30.0,  # no hostile within reach this long: everyone comes home
	"fighter_return_hull": 0.2,  # a fighter under this share of its hull comes home alone
	"wait_s": 90.0,  # before a jump it waits this long for its craft, then leaves the rest (0: it calls none and waits for none)
	"launch_gap_s": 0.8,  # between two craft leaving one bay
	"lanes": 3,  # craft side by side at the back of a big hall
	"elevator_abreast": 3,  # craft side by side on a lift
	"elevator_rows": 2,  # and rows of them a trip,
	"elevator_row_gap_m": 14.0,  # this far apart along the hall
	"approach_m": 60.0,  # a returning craft is taken in this far outside the mouth
	"prow_m": 0.0,  # the hull reaches this far past the approach point beside a bay: a returning craft goes round that
	"clear_m": 40.0,  # a launch lets go this far past the mouth
	"straight_m": 0.0,  # from there straight on this far, out from under what the hull reaches over its mouth
	"run_out_m": 300.0,  # and flies on this far, out of the lane, before its pilot takes it
	"beam_lane_m": 0.0,  # how far before its bay the ship's own beams keep out of a craft's way (0: none reaches there)
	"beam_lane_wide_m": 18.0,  # and how far to each side of the lane
	"wing_reach_m": 4000.0,  # a wing keeps this near the hull (0: no limit),
	"ordered_reach_m": 10000.0,  # one sent at a target this near (0: no limit)
	"reach_margin_m": 500.0,  # and one that was farther counts as back this much inside
	"home_per_lane": 0,  # no more than this many craft fly home to one lane, or out of it, at a time; the rest are called later (0: no limit)
	"door_lead_m": 1500.0,  # a door opens for a returning craft this far out
	"door_idle_s": 3.0,  # and shuts this long after its bay was last used
	"out_at_once": 4,  # a carrier of warships has no more than this many of them out
	"draw_mps2": 0.0,  # its racks pull one on its way home in with so much more than its own engines push
	"regrow_s": 0.0,  # a lost fighter grows again after this long, one at a time (0: never)
	"relief_s": 30.0,  # and sends another for a lost one after this long
}


## A hull's options: its own entry over the file's defaults over `DEFAULTS`.
static func options(hull_type: StringName) -> Dictionary:
	var table: Dictionary = CapitalData.table("carrier_launch")
	var out: Dictionary = DEFAULTS.duplicate(true)
	var hulls: Dictionary = table.get("hulls", {}) if table.get("hulls") is Dictionary else {}
	for layer: Variant in [table.get("defaults", {}), hulls.get(String(hull_type), {})]:
		if layer is Dictionary:
			for key: Variant in layer:
				out[key] = layer[key]
	var wings: Array = []
	var wave: int = int(out["wave"])
	if wave > 0:
		out["wings"] = range(0, carried(hull_type), wave).map(func(from: int) -> int: return mini(wave, carried(hull_type) - from))
	out["skin_stock"] = carried(hull_type) if out.has("skin_craft") else 0
	for n: Variant in out["wings"] if out["wings"] is Array else [out["wings"]]:
		if int(n) > 0:
			wings.append(int(n))
	out["wings"] = wings
	return out


## How many fighters a hull's loadout has.
static func carried(hull_type: StringName) -> int:
	var launches: Dictionary = CapitalData.hull_entry(String(hull_type)).get("launches", {}) as Dictionary
	var n: int = 0
	for type: Variant in launches:
		n += int(launches[type]) if HangarCraft.is_fighter(StringName(str(type))) else 0
	return n


## How far from the hull a wing goes (x) and how near it is back (y) by hangar `options`, `ordered` at a target or not; zero
## where there is no limit.
static func reach(options: Dictionary, ordered: bool) -> Vector2:
	var out_m: float = float(options["ordered_reach_m" if ordered else "wing_reach_m"])
	return Vector2(out_m, maxf(out_m - float(options["reach_margin_m"]), 0.0)) if out_m > 0.0 else Vector2.ZERO


## The threat as one number: hostile fighters, a warship counting `warship_weight` of them.
static func threat(fighters: int, warships: int, warship_weight: float) -> float:
	return float(maxi(fighters, 0)) + float(maxi(warships, 0)) * warship_weight


## How many fighters wing `index` (0 first) takes with `left` in the hangar: its share by `wings`, at most what is left; a last
## wing takes the rest. 0 once every wing has gone.
static func wing_size(wings: Array, index: int, left: int) -> int:
	if index < 0 or index >= wings.size() or left <= 0:
		return 0
	if index == wings.size() - 1:
		return left
	return mini(int(wings[index]), left)


## Whether the first wing goes: a hostile is within reach and nothing has launched yet.
static func first_wing_due(threat_now: float, wings_out: int) -> bool:
	return wings_out == 0 and threat_now > 0.0


## Whether the next wing goes (Q73): some are out, more wings wait, and the threat has grown to `next_wing_threat` times what
## the last wing met, or the wings out have lost `next_wing_losses` of what they took out.
static func next_wing_due(threat_now: float, threat_at_last: float, launched: int, lost: int, options: Dictionary) -> bool:
	if launched <= 0:
		return false
	var grew: bool = threat_now >= float(options["next_wing_threat"]) * maxf(threat_at_last, 1.0)
	var hurt: bool = float(lost) >= float(options["next_wing_losses"]) * float(launched)
	return grew or hurt


## Whether a threat is new after the player's recall (M10-T77, Q101): more hostile fighters or warships within the launch reach
## than the fewest there have been since the recall (`fewest`), so a hostile not counted then has come in.
static func new_threat(fighters: int, warships: int, fewest: Vector2i) -> bool:
	return fighters > fewest.x or warships > fewest.y


## Whether everyone comes home because the fight is over: nothing hostile within reach for `calm_s`.
static func fight_over(calm_for_s: float, options: Dictionary) -> bool:
	return calm_for_s >= float(options["calm_s"])


## Whether one craft comes home alone: its hull is under its share.
static func goes_home(hull_fraction: float, options: Dictionary) -> bool:
	return hull_fraction < float(options["fighter_return_hull"])


## Whether a carrier about to jump stops waiting (Q73, Q27): nobody is still on the way back, or their time is up.
static func may_leave(returning: int, waited_s: float, options: Dictionary) -> bool:
	return returning <= 0 or waited_s >= float(options["wait_s"])


## How many fighters a carrier of `hull_type` met by chance has aboard: one of its loadout's `chance_fighters`, picked by `key` (a hash of
## the game's seed and of the ship, so the same ship always has the same); -1, all it carries, for a hull without the list.
static func chance_fighters(hull_type: StringName, key: int) -> int:
	var counts: Variant = CapitalData.hull_entry(String(hull_type)).get("chance_fighters")
	if not (counts is Array) or (counts as Array).is_empty():
		return -1
	return int((counts as Array)[posmod(hash([key, "fighters aboard"]), (counts as Array).size())])


## The callsign of a carrier's `k`-th wing (0 first) for `faction`, from the file's `callsigns` (the faction's own, else
## `default`), round again with a number after a full turn.
static func callsign(faction: StringName, k: int) -> String:
	var table: Dictionary = CapitalData.table("carrier_launch").get("callsigns", {}) as Dictionary
	var names: Array = table.get(String(Factions.people(faction)), table.get("default", ["Wing"])) as Array
	if names.is_empty():
		names = ["Wing"]
	var base: String = str(names[k % names.size()])
	return base if k < names.size() else "%s%d" % [base, k / names.size() + 1]
