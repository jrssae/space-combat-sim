extends TestSteps
## Each big warship comes about in the time its size gives it (data/capitals/handling.json): half a turn
## from rest to rest without swinging past, pitch as quick as yaw, by its own helm and under a pilot's hand. Each turn is flown and timed.

## Each hull's half turn by its helm, s.
const HULLS: Dictionary[StringName, float] = {&"ea_hyperion": 10.3, &"brakiri_avioki": 10.0, &"ea_nova": 13.7, &"ea_omega": 14.0, &"ea_warlock": 14.3,
		&"centauri_primus": 14.0, &"centauri_primus_driver": 14.3, &"minbari_sharlin": 13.9, &"isa_whitestar": 4.1, &"narn_gquan": 10.3, &"drakh_raider": 4.4, &"ea_explorer": 37.4,
		&"drazi_stormfalcon": 7.8, &"isa_victory": 18.1, &"drazi_sunhawk": 6.4, &"drazi_warbird": 6.4,
		&"shadow_battlecrab": 4.8, &"shadow_battlecrab_1500": 5.3, &"shadow_battlecrab_2000": 6.2, &"shadow_scout": 4.1,
		&"vorlon_destroyer": 6.1, &"vree_xill": 7.2, &"vorlon_heavy_cruiser": 10.1, &"varn_exile": 10.7}
## How near it each comes.
const NEAR_S: float = 1.0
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
	CapitalHangar.stocked_on_spawn = false  # each hull is alone here: its hangar stays empty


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
	main.waves_auto_start = false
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


# A hull 4 km ahead of the player, level and at rest.
func _spawn(type: StringName) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 4000.0), Basis.IDENTITY)
		await wait_physics_frames(2)
	return cap


# How far the bow has still to turn about `axis` (World) to `heading`, deg: negative once past it.
func _left_deg(cap: CapitalShip, heading: Vector3, axis: Vector3) -> float:
	var nose: Vector3 = -cap.global_basis.z
	return rad_to_deg(atan2(nose.cross(heading).dot(axis), nose.dot(heading)))


# Flies a turn of `deg` about the World `axis` until the hull is at rest on it: [seconds, degrees past it, the fastest it
# turned, deg/s]. Its helm is told the heading, or with `by_hand` the pilot's stick is held over until it is time to let go.
func _turn(cap: CapitalShip, axis: Vector3, deg: float, by_hand: bool = false) -> Array[float]:
	var heading: Vector3 = (-cap.global_basis.z).rotated(axis, deg_to_rad(deg))
	var stick := Vector3.ZERO
	var slowing: float = 0.0  # deg/s2: what the hull stops its turn with
	if by_hand:
		var about: int = 0 if absf(axis.dot(cap.global_basis.x)) > 0.5 else 1
		stick[about] = FlightModel.AXIS_SIGN[about] * signf(axis.dot(cap.global_basis[about]))
		slowing = rad_to_deg(cap.spec.rcs_torque_max[about] / cap.spec.inertia[about])
	else:
		cap.set_course(heading, main.world.rest_velocity())
	_fast()
	var t0: float = SimClock.now()
	var past: float = 0.0
	var fastest: float = 0.0
	var at_rest_s: float = INF
	while SimClock.now() - t0 < 120.0 and at_rest_s == INF:
		if by_hand:
			var rate: float = rad_to_deg(cap.angular_velocity.length())
			main.debug_rot = stick if _left_deg(cap, heading, axis) > rate * rate / (2.0 * slowing) + 1.0 else Vector3.ZERO
		await get_tree().physics_frame
		var left: float = _left_deg(cap, heading, axis)
		var dps: float = rad_to_deg(cap.angular_velocity.length())
		if SimClock.now() - t0 > 1.0:  # a half turn begins at the seam between -180 and 180
			past = maxf(past, -left)
		fastest = maxf(fastest, dps)
		if absf(left) < ON_DEG and dps < STILL_DPS:
			at_rest_s = SimClock.now() - t0
	main.debug_rot = Vector3.ZERO
	_normal_speed()
	gut.p("%s, %.0f deg about %s%s: at rest after %.1f s, %.2f deg past it, at up to %.1f deg/s" % [cap.type_id, deg,
			axis.round(), " by hand" if by_hand else "", at_rest_s, past, fastest])
	return [at_rest_s, past, fastest]


func test_each_comes_about_in_its_own_time() -> void:
	for type: StringName in HULLS:
		var cap: CapitalShip = await _spawn(type)
		if cap == null:
			return
		# Dead astern, a degree to the right: the way a levelling helm turns a half turn (about its own up, toward its right).
		var turned: Array[float] = await _turn(cap, Vector3.DOWN, 179.0)
		assert_almost_eq(turned[0], HULLS[type], NEAR_S, "%s: half a turn" % type)
		assert_lt(turned[1], ON_DEG, "%s: it stops on its heading, not past it" % type)
		assert_lt(turned[2], cap.spec.rate_max.y * 1.02, "%s: never faster than its helm's rate" % type)
		cap.queue_free()
		await wait_physics_frames(2)


func test_each_pitches_as_it_yaws() -> void:
	for type: StringName in HULLS:
		var took: Array[float] = []
		for axis: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT]:
			var cap: CapitalShip = await _spawn(type)
			if cap == null:
				return
			var turned: Array[float] = await _turn(cap, axis, 60.0)
			assert_lt(turned[1], ON_DEG, "%s about %s: it stops on its heading, not past it" % [type, axis])
			took.append(turned[0])
			cap.queue_free()
			await wait_physics_frames(2)
		var near_s: float = maxf(0.5, 0.08 * took[0])
		assert_almost_eq(took[1], took[0], near_s, "%s: 60 degrees up as quick as aside" % type)
		assert_almost_eq(took[2], took[0], near_s, "%s: and down" % type)


func test_a_pilot_turns_each_as_quickly_and_it_stops_where_it_is_let_go() -> void:
	for type: StringName in HULLS:
		for about: int in 2:  # pitch, yaw
			assert_eq(main.ship_swap.swap_to(type), "", "%s swaps in" % type)
			await _ticks(3)
			var cap: CapitalShip = (main.ship as FlownCapital).capital
			cap.linear_velocity = main.world.rest_velocity()
			var turned: Array[float] = await _turn(cap, cap.global_basis[about], 179.0, true)
			assert_between(turned[0], 0.8 * HULLS[type], HULLS[type] + NEAR_S, "%s: half a turn by hand, axis %d" % [type, about])
			assert_lt(turned[1], ON_DEG, "%s: it stops when the stick is let go, axis %d" % [type, about])
			assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
			await _ticks(2)
