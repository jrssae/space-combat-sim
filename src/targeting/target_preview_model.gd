class_name TargetPreviewModel
extends RefCounted
## What the target menu's preview panel says about the highlighted entry (architecture §18.20, M5-T43), pure: a title in the IFF
## colour, a line of class and faction, the rows under them and which hull to draw. Read once per highlight (the game is paused
## while the menu shows). The rows a kind of entry gets are `FIELDS`: adding or dropping a line is one entry there.

enum Kind { NONE, SHIP, BEACON, OBJECTIVE, UNKNOWN }

## The rows of each kind, top to bottom. A field with nothing to say (a hull without pod mounts) gives no row.
const FIELDS: Dictionary = {
	Kind.NONE: [],
	Kind.SHIP: [&"hull", &"range", &"closing", &"cargo"],
	Kind.BEACON: [&"range", &"closing"],
	Kind.OBJECTIVE: [&"text", &"range"],
	Kind.UNKNOWN: [&"range", &"closing"],
}
## What the pilot reads for the things that are not ships (their asset id); ships' names are the catalogue's (`class_names`).
const PROP_CLASS_NAMES: Dictionary = {
	"nav_buoy": "Nav buoy",
	"jumpgate": "Jumpgate",
	"cargo_pod_craft": "Cargo pod",
	"maintenance_bot": "Maintenance bot",
}
const FLAG_ATTACKING: String = "ATTACKING YOU"
## The pilot behaviours (`PilotBrain.describe`) that are an attack on their target.
const ATTACK_BEHAVIOURS: Array[String] = ["attack", "ram"]
## Shown in the hull's place for a contact that cannot be told apart.
const NO_ID: String = "NO ID"
const OBJECTIVE_SUBTITLE: String = "Mission objective"
## The same for one of free flight's events.
const EVENT_SUBTITLE: String = "Objective"
const UNKNOWN_SUBTITLE: String = "No transponder"
## An unknown contact's outline (Q176): it swells in and out over `FADE_PERIOD_S`, at most `FADE_PEAK` opaque, and in about one
## `FLICKER_SLOT_S` in `FLICKER_ONE_IN` it flickers for `FLICKER_S`, toggling every `FLICKER_TOGGLE_S`.
const FADE_PERIOD_S: float = 3.6
const FADE_PEAK: float = 0.85
const FLICKER_SLOT_S: float = 1.2
const FLICKER_ONE_IN: int = 3
const FLICKER_S: float = 0.2
const FLICKER_TOGGLE_S: float = 0.05

var kind: Kind = Kind.NONE
## The marker's id (`TargetInfo.id`), 0 for a bare place or nothing.
var target_id: int = 0
var title: String = ""
var title_color: Color = Factions.HUD_LINE_COLOR
var subtitle: String = ""
## The asset whose hull the panel draws, or a docking place's wireframe (`DockWires.key`); "" draws `placeholder` instead (or nothing).
var hull_id: String = ""
var placeholder: String = ""
## One line over the drawing, "" for none.
var flag: String = ""
## The drawing fades in and out (`fade_alpha`): an unknown contact's outline, out of contact range.
var fading: bool = false
## `{field, label, value}` each, with `bar` (0..1) and `color` on a bar row; the `text` row has no label and may wrap.
var rows: Array[Dictionary] = []


## "+120 m/s" closing, "-40 m/s" opening.
static func closing_text(closing_mps: float) -> String:
	return HudReadouts.closing_text(closing_mps)


## Whether a pilot doing `behaviour` is attacking the target it has selected. A ship that merely has the pilot
## selected (an idle one, one running away) is not.
static func is_attacking(behaviour: String) -> bool:
	return ATTACK_BEHAVIOURS.has(behaviour)


## What the pilot reads for each hull (its asset id): the ship catalogue's `name`s and the props'. An unlisted one reads as its id.
static func class_names() -> Dictionary:
	var out: Dictionary = ShipCatalog.data().by_asset("name").duplicate()
	out.merge(PROP_CLASS_NAMES)
	return out


static func class_text(asset_id: String) -> String:
	var ship_name: String = ShipCatalog.data().by_asset("name").get(asset_id, "")
	return ship_name if not ship_name.is_empty() else String(PROP_CLASS_NAMES.get(asset_id, asset_id.capitalize()))


## Nothing to draw: a blank panel, or the "none" entry with what picking it does.
static func none(p_title: String = "", p_subtitle: String = "") -> TargetPreviewModel:
	var out := TargetPreviewModel.new()
	out.title = p_title
	out.title_color = Factions.UNIDENTIFIED_COLOR
	out.subtitle = p_subtitle
	return out


## A ship or a beacon from the menu's list, seen by a pilot of `own_faction` at `own_position` moving at `own_velocity`.
## `facts` is what the list does not carry: `asset_id` (the hull), `class` and `wire` (what it is and its wireframe when it has
## no hull of its own: a docking place), `cargo_pods` and `cargo_mounts` (a hull with pod mounts), `attacking_you`, and `locked`,
## false for a stealthy enemy the pilot has no lock on. A contact too far to identify shows only that last one.
static func contact(info: TargetInfo, own_position: Vector3, own_velocity: Vector3, own_faction: StringName,
		facts: Dictionary = {}, ident_range_m: float = TargetCategories.IDENT_RANGE_M) -> TargetPreviewModel:
	var out := TargetPreviewModel.new()
	out.target_id = info.id
	var readout: TargetReadout = TargetingSystem.compute_readout(info, own_position, own_velocity)
	var category: TargetCategories.Category = TargetCategories.category_of(info, own_position, own_faction, ident_range_m)
	var asset_id: String = String(facts.get("asset_id", ""))
	if category == TargetCategories.Category.UNKNOWN:
		out.kind = Kind.UNKNOWN
		out.title = TargetMenu.UNKNOWN_LABEL
		out.title_color = TargetCategories.COLORS[category]
		out.subtitle = UNKNOWN_SUBTITLE
		out.placeholder = NO_ID
		# Its outline, faint and coming and going; nothing of its hull's state.
		out.hull_id = asset_id
		out.fading = not asset_id.is_empty()
	else:
		out.kind = Kind.BEACON if category == TargetCategories.Category.NAVIGATION else Kind.SHIP
		out.title = info.display_name.to_upper()
		out.title_color = TargetCategories.COLORS[category]
		var what: String = class_text(asset_id) if not asset_id.is_empty() else String(facts.get("class", ""))
		out.subtitle = " · ".join(PackedStringArray([what, Factions.table().display_name(info.faction)])) \
				if not what.is_empty() else Factions.table().display_name(info.faction)
		out.hull_id = drawn(facts)
		if out.kind == Kind.SHIP and bool(facts.get("attacking_you", false)):
			out.flag = FLAG_ATTACKING
		if not info.condition.is_empty():
			out.flag = info.condition
		if not info.warning.is_empty():
			out.flag = info.warning
	var values: Dictionary = {"hull": info.hull_fraction, "hull_part": info.hull_part, "range": readout.range_m, "closing": readout.closing_mps,
			"locked": bool(facts.get("locked", true)), "cargo_pods": int(facts.get("cargo_pods", -1)), "cargo_mounts": int(facts.get("cargo_mounts", 0))}
	out._fill(values)
	return out


## What the panel draws for a contact with these `facts`: its hull, or its docking place's wireframe.
static func drawn(facts: Dictionary) -> String:
	return String(facts.get("asset_id", facts.get("wire", "")))


## One of the mission's objectives as the menu lists them (`{text, label, target_id, position}`); `hull` is what
## its actor is drawn by (`drawn`) when it names one in play.
static func objective(entry: Dictionary, own_position: Vector3, hull: String = "") -> TargetPreviewModel:
	var out := TargetPreviewModel.new()
	out.kind = Kind.OBJECTIVE
	out.target_id = int(entry.get("target_id", 0))
	out.title = str(entry.get("label", "")).to_upper()
	out.title_color = TargetCategories.COLORS[TargetCategories.Category.OBJECTIVES]
	out.subtitle = EVENT_SUBTITLE if entry.get("event") == true else OBJECTIVE_SUBTITLE
	out.hull_id = hull
	out._fill({"text": str(entry.get("text", "")), "range": TargetMenu.objective_range(entry, own_position)})
	return out


## How opaque an unknown contact's outline is `seconds` after it was highlighted: from nothing, a slow swell in and out, and now
## and then a short flicker; `seed` (its target id) places the flickers, so two contacts do not flicker together. The same
## for the same time and seed, from no shared random state.
static func fade_alpha(seconds: float, seed: int) -> float:
	var swell: float = 0.5 - 0.5 * cos(TAU * seconds / FADE_PERIOD_S)
	var alpha: float = FADE_PEAK * smoothstep(0.0, 1.0, swell)
	var slot: int = floori(seconds / FLICKER_SLOT_S)
	var h: int = _mix(seed, slot)
	if h % FLICKER_ONE_IN != 0:
		return alpha
	var start: float = float((h >> 4) % 1000) / 1000.0 * (FLICKER_SLOT_S - FLICKER_S)
	var into: float = seconds - float(slot) * FLICKER_SLOT_S - start
	if into < 0.0 or into >= FLICKER_S:
		return alpha
	return alpha * 0.15 if floori(into / FLICKER_TOGGLE_S) % 2 == 0 else minf(alpha + 0.35, 1.0)


# A small integer hash of a contact's seed and a time slot (31 bits, never negative).
static func _mix(a: int, b: int) -> int:
	var x: int = (a & 0x7FFFFFFF) ^ ((b & 0xFFFF) * 0x9E37)
	x = ((x ^ (x >> 15)) * 0x2C1B3C6D) & 0x7FFFFFFF
	x = ((x ^ (x >> 12)) * 0x297A2D39) & 0x7FFFFFFF
	return x ^ (x >> 15)


## The row of `field`, or null when there is none.
func row(field: StringName) -> Variant:
	for entry: Dictionary in rows:
		if entry["field"] == field:
			return entry
	return null


func _fill(values: Dictionary) -> void:
	for field: StringName in FIELDS[kind]:
		var entry: Dictionary = _row(field, values)
		if not entry.is_empty():
			rows.append(entry)


# One field's row from the entry's values; empty when the entry has nothing for it.
static func _row(field: StringName, values: Dictionary) -> Dictionary:
	match field:
		&"hull":
			var fraction: float = float(values.get("hull", -1.0))
			if fraction < 0.0:
				return {}
			fraction = clampf(fraction, 0.0, 1.0)
			var word: String = ShipLife.word_of(str(values.get("hull_part", "")))
			return {"field": field, "label": word if not word.is_empty() else "HULL", "value": "%d %%" % roundi(fraction * 100.0), "bar": fraction,
					"color": HudLayout.hull_color(fraction)}
		&"range":
			return {"field": field, "label": "RANGE", "value": TargetMenu.range_text(float(values.get("range", 0.0)))}
		&"closing":
			return {"field": field, "label": "CLOSING", "value": closing_text(float(values.get("closing", 0.0))) \
					if bool(values.get("locked", true)) else HudLockNote.NO_LOCK}
		&"cargo":
			var mounts: int = int(values.get("cargo_mounts", 0))
			if int(values.get("cargo_pods", -1)) < 0 or mounts <= 0:
				return {}
			return {"field": field, "label": "CARGO PODS", "value": "%d of %d" % [int(values["cargo_pods"]), mounts]}
		&"text":
			var text: String = str(values.get("text", ""))
			return {"field": field, "label": "", "value": text} if not text.is_empty() else {}
	return {}
