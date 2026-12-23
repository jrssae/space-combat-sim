extends GutTest
## A carrier's own craft never meet at its bays: with no enemy about, a Nova, an Omega and a Hyperion each send out half a
## strike, call it home from every side while the other half is still launching, and get every craft back with no ram between
## two of them or with the ship. Run from several starts, since a few millimeters used to tip the outcome.

const SPEED_UP: float = 8.0
const HULLS: Array[StringName] = [&"ea_nova", &"ea_omega", &"ea_hyperion"]
## Craft each sends at a time: a full wing of the Nova's, a wing of the Omega's, half the Hyperion's six.
const HALVES: Array[int] = [12, 8, 3]
## How far apart they stand, and above the player: off the station, and near enough that none is parked as far away.
const APART_M: float = 5500.0
const UP_M: float = 5000.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	(main.input_source as FakeInputSource).release_all()
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	DebugConsole.flags.invulnerable = false


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


# The three carriers, each far from the others, held on their course and launching by hand.
func _carriers(shift_m: float) -> Array[CapitalHangar]:
	var out: Array[CapitalHangar] = []
	var rest: Vector3 = main.world.rest_velocity()
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	for k: int in HULLS.size():
		var cap: CapitalShip = CapitalShip.create(HULLS[k], Factions.EARTH_ALLIANCE, String(HULLS[k]).to_upper(), rest)
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % HULLS[k])
		var at := Vector3(APART_M * float(k - 1), UP_M, shift_m)
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + at), Basis.IDENTITY)
		cap.set_course(Vector3.ZERO, rest)
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
		cap.hangar.auto = false
		cap.hangar.prepare_pool()
		out.append(cap.hangar)
	return out


# Half of each carrier's craft out, thrown to every side of it; the other half launching while all are called home.
func _run(shift_m: float) -> void:
	var hangars: Array[CapitalHangar] = _carriers(shift_m)
	var rams: PackedStringArray = []
	RamResolver.current().ram_resolved.connect(func(info: HitInfo) -> void: rams.append("%s <- %s, %.1f m/s, %.1f damage" % [
			HitResolver.name_of(info.target_id), HitResolver.name_of(info.shooter_id), info.relative_speed_mps, info.damage]))
	for k: int in hangars.size():
		assert_eq(hangars[k].launch(&"starfury_ally", HALVES[k]), HALVES[k])
	await _fly(60.0, func() -> bool: return hangars.all(func(h: CapitalHangar) -> bool: return h.out_count() > 0 and not h.is_launching()))
	await _fly(8.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(shift_m)
	for k: int in hangars.size():
		assert_eq(hangars[k].held_ships().size(), 0, "%s: all let go" % HULLS[k])
		for entry: Dictionary in hangars[k].craft_out():
			var craft: Ship = entry["ship"]
			var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			craft.reset_to(Transform3D(craft.global_basis, hangars[k].ship.global_position + way * rng.randf_range(1200.0, 2600.0)))
			craft.linear_velocity = hangars[k].ship.linear_velocity + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 50.0
		assert_eq(hangars[k].launch(&"starfury_ally", HALVES[k]), HALVES[k])
	await _fly(2.0)
	for h: CapitalHangar in hangars:
		h.recall_all()
	await _fly(320.0, func() -> bool: return hangars.all(func(h: CapitalHangar) -> bool: return h.out_count() == 0 and not h.is_launching()))
	assert_eq(rams, PackedStringArray(), "no craft met another or its ship")
	for k: int in hangars.size():
		assert_eq(hangars[k].sent, 2 * HALVES[k], "%s sent both halves" % HULLS[k])
		assert_eq(hangars[k].recoveries, 2 * HALVES[k], "%s: every one came home" % HULLS[k])


func test_every_craft_comes_home_through_a_launch() -> void:
	await _run(0.0)


func test_every_craft_comes_home_from_a_start_three_millimeters_on() -> void:
	await _run(0.003)


func test_every_craft_comes_home_from_other_sides() -> void:
	await _run(1.7)
