extends TestSteps
## The exile warship's plasma guns take turns, in the real main scene: one after the other, spread over the time one gun needs, on the
## pilot's trigger and on a computer captain's; the weapon button links them and back with no free shot; and the turn goes on evenly
## among the guns left when one is shot away or the lower ships leave and join.

const EXILE: StringName = &"varn_exile"
const CYCLE_S: float = 5.0
## Half a tick either way, and a rounding.
const SLACK_S: float = 0.02
const SPEED_UP: int = 4

var main: Main = null
var _seat: FlownCapital = null
var _cap: CapitalShip = null
var _shots: Array = []  # [sim time, mount name], of the plasma guns of `_cap`, in order
var _counted: Dictionary = {}  # mount name -> shots seen
var _pace: Array = []
var _threads: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_shots = []
	_counted = {}
	_pace = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	_threads = Settings.get_value(&"perf_threads")
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(int(_pace[2]), SPEED_UP)


func after_each() -> void:
	if main != null and is_instance_valid(main):
		main.debug_fire = false
	DebugConsole.flags.invulnerable = false
	Settings.set_value(&"perf_threads", _threads)
	Engine.physics_ticks_per_second = _pace[0]
	Engine.time_scale = _pace[1]
	Engine.max_physics_steps_per_frame = _pace[2]


# The main scene with `ship` flown.
func _main(ship: StringName = &"") -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 0
	if ship != &"":
		main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


func _flown() -> void:
	await _main(EXILE)
	_seat = main.ship as FlownCapital
	_seat.reset_to(Transform3D(_seat.global_basis, _seat.global_position + _seat.global_basis.z * 30000.0))
	await _ticks(3)
	_cap = _seat.capital
	_note()
	_shots = []


# Writes down the plasma shots of `_cap` since the last look.
func _note() -> void:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for k: int in guns.mounts_of(_cap):
		var state: Dictionary = guns.state(k)
		var mount: Dictionary = state["mount"]
		if str(mount["weapon"]) != "exile_plasma":
			continue
		var name: String = str(mount["name"])
		for _i: int in int(state["shots"]) - int(_counted.get(name, 0)):
			_shots.append([SimClock.now(), name])
		_counted[name] = int(state["shots"])


# `seconds` of sim time with the trigger held or not, the shots written down.
func _run(seconds: float, fire: bool = true) -> void:
	main.debug_fire = fire
	var until: float = SimClock.now() + seconds
	while SimClock.now() < until - 0.001:
		await get_tree().physics_frame
		_note()


# A press of `ticks` ticks, then `rest_s` without.
func _tap(rest_s: float, ticks: int = 2) -> void:
	main.debug_fire = true
	for _i: int in ticks:
		await get_tree().physics_frame
		_note()
	await _run(rest_s, false)


func _next_mode() -> void:
	(main.input_source as FakeInputSource).hold(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	(main.input_source as FakeInputSource).release(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	_note()


func _times(from: int = 0) -> Array:
	return _shots.slice(from).map(func(s: Array) -> float: return s[0])


func _names(from: int = 0) -> Array:
	return _shots.slice(from).map(func(s: Array) -> String: return s[1])


# The time between each shot and the next, from shot `from` on.
func _gaps(from: int = 0) -> Array:
	var times: Array = _times(from)
	var out: Array = []
	for i: int in range(1, times.size()):
		out.append(times[i] - times[i - 1])
	return out


func _assert_even(from: int, gap_s: float, what: String) -> void:
	var gaps: Array = _gaps(from)
	assert_gt(gaps.size(), 2, "%s: shots to measure, %s" % [what, _times(from)])
	for gap: float in gaps:
		assert_almost_eq(gap, gap_s, SLACK_S, "%s: %s" % [what, gaps])


# No gun fires again within its own cycle.
func _assert_no_gun_hurries(what: String) -> void:
	var last: Dictionary = {}
	for shot: Array in _shots:
		if last.has(shot[1]):
			assert_gte(shot[0] - float(last[shot[1]]), CYCLE_S - SLACK_S, "%s: %s fired again too soon" % [what, shot[1]])
		last[shot[1]] = shot[0]


func _hud_mode() -> String:
	return main._build_hud_input().fire_mode


func _kill(mount: String) -> void:
	_cap.damage.hit_mount(mount, _cap.damage.mounts[mount].max_hp)
	assert_false(_cap.mount_works(mount), "%s is shot away" % mount)


func test_only_the_exile_ship_takes_turns() -> void:
	var types: Array = ShipCatalog.types_where("role", "capital")
	assert_has(types, EXILE)
	for type: StringName in types:
		assert_eq(CapitalData.hull_entry(String(type)).get("in_sequence", []), ["exile_plasma"] if type == EXILE else [], String(type))


func test_a_held_trigger_runs_through_the_guns_one_after_the_other() -> void:
	await _flown()
	assert_eq(_hud_mode(), "alternating", "the default")
	await _run(14.9)
	assert_eq(_shots.size(), 12, "one shot every 5 s / 4: %s" % [_times()])
	_assert_even(0, CYCLE_S / 4.0, "four guns")
	var first: Array = _names().slice(0, 4)
	assert_eq(first.duplicate().filter(func(n: String) -> bool: return first.count(n) == 1).size(), 4, "each of the four once: %s" % [first])
	assert_eq(_names(4).slice(0, 4), first, "and round again in the same order")


func test_a_tap_fires_the_next_gun_and_never_faster() -> void:
	await _flown()
	for _i: int in 30:
		await _tap(0.3)
	assert_gt(_shots.size(), 4, "taps fire: %s" % [_times()])
	for gap: float in _gaps():
		assert_gte(gap, CYCLE_S / 4.0 - SLACK_S, "letting go and pulling again is no faster: %s" % [_gaps()])
	_assert_no_gun_hurries("quick taps")
	await _run(6.0, false)
	var from: int = _shots.size()
	for _i: int in 6:
		await _tap(1.9)
	assert_eq(_shots.size() - from, 6, "each slow tap fires one")
	var four: Array = _names(from).slice(0, 4)
	assert_eq(four.filter(func(n: String) -> bool: return four.count(n) == 1).size(), 4, "the next one in turn each time: %s" % [_names(from)])


func test_a_gun_shot_away_leaves_the_others_evenly_spaced() -> void:
	await _flown()
	await _run(7.0)
	_kill("plasma_lower_r")
	var from: int = _shots.size() - 1
	await _run(20.0)
	for gap: float in _gaps(from):
		assert_between(gap, CYCLE_S / 3.0 - SLACK_S, CYCLE_S, "no double shot and no long hole: %s" % [_gaps(from)])
	_assert_even(_shots.size() - 6, CYCLE_S / 3.0, "three guns")
	_assert_no_gun_hurries("a gun lost")


func test_the_turn_goes_on_as_the_lower_ships_leave_and_join() -> void:
	await _flown()
	var joined := WarshipRacks.of(_cap) as JoinedPieces
	await _run(6.0)
	var from: int = _shots.size() - 1
	assert_eq(joined.launch(), 2, "both leave")
	while joined.waiting_count() > 0 or joined.busy_count() > 0:
		await _run(0.5)
	assert_eq(joined.out_count(), 2)
	await _run(15.0)
	for gap: float in _gaps(from):
		assert_between(gap, CYCLE_S / 4.0 - SLACK_S, CYCLE_S + SLACK_S, "parting: %s" % [_gaps(from)])
	_assert_even(_shots.size() - 5, CYCLE_S / 2.0, "two guns, apart")
	_kill("plasma_upper_r")
	from = _shots.size() - 1
	await _run(22.0)
	_assert_even(_shots.size() - 4, CYCLE_S, "one gun")
	from = _shots.size() - 1
	joined.recall()
	var waited: float = SimClock.now()
	while joined.out_count() > 0 and SimClock.now() - waited < 240.0:
		await _run(1.0)
	assert_eq(joined.out_count(), 0, "joined again")
	await _run(15.0)
	for gap: float in _gaps(from):
		assert_between(gap, CYCLE_S / 3.0 - SLACK_S, CYCLE_S + SLACK_S, "joining: %s" % [_gaps(from)])
	_assert_even(_shots.size() - 6, CYCLE_S / 3.0, "three guns, joined")
	_assert_no_gun_hurries("parted and joined")


func test_the_weapon_button_links_the_guns_and_back_with_no_free_shot() -> void:
	await _flown()
	await _run(3.0)
	await _next_mode()
	assert_eq(_hud_mode(), "linked")
	assert_eq(Array((_seat.weapons as FlownWeapons).mode_names()), ["alternating", "linked"], "the button's two settings")
	var from: int = _shots.size()
	await _run(17.0)
	var times: Array = _times(from)
	assert_eq(times.size() % 4, 0, "volleys of all four: %s" % [times])
	assert_gte(times.size(), 12)
	for i: int in times.size():
		assert_eq(times[i], times[i - i % 4], "together: %s" % [times])
		if i >= 4:
			assert_almost_eq(float(times[i] - times[i - 4]), CYCLE_S, SLACK_S, "every 5 s: %s" % [times])
	_assert_no_gun_hurries("linked")
	await _next_mode()
	assert_eq(_hud_mode(), "alternating")
	from = _shots.size() - 1
	await _run(15.0)
	_assert_even(_shots.size() - 6, CYCLE_S / 4.0, "in turn again")
	assert_gte(float(_gaps(from)[0]), CYCLE_S / 4.0 - SLACK_S, "no free shot")
	# The button worked all the while: no gun ever fires sooner for it.
	for i: int in 30:
		await _next_mode()
		await _run(0.4)
	_assert_no_gun_hurries("switching")


func test_a_computer_captain_fires_in_turn_too() -> void:
	await _main()
	var rest: Vector3 = main.world.rest_velocity()
	var ahead: Vector3 = -main.ship.global_basis.z
	CapitalHangar.stocked_on_spawn = false
	_cap = CapitalShip.create(EXILE, &"exiles", "Exile", rest)
	main.world.spawn(_cap, main.world.to_universe(main.ship.global_position + ahead * 3000.0), main.ship.global_basis)
	_cap.set_course(ahead, rest)
	(WarshipRacks.of(_cap) as JoinedPieces).auto = false
	var target: CapitalShip = CapitalShip.create(&"ea_omega", Factions.RAIDERS, "Target", rest)
	main.world.spawn(target, main.world.to_universe(main.ship.global_position + ahead * 7000.0),
			main.ship.global_basis.rotated(main.ship.global_basis.y, PI / 2.0))
	CapitalHangar.stocked_on_spawn = true
	target.set_course(-main.ship.global_basis.x, rest)
	target.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(target, true)
	CapitalGuns.of(main.world).hold_interceptors(target, true)
	CapitalBeams.of(main.world).hold(target, true)
	await _ticks(3)
	_note()
	_shots = []
	await _run(30.0, false)
	assert_gte(_shots.size(), 16, "it fires: %s" % [_times()])
	for gap: float in _gaps():
		assert_gte(gap, CYCLE_S / 4.0 - SLACK_S, "never two at once: %s" % [_gaps()])
	_assert_even(_shots.size() - 8, CYCLE_S / 4.0, "evenly, in turn")


func test_the_turns_are_the_same_with_one_thread_and_six() -> void:
	var one: Array[int] = await _battle(1)
	var six: Array[int] = await _battle(6)
	assert_eq(one.size(), six.size())
	assert_eq(one, six, "every mount and turn alike each tick")


func _battle(threads: int) -> Array[int]:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self, {SeededBattle.OPT_SHIPS: 16})
	var ships: Array[Combatant] = fight["ships"]
	var world: WorldFrame = fight["world"]
	var at: Vector3 = ships[0].ship.global_position + Vector3(0.0, 0.0, 6500.0)
	var cap: CapitalShip = CapitalShip.create(EXILE, Factions.EARTH_ALLIANCE, "Exile", Vector3.ZERO)
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	var target: CapitalShip = CapitalShip.create(&"ea_omega", Factions.RAIDERS, "Target", Vector3.ZERO)
	world.spawn(target, world.to_universe(at + Vector3(0.0, 0.0, -3500.0)), Basis(Vector3.UP, PI / 2.0))
	target.damageable.invulnerable = true
	var out: Array[int] = []
	var fired: int = 0
	for _t: int in 900:
		await get_tree().physics_frame
		var guns: CapitalGuns = CapitalGuns.of(world)
		out.append(guns.digest())
		fired = 0
		for k: int in guns.mounts_of(cap):
			var state: Dictionary = guns.state(k)
			if str((state["mount"] as Dictionary)["weapon"]) == "exile_plasma":
				fired += int(state["shots"])
	assert_gt(fired, 4, "%d threads: the plasma guns fired in the battle" % threads)
	await SeededBattle.finish(fight)
	return out
