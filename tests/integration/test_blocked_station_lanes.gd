extends GutTest
## Babylon 5 lets nobody go into a big ship that lies off its bays: a wing's launch and the way out of the docking bay wait until it is
## gone, and Control says so.

const SCENARIO: String = "res://data/scenarios/station_dock.json"
const SPEED_UP: float = 4.0

var main: Main
var station: Station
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
	main.scenario_path = SCENARIO
	main.raider_pool_size = 2
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(3)
	station = main.far_props.station
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false


func _hyperion(at: Vector3) -> CapitalShip:
	var rest: Vector3 = main.world.anchored_velocity()
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "BLOCKER", rest)
	if cap == null:
		return null
	cap.tier_exempt = true
	main.world.spawn(cap, main.world.to_universe(at), Basis.IDENTITY)
	cap.set_course(Vector3.ZERO, rest)
	cap.hangar.empty()
	return cap


func _put(cap: CapitalShip, at: Vector3) -> void:
	cap.global_position = at
	for rotor: CapitalRotor in cap.rotors:
		rotor.snap()


func test_a_wings_launch_waits_for_a_ship_off_its_bays() -> void:
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	var cap: CapitalShip = _hyperion(station.global_position + Vector3(0.0, 12000.0, 0.0))
	if cap == null:
		pending("the ea_hyperion asset is not generated")
		return
	assert_true(DebugConsole.registry.execute("stationcmd launch beta")[0].ok)
	var launch: Dictionary = main.launches.launches[0]
	var seq: LaunchSequence = launch["seq"]
	var blocked: Array[String] = []
	main.launches.lane_blocked.connect(func(wing: String) -> void: blocked.append(wing))
	var rams: Array[String] = []
	RamResolver.current().ram_resolved.connect(func(info: HitInfo) -> void: rams.append(HitResolver.name_of(info.target_id)))
	# It keeps before the wing's first bay as the drum turns: a fighter goes only when its own bay points past it.
	var ahead: Callable = func() -> void:
		var state: Dictionary = main.launches._world_state(seq.handoff_at(seq.bays[seq.fighters[0]["bay"]], station.drum_origin), station)
		var from: Vector3 = (state["transform"] as Transform3D).origin
		var way: Vector3 = (state["velocity"] as Vector3) - main.world.anchored_velocity()
		_put(cap, from + way.normalized() * 620.0)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 25.0:
		ahead.call()
		await get_tree().physics_frame
	assert_eq(blocked, ["beta"] as Array[String], "told once")
	assert_eq(main.station_commands.last_line, "Beta Wing, hold. Your launch lane is blocked.")
	_put(cap, station.global_position + Vector3(0.0, 12000.0, 0.0))
	while SimClock.now() - t0 < 120.0 and seq.fighters.any(func(f: Dictionary) -> bool: return f["phase"] != LaunchSequence.Phase.RELEASED):
		await get_tree().physics_frame
	assert_true(seq.fighters.all(func(f: Dictionary) -> bool: return f["phase"] == LaunchSequence.Phase.RELEASED), "all go once it is gone")
	assert_false(cap.damageable.hull.destroyed)
	assert_eq(rams, [] as Array[String], "and none went into it")


func test_the_docking_bay_keeps_a_ship_in_while_one_lies_before_its_mouth() -> void:
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	var lane: DockingLane = main.docking.lane
	assert_true(lane.is_way_out_open(station), "nothing there")
	var out: Vector3 = -(station.global_basis * lane.axis()).normalized()
	var cap: CapitalShip = _hyperion(station.global_transform * lane.plan.mouth + out * 700.0)
	if cap == null:
		pending("the ea_hyperion asset is not generated")
		return
	await wait_physics_frames(3)
	assert_false(lane.is_way_out_open(station), "a ship lies across it")
	_put(cap, cap.global_position + Vector3(0.0, 6000.0, 0.0))
	await wait_physics_frames(3)
	assert_true(lane.is_way_out_open(station))
