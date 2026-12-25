class_name CapitalRecovery
extends Node
## What a capital ship gets over by itself, and what throws it (D12.11, Q297). A child of `World`, after every source of damage in
## the tick, so near and far ships (their ledgers are the same) are alike:
##
## - **Healing.** The hulls the data names (`CapitalData.healing_rule`) close their quiet wounds twice a second, each on its own
##   beat by the order they joined in, those whose turn a tick is in one native call (`damage_store/healing.rs`). A hull heals so far
##   above the lowest it has ever been; only a repair forgets that. A fighter that heals (`join_craft`) has one hull and no sections.
## - **Coming back** (`CapitalComeback`): a ship its damage sent out comes back repaired, or healed above half while its allies fight.
## - **Shock.** A ship of a faction the data names (`CapitalData.shock_s`) that loses a section drifts, without a command or
##   assist, and fires nothing for a few seconds, whoever flies it. Its course, orders and target stay, its fighters still
##   launch, and a mission's `hold` on its weapons outlives the shock. Another section lost starts the time again.
##
## Console: provider and command `recovery` (`RecoveryConsole`).

const NODE_NAME: StringName = &"CapitalRecovery"
const PRIORITY: int = RamResolver.LATE_PRIORITY + 2
## How often each ship heals, s.
const STEP_S: float = 0.5
## Their steps are spread over this many turns: one a tick at 60 ticks a second.
const TURNS: int = 30
# The ticks' seconds add up to a shock's end within this.
const TIME_SLACK_S: float = 1e-6

## Wall-clock microseconds of the last tick of healing (a readout, never gameplay).
var last_us: int = 0

var _ships: Array[CapitalShip] = []
## Who comes back after it withdrew.
var comeback: CapitalComeback = null

var _healers: Dictionary[int, CapitalShip] = {}  # by their ledgers
var _craft: Dictionary[int, WeakRef] = {}  # the `Damageable`s of the fighters that heal, by their hulls
var _shock: Dictionary[CapitalShip, float] = {}  # the seconds each has left
var _turn: int = 0  # the next ship's, counted in the order they join
var _look_s: float = 0.0  # since it last asked who comes back


func _init() -> void:
	name = NODE_NAME
	process_physics_priority = PRIORITY
	comeback = CapitalComeback.new(self)


static func attach(world: Node) -> CapitalRecovery:
	var found: CapitalRecovery = of(world)
	if found != null:
		return found
	var made := CapitalRecovery.new()
	world.add_child(made)
	return made


static func of(world: Node) -> CapitalRecovery:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as CapitalRecovery


func _ready() -> void:
	RecoveryConsole.new(self).register()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Takes `ship` in. It heals by `rule` (`{rate, quiet_s, limit_share}`; empty: its hull's own in the data, none for most). A ship
## that comes back keeps the lowest it has been.
func join(ship: CapitalShip, rule: Dictionary = {}) -> void:
	if ship == null:
		return
	if not _ships.has(ship):
		_ships.append(ship)
		ship.section_changed.connect(_on_section_changed.bind(ship))
		ship.damageable.restored.connect(_end_shock.bind(ship))
		ship.ship_disabled.connect(_end_shock.bind(ship))
		ship.damageable.restored.connect(comeback.repaired.bind(ship))
		_watch_exits()
	var own: Dictionary = rule if not rule.is_empty() else CapitalData.healing_rule(ship.type_id)
	var rate: float = float(own.get("rate", 0.0))
	if rate <= 0.0:
		_stop_healing(ship)
		return
	if not _healers.has(ship.damage.ledger):
		_next_turn()
	_healers[ship.damage.ledger] = ship
	DamageStore.store.capital_set_healing(ship.damage.ledger, ship.damageable.hull.id, rate, float(own["quiet_s"]),
			float(own["limit_share"]), STEP_S * _turn / TURNS)


## The fighter `hull` belongs to heals its one hull from now on, by `rule` (empty: hull `type_id`'s own in the data, none for most).
## Once per ship: the hull keeps its rule through its pool's parking and re-use, and its respawns.
func join_craft(hull: Damageable, type_id: StringName, rule: Dictionary = {}) -> void:
	var own: Dictionary = rule if not rule.is_empty() else CapitalData.healing_rule(type_id)
	if hull == null or own.is_empty():
		return
	_next_turn()
	_craft[hull.hull.id] = weakref(hull)
	DamageStore.store.hull_set_healing(hull.hull.id, float(own["rate"]), float(own["quiet_s"]), float(own["limit_share"]),
			STEP_S * _turn / TURNS)


# The next ship's place among the beats.
func _next_turn() -> void:
	_turn = _turn % TURNS + 1


func leave(ship: CapitalShip) -> void:
	if not _ships.has(ship):
		return
	_end_shock(ship)
	_stop_healing(ship)
	_ships.erase(ship)
	ship.section_changed.disconnect(_on_section_changed.bind(ship))
	ship.damageable.restored.disconnect(_end_shock.bind(ship))
	ship.ship_disabled.disconnect(_end_shock.bind(ship))
	ship.damageable.restored.disconnect(comeback.repaired.bind(ship))
	comeback.forget(ship)


## How many ships heal.
func healer_count() -> int:
	return _healers.size()


## `ship`'s healing stands still while `on`: a Vorlon ship with its shield up. Its quiet time runs on. It may be told before the
## ship joins, and only another call lifts it: a repair or a respawn does not.
func pause(ship: CapitalShip, on: bool) -> void:
	DamageStore.store.capital_pause_healing(ship.damage.ledger, on)


## `ship`'s healing as the store holds it: `{rate, limit, healed, paused, quiet}` (`limit` the hull points it heals up to, `healed` those
## its sections got so far, `quiet` how many of its wounds are healing now), empty for a hull that does not heal.
func state(ship: CapitalShip) -> Dictionary:
	if ship == null or not _healers.has(ship.damage.ledger):
		return {}
	var raw: PackedFloat64Array = DamageStore.store.capital_healing_state(ship.damage.ledger)
	var open: int = 0
	for name: String in ship.damage.sections:
		var s: CapitalSection = ship.damage.sections[name]
		if not s.lost() and s.hp < s.max_hp and raw[6 + s.slot] > raw[1]:
			open += 1
	return {"rate": raw[0], "limit": minf(raw[5] / ship.damage.hull_max + raw[2], 1.0) * ship.damage.hull_max, "healed": raw[3], "paused": raw[4] != 0.0, "quiet": open}


## `seconds` of healing at once for every ship that heals (the console, the tests).
func heal(seconds: float) -> void:
	_take(DamageStore.store.capital_heal_step(seconds))


# What healed, onto the ships' copies and the core's rows.
func _take(out: Array) -> void:
	if not out.is_empty():
		DamageStore.take_writes(out[0])
		DamageStore.apply(out[1])
		var sim: SimCore = SimCore.for_tree(get_tree())
		for ledger: int in out[2] as PackedInt64Array:
			var ship: CapitalShip = _healers.get(ledger)
			if ship != null and sim != null and sim.core != null:
				var hull: HullHealth = ship.damageable.hull
				sim.core.note_hull(ship.get_instance_id(), hull.hp, hull.max_hp)  # what the brains and the far tier read
		for id: int in out[3] as PackedInt64Array:
			var craft: Damageable = _craft[id].get_ref() as Damageable if _craft.has(id) else null
			if craft != null and craft.body() != null and sim != null and sim.core != null:
				sim.core.note_hull(craft.body().get_instance_id(), craft.hull.hp, craft.hull.max_hp)


## `ship` is in shock for `seconds` from now, or for what is left of an earlier one if that is longer; not a hulk or a wreck.
func shock(ship: CapitalShip, seconds: float) -> void:
	if ship == null or seconds <= 0.0 or not _ships.has(ship) or not ship.damage.has_power():
		return
	_shock[ship] = maxf(seconds, _shock.get(ship, 0.0))
	if not ship.in_shock:
		_set_shock(ship, true)


## The seconds `ship` still is in shock, 0 when it is not.
func shock_left_s(ship: CapitalShip) -> float:
	return _shock.get(ship, 0.0)


func _physics_process(delta: float) -> void:
	for ship: CapitalShip in _shock.keys():
		_shock[ship] -= delta
		if _shock[ship] <= TIME_SLACK_S:
			_end_shock(ship)
	_look_s += delta
	if _look_s >= STEP_S:
		_look_s = 0.0
		comeback.step(_healers.values())
	if _healers.is_empty() and _craft.is_empty():
		return
	var started: int = Time.get_ticks_usec()  # readout only
	_take(DamageStore.store.capital_heal_tick(delta, STEP_S))
	last_us = Time.get_ticks_usec() - started


func _on_section_changed(_section: String, section_state: int, ship: CapitalShip) -> void:
	if section_state == CapitalSection.State.DISABLED or section_state == CapitalSection.State.DESTROYED:
		shock(ship, CapitalData.shock_s(ship.faction))


func _end_shock(ship: CapitalShip) -> void:
	if _shock.erase(ship):
		_set_shock(ship, false)


func _set_shock(ship: CapitalShip, on: bool) -> void:
	ship.in_shock = on
	var world: Node = get_parent()
	var guns: CapitalGuns = CapitalGuns.of(world)
	if guns != null:
		guns.stun(ship, on)
	var beams: CapitalBeams = CapitalBeams.of(world)
	if beams != null:
		beams.stun(ship, on)
	var layers: MineLayers = MineLayers.of(world)
	if layers != null:
		layers.refresh(ship)
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	if sim != null and sim.core != null:
		sim.core.capital_set_drift(ship.get_instance_id(), on)
	var flight: CapitalFlight = CapitalFlight.of(world)
	if flight != null:
		flight.reset_assist(ship)  # its assist starts from the motion it has


func _stop_healing(ship: CapitalShip) -> void:
	if _healers.erase(ship.damage.ledger):
		DamageStore.store.capital_set_healing(ship.damage.ledger, ship.damageable.hull.id, 0.0, 0.0, 0.0, 0.0)


# A ship gone through its exit is asked after from then on.
func _watch_exits() -> void:
	var brains: CapitalBrains = CapitalBrains.of(get_parent())
	if brains != null and not brains.withdrew.is_connected(_on_withdrew):
		brains.withdrew.connect(_on_withdrew)


func _on_withdrew(ship: CapitalShip, via: StringName) -> void:
	var brains: CapitalBrains = CapitalBrains.of(get_parent())
	comeback.went(ship, bool(brains.brain_state(ship).get("leaving", false)))
	var leader: CapitalShip = brains.calls.leader_of(ship)
	if leader != null and leader.pilot != null and via == CapitalWithdraw.VIA_OWN_POINT:
		comeback.went_after(ship, leader)
