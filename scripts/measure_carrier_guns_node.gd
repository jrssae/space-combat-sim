extends Node
## How often a carrier's own guns hit the wings it has out in a fight, and what the guns' check for friends in their line costs in
## damage and time (`friend_lane.rs`): an Omega and a Nova with two wings beside them, then at will, against a hostile Omega
## and raiders. Nobody dies, so every seed fights the same numbers all along. Started by scripts/measure_friend_fire.gd; it reports.

const SPEED_UP: float = 8.0
const SEEDS: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8]
const RAIDERS: int = 12
const PHASE_S: float = 60.0
const FOE_M: float = 2600.0
const UP_M: float = 6000.0
## `only=<hull>:<seed>` runs one fight alone, so several processes share the work.
const ONLY_ARG: String = "only="
const Order = CarrierWing.Order

var main: Main
var cap: CapitalShip
var _friends: Dictionary = {}
var _foes: Dictionary = {}
var _count: Dictionary = {}


func _ready() -> void:
	await _fight(&"ea_omega")
	await _fight(&"ea_nova")
	get_tree().quit()


# The one fight asked for, or none for all of them.
static func _only() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(ONLY_ARG):
			return arg.trim_prefix(ONLY_ARG)
	return ""


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _start(type: StringName, seed_value: int) -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = seed_value
	main.waves_auto_start = false
	add_child(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	_friends = {}
	_foes = {}
	cap = _capital(type, Factions.EARTH_ALLIANCE, Vector3(0.0, UP_M, 0.0), Basis.IDENTITY)
	cap.hangar.auto = false
	cap.hangar.prepare_pool()
	(main.world.get_parent().find_child("HitResolver", true, false) as HitResolver).hit_resolved.connect(func(info: HitInfo) -> void:
		if info.shooter_id == cap.get_instance_id():
			_note(info.target_id, info.damage))
	CapitalBeams.of(main.world).set_hit_log(true)


func _capital(type: StringName, faction: StringName, at: Vector3, basis: Basis) -> CapitalShip:
	var made: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [faction, type], main.world.rest_velocity())
	main.world.spawn(made, main.world.to_universe(main.ship.global_position + at), basis)
	made.damageable.invulnerable = true
	return made


func _note(target: int, damage: float) -> void:
	var side: String = "friend" if _friends.has(target) else "foe" if _foes.has(target) else "other"
	_count[side + "_hits"] = int(_count.get(side + "_hits", 0)) + 1
	_count[side + "_damage"] = float(_count.get(side + "_damage", 0.0)) + damage


func _raiders(seed_value: int) -> void:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	pool.prepare(&"raider_fighter", RAIDERS)
	for k: int in RAIDERS:
		var turn: float = TAU * float(k) / float(RAIDERS) + 0.3 * float(seed_value)
		var at := Vector3(cos(turn) * 2200.0, 300.0 * sin(3.0 * turn), sin(turn) * 2200.0)
		var where: UniversePos = main.world.to_universe(cap.global_transform * at)
		var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, where, 100 * seed_value + k)
		var c: Combatant = pool.acquire("Raider %d" % k, where, Basis.IDENTITY, main.world.rest_velocity(), made["brain"] as PilotBrain, &"raider_fighter")
		c.damageable.invulnerable = true
		_foes[c.damageable.get_instance_id()] = true
		_foes[c.ship.get_instance_id()] = true


# Flies at `SPEED_UP` for `seconds` of the sim's time, or until `done`; the guns' step cost of each tick, us.
func _fly(seconds: float, done: Callable = Callable()) -> PackedFloat64Array:
	var costs := PackedFloat64Array()
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
		costs.append(CapitalGuns.of(main.world).kernel_us)
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	return costs


func _wings_out() -> void:
	CapitalGuns.of(main.world).hold(cap, true)
	for k: int in 2:
		cap.hangar.launch_wing(k)
		cap.hangar.wings.give(k, Order.FORM_UP)
	await _fly(150.0, func() -> bool:
		var formed: Vector2i = cap.hangar.wings.formed_up()
		return formed.y > 0 and formed.x == formed.y and not cap.hangar.is_launching())
	for w: CarrierWing in cap.hangar.wings.list:
		for c: Combatant in w.flying():
			c.damageable.invulnerable = true
			_friends[c.damageable.get_instance_id()] = true
			_friends[c.ship.get_instance_id()] = true
	CapitalGuns.of(main.world).hold(cap, false)


func _beam_hits(from: int) -> int:
	var log: Array = CapitalBeams.of(main.world).hit_log()
	for k: int in range(from, log.size()):
		if int(log[k][2]) == cap.get_instance_id():
			var side: String = "beam_friend" if _friends.has(int(log[k][0])) or _friends.has(int(log[k][1])) else "beam_foe"
			_count[side] = float(_count.get(side, 0.0)) + float(log[k][3])
	return log.size()


# One phase's line: the ship's hits on friends and foes, the hull points of its fire, its shots and pulses, the time held.
func _phase(name_: String, seconds: float) -> Dictionary:
	_count = {}
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var beams_at: int = CapitalBeams.of(main.world).hit_log_size()
	var shots: int = guns.shots
	var held: PackedInt64Array = _held()
	var costs: PackedFloat64Array = await _fly(seconds)
	_beam_hits(beams_at)
	var now: PackedInt64Array = _held()
	costs.sort()
	_count["shots"] = guns.shots - shots
	_count["pulses"] = int(guns.intercept_readouts()[0])
	_count["us"] = snappedf(costs[costs.size() / 2], 0.1)
	for k: int in now.size():
		_count["held%d" % k] = now[k] if k % 3 == 2 else now[k] - held[k]  # the longest hold so far, else this phase's own
	print("MEASURE %s %s" % [name_, JSON.stringify(_count)])
	return _count


func _held() -> PackedInt64Array:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	if not guns.has_method(&"friend_waits"):
		return PackedInt64Array()
	return guns.call(&"friend_waits", cap) + CapitalBeams.of(main.world).call(&"friend_waits", cap)


func _fight(type: StringName) -> void:
	var only: String = _only()
	for seed_value: int in SEEDS:
		if not only.is_empty() and only != "%s:%d" % [type, seed_value]:
			continue
		await _start(type, seed_value)
		await _wings_out()
		var foe: CapitalShip = _capital(&"ea_omega", Factions.RAIDERS, Vector3(FOE_M, UP_M, -300.0), Basis(Vector3.UP, 0.4 * seed_value))
		foe.hangar.auto = false
		_foes[foe.damageable.get_instance_id()] = true
		_foes[foe.get_instance_id()] = true
		for rotor: CapitalRotor in foe.rotors:
			_foes[Damageable.of(rotor).get_instance_id()] = true
			_foes[rotor.get_instance_id()] = true
		_raiders(seed_value)
		await _phase("%s seed %d beside" % [type, seed_value], PHASE_S)
		cap.hangar.wings.give(-1, Order.AT_WILL)
		await _phase("%s seed %d at will" % [type, seed_value], PHASE_S)
		main.queue_free()
		await _ticks(3)
