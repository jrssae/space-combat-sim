extends GutTest
## The stations of the capital framework on the radar: one longer than the Io transfer station is drawn by its hull and is as far off as
## its nearest skin, turning sections included, as Babylon 5 is; a smaller one keeps its mark.

const SHOWN: Array[StringName] = [&"centauri_station", &"narn_jastat", &"narn_jadul"]
const MARKED: Array[StringName] = [&"io_transfer_station", &"ea_aegis"]
const OFF_M: Vector3 = Vector3(0.0, 0.0, -40000.0)

var main: Main
var eye: Node3D


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	eye = Node3D.new()
	main.world.add_child(eye)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _spawn(type: StringName) -> CapitalShip:
	var post: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), String(type), main.world.rest_velocity())
	assert_not_null(post, "%s is generated (scripts/gen_assets.sh)" % type)
	if post != null:
		main.world.spawn(post, main.world.to_universe(main.ship.global_position + OFF_M), Basis.IDENTITY)
		await wait_physics_frames(3)
	return post


func _plot() -> RadarPlot:
	return RadarModel.plot(RadarContacts.gather(get_tree(), eye, 25000.0), 0, eye.global_position, eye.global_basis, Factions.EARTH_ALLIANCE)


# The drawn hull of the contact at `k`, as a box on the unit radar.
func _box(plot: RadarPlot, k: int) -> Rect2:
	for outline: Dictionary in plot.outlines:
		if int(outline["index"]) == k:
			var points: PackedVector2Array = outline["points"]
			var box := Rect2(points[0], Vector2.ZERO)
			for p: Vector2 in points:
				box = box.expand(p)
			return box
	return Rect2()


func test_a_large_station_is_drawn_by_its_hull_and_grows_as_it_nears(type: StringName = use_parameters(SHOWN)) -> void:
	var post: CapitalShip = await _spawn(type)
	if post == null:
		return
	var id: int = post.targetable.get_instance_id()
	assert_between(int(post.mooring.radar_hull.block_count()), 3, 400, "%s: few enough blocks for every frame" % type)
	var size_m: float = post.outline().get_longest_axis_size()
	var last: float = 0.0
	for gap_m: float in [15000.0, 5000.0, 1500.0]:
		eye.global_position = post.global_position + Vector3(size_m + gap_m, 0.0, 0.0)
		eye.global_position += Vector3.RIGHT * (gap_m - post.mooring.nearest_hull(eye.global_position).distance_to(eye.global_position))
		eye.global_basis = Basis.looking_at(Vector3.LEFT)
		var plot: RadarPlot = _plot()
		var k: int = plot.ids.find(id)
		assert_gt(k, -1, "%s is a contact" % type)
		var near: float = post.mooring.nearest_hull(eye.global_position).distance_to(eye.global_position)
		assert_almost_eq(plot.ranges[k], near, 1.0, "%s: its range is to its nearest skin" % type)
		assert_lt(near, eye.global_position.distance_to(post.global_position), "%s: nearer than its middle" % type)
		var width: float = _box(plot, k).size.length()
		assert_gt(width, last, "%s: larger from %.0f m" % [type, gap_m])
		last = width
		var info: TargetInfo = TargetScan.live_info(get_tree(), id)
		assert_almost_eq(info.range_from(eye.global_position), near, 1.0, "%s: every readout gives that distance" % type)
		assert_eq(Targetable.near_point_of(id, eye.global_position, Vector3.ONE), post.mooring.nearest_hull(eye.global_position))
	for rotor: CapitalRotor in post.rotors:
		var at: Vector3 = rotor.to_global(Vector3.ZERO)
		assert_lt(post.mooring.nearest_hull(at).distance_to(at), maxf(rotor.reach_m, 1.0), "%s: its turning section is part of it" % type)


func test_a_small_station_keeps_its_mark(type: StringName = use_parameters(MARKED)) -> void:
	var post: CapitalShip = await _spawn(type)
	if post == null:
		return
	assert_null(Targetable.shown_mooring(post.targetable), "%s is no larger than the Io transfer station" % type)
	eye.global_position = post.global_position + Vector3(3000.0, 0.0, 0.0)
	var plot: RadarPlot = _plot()
	var k: int = plot.ids.find(post.targetable.get_instance_id())
	assert_gt(k, -1, "%s is a contact" % type)
	assert_eq(_box(plot, k), Rect2(), "%s: no hull drawn" % type)
	assert_almost_eq(plot.ranges[k], 3000.0, 5.0, "%s: measured to its middle" % type)
