extends GutTest
## A traffic freighter's cargo through the reference Babylon 5's cargo bay doors, on the real main scene: a Saturn 3 unloaded and a
## Saturn 4 transport (the longest blocks) loaded; every physics tick nothing lies across the doors' plane unless they stand open
## and nothing goes into the back wall or comes out of it unless they are shut; the doors open and shut for the work; the job
## finishes and the freighter leaves. Flown with the physics rate and the time scale raised together; a slow file.

const SCENARIO: String = "res://data/scenarios/station_launch.json"
const SPEED_UP: float = 8.0

var main: Main
var station: Station
var crossings: int = 0
var crossing_unopen := PackedStringArray()
var wall_changes: int = 0
var wall_unshut := PackedStringArray()
var opened: int = 0
var _seen: Dictionary = {}
var _was_open: bool = false
var _model_before: Variant = null
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	var slow: Variant = SlowTests.skip_reason()
	if slow is String:
		return slow
	var why: String = StationModel.problem(StationModel.id_of(StationModel.REFERENCE))
	return slow if why.is_empty() else "the reference station: %s" % why


func before_each() -> void:
	get_tree().paused = false
	_model_before = Settings.get_value(StationModel.SETTING)
	Settings.set_value(StationModel.SETTING, StationModel.REFERENCE)
	StationModel.reset()
	CargoLoadTime.reset()
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	Settings.set_value(StationModel.SETTING, _model_before)
	StationModel.reset()
	CargoLoadTime.reset()
	ContactScan.invalidate()


func _start() -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	station = main.far_props.station
	if station == null or station.cargo_pods == null or station.cargo_doors == null:
		return false
	main.combatant.damageable.invulnerable = true
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	return true


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


# Flies until `done` or `limit_s` of sim time, checking the doors every tick against the fleet's pods and `cargo`'s blocks.
func _until(done: Callable, limit_s: float, cargo: FreighterCargo = null) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		_check(cargo)
		await get_tree().physics_frame
	return bool(done.call())


func _check(cargo: FreighterCargo) -> void:
	var gate: CargoDoorGate = station.cargo_doors.gate
	var across := PackedStringArray()
	if cargo != null and is_instance_valid(cargo) and cargo.job != null:
		for i: int in cargo.job.pods.size():
			var p: FerryPod = cargo.job.pods[i]
			var box: AABB = p.trip.pose_at(p.s) * AABB(-p.trip.size * 0.5, p.trip.size)
			if not p.done() and box.position.z < gate.plane_z and box.end.z > gate.plane_z:
				across.append("block %d" % i)
			_seen_change("block %d" % i, p.inside_wall(), gate)
	for craft: CargoPodCraft in station.cargo_pods.pods:
		var m: CargoPodMotion = craft.motion
		if m.is_visible() and absf(m.position.z - gate.plane_z) < CargoFerryPlan.CRAFT_HALF_M:
			across.append(craft.name)
		_seen_change(craft.name, not m.is_visible(), gate)
	if not across.is_empty():
		crossings += 1
		if not gate.doors.is_open():
			crossing_unopen.append("%s (%.2f open)" % [", ".join(across), gate.doors.fraction])
	if gate.doors.is_open() and not _was_open:
		opened += 1
	_was_open = gate.doors.is_open()


func _seen_change(key: String, in_wall: bool, gate: CargoDoorGate) -> void:
	if _seen.has(key) and bool(_seen[key]) != in_wall:
		wall_changes += 1
		if not gate.doors.is_shut():
			wall_unshut.append("%s %s (%.2f open)" % [key, "in" if in_wall else "out", gate.doors.fraction])
	_seen[key] = in_wall


func _freighter(line: String) -> FreighterCargo:
	var result: ConsoleResult = _run(line)
	assert_true(result.ok, "\n".join(result.lines))
	var c: Combatant = main.traffic.last_ship()
	if c == null:
		return null
	var cargo: Array[FreighterCargo] = [null]
	await _until(func() -> bool:
		cargo[0] = c.ship.get_node_or_null(NodePath(FreighterCargo.NODE_NAME)) as FreighterCargo
		return cargo[0] != null and cargo[0].job != null, 60.0)
	return cargo[0]


func test_a_saturn_unloads_and_another_loads_through_the_doors() -> void:
	if not await _start():
		pending("the reference station (its cargo pods or doors) is not generated")
		return
	var fleet: CargoPodFleet = station.cargo_pods
	var baseline: int = fleet.pods.size()
	for run: Array in [["saturn_3_freighter", "hold"], ["saturn_4_transport", "hold load"]]:
		var hull: String = run[0]
		crossings = 0
		crossing_unopen.clear()
		wall_changes = 0
		wall_unshut.clear()
		opened = 0
		_seen.clear()
		var cargo: FreighterCargo = await _freighter("traffic freighter %s %s" % [hull, run[1]])
		assert_not_null(cargo, "%s: the cargo pods came for its cargo" % hull)
		if cargo == null:
			continue
		var ship: Ship = cargo.ship
		var job: CargoFerryJob = cargo.job
		assert_eq(job.gate, station.cargo_doors.gate, "%s: the job heeds the station's doors" % hull)
		var held: WeakRef = weakref(cargo)
		var done: bool = await _until(func() -> bool: return held.get_ref() == null or job.cargo_done(), 1500.0, cargo)
		assert_true(done, "%s: every block carried (%d of %d)" % [hull, job.pods_done(), job.pods.size()])
		var home: bool = await _until(func() -> bool: return fleet.pods.size() == baseline, 300.0)
		assert_true(home, "%s: the crew is home" % hull)
		assert_gt(crossings, 0, "%s: blocks and pods crossed the doors' plane" % hull)
		assert_eq(crossing_unopen, PackedStringArray(), "%s: only while they stood open" % hull)
		assert_gt(wall_changes, 0, "%s: things went into the wall and came out" % hull)
		assert_eq(wall_unshut, PackedStringArray(), "%s: only while they were shut" % hull)
		assert_gt(opened, 1, "%s: the doors opened and shut for the work" % hull)
		var hold: Vector3 = station.hardpoints.cargo_bay["cargo_bay_hold"]
		var left: bool = await _until(func() -> bool:
			return not is_instance_valid(ship) or station.to_local(ship.global_position).distance_to(hold) > 150.0, 180.0)
		assert_true(left, "%s: it left once the cargo pods were done" % hull)
		_run("traffic clear")
