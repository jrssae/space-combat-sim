class_name AiPilot
extends AiPilotSlot
## The utility brain (architecture §16 D34): behaviours score themselves every tick, weighted by the pilot's `AiProfile`,
## and the winner flies the ship. Same `PilotBrain` interface as M2's brains, so the driver, avoidance and pool are unchanged.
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
## Later tasks add behaviours with `add_behaviour` and fields to `AiContext`; the selection does not change.
##
## The native half (the slot in the native host, the pending answers, the mirrored state) is `AiPilotSlot`; what the slot is
## given is `PilotWire`.

# Scores by behaviour index, in packed arrays: selection runs for every AI ship every tick (AC13's budget).
var _weights: PackedFloat64Array = PackedFloat64Array()
var _raw: PackedFloat64Array = PackedFloat64Array()
var _weighted: PackedFloat64Array = PackedFloat64Array()
var _idle_index: int = -1
var _evade_index: int = -1
## The latest bolt hit reacted to (sim time), so each hit interrupts once.
var _reacted_hit_s: float = -INF
## The first bolt hit since it last reacted (Q80), so a burst is answered on time rather than once it stops.
var _unanswered_hit_s: float = -INF


## No behaviours given: the standard set (ram, retreat, evade, attack, idle). No temperament: the profile's own.
func _init(p_profile: AiProfile = null, p_seed: int = 0, p_behaviours: Array[AiBehaviour] = [],
		p_temperament: AiTemperament = null) -> void:
	base_profile = p_profile if p_profile != null else AiProfile.new()
	seed_value = p_seed
	temperament = p_temperament if p_temperament != null else AiTemperament.new(base_profile.skill, base_profile.aggression)
	profile = temperament.apply(base_profile)
	context.profile = profile
	wanted_target_id = TARGET_NONE
	var list: Array[AiBehaviour] = p_behaviours
	if list.is_empty():
		list = [BehaviourRam.new(hash([p_seed, "ram"])), BehaviourRetreat.new(profile), BehaviourEvade.new(hash([p_seed, "evade"])),
				BehaviourAttack.new(profile, hash([p_seed, "attack"])), BehaviourIdle.new(profile.idle_hold)]
	for b: AiBehaviour in list:
		add_behaviour(b)


## Adds a behaviour at its `TIE_ORDER` place, weighted by the profile's weight for its id as of now.
func add_behaviour(b: AiBehaviour) -> void:
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()  # what a think left is written before anything changes the behaviours
	var rank: int = _rank(b.id)
	var at: int = behaviours.size()
	for i: int in behaviours.size():
		if _rank(behaviours[i].id) > rank:
			at = i
			break
	behaviours.insert(at, b)
	b.retune(profile, temperament)
	_weights.insert(at, profile.weight(b.id))
	_raw.insert(at, 0.0)
	_weighted.insert(at, 0.0)
	_current_index = behaviours.find(current)
	_idle_index = _index_of(&"idle")
	_evade_index = _index_of(&"evade")
	var formation := _behaviour_of(&"formation") as BehaviourFormation
	if formation != null:
		formation.gunner = _behaviour_of(&"attack") as BehaviourAttack  # a ship in its slot shoots with its attack's gate (M8-T19)
	_native_ok = -1
	_kind_index.resize(TIE_ORDER.size())
	for k: int in TIE_ORDER.size():
		_kind_index[k] = _index_of(TIE_ORDER[k])
	if _slot >= 0 and is_instance_valid(_native):
		var kind: int = PilotWire.native_kind_of(b)
		if kind >= 0:
			_native.add_behaviour(_slot, kind)
		else:
			_native_ok = 0


## Changes skill and aggression live and retunes every behaviour.
func set_temperament(t: AiTemperament) -> void:
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()  # what a think left is written before anything changes the behaviours
	temperament = t
	profile = t.apply(base_profile)
	context.profile = profile
	for i: int in behaviours.size():
		behaviours[i].retune(profile, t)
		_weights[i] = profile.weight(behaviours[i].id)
	_temperaments_since_reset.append(Vector2(t.skill, t.aggression))
	if _slot >= 0 and is_instance_valid(_native):
		_native.set_temperament(_slot, t.skill, t.aggression)


## This tick's weighted score of a behaviour (0 for an id it does not have).
func score_of(behaviour_id: StringName) -> float:
	if _native_pending:
		settle_native()
	if native_last:
		var k: int = TIE_ORDER.find(behaviour_id)
		return _out[_out_base + NATIVE_WEIGHTED + k] if k >= 0 and _index_of(behaviour_id) >= 0 else 0.0
	var i: int = _index_of(behaviour_id)
	return _weighted[i] if i >= 0 else 0.0


## This tick's score of a behaviour as the behaviour gave it, before the weight.
func raw_score_of(behaviour_id: StringName) -> float:
	if _native_pending:
		settle_native()
	if native_last:
		var k: int = TIE_ORDER.find(behaviour_id)
		return _out[_out_base + NATIVE_RAW + k] if k >= 0 and _index_of(behaviour_id) >= 0 else 0.0
	var i: int = _index_of(behaviour_id)
	return _raw[i] if i >= 0 else 0.0


func think(p: Perception, dt: float) -> PilotCommand:
	if _native_pending:
		settle_native()
	if p.brains != null:
		var native: PilotCommand = try_think_native(p, dt)
		if native != null:
			return native
	native_last = false
	context.refresh(p)
	select(dt)
	if current == null:
		wanted_target_id = TARGET_NONE
		return PilotCommand.new()
	current.has_desired_velocity = false
	var cmd: PilotCommand = current.think(context, dt)
	desired_velocity = current.desired_velocity
	has_desired_velocity = current.has_desired_velocity
	desired_all_axes = current.desired_all_axes
	wanted_target_id = current.target_id()
	context.current_target_id = maxi(wanted_target_id, 0)
	if current.id == &"attack" and wanted_target_id > 0:
		context.attack_target_id = wanted_target_id
	var ram := current as BehaviourRam
	avoid_exempt_id = ram.target_id_value if ram != null and ram.committed else 0
	if not profile.fires:
		cmd.combat.fire = false
	return cmd


## No: the behaviours choose targets from the contacts.
func reads_target() -> bool:
	return false


## Its wing, leader, targets and route pace ship stay in its contacts beyond the nearest k (`AiContext.keep_ids`).
func keep_ids() -> PackedInt64Array:
	if _native_pending:
		settle_native()
	var ids: PackedInt64Array = context.keep_ids()
	if wanted_target_id > 0:
		ids.append(wanted_target_id)
	return ids


## The objective and the guarded ship, by name (`AiContext.keep_names`).
func keep_names() -> PackedStringArray:
	return context.keep_names()


## Scores the behaviours and hands control over by the rule above. Returns the behaviour in control.
func select(dt: float) -> AiBehaviour:
	dwell_s += dt
	var best: int = -1
	var best_score: float = 0.0
	for i: int in behaviours.size():
		var weight: float = _weights[i]
		var raw: float = clampf(behaviours[i].score(context), 0.0, 1.0) if weight > 0.0 else 0.0
		var weighted: float = raw * weight
		_raw[i] = raw
		_weighted[i] = weighted
		if weighted > best_score:
			best_score = weighted
			best = i
	if _evade_index >= 0 and _weights[_evade_index] > 0.0:
		var evade := behaviours[_evade_index] as BehaviourEvade
		var hit_s: float = context.perception.last_bolt_hit_s
		if hit_s > _reacted_hit_s and _unanswered_hit_s == -INF:
			_unanswered_hit_s = hit_s
		var committed: bool = current != null and current.id == &"ram" and (current as BehaviourRam).committed
		if _unanswered_hit_s > -INF and not committed \
				and context.perception.now_s + dt - _unanswered_hit_s >= temperament.reaction_s() - 1e-6:  # by the end of this tick
			_reacted_hit_s = hit_s
			_unanswered_hit_s = -INF
			if _current_index != _evade_index:
				_switch(_evade_index)
			if evade != null:
				evade.on_hit()
			return current
		if _current_index == _evade_index and evade != null and evade.locked():
			return current
	if best < 0:
		# Nothing scores: idle is the fallback.
		if _idle_index >= 0 and _idle_index != _current_index:
			_switch(_idle_index)
		return current
	if best == _current_index:
		return current
	if _current_index < 0:
		_switch(best)
		return current
	var current_score: float = _weighted[_current_index]
	var lead_needed: float = profile.emergency_margin if dwell_s < profile.min_dwell_s else profile.stickiness
	if current_score <= 0.0 or best_score > current_score + lead_needed:
		_switch(best)
	return current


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
		if current != null:
			var inner: Dictionary = current.describe()
			for key: Variant in inner:
				out[key] = inner[key]
		var by_id: Dictionary = {}
		for i: int in behaviours.size():
			by_id[String(behaviours[i].id)] = snappedf(_weighted[i], 0.01)
		out["scores"] = by_id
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
	_reacted_hit_s = -INF
	_unanswered_hit_s = -INF
	avoid_exempt_id = 0
	_raw.fill(0.0)
	_weighted.fill(0.0)
	wanted_target_id = TARGET_NONE
	for b: AiBehaviour in behaviours:
		b.reset()
	native_last = false
	_was_reset = true
	_temperaments_since_reset.clear()
	_ram_pushed = false
	if _slot >= 0 and is_instance_valid(_native):
		_native.reset(_slot)


func _switch(index: int) -> void:
	_current_index = index
	current = behaviours[index]
	dwell_s = 0.0
	switches += 1
	current.enter()


static func _rank(behaviour_id: StringName) -> int:
	var i: int = TIE_ORDER.find(behaviour_id)
	return i if i >= 0 else TIE_ORDER.size()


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
