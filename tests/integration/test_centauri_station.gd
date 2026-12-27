extends GutTest
## The civilian station (530 m across) in the real main scene, on its generated asset: unarmed and at rest, shots and rams meet its hull and
## nothing beside it, and a warship on a course through its middle goes round it.

const STATION: StringName = &"centauri_station"
const SECTIONS: int = 8
const SPEED_UP: float = 8.0
const COURSE_MPS: float = 60.0

var main: Main
var _engine: Array = []
var _tier_backup: Variant = null
var _rams: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)
	_rams = {}
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	main.rams.ram_resolved.connect(func(info: HitInfo) -> void:
		for id: int in [info.target_id, info.shooter_id]:
			_rams[id] = int(_rams.get(id, 0)) + 1)


func after_each() -> void:
	_speed(1.0)
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _speed(times: float) -> void:
	Engine.physics_ticks_per_second = _engine[0] if times == 1.0 else roundi(60.0 * times)
	Engine.time_scale = _engine[1] if times == 1.0 else times
	Engine.max_physics_steps_per_frame = _engine[2] if times == 1.0 else maxi(_engine[2], roundi(times))


func _put(type: StringName, faction: StringName, at: Vector3, bow: Vector3, speed: float) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var ship: CapitalShip = CapitalShip.create(type, faction, String(type), rest + bow * speed)
	assert_not_null(ship, "%s is generated (scripts/gen_assets.sh)" % type)
	if ship != null:
		main.world.spawn(ship, main.world.to_universe(at), Basis.looking_at(bow, Vector3.UP))
		ship.set_course(bow, rest + bow * speed)
	return ship


func _ahead(m: float) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * m


# What a straight line meets first, between two points in the station's own frame.
func _meets(station: CapitalShip, from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(station.to_global(from), station.to_global(to), 0xFFFFFFFF)
	return station.get_world_3d().direct_space_state.intersect_ray(query).get("collider") == station


func test_the_console_puts_it_at_rest_unarmed_and_it_stays() -> void:
	main.ship.linear_velocity = main.world.rest_velocity() - main.ship.global_basis.z * 40.0
	var said: Array = DebugConsole.registry.execute("capital spawn centauri_station 1500")
	assert_true(said[0].ok, str(said[0].text) if &"text" in said[0] else "")
	var station: CapitalShip = get_tree().get_nodes_in_group(CapitalShip.GROUP).filter(func(n: Node) -> bool: return (n as CapitalShip).type_id == STATION)[0]
	assert_true(station.civilian)
	assert_eq(station.damage.sections.size(), SECTIONS)
	assert_eq(station.damage.mounts.size(), 0, "no guns")
	_speed(SPEED_UP)
	await wait_physics_frames(1200)
	_speed(1.0)
	assert_lt((station.linear_velocity - main.world.rest_velocity()).length(), 0.5, "it does not drift with the player")
	assert_lt(station.angular_velocity.length(), 0.001)


func test_a_line_meets_its_hull_and_nothing_beside_it() -> void:
	var station: CapitalShip = _put(STATION, &"centauri", _ahead(2500.0), Vector3.FORWARD, 0.0)
	if station == null:
		return
	await wait_physics_frames(3)
	assert_true(_meets(station, Vector3(0, 0, -800), Vector3(0, 0, 800)), "the belt's middle")
	assert_true(_meets(station, Vector3(150, 80, -800), Vector3(150, 80, 800)), "an upper plate")
	assert_true(_meets(station, Vector3(150, -80, -800), Vector3(150, -80, 800)), "a lower plate")
	for beside: Vector3 in [Vector3(230, 150, 0), Vector3(-230, 150, 0), Vector3(230, -150, 0), Vector3(60, 330, 0), Vector3(-60, -330, 0), Vector3(290, 0, 0)]:
		assert_false(_meets(station, beside - Vector3(0, 0, 800), beside + Vector3(0, 0, 800)), "open space at %s" % beside)


func test_a_ship_that_flies_into_it_rams_it() -> void:
	var station: CapitalShip = _put(STATION, &"centauri", _ahead(1200.0), -main.ship.global_basis.z, 0.0)
	if station == null:
		return
	main.ship.linear_velocity = main.world.rest_velocity() - main.ship.global_basis.z * 150.0
	for i: int in 900:
		await get_tree().physics_frame
		if _rams.has(station.get_instance_id()):
			break
	assert_true(_rams.has(station.get_instance_id()), "the ram lands on the station")


func test_a_warship_on_a_course_through_its_middle_goes_round_it() -> void:
	# On the player's far side from Babylon 5, along a course square to the line there.
	var found: Array[Node] = get_tree().root.find_children("*", "Station", true, false)
	var away: Vector3 = -main.ship.global_basis.z if found.is_empty() else (found[0] as Node3D).global_position.direction_to(main.ship.global_position)
	var middle: Vector3 = main.ship.global_position + away * 6000.0
	var course: Vector3 = away.cross(Vector3.UP).normalized()
	var station: CapitalShip = _put(STATION, &"centauri", middle, Vector3.FORWARD, 0.0)
	var nova: CapitalShip = _put(&"ea_nova", Factions.EARTH_ALLIANCE, middle - course * 3000.0, course, COURSE_MPS)
	if station == null or nova == null:
		return
	var detoured: bool = false
	var nearest: float = INF
	_speed(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 200.0 and (nova.global_position - station.global_position).dot(course) < 1500.0:
		await get_tree().physics_frame
		detoured = detoured or bool(nova.helm_state().get("detour", false))
		nearest = minf(nearest, nova.global_position.distance_to(station.global_position))
	_speed(1.0)
	gut.p("the Nova came within %.0f m of its middle" % nearest)
	assert_true(detoured, "it steers round it")
	assert_false(_rams.has(station.get_instance_id()), "and touches nothing")
	assert_gt((nova.global_position - station.global_position).dot(course), 1400.0, "it is past it")
