class_name GateShotPool
extends RefCounted
## The gate jump's camera takes (M8-T29, maintainer 2026-11-19): so jumps do not all look alike, and no angle is held 3 s or more,
## each stage of the jump is cut into short takes picked from a pool in `data/jump/gate_shots.json`. Pure: the takes, how a
## stage is sliced into takes, and which take comes next; `GateShotDirector` plays them and supplies the clearance test.

const PATH: String = "res://data/jump/gate_shots.json"
## The pools, one per stage: the run-in, the mouth, the arrival side opening, the ship bursting back out.
const APPROACH: StringName = &"approach"
const MOUTH: StringName = &"mouth"
const ARRIVAL_OPEN: StringName = &"arrival_open"
const ARRIVAL_OUT: StringName = &"arrival_out"
## M8-T17: outside on the gate while the departure vortex is held open for the player's following wingmen.
const HOLD: StringName = &"hold"
const SLOTS: Array[StringName] = [APPROACH, MOUTH, ARRIVAL_OPEN, ARRIVAL_OUT, HOLD]
## The hold's takes watch this actor: the following wingman nearest the mouth.
const WINGMAN_ACTOR: String = "wingman"
## ... and the last of them still on its way, for a take that frames them all.
const LAST_WINGMAN_ACTOR: String = "last_wingman"
## The hold films the wingmen zoomed out (Q161): its camera stays this far from every wingman, m. A fighter passes that far
## off slowly across the picture and reads as one ship of the scene, never one sweeping past the lens.
const HOLD_WINGMAN_CLEAR_M: float = 300.0
## And no wingman's hull spans more than this share of the picture's height (inside the letterbox): some 40 px of a 1080p
## picture, a ship beside the gate rather than a close-up.
const HOLD_WINGMAN_SHARE: float = 0.05
const DEFAULT_CUT_LEAD_S: float = 3.5
## A take is cut no later than this (the maintainer: an angle under 3 s, with room for the ring's 0.3 s flash at the end) ...
const TAKE_MAX_S: float = 2.6
## ... or this for a take marked `"feature": true` (maintainer, 2026-11-19: an interesting angle may run up to 5 s) ...
const FEATURE_MAX_S: float = 4.6
## A feature take is held at least this, so its moment plays out (the reviewer, 2026-11-19: the burst out needs it).
const FEATURE_MIN_S: float = 2.5
## ... and held at least this (M7-T08), unless the stage itself is shorter.
const MIN_HOLD_S: float = 1.0
## What the data's gate actor is called; `keys` swaps it for the caller's name.
const GATE_ACTOR: String = "gate"
const PLAYER_ACTOR: String = "player"
## ... and where the player's ship has slowed down after it came out: a take standing there sees it lose its speed.
const SLOWED_ACTOR: String = "slowed"
## The takes that ride with the player's ship are made for a fighter; a capital's are longer by its bounding radius over this, m:
## far enough out that the camera is outside the hull and the gate's arms stay in the picture.
const CAPITAL_SHOT_RADIUS_M: float = 30.0
## A mouth take's tag: made for the moment the ship enters the mouth, or only for before it (a close take whose view the core
## would fill); a take with neither goes anywhere. A stage's slices are `BEFORE`, `ENTRY` or `AFTER` the entry ("" elsewhere).
const ENTRY: String = "entry"
const BEFORE: String = "before"
const AFTER: String = "after"
## A way-out take's tag: it waits for the ship to have passed into normal space this long, s, and then goes first.
const SLOWS: String = "slows"
const SLOWS_AFTER_S: float = 0.6

## `{id, keys, when?}` per take, by slot.
var takes: Dictionary = {}
var cut_lead_s: float = DEFAULT_CUT_LEAD_S
## The takes' offsets from the player's ship are this many times as long (`JumpgateCamera.fit_shots`).
var player_scale: float = 1.0
var error: String = ""


## The pool in the data file (with `error` set when a stage has no takes).
static func load_file(path: String = PATH) -> GateShotPool:
	var file := FileAccess.open(path, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(file.get_as_text()) if file != null else null
	return from_dict(parsed if parsed is Dictionary else {})


static func from_dict(data: Dictionary) -> GateShotPool:
	var pool := GateShotPool.new()
	var lead: Variant = data.get("cut_lead_s")
	pool.cut_lead_s = float(lead) if (lead is float or lead is int) and float(lead) >= 0.0 else DEFAULT_CUT_LEAD_S
	for slot: StringName in SLOTS:
		var list: Array[Dictionary] = []
		var raw: Variant = data.get(String(slot))
		if raw is Array:
			for entry: Variant in raw:
				if entry is Dictionary and (entry as Dictionary).get("id") is String and (entry as Dictionary).get("keys") is Array:
					list.append(entry)
		if list.is_empty():
			pool.error = "no %s takes" % slot
		pool.takes[slot] = list
	return pool


func ids(slot: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in takes.get(slot, []):
		out.append(String(entry["id"]))
	return out


## The take's tag (`entry`, `before`, or "").
func when(slot: StringName, id: String) -> String:
	return String(_entry(slot, id).get("when", ""))


## Whether the take is marked a feature, allowed to run longer.
func is_feature(slot: StringName, id: String) -> bool:
	return bool(_entry(slot, id).get("feature", false))


## Whether the take frames the jump point forming as a whole (Q147): it opens the way back while the blue vortex forms.
func forms(slot: StringName, id: String) -> bool:
	return bool(_entry(slot, id).get("forms", false))


## The takes of `slot` that frame the jump point forming.
func forming(slot: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for id: String in ids(slot):
		if forms(slot, id):
			out.append(id)
	return out


## Whether the take may open its stage (Q137: a take looking along the default autopilot view's line, `"opens": false`, plays
## only after another take of its stage).
func opens(slot: StringName, id: String) -> bool:
	return bool(_entry(slot, id).get("opens", true))


## Whether two takes may never follow each other (Q137: near-copies of one angle; either lists the other in its `apart`).
func apart(slot: StringName, a: String, b: String) -> bool:
	var of_a: Variant = _entry(slot, a).get("apart", [])
	var of_b: Variant = _entry(slot, b).get("apart", [])
	return (of_a is Array and (of_a as Array).has(b)) or (of_b is Array and (of_b as Array).has(a))


## The takes of `slot` that may open it.
func openers(slot: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for id: String in ids(slot):
		if opens(slot, id):
			out.append(id)
	return out


## The run-in's opening take (Q137), so jumps open on every legal opener in turn and none twice within a few jumps: from `legal`
## (the openers that may open now), one still in this round's `bag` and not among the `recent` openings, else one not recent, else
## any. Seeded per jump by `rng`.
static func pick_opener(rng: RandomNumberGenerator, legal: PackedStringArray, bag: PackedStringArray,
		recent: PackedStringArray) -> String:
	for rule: int in 3:
		var choices := PackedStringArray()
		for id: String in legal:
			if rule < 2 and recent.has(id):
				continue
			if rule < 1 and not bag.has(id):
				continue
			choices.append(id)
		if not choices.is_empty():
			return choices[rng.randi_range(0, choices.size() - 1)]
	return ""


## The longest the take is held: its own `max_s` when it has one (an insert, M8-T17), never past its kind's limit.
func max_s(slot: StringName, id: String) -> float:
	var limit: float = FEATURE_MAX_S if is_feature(slot, id) else TAKE_MAX_S
	var own: Variant = _entry(slot, id).get("max_s")
	return clampf(float(own), MIN_HOLD_S, limit) if own is float or own is int else limit


## When the run-in's approach takes give way to the mouth's, s after its start, for an arrival `arrival_s` out.
func cut_s(arrival_s: float) -> float:
	return maxf(arrival_s - cut_lead_s, MIN_HOLD_S)


## How long a take starting at `start_s` is held in a stage ending at `end_s` (INF: open-ended): all of what is left when it fits
## in `longest_s`, else an even share of it, so the takes left are alike and a late or early end still leaves the last one its
## second (no take under `MIN_HOLD_S`).
static func take_length(start_s: float, end_s: float, longest_s: float) -> float:
	var left: float = end_s - start_s
	if not is_finite(left):
		return longest_s
	if left <= longest_s:
		return maxf(left, 0.0)
	return maxf(left / ceilf(left / longest_s), minf(MIN_HOLD_S, longest_s))


## The next take for `slot`: one `usable(slot, id) -> bool` passes and the sequence has not `used` yet, never `previous` (the take
## just before) and never `avoid` (the last jump's opening take) while another is left; never a take kept from opening first, never
## one `apart` from `previous`. `slice` (`BEFORE`, `ENTRY`, `AFTER` or "") says where the take goes: an entry slice wants an entry take, and a take tagged for the entry or for before it waits elsewhere
## while others are left. "" when the stage has none.
func next(rng: RandomNumberGenerator, slot: StringName, used: PackedStringArray, previous: String, avoid: String,
		usable: Callable, slice: String = "") -> String:
	# Never broken (Q137): a take kept from opening does not open, near-copies never follow each other.
	var allowed := PackedStringArray()
	var picks := PackedStringArray()  # the mouth's takes of the jump point forming play only where the director puts them
	for id: String in ids(slot):
		if slot != MOUTH or not forms(slot, id):
			picks.append(id)
	for id: String in picks:
		if (used.is_empty() and not opens(slot, id)) or (not previous.is_empty() and apart(slot, id, previous)):
			continue
		allowed.append(id)
	if allowed.is_empty():
		allowed = picks
	var clear := PackedStringArray()
	for id: String in allowed:
		if bool(usable.call(slot, id)):
			clear.append(id)
	if clear.is_empty():
		clear = allowed
	for rule: int in 4:  # the strictest choice first, then one rule fewer each time
		var choices := PackedStringArray()
		for id: String in clear:
			if id == previous and clear.size() > 1:
				continue
			if rule < 3 and id == avoid:
				continue
			if rule < 2 and used.has(id):
				continue
			if rule < 1 and not fits(when(slot, id), slice):
				continue
			if rule < 3 and (when(slot, id) == BEFORE and slice != BEFORE or when(slot, id) == SLOWS and slice != SLOWS):
				continue
			choices.append(id)
		if not choices.is_empty():
			return choices[rng.randi_range(0, choices.size() - 1)]
	return clear[0] if not clear.is_empty() else ""


## The kind of the way out's slice that starts `clock_s` into it, `left_s` before control returns: a take tagged `before` opens the burst,
## its core white; one tagged `slows` sees the last of the speed go.
static func way_out_slice(clock_s: float, left_s: float) -> String:
	if left_s <= JumpPassageRules.SLOW_S - SLOWS_AFTER_S:
		return SLOWS
	return BEFORE if clock_s < 0.5 else AFTER


## Whether a take tagged `tag` belongs in a slice of kind `slice`.
static func fits(tag: String, slice: String) -> bool:
	if slice == ENTRY or slice == SLOWS:
		return tag == slice
	return tag.is_empty() or tag == slice


## A take's keys as written, the gate's actor named `gate_actor` and the player's offsets at `player_scale`. Empty for an unknown
## take.
func keys(slot: StringName, id: String, gate_actor: String) -> Array:
	var out: Array = []
	for raw: Variant in _entry(slot, id).get("keys", []):
		var key: Dictionary = (raw as Dictionary).duplicate(true)
		for part: String in ["position", "look_at"]:
			if key.get(part) is Dictionary and String((key[part] as Dictionary).get("actor", "")) == GATE_ACTOR:
				key[part]["actor"] = gate_actor
			elif player_scale != 1.0 and key.get(part) is Dictionary and String((key[part] as Dictionary).get("actor", "")) in [PLAYER_ACTOR, SLOWED_ACTOR]:
				var offset: Variant = (key[part] as Dictionary).get("offset")
				if offset is Array:
					key[part]["offset"] = (offset as Array).map(func(m: float) -> float: return m * player_scale)
		out.append(key)
	return out


## The camera's positions at `times` (s into the take), with `pose_at(actor, i)` the actors' predicted poses at `times[i]`: what a
## clearance test reads.
static func camera_path(shot: CinematicShot, times: PackedFloat32Array, pose_at: Callable) -> PackedVector3Array:
	var camera := PackedVector3Array()
	for i: int in times.size():
		var poses: Callable = func(actor: String) -> Variant: return pose_at.call(actor, i)
		camera.append(shot.pose_at(times[i], poses, func(_o: PackedFloat64Array) -> Vector3: return Vector3.ZERO).transform.origin)
	return camera


func _entry(slot: StringName, id: String) -> Dictionary:
	for e: Dictionary in takes.get(slot, []):
		if String(e["id"]) == id:
			return e
	return {}
