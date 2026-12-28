extends GutTest
## Every built capital's handling, flown: a half turn from rest to rest, its mains' push and its side thrusters', all as its row
## in `data/capitals/handling.json` says. The helm is told a heading or a speed and the hull is timed: a half turn at its row's
## top rate and build-up. The longer the hull, the longer it takes to swing on and to steady. All fly at once, far apart and high over
## the station and its traffic. The freighters the table lists fly on their pilot's sticks. A `stationary` hull is left out.

const TABLE: String = "res://data/capitals/handling.json"
const SPEED_UP: float = 8.0
## At rest on the heading: the bow within this of it, deg, turning slower than `STILL_DPS`, deg/s.
const ON_DEG: float = 2.0
const STILL_DPS: float = 0.2
## A half turn ends within this long, s; every ship's must.
const TURN_MOST_S: float = 45.0
## A helm's half turn against the least its rate and build-up allow: a little longer, for it steadies on the heading.
const TURN_OVER: float = 1.08
const TURN_OVER_NEAR: float = 0.07
## The way to turn: a degree to the right of dead astern, the way a levelling helm takes a half turn.
const TURN_DEG: float = -179.0
## The push is read between these, s: the drive spun up, and well before the speed told is near.
const PUSH_FROM_S: float = 3.0
const PUSH_TO_S: float = 10.0
const FAR_MPS: float = 600.0
## The hulls stand in rows this wide, all within the radius where a ship flies in full, m.
const COLUMNS: int = 6
const APART_M: float = 6000.0
const NEAR_M: float = 30000.0
## A stop is told from this speed (`approach_mps`), m/s, and is done below `STOPPED_MPS` with the bow back on the course it had.
const STOP_FROM_MPS: float = 80.0
const STOPPED_MPS: float = 3.0
const STOP_MOST_S: float = 100.0

var main: Main
var ships: Array[CapitalShip] = []
var _rows: Dictionary = {}
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null
var _stocked_backup: bool = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	_stocked_backup = CapitalHangar.stocked_on_spawn
	CapitalHangar.stocked_on_spawn = false
	Settings.set_value(&"tier_radius_m", NEAR_M)
	_rows = (JSON.parse_string(FileAccess.get_file_as_string(TABLE)) as Dictionary)["ships"]
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	ships.clear()
	for id: String in _rows:
		if not ShipCatalog.is_capital(StringName(id)) or ShipCatalog.stays_put(StringName(id)):
			continue  # not built yet, or it stays where it is put and takes no course
		var i: int = ships.size()
		var cap: CapitalShip = CapitalShip.create(StringName(id), Factions.EARTH_ALLIANCE, "Test %d" % i, main.world.rest_velocity())
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % id)
		if cap != null:
			var at := Vector3(APART_M * (i % COLUMNS - (COLUMNS - 1) / 2.0), 9000.0 + 3000.0 * floorf(i / float(COLUMNS)), 0.0)
			assert_lt(at.length(), NEAR_M - 1000.0, "%s flies in full" % id)
			main.world.spawn(cap, main.world.to_universe(main.ship.global_position + at), Basis.IDENTITY)
			ships.append(cap)
	await wait_physics_frames(3)
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	CapitalHangar.stocked_on_spawn = _stocked_backup
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false


func test_every_built_capital_has_a_row_and_the_nozzles_it_says() -> void:
	for id: StringName in ShipCatalog.data().finalized_ids():
		if ShipCatalog.is_capital(id):
			assert_true(_rows.has(String(id)), "%s has a row in %s" % [id, TABLE])
	for cap: CapitalShip in ships:
		assert_eq(CapitalPropulsion.main_count(cap.layout), int((_rows[String(cap.type_id)] as Dictionary)["nozzles"]),
				"%s: its main nozzles" % cap.type_id)


func test_the_white_star_handles_as_the_starfury() -> void:
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_aurora")
	var star: ShipSpec = ShipCatalog.hull_spec(&"isa_whitestar")
	for axis: int in 3:
		assert_almost_eq(star.rate_max[axis], fury.rate_max[axis], 0.01, "top turn rate on axis %d" % axis)
		var ratio: float = (star.rcs_torque_max[axis] / star.inertia[axis]) / (fury.rcs_torque_max[axis] / fury.inertia[axis])
		assert_almost_eq(ratio, 1.0, 0.01, "turn build-up on axis %d" % axis)
	var wing: Ship = Ship.create(fury, main.world)
	main.world.spawn(wing, main.world.to_universe(main.ship.global_position + Vector3(0.0, 6000.0, 0.0)))
	var row: Dictionary = _rows["isa_whitestar"]
	var ahead := FlightCommand.new()
	ahead.main_left = 1.0
	ahead.main_right = 1.0
	var aside := FlightCommand.new()
	aside.strafe = Vector2(1.0, 0.0)
	for leg: Array in [[ahead, Vector3.FORWARD, "ahead_mps2"], [aside, Vector3.RIGHT, "side_mps2"]]:
		wing.linear_velocity = main.world.rest_velocity()
		wing.set_flight_command(leg[0])
		await get_tree().physics_frame
		var t0: float = SimClock.now()
		var v0: float = wing.linear_velocity.dot(leg[1])
		while SimClock.now() - t0 < 3.0:
			await get_tree().physics_frame
		var push: float = (wing.linear_velocity.dot(leg[1]) - v0) / (SimClock.now() - t0)
		gut.p("Starfury: %.2f m/s2 (%s)" % [push, leg[2]])
		assert_almost_eq(float(row[leg[2]]), push, 0.05 * push, "%s: as the Starfury flies" % leg[2])


## The two freighters in the table: the Panama handles as the raider carrier, the Skylark 15 % better.
func test_the_freighters_turn_and_push_as_their_rows_say(p: Array = use_parameters([[&"ea_panama", 1.0, 4.0], [&"skylark_transport", 1.15, 5.0]])) -> void:
	var base: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(TABLE)) as Dictionary)["baseline"]
	var row: Dictionary = _rows.get(String(p[0]), {})
	assert_eq([row.get("share"), row.get("ahead_mps2")], [p[1], p[2]], "%s has its row" % p[0])
	var ship: Ship = Ship.create(ShipCatalog.spec_for(p[0]), main.world)
	main.world.spawn(ship, main.world.to_universe(main.ship.global_position + Vector3(0.0, 6000.0, 0.0)))
	await wait_physics_frames(2)
	var ahead := FlightCommand.new()
	ahead.main_left = 1.0
	ahead.main_right = 1.0
	var aside := FlightCommand.new()
	aside.strafe = Vector2(1.0, 0.0)
	for leg: Array in [[ahead, Vector3.FORWARD, p[2]], [aside, Vector3.RIGHT, float(base["side_mps2"]) * p[1]]]:
		ship.linear_velocity = main.world.rest_velocity()
		ship.set_flight_command(leg[0])
		await wait_physics_frames(2)
		var t0: float = SimClock.now()
		var v0: float = ship.linear_velocity.dot(leg[1])
		while SimClock.now() - t0 < 3.0:
			await get_tree().physics_frame
		var push: float = (ship.linear_velocity.dot(leg[1]) - v0) / (SimClock.now() - t0)
		gut.p("%s: %.2f m/s2 along %s" % [p[0], push, leg[1]])
		assert_almost_eq(push, float(leg[2]), 0.05 * leg[2], "%s: its push along %s" % [p[0], leg[1]])
	for axis: int in 3:
		var turn := FlightCommand.new()
		turn.rot[axis] = 1.0
		ship.angular_velocity = Vector3.ZERO
		ship.set_flight_command(turn)
		var t0: float = SimClock.now()
		var early: float = 0.0
		while SimClock.now() - t0 < 6.0:
			await get_tree().physics_frame
			if early == 0.0 and SimClock.now() - t0 >= 0.2:
				early = rad_to_deg(ship.angular_velocity.length()) / (SimClock.now() - t0)
		var rate: float = rad_to_deg(ship.angular_velocity.length())
		gut.p("%s: axis %d, %.1f deg/s2 at first, %.1f deg/s in the end" % [p[0], axis, early, rate])
		assert_almost_eq(rate, float(base["rate_dps"][axis]) * p[1], 0.05 * rate + 0.05, "%s: its top turn rate on axis %d" % [p[0], axis])
		assert_almost_eq(early, float(base["turn_dps2"][axis]) * p[1], 0.15 * early + 0.05, "%s: its turn build-up on axis %d" % [p[0], axis])


## The hulls that handle by their size: a longer one is slower to its full turn rate and slower to stop from it, on every axis.
func test_the_longer_a_hull_the_longer_it_takes_to_swing_on() -> void:
	var sized: Array = _rows.keys().filter(func(id: String) -> bool: return (_rows[id] as Dictionary).has("length_m"))
	sized.sort_custom(func(a: String, b: String) -> bool: return float(_rows[a]["length_m"]) < float(_rows[b]["length_m"]))
	assert_gt(sized.size(), 15, "most capitals go by their length")
	var before := Vector3.ZERO
	for id: String in sized:
		var spec: ShipSpec = ShipCatalog.hull_spec(StringName(id))
		var swing := Vector3.ZERO  # s
		for axis: int in 3:
			swing[axis] = spec.rate_max[axis] / rad_to_deg(spec.rcs_torque_max[axis] / spec.inertia[axis])
			assert_gt(swing[axis], before[axis] - 0.01, "%s: no quicker to its full rate than a shorter hull, axis %d" % [id, axis])
		before = swing


func test_each_comes_about_as_its_row_says_and_stops_on_its_heading() -> void:
	var heading: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(TURN_DEG))
	for cap: CapitalShip in ships:
		cap.set_course(heading, main.world.rest_velocity())
	var t0: float = SimClock.now()
	var took: Dictionary[StringName, float] = {}
	var past: Dictionary[StringName, float] = {}
	var fastest: Dictionary[StringName, float] = {}
	while SimClock.now() - t0 < TURN_MOST_S:
		await get_tree().physics_frame
		for cap: CapitalShip in ships:
			var nose: Vector3 = -cap.global_basis.z
			var left: float = -rad_to_deg(atan2(nose.cross(heading).dot(Vector3.UP), nose.dot(heading)))
			var turning: float = rad_to_deg(cap.angular_velocity.length())
			past[cap.type_id] = maxf(past.get(cap.type_id, 0.0), -left)
			fastest[cap.type_id] = maxf(fastest.get(cap.type_id, 0.0), turning)
			if not took.has(cap.type_id) and absf(left) < ON_DEG and turning < STILL_DPS:
				took[cap.type_id] = SimClock.now() - t0
	for cap: CapitalShip in ships:
		var id: StringName = cap.type_id
		assert_true(took.has(id), "%s comes to rest on its heading within %.0f s" % [id, TURN_MOST_S])
		assert_lt(past[id], ON_DEG, "%s stops on its heading, not past it (%.2f deg)" % [id, past[id]])
		assert_lt(fastest[id], cap.spec.rate_max.y * 1.02, "%s: never faster than its helm's rate" % id)
		gut.p("%s: half turn in %.1f s, %.2f deg past, at up to %.1f deg/s" % [id, took.get(id, INF), past[id], fastest[id]])
		var build_up: float = rad_to_deg(cap.spec.rcs_torque_max.y / cap.spec.inertia.y)
		var least: float = 180.0 / cap.spec.rate_max.y + cap.spec.rate_max.y / build_up
		assert_almost_eq(took.get(id, INF) / least, TURN_OVER, TURN_OVER_NEAR, "%s: the half turn its rate and build-up give" % id)


func test_each_pushes_ahead_and_aside_as_its_row_says() -> void:
	var base: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(TABLE)) as Dictionary)["baseline"]
	var rest: Vector3 = main.world.rest_velocity()
	for way: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]:
		for cap: CapitalShip in ships:
			cap.linear_velocity = rest
			cap.set_course(Vector3.FORWARD, rest + way * FAR_MPS)
		var t0: float = SimClock.now()
		var from: Dictionary[StringName, Vector2] = {}
		var last: Dictionary[StringName, Vector2] = {}
		while SimClock.now() - t0 < PUSH_TO_S:
			await get_tree().physics_frame
			for cap: CapitalShip in ships:
				last[cap.type_id] = Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(way))
				if last[cap.type_id].x <= PUSH_FROM_S:
					from[cap.type_id] = last[cap.type_id]
		for cap: CapitalShip in ships:
			var row: Dictionary = _rows[String(cap.type_id)]
			var wanted: float = float(row["ahead_mps2"]) if way == Vector3.FORWARD \
					else float(row.get("side_mps2", float(base["side_mps2"]) * float(row.get("share", 1.0))))
			var run: Vector2 = last[cap.type_id] - from[cap.type_id]
			gut.p("%s: %.2f m/s2 along %s" % [cap.type_id, run.y / run.x, way])
			assert_almost_eq(run.y / run.x, wanted, 0.05 * wanted, "%s: %.2f m/s2 along %s" % [cap.type_id, run.y / run.x, way])


func test_each_stops_from_its_captains_pace_with_its_bow_back_on_its_course() -> void:
	var rest: Vector3 = main.world.rest_velocity()
	for cap: CapitalShip in ships:
		cap.linear_velocity = rest + Vector3.FORWARD * STOP_FROM_MPS
		cap.set_course(Vector3.FORWARD, rest)
	var t0: float = SimClock.now()
	var took: Dictionary[StringName, float] = {}
	var back: Dictionary[StringName, float] = {}
	while SimClock.now() - t0 < STOP_MOST_S and took.size() < ships.size():
		await get_tree().physics_frame
		for cap: CapitalShip in ships:
			var ahead: float = (cap.linear_velocity - rest).dot(Vector3.FORWARD)
			back[cap.type_id] = maxf(back.get(cap.type_id, 0.0), -ahead)
			if not took.has(cap.type_id) and (cap.linear_velocity - rest).length() < STOPPED_MPS and (-cap.global_basis.z).z < -0.999:
				took[cap.type_id] = SimClock.now() - t0
	for cap: CapitalShip in ships:
		gut.p("%s: stopped from %.0f m/s in %.1f s (%s)" % [cap.type_id, STOP_FROM_MPS, took.get(cap.type_id, INF),
				"bow held" if CapitalPropulsion.has_retros(cap.spec) else "turned about"])
		assert_true(took.has(cap.type_id), "%s stops within %.0f s, its bow on its course again" % [cap.type_id, STOP_MOST_S])
		assert_lt(back[cap.type_id], STOPPED_MPS, "%s: it does not fall back past its stop" % cap.type_id)
