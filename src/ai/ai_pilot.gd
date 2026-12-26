class_name AiPilot
extends AiPilotSlot
## The utility brain (architecture §16 D34): behaviours score themselves every tick, weighted by the pilot's `AiProfile`,
## and the winner flies the ship. The whole think runs in the native brain host (`native/src/brain_behaviours.rs`); this
## object says who the pilot is (profile, temperament, behaviours, orders) and reads back what it does.
##
## Selection: the best weighted score above 0 wins (ties go to the earlier `TIE_ORDER`; a behaviour weighted 0 is not
## scored). A challenger replaces the one in control only if it beats it by more than `profile.stickiness`, or within
## `profile.min_dwell_s` of the last switch, by more than `profile.emergency_margin`. A current behaviour scoring 0 (its
## target is gone) hands over at once. When nothing scores, the pilot idles. No randomness or clock in the selection.
##
## Temperament (M3-T13, Q12): the pilot flies `profile`, its `base_profile` scaled by `temperament` (skill, aggression).
##
## Hit reaction (M3-T10, Q11): a fresh bolt hit hands control to evade after the pilot's reaction time (ace 0.1 s, regular
## 0.25 s, rookie 0.6 s), whatever the scores, and evade keeps it while `BehaviourEvade.locked()`. The time counts from the
## first hit it has not yet answered (Q80), so a burst faster than the reaction still breaks it off. A pilot without evade,
## or weighting it 0 (the instructor), never reacts.
##
## `wanted_target_id` follows the behaviour in control, so the targeting computer shows what the ship is really attacking.
## With `profile.fires` false the trigger is never pulled.
##
## The native half (the slot in the native host, the pending answers, the mirrored state) is `AiPilotSlot`; what the slot is
## given is `PilotWire`.

## No behaviours given: the standard set (ram, retreat, evade, attack, idle). No temperament: the profile's own.
func _init(p_profile: AiProfile = null, p_seed: int = 0, p_behaviours: Array[AiBehaviour] = [],
		p_temperament: AiTemperament = null) -> void:
	base_profile = p_profile if p_profile != null else AiProfile.new()
	seed_value = p_seed
	temperament = p_temperament if p_temperament != null else AiTemperament.new(base_profile.skill, base_profile.aggression)
	profile = temperament.apply(base_profile)
	wanted_target_id = TARGET_NONE
	var list: Array[AiBehaviour] = p_behaviours
	if list.is_empty():
		list = [BehaviourRam.new(), AiBehaviour.new(&"retreat"), BehaviourEvade.new(), BehaviourAttack.new(),
				AiBehaviour.new(&"idle")]
	for b: AiBehaviour in list:
		add_behaviour(b)


## Adds a behaviour at its `TIE_ORDER` place (it is one of those the native brain flies).
func add_behaviour(b: AiBehaviour) -> void:
	assert(TIE_ORDER.has(b.id), "no native brain flies '%s'" % b.id)
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()  # what a think left is written before anything changes the behaviours
	var rank: int = TIE_ORDER.find(b.id)
	var at: int = behaviours.size()
	for i: int in behaviours.size():
		if TIE_ORDER.find(behaviours[i].id) > rank:
			at = i
			break
	behaviours.insert(at, b)
	_current_index = behaviours.find(current)
	_behaviour_added(b)


## Changes skill and aggression live.
func set_temperament(t: AiTemperament) -> void:
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()  # what a think left is written before anything changes the behaviours
	temperament = t
	profile = t.apply(base_profile)
	_temperament_set(t)


## This tick's weighted score of a behaviour (0 for an id it does not have).
func score_of(behaviour_id: StringName) -> float:
	if _native_pending:
		settle_native()
	if not native_last or _index_of(behaviour_id) < 0:
		return 0.0
	return _out[_out_base + NATIVE_WEIGHTED + TIE_ORDER.find(behaviour_id)]


## This tick's score of a behaviour as the behaviour gave it, before the weight.
func raw_score_of(behaviour_id: StringName) -> float:
	if _native_pending:
		settle_native()
	if not native_last or _index_of(behaviour_id) < 0:
		return 0.0
	return _out[_out_base + NATIVE_RAW + TIE_ORDER.find(behaviour_id)]


## One think in the native host the perception names; the command of a pilot that does nothing when the host declines (no row
## for the ship). The driver asks `try_think_native` instead, so a declined think flies on.
func think(p: Perception, dt: float) -> PilotCommand:
	if _native_pending:
		settle_native()
	var cmd: PilotCommand = try_think_native(p, dt)
	return cmd if cmd != null else PilotCommand.new()


## `behaviour`, `state` (the current behaviour's), `for_s` (seconds in control), `scores` (weighted, by id in tie order),
## `objective` (when it has one, M3-T17), and the current behaviour's other fields (attack: `target`, `range_m`, `firing`).
func describe() -> Dictionary:
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()
	var out: Dictionary
	if native_last and _slot >= 0 and is_instance_valid(_native):
		out = _native.describe(_slot)
	else:
		out = {"behaviour": String(current.id) if current != null else "none", "state": "none",
				"for_s": snappedf(dwell_s, 0.1) if current != null else 0.0}
		var by_id: Dictionary = {}
		for b: AiBehaviour in behaviours:
			by_id[String(b.id)] = 0.0
		out["scores"] = by_id  # no think yet, or none since a reset
	if not context.objective_name.is_empty():
		out["objective"] = context.objective_name
	out["skill"] = "%s %.2f" % [AiTemperament.skill_name(temperament.skill), temperament.skill]
	out["aggression"] = "%s %.2f" % [AiTemperament.aggression_name(temperament.aggression), temperament.aggression]
	return out


func reset() -> void:
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()  # what a think left is written before anything changes the behaviours
	current = null
	dwell_s = 0.0
	switches = 0
	_current_index = -1
	avoid_exempt_id = 0
	wanted_target_id = TARGET_NONE
	for b: AiBehaviour in behaviours:
		b.reset()
	native_last = false
	_note_reset()


## `AiProfile` as the host takes it (`PilotWire.native_profile`).
static func native_profile(p: AiProfile) -> PackedFloat64Array:
	return PilotWire.native_profile(p)


## `RaiderTactics` as the host takes it (`PilotWire.native_tactics`).
static func native_tactics(t: RaiderTactics, reach_m: float = INF) -> PackedFloat64Array:
	return PilotWire.native_tactics(t, reach_m)


## The behaviours as kinds (`PilotWire.native_kinds`).
static func native_kinds(list: Array[AiBehaviour]) -> PackedByteArray:
	return PilotWire.native_kinds(list)


## `ShipCapability` as the host takes it (`PilotWire.native_capability`).
static func native_capability(cap: ShipCapability) -> PackedFloat64Array:
	return PilotWire.native_capability(cap)


## Pushes everything of `ctx` the slot keeps (`PilotWire.native_push_context`).
static func native_push_context(host: Object, slot: int, ctx: AiContext) -> void:
	PilotWire.native_push_context(host, slot, ctx)
