extends TestSteps
## The sounds of a whole jump, out and back, on the real main scene: the ship the player flies opens its own point, its wings out go through
## behind it, and they come back. Each sound the trip has is begun, and heard at its full level however far the camera stands.

const SPEED_UP: float = 8.0
const TOL_DB: float = 0.6
const Stage = OwnJumpPoint.Stage
const SOUNDS: Dictionary[StringName, Array] = {
	&"departure": [VortexSound.OPEN, VortexSound.HELD, &"hyperspace_enter", VortexSound.CLOSE],
	&"arrival": [VortexSound.OPEN, VortexSound.HELD, &"hyperspace_leave", VortexSound.CLOSE],
}

var main: Main = null
var _zoom: Variant = null
var _best_db: Dictionary[String, float] = {}  # "<way> <sound>" -> the loudest it was heard
var _begun: Dictionary[String, int] = {}  # the same -> how often it began
var _before: Dictionary[JumpVortex, Dictionary] = {}
var _most_passing: int = 0


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_zoom = Settings.get_value(&"chase_distance")
	Settings.set_value(&"chase_distance", &"farther")
	_best_db.clear()
	_begun.clear()
	_before.clear()
	_most_passing = 0


func after_each() -> void:
	Settings.set_value(&"chase_distance", _zoom)
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 0
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


func _fly(seconds: float, done: Callable) -> bool:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not bool(done.call()):
		await get_tree().physics_frame
		_listen()
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	return bool(done.call())


# Notes what every vortex in play lets hear now.
func _listen() -> void:
	for vortex: JumpVortex in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var last: Dictionary = _before.get_or_add(vortex, {})
		var passing: int = 0
		for part: VortexSound.Part in vortex.sound._parts:
			if part.sound == &"" or not part.voice.playing:
				continue
			passing += 1 if VortexSound.PASSAGE.has(part.sound) else 0
			if not vortex.is_active():
				continue
			var key: String = "%s %s" % [vortex.direction_name(), part.sound]
			var heard: float = HeardLevel.of(part.voice, main.audio.ear.camera_distance_to(part.voice.global_position))
			_best_db[key] = maxf(_best_db.get(key, SoundReach.SILENT_DB), heard)
		_most_passing = maxi(_most_passing, passing)
		for sound: StringName in vortex.sound.played:
			var more: int = vortex.sound.played[sound] - int(last.get(sound, 0))
			if more > 0:
				last[sound] = vortex.sound.played[sound]
				var key: String = "%s %s" % [vortex.direction_name(), sound]
				_begun[key] = int(_begun.get(key, 0)) + more


func _check_both_ways(what: String, lamps: bool = false) -> void:
	for way: StringName in SOUNDS:
		for sound: StringName in SOUNDS[way] + ([VortexSound.LIGHTS] if lamps else []):
			var key: String = "%s %s" % [way, sound]
			gut.p("%-16s %-32s begun %d, heard at %.1f dB" % [what, key, _begun.get(key, 0), _best_db.get(key, SoundReach.SILENT_DB)])
			assert_gt(int(_begun.get(key, 0)), 0, "%s: %s is begun" % [what, key])
			assert_gt(float(_best_db.get(key, SoundReach.SILENT_DB)), SoundMix.level_db(sound) - TOL_DB, "%s: %s at its full level" % [what, key])


# Through the flown ship's own point and out again, until the last point has folded.
func _round_trip() -> void:
	var jump: OwnJumpPoint = main.own_ship.jump
	assert_true(_exec("shipcmd jump open").ok)
	if jump.stage == Stage.CALLED:
		assert_true(_exec("shipcmd jump open").ok)
	assert_true(await _fly(90.0, func() -> bool: return jump.jumps == 1), "out and back")
	assert_true(await _fly(40.0, func() -> bool:
		return get_tree().get_nodes_in_group(JumpVortex.GROUP).all(func(v: JumpVortex) -> bool: return not v.is_active())), "the point has folded")


func _to_open_space() -> void:
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0))
	await _ticks(3)


func test_an_omega_and_her_wings_are_heard_going_and_coming_back() -> void:
	await _start(&"ea_omega")
	await _to_open_space()
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	for k: int in 2:
		assert_true(_exec("shipcmd wings will %d" % (k + 1)).ok)
	assert_true(await _fly(150.0, func() -> bool: return not cap.hangar.is_launching()), "all launched")
	assert_gt(main.audio.times_played(HullSounds.sound(&"ea_omega", "launch", &"")), 3, "each launch is heard")
	assert_true(_exec("spawn raider idle 6000").ok)  # a hostile near: the fighters form up, none docks
	await _ticks(2)
	main.ships.alive(ShipPool.DEFAULT_TYPE)[0].damageable.invulnerable = true
	assert_true(_exec("shipcmd wings form").ok)
	assert_true(await _fly(90.0, func() -> bool:
		var close: Vector2i = cap.hangar.wings.formed_up(CarrierLeave.CLOSE_M)
		return close.y > 0 and close.x == close.y), "formed up")
	await _round_trip()
	assert_gt(main.own_ship.jump.came_along, 8, "the wings came along")
	_check_both_ways("ea_omega")
	assert_gt(_begun["departure hyperspace_enter"], 2, "the ship, then her wings")
	assert_lte(_most_passing, VortexSound.PASSAGE_VOICES, "a whole wing does not pile up")


func test_a_white_star_is_heard_going_and_coming_back() -> void:
	await _start(&"isa_whitestar")
	await _to_open_space()
	await _round_trip()
	_check_both_ways("isa_whitestar")


func test_a_fighter_hears_the_gate_it_jumps_through() -> void:
	await _start(&"starfury_aurora")
	assert_true(_exec("gate approach 1.5").ok)
	await _ticks(3)
	assert_true(_exec("gate jump").ok)
	assert_true(await _fly(120.0, func() -> bool: return main.gates.jump.completed == 1), "out and back")
	assert_true(await _fly(40.0, func() -> bool: return not main.gates.gate().vortex.is_active()), "the gate is shut")
	_check_both_ways("starfury_aurora", true)


func test_a_point_of_another_ship_is_hers_once_she_flies_through_it() -> void:
	await _start(&"starfury_aurora")
	var point: JumpVortex = JumpVortex.create()
	main.world.add_child(point)
	autofree(point)
	point.set_physics_process(false)
	var far: Vector3 = main.ship.global_position - main.ship.global_basis.z * 7000.0
	point.open_at(Transform3D(Basis.IDENTITY, main.world.to_local(far)), VortexFit.for_ship(400.0), JumpVortex.Direction.DEPARTURE, 10.0)
	point.advance(0.1)
	assert_gt(point.sound.distance_m(main.audio), 6000.0, "a stranger's: softer with the way")
	point.spare(main.ship)
	assert_eq(point.sound.distance_m(main.audio), 0.0, "she goes in: in full")
	point.stop()
