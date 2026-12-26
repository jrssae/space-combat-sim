class_name AiPilotSlot
extends PilotBrain
## The native half under every `AiPilot` (architecture §16 D34, §17.13): the pilot's state that a native think writes and
## the game reads, the slot in the native host, and the whole boundary to it (`try_think_native`, `prepare_native`,
## `apply_native`, the pending answers, `sync_rows`). `AiPilot` (the class everyone names) extends it and keeps the selection,
## the temperament and the hit reaction. A field or method belongs here when a native think writes or reads it; nothing here
## calls an `AiPilot` method. What the slot is given (the encoders, the context last pushed) is `PilotWire`. The subclass tells
## the slot what changed through `_behaviour_added`, `_temperament_set` and `_note_reset`: any code that changes `behaviours`
## must call `_behaviour_added`, so the native capability and the tie lookup follow.
##
## Native brains: with the perception on the rows (`Perception.brains`, the driver's native path) `try_think_native` runs the
## whole think in the native host (`ScsBrains`): the contacts picked from the core's rows, the context, the scoring, the
## behaviour in control and the driver's avoidance, one native call. This object keeps a slot there, made at the first native
## think from the base profile, the temperament and the behaviours (the driver's reset and any retune since replayed, so the
## seeded rolls stand where the GDScript's do), and mirrors what the game reads back: `current`, the scores,
## `wanted_target_id`, the wish, and the behaviour in control's own state (an evade's jinks, an attack's run, a route's
## progress), so wings, orders, the console and the tests see one pilot. The GDScript behaviours stay the reference and fly
## whenever the perception is not on the rows (a pilot with a scripted behaviour never goes native).
##
## Rows batches: when the think went through a rows batch, its output is not read at once. The pilot keeps the tick's
## `BrainAnswer` and its place in it (`set_pending`) and reads it the first time anything asks: `current`, the scores,
## `describe`, `behaviour`, the wanted target, the wish, dwell and switches. What a newer think replaces unread is skipped as
## the lazy mirror skips it, except a rammer's and a route's state and the attack's target in the context.

## The behaviours in `PilotWire.TIE_ORDER`, the order ties go by.
const TIE_ORDER: Array[StringName] = PilotWire.TIE_ORDER
## The native think's output (`ScsBrains.think`): the four levels, strafe, rot, brake, fire, the wanted target in two halves,
## the dodge flags, the wish, the behaviour in control, dwell, switches, the contacts seen, the raw and weighted scores by
## `TIE_ORDER` place, and the behaviour in control's mirrored state.
const NATIVE_MAIN_LEFT: int = 0
const NATIVE_STRAFE: int = 4
const NATIVE_ROT: int = 6
const NATIVE_BRAKE: int = 9
const NATIVE_FIRE: int = 10
const NATIVE_TARGET: int = 11
const NATIVE_AVOIDING: int = 13
const NATIVE_HAS_DESIRED: int = 15
const NATIVE_ALL_AXES: int = 16
const NATIVE_DESIRED: int = 17
const NATIVE_CURRENT: int = 20
const NATIVE_DWELL: int = 21
const NATIVE_SWITCHES: int = 22
const NATIVE_CONTACTS: int = 23
const NATIVE_RAW: int = 24
const NATIVE_WEIGHTED: int = 33
const NATIVE_MIRROR: int = 42
const NATIVE_RAM_COMMITTED: int = 54
const NATIVE_OUT_LEN: int = 55
## The behaviours in control whose mirrored state nothing in the game reads between thinks (evade, attack, guard, formation):
## written into their GDScript objects only when the behaviours are read (`current`, `behaviour`, `describe`). Ram
## and follow-path stay eager: the avoidance's exemption and the instructor's route are read every tick.
const LAZY_MIRROR: Array[int] = [2, 3, 4, 5]

## `profile` is what it flies: `base_profile` scaled by `temperament`.
var profile: AiProfile = null
var base_profile: AiProfile = null
var temperament: AiTemperament = null
var context: AiContext = AiContext.new()
## In `TIE_ORDER` (ids it does not list go after the listed ones, in the order added).
var behaviours: Array[AiBehaviour] = []
## The behaviour in control (null before the first tick), and seconds since it took over.
var current: AiBehaviour = null:
	get:
		if _native_pending:
			settle_native()
		if _mirror_kind >= 0:
			_sync_mirror()
		return current
var dwell_s: float = 0.0:
	get:
		if _native_pending:
			settle_native()
		return dwell_s
## How many times control changed hands.
var switches: int = 0:
	get:
		if _native_pending:
			settle_native()
		return switches

var _current_index: int = -1
## The seed the behaviours roll from (the native slot rolls from the same).
var seed_value: int = 0
## Whether the last think ran in the native brains, and what the driver reads of it: the dodge and the contacts seen.
var native_last: bool = false:
	get:
		if _native_pending:
			settle_native()
		return native_last
var native_avoiding: bool = false:
	get:
		if _native_pending:
			settle_native()
		return native_avoiding
var native_avoiding_urgent: bool = false:
	get:
		if _native_pending:
			settle_native()
		return native_avoiding_urgent
var native_contacts: int = 0:
	get:
		if _native_pending:
			settle_native()
		return native_contacts
var _native: Object = null
var _slot: int = -1
var _native_ok: int = -1
var _bound_body: int = 0
var _bound_capability: ShipCapability = null
var _out: PackedFloat64Array = PackedFloat64Array()
# Where the last native think's output starts in `_out` (a batch's whole answer), and the behaviour whose native
# state is still to be written into its GDScript object (-1: none): written when something reads the behaviours.
var _out_base: int = 0
var _mirror_kind: int = -1
var _mirror_behaviour: AiBehaviour = null
var _kind_index: PackedInt32Array = PackedInt32Array()
var _was_reset: bool = false
var _temperaments_since_reset: Array[Vector2] = []
var _ram_pushed: bool = false
# The host steps this pilot's driver: the think's output is read from the host's slot when something asks, and
# this counts the thinks read so far.
var _hosted: bool = false
var _hosted_seen: int = 0
## The attack's target as the GDScript behaviour shows it on the native path: its id, nothing else.
var _mirror_target: Contact = Contact.new()
# A rows batch's answer this pilot has not read yet, and its place in it.
var _pending: BrainAnswer = null
var _pending_index: int = 0
# The answer before `_pending`, kept whole while `_pending` has not come (the step one tick behind): a read then
# lands it in full, as a read before the newer think would have; once `_pending` has come it is retired as an unread
# answer always was.
var _pending_prev: BrainAnswer = null
var _prev_index: int = 0
# The context last pushed to the slot, and the route follower's restart for when the slot's route restarts.
var _wire: PilotWire = PilotWire.new()
var _on_route_restart: Callable = _restart_follow
## The wing order last pushed to the slot (-1 before the first push).
var _pushed_order: int:
	get:
		return _wire.pushed_order()


## The behaviour with this id, or null.
func behaviour(behaviour_id: StringName) -> AiBehaviour:
	if _native_pending:
		settle_native()
	if _mirror_kind >= 0:
		_sync_mirror()
	for b: AiBehaviour in behaviours:
		if b.id == behaviour_id:
			return b
	return null


## Whether a native brain can stand in for this pilot: every behaviour is one of the nine, unsubclassed, and built as the
## pilot builds it (its seed from the pilot's seed and the behaviour's label, its numbers from the profile), since the slot
## rebuilds them that way.
func native_capable() -> bool:
	if _native_ok < 0:
		_native_ok = 1
		for b: AiBehaviour in behaviours:
			if PilotWire.native_kind_of(b) < 0 or not PilotWire.built_as_default(b, seed_value, profile):
				_native_ok = 0
	return _native_ok == 1


# A behaviour joined the list: the capability is checked again, the tie lookup rebuilt, and a live slot takes it (or the
# pilot stops going native when it cannot).
func _behaviour_added(b: AiBehaviour) -> void:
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


# A new temperament: a slot made later replays it, a live one takes it now.
func _temperament_set(t: AiTemperament) -> void:
	_temperaments_since_reset.append(Vector2(t.skill, t.aggression))
	if _slot >= 0 and is_instance_valid(_native):
		_native.set_temperament(_slot, t.skill, t.aggression)


# The pilot was reset: a slot made later replays the reset, a live one is reset now.
func _note_reset() -> void:
	_was_reset = true
	_temperaments_since_reset.clear()
	_ram_pushed = false
	if _slot >= 0 and is_instance_valid(_native):
		_native.reset(_slot)


## Whether this pilot has a brain in the native host (a declined think then holds rather than runs the GDScript objects).
func has_native_slot() -> bool:
	return _slot >= 0 and is_instance_valid(_native)


## The slot itself (-1 for none): the step's tests ask the host about it.
func native_slot_index() -> int:
	return _slot


## The native think: the command from the host (`Perception.brains`), with this pilot's state mirrored; null when the host
## declines (no slot, no row for the ship this tick), and then nothing has changed and the GDScript think may run.
func try_think_native(p: Perception, dt: float) -> PilotCommand:
	if prepare_native(p) < 0:
		return null
	var out: PackedFloat64Array = _native.think(_slot, p.relation_row, p.now_s, dt, p.hull_fraction, p.selected_id,
			p.last_hit_s, p.last_bolt_hit_s, p.last_attacker_id, p.friendly_fire, p.frame_origin.x, p.frame_origin.y,
			p.frame_origin.z)
	return apply_native(out)


## Readies this pilot's native slot for a think on `p`'s host (split from the think so a batch can carry it): makes the
## slot, binds the ship and pushes what changed of the context. Returns the slot, or -1 when the think cannot be native.
func prepare_native(p: Perception) -> int:
	var host: Object = p.brains
	if host == null or not native_capable():
		return -1
	if host != _native:
		if _slot >= 0 and is_instance_valid(_native):
			_native.free_slot(_slot)
		_native = host
		_slot = -1
	if _slot < 0:
		_slot = host.create(seed_value, PilotWire.native_profile(base_profile),
				PilotWire.native_tactics(base_profile.tactics, p.weapon_reach_m), PilotWire.native_kinds(behaviours),
				temperament.skill, temperament.aggression)
		if _slot < 0:
			_native_ok = 0
			return -1
		# The slot stands where the GDScript objects stand: the driver's reset and the retunes since, in order.
		if _was_reset:
			host.reset(_slot)
			for t: Vector2 in _temperaments_since_reset:
				host.set_temperament(_slot, t.x, t.y)
		_bound_body = 0
		_wire.mark(context)
		_ram_pushed = false
		context.native_host = host
		context.native_slot = _slot
		context.native_pilot = self
		PilotWire.native_push_context(host, _slot, context)
	if _bound_body != p.own_body_id:
		host.bind_ship(_slot, PilotWire.native_capability(p.capability), p.muzzle_local, p.muzzle_speed_mps, p.weapon_lifetime_s,
				p.bounding_radius, p.tie_hash, p.own_body_id, p.self_id)
		_bound_body = p.own_body_id
		_watch_capability(p.capability)
	_sync_context(host)
	var ram := _behaviour_of(&"ram") as BehaviourRam
	if ram != null and ram.committed and not _ram_pushed:
		host.ram_commit(_slot, ram.target_id_value)  # committed from outside with no slot yet: the slot follows, once
		_ram_pushed = true
	return _slot


# The slot holds a copy of what its ship can do: it takes the new numbers when the ship's load changes, hosted or not.
func _watch_capability(cap: ShipCapability) -> void:
	if _bound_capability == cap:
		return
	if _bound_capability != null:
		_bound_capability.changed.disconnect(_push_capability)
	_bound_capability = cap
	cap.changed.connect(_push_capability)


func _push_capability() -> void:
	if _slot >= 0 and is_instance_valid(_native):
		_native.set_capability(_slot, PilotWire.native_capability(_bound_capability))


## The command of a native think from its output (`NATIVE_OUT_LEN` numbers from `base`: a batch's answer is read in
## place), with this pilot's state mirrored; null when there is no think's output there (the host declined).
func apply_native(out: PackedFloat64Array, base: int = 0) -> PilotCommand:
	if base < 0 or out.size() < base + NATIVE_OUT_LEN:
		return null
	if _pending != null:
		if _pending.ready:
			settle_native()  # an older rows think is read first, as it would have been
		else:
			set_pending(null, 0)  # a rows think not flushed yet (a hand-driven test): this one replaces it
	var cmd := PilotCommand.new()
	cmd.flight = native_flight(out, base)
	cmd.combat.fire = out[base + NATIVE_FIRE] != 0.0
	_apply_state(out, base)
	return cmd


## The flight command of a native think's output at `base` (`NATIVE_OUT_LEN` numbers).
static func native_flight(out: PackedFloat64Array, base: int) -> FlightCommand:
	var flight := FlightCommand.new()
	flight.main_left = out[base + NATIVE_MAIN_LEFT]
	flight.main_right = out[base + NATIVE_MAIN_LEFT + 1]
	flight.retro_left = out[base + NATIVE_MAIN_LEFT + 2]
	flight.retro_right = out[base + NATIVE_MAIN_LEFT + 3]
	flight.strafe = Vector2(out[base + NATIVE_STRAFE], out[base + NATIVE_STRAFE + 1])
	flight.rot = Vector3(out[base + NATIVE_ROT], out[base + NATIVE_ROT + 1], out[base + NATIVE_ROT + 2])
	flight.brake = out[base + NATIVE_BRAKE] != 0.0
	return flight


# This pilot's state from a native think's output at `base`, mirrored where the game reads it.
func _apply_state(out: PackedFloat64Array, base: int) -> void:
	var ram := _behaviour_of(&"ram") as BehaviourRam
	_out = out
	_out_base = base
	native_last = true
	wanted_target_id = native_target_id(out, base)
	context.current_target_id = maxi(wanted_target_id, 0)
	native_avoiding = out[base + NATIVE_AVOIDING] != 0.0
	native_avoiding_urgent = out[base + NATIVE_AVOIDING + 1] != 0.0
	has_desired_velocity = out[base + NATIVE_HAS_DESIRED] != 0.0
	desired_all_axes = out[base + NATIVE_ALL_AXES] != 0.0
	desired_velocity = Vector3(out[base + NATIVE_DESIRED], out[base + NATIVE_DESIRED + 1], out[base + NATIVE_DESIRED + 2])
	dwell_s = out[base + NATIVE_DWELL]
	switches = int(out[base + NATIVE_SWITCHES])
	native_contacts = int(out[base + NATIVE_CONTACTS])
	var kind: int = int(out[base + NATIVE_CURRENT])
	_current_index = _kind_index[kind] if kind >= 0 else -1
	_mirror_kind = -1
	current = behaviours[_current_index] if _current_index >= 0 else null
	if current != null and current.id == &"attack" and wanted_target_id > 0:
		context.attack_target_id = wanted_target_id
	if kind in LAZY_MIRROR:
		_mirror_behaviour = current  # read before the kind is pending: `current`'s getter writes a pending mirror
		_mirror_kind = kind  # nothing in the game reads these between thinks: written when read
		avoid_exempt_id = 0
	else:
		_mirror(kind, out, base, current)
	if ram != null:
		ram.committed = out[base + NATIVE_RAM_COMMITTED] != 0.0  # the slot's commitment, whatever is in control
		_ram_pushed = ram.committed


## Keeps a rows batch's answer and this pilot's place in it, to be read when something first asks. An answer
## still unread is retired first: only what a newer think does not overwrite is taken from it.
func set_pending(answer: BrainAnswer, index: int) -> void:
	if _pending != null:
		if answer == null:
			_retire_pending()
		else:
			# The newer think's answer comes a tick later: the one before stays whole until then, so a read in between
			# lands it as a read before the newer think would have; once the newer one has come it is retired as before.
			if _pending_prev != null:
				_retire_prev()
			_pending_prev = _pending
			_prev_index = _pending_index
			_pending = null
	_pending = answer
	_pending_index = index
	_native_pending = answer != null or _pending_prev != null


## The host steps this pilot's driver: the latest think is read from the slot when something asks.
func set_hosted(on: bool) -> void:
	if on and _pending != null:
		settle_native()  # the answer of the think just before hosting lands first; the host's outputs follow
		if _pending != null and _pending.ready:
			_pending = null  # an answer still to come (the step one tick behind) lands at the next read
	_hosted = on
	if on:
		_hosted_seen = int(_native.slot_think_count(_slot)) if _slot >= 0 and is_instance_valid(_native) else 0
		_native_pending = true  # every read asks the host whether a newer think landed
	elif _pending == null:
		_native_pending = false


func is_hosted() -> bool:
	return _hosted


## Reads the pending rows answer into this pilot, if it has come (a declined think leaves everything as it was).
func settle_native() -> void:
	var answer: BrainAnswer = _pending
	if _hosted and _slot >= 0 and is_instance_valid(_native) and int(_native.slot_think_count(_slot)) != _hosted_seen:
		# The host has thought for this pilot since the last read: its latest think wins over any answer still kept
		# from before the hosting (the step one tick behind), which is retired as an unread answer is.
		if _pending_prev != null:
			_retire_prev()
		if answer != null:
			_retire_pending()
			answer = null
	if _pending_prev != null:
		if answer == null or not answer.ready:
			# The newer think has not come: the one before lands in full, as a read between the two would have landed it.
			if _pending_prev.ready:
				var prev: BrainAnswer = _pending_prev
				_pending_prev = null
				if prev.thought(_prev_index):
					_apply_state(prev.out, _prev_index * BrainBatch.STRIDE + 1)
			if answer == null:
				_native_pending = _hosted or _pending_prev != null
				return
		else:
			_retire_prev()
	if answer == null:
		if _hosted and _slot >= 0 and is_instance_valid(_native):
			var count: int = int(_native.slot_think_count(_slot))
			if count != _hosted_seen:
				_hosted_seen = count
				var out: PackedFloat64Array = _native.slot_output(_slot)
				if out.size() >= NATIVE_OUT_LEN:
					_apply_state(out, 0)
					# The thinks between reads that attacked: their target lands as `_retire_pending` landed it.
					var attacked: int = int(_native.slot_attack_target(_slot))
					if attacked > 0 and (current == null or current.id != &"attack"):
						context.attack_target_id = attacked
			return  # `_native_pending` stays: the next read asks again
		_native_pending = false
		return
	if not answer.ready:
		return  # the batch has not flushed yet: read it later
	_pending = null
	_native_pending = _hosted  # hosted: the next read asks the host again
	if answer.thought(_pending_index):
		_apply_state(answer.out, _pending_index * BrainBatch.STRIDE + 1)


func _settle_native() -> void:
	settle_native()


# An unread answer a newer think replaces: what the newer one leaves as it was still lands (a rammer's and a route's
# state, eagerly mirrored, and the attack's target in the context); the rest it overwrites.
func _retire_pending() -> void:
	var answer: BrainAnswer = _pending
	_pending = null
	_native_pending = _hosted
	_retire_answer(answer, _pending_index)


# The answer before the pending one, replaced unread once the newer one has come.
func _retire_prev() -> void:
	var prev: BrainAnswer = _pending_prev
	_pending_prev = null
	_retire_answer(prev, _prev_index)


func _retire_answer(answer: BrainAnswer, index: int) -> void:
	if not answer.thought(index):
		return
	var base: int = index * BrainBatch.STRIDE + 1
	var kind: int = int(answer.out[base + NATIVE_CURRENT])
	if kind == 0 or kind == 7:
		_apply_state(answer.out, base)
	elif kind == 3:
		var target: int = native_target_id(answer.out, base)
		if target > 0:
			context.attack_target_id = target


## Whether this pilot's slot on `host` is made and bound to the ship `body_id` (a rows think then needs no perception).
func rows_ready(host: Object, body_id: int) -> bool:
	return host == _native and _slot >= 0 and _bound_body == body_id and _native_ok == 1


## Pushes what changed of the context to this pilot's ready slot for a rows think (`rows_ready` said yes), and a
## rammer committed from outside. Returns the slot.
func sync_rows(host: Object) -> int:
	_sync_context(host)
	var at: int = _kind_index[0] if not _kind_index.is_empty() else -1
	var ram := behaviours[at] as BehaviourRam if at >= 0 else null
	if ram != null and ram.committed and not _ram_pushed:
		host.ram_commit(_slot, ram.target_id_value)
		_ram_pushed = true
	return _slot


# Writes the behaviour in control's native state into its GDScript object, so what the game reads of it is current.
func _mirror(kind: int, out: PackedFloat64Array, base: int, b: AiBehaviour) -> void:
	var m: int = base + NATIVE_MIRROR
	match kind:
		3:
			var a := b as BehaviourAttack
			if wanted_target_id > 0:
				_mirror_target.id = wanted_target_id
				a._target = _mirror_target
			else:
				a._target = null
			a.uses_slash = out[m] != 0.0
			a.brain.state = int(out[m + 1]) as AttackBrain.State
			a.brain.firing = out[m + 2] != 0.0
			a.brain.on_target_s = out[m + 3]
			a.brain.state_time_s = out[m + 4]
			a.slash.state = int(out[m + 5]) as AttackSlash.State
			a.slash.firing = out[m + 6] != 0.0
			a.slash.in_gate = out[m + 7] != 0.0
			a.slash.passes = int(out[m + 8])
			a.slash.time_on_target_s = out[m + 9]
			a.slash.state_time_s = out[m + 10]
		2:
			var e := b as BehaviourEvade
			e.jinks = int(out[m])
			e.jink_left_s = out[m + 1]
			e._lock_until_jinks = int(out[m + 2])
		0:
			var r := b as BehaviourRam
			r.committed = out[m] != 0.0
			r.rolls = int(out[m + 1])
			r.max_friends_seen = int(out[m + 2])
			r.target_id_value = _join_id(out[m + 3], out[m + 4])
			avoid_exempt_id = r.target_id_value if r.committed else 0
		5:
			var fo := b as BehaviourFormation
			fo.slot_error_m = out[m]
			fo.firing = out[m + 2] != 0.0
			fo.holding = out[m + 3] != 0.0
		4:
			(b as BehaviourGuard).post_error_m = out[m]
		7:
			var f := b as BehaviourFollowPath
			f.index = int(out[m])
			f.phase = int(out[m + 1]) as BehaviourFollowPath.Phase
			f.lag_m = out[m + 2]
			if int(out[m + 3]) != f.visited.size():
				f.visited = _native.path_visited(_slot)
			if int(out[m + 4]) != f.results.size():
				f.results.assign(_native.path_results(_slot))
			f._hold_left_s = out[m + 5]
	if kind != 0:
		avoid_exempt_id = 0


# Writes the pending native state of the behaviour in control (the lazy mirror).
func _sync_mirror() -> void:
	var kind: int = _mirror_kind
	_mirror_kind = -1
	_mirror(kind, _out, _out_base, _mirror_behaviour)
	_mirror_behaviour = null


# Pushes what changed of the context to the slot.
func _sync_context(host: Object) -> void:
	_wire.sync(host, _slot, context, _on_route_restart)


# A restarted route starts the pilot's follower afresh too; reading the behaviour first lands any think still pending.
func _restart_follow() -> void:
	var follow := behaviour(&"follow_path") as BehaviourFollowPath
	if follow != null:
		follow.reset()


func _index_of(behaviour_id: StringName) -> int:
	for i: int in behaviours.size():
		if behaviours[i].id == behaviour_id:
			return i
	return -1


func _behaviour_of(behaviour_id: StringName) -> AiBehaviour:
	var i: int = _index_of(behaviour_id)
	return behaviours[i] if i >= 0 else null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _slot >= 0 and is_instance_valid(_native):
		_native.free_slot(_slot)
		_slot = -1
		if context != null:
			context.native_host = null
			context.native_slot = -1


## The wanted target out of a native think: `TARGET_NONE`, or the id from its two halves.
static func native_target_id(out: PackedFloat64Array, base: int = 0) -> int:
	return _join_id(out[base + NATIVE_TARGET], out[base + NATIVE_TARGET + 1])


static func _join_id(hi: float, lo: float) -> int:
	if hi < 0.0:
		return TARGET_NONE
	return (int(hi) << 32) | int(lo)
