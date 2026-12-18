extends GutTest
## The strike carrier outside a raid, in the real main scene: every cradle carries a fighter; a hostile within its brain's
## reach launches a number of them from its loadout's 6 to all 18, drawn from the ship's name and the sortie, the same with
## one thread and with six, and the rest stay clamped; calm brings them home, and the next fight draws a new number; a
## jump waits for them; a hulk launches nothing.

const TYPE: StringName = &"raider_strike_carrier"
const SPEED_UP: float = 4.0
## In front of the player, near enough that the ship is flown in full (a far one waits in the low-attention tier).
const AHEAD_M: float = 2500.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _threads_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_threads_backup = Settings.get_value(&"perf_threads")
	await _start()


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	DebugConsole.flags.invulnerable = false


# The main scene anew, the player alone in it.
func _start() -> void:
	if main != null:
		main.free()
		await wait_physics_frames(2)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)


# A strike carrier called `label` on the player's side (so only the test's own hostile is one), held on its course across the
# player's nose, its fighters aboard.
func _carrier(label: String) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, label, rest)
	assert_not_null(cap, "the strike carrier is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var player: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - player.z * AHEAD_M), Basis(player.z, player.y, -player.x))
	cap.set_course(Vector3.ZERO, rest)
	await wait_physics_frames(3)
	return cap


# A raider holding still 8 km off `cap`'s side, which no shot kills: the hostile its brain counts.
func _hostile(cap: CapitalShip) -> Combatant:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var at: UniversePos = main.world.to_universe(cap.global_position + cap.global_basis.x * 8000.0)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle", "hold": true}, at, 9)
	var raider: Combatant = main.ships.acquire("RAIDER 1", at, Basis.IDENTITY, main.world.rest_velocity(), made["brain"] as PilotBrain,
			ShipPool.DEFAULT_TYPE)
	assert_not_null(raider)
	raider.damageable.invulnerable = true
	return raider


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


# A name whose first sortie draws between `low` and `high` fighters.
func _name_drawing(low: int, high: int) -> String:
	for k: int in 200:
		var label: String = "CORSAIR %d" % k
		var n: int = CarrierComplement.launch_count(label, 0, 6, 18)
		if n >= low and n <= high:
			return label
	return ""


# Flies until `cap`'s wing has left its cradles; returns how many it launched.
func _sortie(cap: CapitalShip) -> int:
	var complement: CarrierComplement = CarrierComplement.of(cap)
	await _fly(20.0, func() -> bool: return complement.launched_now > 0)
	await _fly(240.0, func() -> bool:
		return complement.out_count() == complement.launched_now and cap.pads.busy_count() == 0 and cap.pads.rules.queued_count() == 0)
	return complement.launched_now


func test_every_cradle_carries_a_fighter_and_none_leaves_with_nothing_hostile_in_reach() -> void:
	var cap: CapitalShip = await _carrier("CORSAIR")
	if cap == null:
		return
	var complement: CarrierComplement = CarrierComplement.of(cap)
	assert_not_null(complement, "a carrier that is no raid's has its own fighters")
	assert_eq(cap.pads.docked_count(), 18, "one on every cradle")
	assert_eq(cap.pads.free_count(), 0)
	for ship: Ship in cap.pads.held_ships():
		assert_eq(main.ships.combatant_of(ship).faction, Factions.EARTH_ALLIANCE, "flying for its side")
	await _fly(5.0)
	assert_eq(complement.threat, 0, "nothing hostile within its reach")
	assert_eq(complement.launched_total, 0)
	assert_eq(cap.pads.docked_count(), 18, "they stay clamped")
	assert_string_contains(complement.describe(), "18 clamped")


func test_a_hostile_launches_the_number_its_name_draws_and_calm_brings_them_home() -> void:
	var label: String = _name_drawing(7, 9)
	var cap: CapitalShip = await _carrier(label)
	if cap == null:
		return
	var complement: CarrierComplement = CarrierComplement.of(cap)
	complement.calm_s = 4.0
	var drawn: int = CarrierComplement.launch_count(label, 0, 6, 18)
	var raider: Combatant = _hostile(cap)
	assert_eq(await _sortie(cap), drawn, "the number its name and sortie draw")
	assert_eq(complement.threat, 1, "its brain saw the raider within 15 km")
	assert_eq(cap.pads.docked_count(), 18 - drawn, "the others stay clamped")
	assert_eq(complement.out_count(), drawn)
	assert_eq(complement.sortie, 1)
	await _fly(10.0)
	assert_eq(complement.launched_total, drawn, "one wing a fight: no more follow while the threat lasts")
	main.ships.release(raider)
	await _fly(400.0, func() -> bool: return complement.launched_now == 0)
	assert_eq(complement.out_count(), 0, "the fight over, they came home")
	assert_eq(cap.pads.docked_count(), 18)
	# The next fight is a new sortie, with its own number.
	raider = _hostile(cap)
	assert_eq(await _sortie(cap), CarrierComplement.launch_count(label, 1, 6, 18), "the second sortie's own number")
	main.ships.release(raider)


func test_a_fighter_that_does_not_come_home_holds_up_no_later_launch() -> void:
	var label: String = _name_drawing(6, 8)
	var cap: CapitalShip = await _carrier(label)
	if cap == null:
		return
	var complement: CarrierComplement = CarrierComplement.of(cap)
	complement.calm_s = 4.0
	complement.wait_s = 6.0  # far less than a wing needs to land: some are still out when its patience ends
	var raider: Combatant = _hostile(cap)
	var first: int = await _sortie(cap)
	main.ships.release(raider)
	var t0: float = SimClock.now()
	await _fly(60.0, func() -> bool: return complement.launched_now == 0)
	assert_eq(complement.launched_now, 0, "called home and waited for, the sortie is over")
	assert_almost_eq(SimClock.now() - t0, complement.calm_s + complement.wait_s, 3.0, "after its calm and its wait")
	var stragglers: int = complement.out_count()
	assert_gt(stragglers, 0, "though some of the %d are still out" % first)
	var aboard: int = cap.pads.docked_count()
	# The next fight launches from those aboard, the stragglers or not.
	raider = _hostile(cap)
	await _fly(20.0, func() -> bool: return complement.sortie == 2)
	assert_eq(complement.sortie, 2, "a new sortie")
	assert_gt(complement.launched_now, 0)
	assert_eq(complement.launched_now, mini(CarrierComplement.launch_count(label, 1, 6, 18), aboard), "its own number of those aboard")
	main.ships.release(raider)
	# The stragglers are still its own: every one takes its cradle in the end.
	complement.wait_s = 600.0
	await _fly(900.0, func() -> bool: return complement.launched_now == 0 and complement.out_count() == 0)
	assert_eq(complement.out_count(), 0, "all home in the end")
	assert_eq(cap.pads.docked_count(), 18)


func test_the_same_ship_launches_the_same_fighters_with_one_thread_and_with_six() -> void:
	var label: String = _name_drawing(8, 14)
	var seen: Array = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		await _start()
		var cap: CapitalShip = await _carrier(label)
		if cap == null:
			return
		_hostile(cap)
		var count: int = await _sortie(cap)
		var states: Array = []
		for i: int in cap.pads.cradles.count():
			states.append(cap.pads.cradles.states[i])
		seen.append([count, states])
	assert_eq(seen[0][0], CarrierComplement.launch_count(label, 0, 6, 18))
	assert_between(int(seen[0][0]), 6, 18)
	assert_eq(seen[1], seen[0], "the same number off the same cradles with 1 and 6 threads")


func test_a_jump_waits_for_those_out_and_those_clamped_leave_with_the_ship() -> void:
	var label: String = _name_drawing(6, 8)
	var cap: CapitalShip = await _carrier(label)
	if cap == null:
		return
	var complement: CarrierComplement = CarrierComplement.of(cap)
	var raider: Combatant = _hostile(cap)
	var out: int = await _sortie(cap)
	main.ships.release(raider)
	complement.wait_s = 3.0
	assert_false(complement.ready_to_jump(), "it waits for them")
	await _fly(5.0)
	assert_true(complement.ready_to_jump(), "time up")
	var in_use: int = main.ships.in_use_count()
	var clamped: int = cap.pads.docked_count()
	assert_between(clamped, 18 - out, 18)
	cap.leave_play()
	assert_eq(cap.pads.docked_count(), 0, "those on its cradles went with it")
	assert_eq(main.ships.in_use_count(), in_use - clamped, "back to their pool")


func test_a_hulk_launches_nothing() -> void:
	var cap: CapitalShip = await _carrier("CORSAIR")
	if cap == null:
		return
	var complement: CarrierComplement = CarrierComplement.of(cap)
	assert_true(cap.scuttle(), "the crew makes it a hulk")
	await _fly(1.0)
	_hostile(cap)
	complement.on_threat(1, 0)  # a dead ship's brain counts nothing: told by hand
	await _fly(5.0)
	assert_eq(complement.launched_total, 0, "no power: nobody leaves")
	assert_eq(cap.pads.docked_count(), 18, "they stay clamped on the wreck")
