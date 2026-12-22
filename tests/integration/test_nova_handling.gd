extends GutTest
## The Nova's handling: a half turn from rest to rest in 20 s, and 2 m/s2 ahead on its mains. Each is flown, not read off the
## spec: the helm is told the heading dead astern (or a speed straight ahead) and the hull is timed.

const SPEED_UP: float = 8.0
## At rest on the heading: the bow within this of it, deg, turning slower than `STILL_DPS`, deg/s.
const ON_DEG: float = 2.0
const STILL_DPS: float = 0.2

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # the Nova is alone here: its hangar stays empty


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_normal_speed()
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


# A Nova 4 km ahead of the player, level and at rest.
func _nova() -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "Turner", main.world.rest_velocity())
	assert_not_null(cap, "the Nova is generated (scripts/gen_assets.sh)")
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 4000.0), Basis.IDENTITY)
		await wait_physics_frames(2)
	return cap


# The bow's angle from `heading` about the World's up, deg: positive while it has still to turn, negative once past it.
func _left_deg(cap: CapitalShip, heading: Vector3, side: float) -> float:
	var nose: Vector3 = -cap.global_basis.z
	return side * rad_to_deg(atan2(nose.cross(heading).dot(Vector3.UP), nose.dot(heading)))


func test_it_comes_about_from_rest_to_rest_in_20_seconds() -> void:
	var cap: CapitalShip = await _nova()
	if cap == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	# Dead astern, a degree to the right: the way a levelling helm turns a half turn (about its own up, toward its right).
	var heading: Vector3 = (-cap.global_basis.z).rotated(Vector3.UP, deg_to_rad(-179.0))
	var side: float = -1.0 if _left_deg(cap, heading, 1.0) < 0.0 else 1.0
	cap.set_course(heading, rest)
	_fast()
	var t0: float = SimClock.now()
	var past: float = 0.0
	var fastest: float = 0.0
	var at_rest_s: float = INF
	while SimClock.now() - t0 < 60.0 and at_rest_s == INF:
		await get_tree().physics_frame
		var left: float = _left_deg(cap, heading, side)
		past = maxf(past, -left)
		fastest = maxf(fastest, rad_to_deg(cap.angular_velocity.length()))
		if absf(left) < ON_DEG and rad_to_deg(cap.angular_velocity.length()) < STILL_DPS:
			at_rest_s = SimClock.now() - t0
	_normal_speed()
	gut.p("half turn: at rest on its heading after %.1f s, %.2f deg past it, at up to %.1f deg/s" % [at_rest_s, past, fastest])
	assert_lt(at_rest_s, 20.0, "a half turn from rest to rest within 20 s (%.1f s)" % at_rest_s)
	assert_gt(at_rest_s, 16.0, "and not much faster: the hull is still a dreadnought (%.1f s)" % at_rest_s)
	assert_lt(past, ON_DEG, "it stops on its heading, not past it (%.2f deg)" % past)
	assert_lt(fastest, cap.spec.rate_max.y * 1.02, "never faster than its helm's rate")


func test_its_mains_push_it_at_2_meters_a_second_squared() -> void:
	var cap: CapitalShip = await _nova()
	if cap == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	cap.set_course(bow, rest + bow * 200.0)
	_fast()
	var t0: float = SimClock.now()
	var samples: Array[Vector2] = []  # (time, speed along the bow) while the mains burn
	while SimClock.now() - t0 < 30.0:
		await get_tree().physics_frame
		samples.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(bow)))
	_normal_speed()
	# The steady push: from 5 s on (the mains spun up) to 25 s, well before the helm eases off near 200 m/s.
	var a: Vector2 = samples[0]
	var b: Vector2 = samples[0]
	for s: Vector2 in samples:
		if s.x <= 5.0:
			a = s
		if s.x <= 25.0:
			b = s
	var accel: float = (b.y - a.y) / (b.x - a.x)
	gut.p("mains: %.2f m/s2 (%.0f m/s at %.0f s, %.0f m/s at %.0f s)" % [accel, a.y, a.x, b.y, b.x])
	assert_almost_eq(accel, 2.0, 0.1, "2 m/s2 ahead (%.2f)" % accel)
