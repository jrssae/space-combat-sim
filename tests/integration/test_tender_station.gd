extends TestSteps
## The construction tender's welder on the real Babylon 5: it mends the turrets and sections of the part that stands still at the data's
## pace, never anything on the turning drum, nothing lost, and the station's own bots leave the part to it.

var main: Main = null
var source: FakeInputSource = null
var welder: TenderWelder = null
var station: Station = null
var tool: Vector3 = Vector3.ZERO


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.player_ship = &"ea_construction_tender"
	add_child_autofree(main)
	await _ticks(3)
	welder = main.services.welder
	station = main.far_props.station
	tool = WeldWork.tool_of(&"ea_construction_tender")


func after_each() -> void:
	get_tree().paused = false
	Factions.reset()


# The tender with its tool `gap_m` off the hull nearest to `at` in the frame of the station's `body`, coming from `out` of it.
func _put_tool(at: Vector3, out: Vector3, gap_m: float, body: Node3D = station) -> void:
	var from: Vector3 = body.global_transform * (at + out)
	var found: WeldWork = WeldWork.nearest_on(station, from)
	var on_hull: Vector3 = found.piece.global_transform * found.point
	var away: Vector3 = (from - on_hull).normalized()
	var basis := Basis.looking_at(-away, Vector3.UP if absf(away.y) < 0.9 else Vector3.BACK)
	main.ship.reset_to(Transform3D(basis, on_hull + away * gap_m - basis * tool))
	main.ship.linear_velocity = main.world.rest_velocity()
	main.camera_rig.reset_physics_interpolation()


func _section(section_name: String) -> int:
	return station.sections.index_of(section_name)


func _mount(mount_name: String) -> int:
	return station.damage.mounts.index_of(mount_name)


# The way mount `m` faces, off the hull.
func _out_of(m: int) -> Vector3:
	return station.bots.crew.areas.target(station.sections.count() + m)["out"]


func test_every_mount_can_be_reached_with_the_tool() -> void:
	var mounts: GridMountHealth = station.damage.mounts
	for i: int in mounts.count():
		station.grid.damage_mount(i, 10.0)
	for i: int in mounts.count():
		var found: WeldWork = WeldWork.nearest_on(station, station.global_transform * (mounts.positions[i] + _out_of(i) * 25.0))
		assert_eq(found.area, station.sections.count() + i, "%s: %.1f m off the skin, that %.1f m off the mount" % [mounts.names[i],
				found.distance_m, found.point.distance_to(mounts.positions[i])])


func test_every_mount_and_six_sections_stand_still() -> void:
	var still := PackedStringArray()
	for i: int in station.sections.count():
		station.damage_section(i, 100.0)
	for i: int in station.damage.mounts.count():
		station.grid.damage_mount(i, 10.0)
	for area: int in StationMend.hurt_areas(station):
		still.append(StationMend.name_of(station, area))
	assert_eq(", ".join(still.slice(0, 6)), "command, spine, cargo, vanes, hub, reactor")
	assert_eq(still.size(), 6 + station.damage.mounts.count(), "every mount too: %s" % ", ".join(still.slice(6)))


func test_a_turret_is_mended_at_the_datas_pace_and_its_section_after_it() -> void:
	var m: int = _mount("S1-Ts")
	var mounts: GridMountHealth = station.damage.mounts
	station.grid.damage_mount(m, 150.0)
	_put_tool(mounts.positions[m], _out_of(m) * 25.0, 3.0)
	await _ticks(15)
	assert_eq(welder.work.section, "TURRET S1-Ts")
	assert_eq(main._build_hud_input().prompt_line, "HOLD %s: WELD" % main.services.control_name(InputAdapter.FIRE))
	var before: float = mounts.health[m]
	source.hold(InputAdapter.FIRE)
	await _ticks(120)
	assert_almost_eq(mounts.health[m] - before, mounts.max_health[m] * 2.0 / WeldWork.rule("mount_s"), mounts.max_health[m] * 0.01)
	assert_eq(welder.state_text(), "mending")
	assert_string_contains(main._build_hud_input().tool_text, "WELDING  TURRET S1-TS")
	assert_true(station.bots.crew.areas.is_tenders(welder.work.area), "the bots leave it to the tender")


func test_the_reactor_and_the_hull_with_it() -> void:
	var r: int = _section("reactor")
	station.damage_section(r, 2000.0)
	assert_eq(station.damage.hull_hp, station.damage.hull_max - 1000.0)
	_put_tool((station.sections.sections[r]["aabb"] as AABB).get_center(), Vector3(4000.0, 0.0, 0.0), 3.0)
	await _ticks(15)
	assert_eq(welder.work.section, "reactor")
	var need: TenderWelder.Need = welder.needs[0]
	assert_eq([need.body, need.open, need.life.part], [station, true, "reactor"])
	assert_eq(need.sections.map(func(s: Array) -> String: return s[0]), ["reactor"], "the part has a bar with its name")
	source.hold(InputAdapter.FIRE)
	var before: float = station.sections.health[r]
	await _ticks(120)
	var gained: float = station.sections.health[r] - before
	assert_almost_eq(gained, station.sections.max_health[r] * 2.0 / WeldWork.rule("section_s"), 1.0)
	assert_almost_eq(station.damage.hull_hp, station.damage.hull_max - 1000.0 + gained * 0.5, 1.0, "the hull half, as the hits took")
	assert_almost_eq(station.hull.hp, station.damage.hull_hp, 1e-3)


func test_a_lost_part_waits_for_the_stations_own_bots() -> void:
	var c: int = _section("cargo")
	station.damage_section(c, 1.0e4)
	assert_true(station.sections.is_lost(c))
	station.bots.held_in = true
	_put_tool((station.sections.sections[c]["aabb"] as AABB).get_center(), Vector3(0.0, 600.0, 0.0), 3.0)
	source.hold(InputAdapter.FIRE)
	await _ticks(60)
	assert_eq(welder.work.section, "cargo")
	assert_eq(station.sections.health[c], 0.0)
	station.repair_section(c, 5.0)
	await _ticks(30)
	assert_gt(station.sections.health[c], 5.0, "back by a bot's work, it can be welded")


func test_the_drum_is_never_mended() -> void:
	var g: int = _section("forward_drum")
	var r: int = _section("reactor")
	station.damage_section(g, 2000.0)
	station.set_spinning(false)
	_put_tool((station.sections.sections[g]["aabb"] as AABB).get_center(), Vector3(1500.0, 0.0, 0.0), 2.0, station.drum_body)
	source.hold(InputAdapter.FIRE)
	await _ticks(30)
	assert_true(welder.work.is_turning())
	assert_true(welder.in_reach())
	assert_eq(station.sections.health[g], station.sections.max_health[g] - 2000.0)
	assert_eq([welder.needs[0].open, welder.needs[0].sections], [false, []], "its bar is gray")
	assert_eq(main._build_hud_input().prompt_line, "NOTHING TO WELD ON THE STATION")
	station.damage_section(r, 100.0)
	await _ticks(15)
	assert_eq(main._build_hud_input().prompt_line, "THE DRUM TURNS, GO TO A MARKED PART")


func test_a_whole_station_has_no_bar() -> void:
	await _ticks(15)
	assert_eq(welder.needs.size(), 0, "whole, it has no bar")
