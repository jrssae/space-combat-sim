extends TestSteps
## Babylon 5 on the radar, on the real station in free flight: its contact stands on the point of the hull nearest to the ship, not on
## its middle 10 km further in; its hull is drawn round that, its near edge as far out as the hull is, along the station's own line, and
## larger the nearer the ship; only a station is drawn so.

const GAPS_M: Array[float] = [20000.0, 10000.0, 5000.0, 2000.0, 500.0]

var main: Main
var station: Station
var eye: Node3D


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	station = main.far_props.station
	eye = Node3D.new()
	main.world.add_child(eye)


# The radar of a ship `gap_m` off the hull, out along `way` (the station's frame) from the point `along_m` up its axis, its nose on it.
func _plot(way: Vector3, along_m: float, gap_m: float) -> RadarPlot:
	var out: Vector3 = station.global_basis * way
	var from: Vector3 = station.global_transform * Vector3(0.0, 0.0, along_m)
	var query := PhysicsRayQueryParameters3D.create(from + out * 40000.0, from, CollisionLayers.layer_of(Station.COLLISION_KIND))
	var hit: Dictionary = main.world.get_world_3d().direct_space_state.intersect_ray(query)
	assert_false(hit.is_empty(), "the hull lies there")
	eye.global_position = (hit["position"] as Vector3) + out * gap_m
	for _i: int in 12:  # another part may stand farther out than the one straight in: on until the nearest is as far off
		var near: Vector3 = station.surfaces.radar_hull.nearest(station.radar_places(), eye.global_position)
		eye.global_position += out * (gap_m - near.distance_to(eye.global_position))
	eye.global_basis = Basis.looking_at(-out, station.global_basis.y)
	return RadarModel.plot(_contacts(), 0, eye.global_position, eye.global_basis, Factions.EARTH_ALLIANCE)


func _contacts() -> RadarContacts:
	return RadarContacts.gather(get_tree(), eye, 25000.0)


func _index(plot: RadarPlot) -> int:
	return plot.ids.find(station.targetable.get_instance_id())


# How far off a thing level with the ship is, on the radar's scale, that the tilted display puts at `p`.
func _level(p: Vector2) -> float:
	var a: float = RadarModel.PERSPECTIVE * sin(RadarModel.TILT_RAD)
	var y: float = (1.0 - sqrt(1.0 + 4.0 * a * p.y / cos(RadarModel.TILT_RAD))) / (2.0 * a)
	return Vector2(p.x / (1.0 - a * y), y).length()


# How far off the outline's nearest edge is, on the radar's scale.
func _near_edge(plot: RadarPlot) -> float:
	var best: float = INF
	var from: int = 0
	var points: PackedVector2Array = plot.outlines[0]["points"]
	for n: int in plot.outlines[0]["counts"] as PackedInt32Array:
		for i: int in n:
			for step: int in 11:
				best = minf(best, _level(points[from + i].lerp(points[from + (i + 1) % n], step / 10.0)))
		from += n
	return best


# The display's scale: linear to 5 km, then logarithmic to its rim.
func _radius(range_m: float) -> float:
	if range_m <= RadarModel.LINEAR_RANGE_M:
		return RadarModel.LINEAR_RADIUS * range_m / RadarModel.LINEAR_RANGE_M
	return lerpf(RadarModel.LINEAR_RADIUS, 1.0, log(range_m / RadarModel.LINEAR_RANGE_M) / log(RadarModel.MAX_RANGE_M / RadarModel.LINEAR_RANGE_M))


func _box(plot: RadarPlot) -> Rect2:
	var points: PackedVector2Array = plot.outlines[0]["points"]
	var box := Rect2(points[0], Vector2.ZERO)
	for p: Vector2 in points:
		box = box.expand(p)
	return box


func test_the_mark_and_the_hulls_edge_are_as_far_off_as_the_hull() -> void:
	for side: Array in [["the side", Vector3.RIGHT, 0.0], ["an end", Vector3.FORWARD, 0.0]]:
		var last_area: float = 0.0
		for gap_m: float in GAPS_M:
			var plot: RadarPlot = _plot(side[1], side[2], gap_m)
			var k: int = _index(plot)
			var what: String = "%.1f km from %s" % [gap_m / 1000.0, side[0]]
			assert_between(plot.ranges[k], gap_m * 0.98, gap_m * 1.02, "%s: the contact's range" % what)
			assert_eq(plot.outlines.size(), 1, "one hull drawn")
			assert_almost_eq(_near_edge(plot), _radius(plot.ranges[k]), 0.025 if gap_m > 500.0 else 0.002, "%s: the hull's near edge" % what)
			assert_gt(_box(plot).size.x, 0.6 if side[0] == "the side" else 0.05, "%s: its width shows" % what)
			var area: float = _box(plot).get_area()
			assert_gt(area, last_area * 0.97, "%s: no smaller than from farther off" % what)
			last_area = area
			assert_almost_eq(RadarModel.mark_scale(plot, k, 100.0, 4.0) * RadarMarks.STATION_HALF_WIDTH, 4.0, 1e-4, "the mark itself stays small")


func test_the_hull_lies_as_the_station_lies_and_turns_with_the_ship() -> void:
	var axis: Vector3 = station.global_basis.z
	var plot: RadarPlot = _plot(Vector3.RIGHT, 0.0, 10000.0)
	assert_eq(plot.outlines.size(), 1)
	eye.global_basis = Basis.looking_at(axis, station.global_basis.y)
	var along: Vector2 = _box(RadarModel.plot(_contacts(), 0, eye.global_position, eye.global_basis, &"")).size
	eye.global_basis = Basis.looking_at(-station.global_basis.x, station.global_basis.y)
	var across: Vector2 = _box(RadarModel.plot(_contacts(), 0, eye.global_position, eye.global_basis, &"")).size
	assert_gt(along.y, 1.5 * along.x, "flown along it, its length runs up the radar: %s" % along)
	assert_gt(across.x, 1.5 * across.y, "flown at its side, it lies across: %s" % across)


func test_past_the_sensors_it_is_a_hollow_mark_and_ships_have_no_hull() -> void:
	eye.global_position = station.global_position + station.global_basis.x * 60000.0
	var plot: RadarPlot = RadarModel.plot(_contacts(), 0, eye.global_position, eye.global_basis, &"")
	assert_eq([plot.rims[_index(plot)], plot.outlines.size()], [1, 0])
	var contacts: RadarContacts = _contacts()
	assert_eq(contacts.hulls.keys(), [station.targetable.get_instance_id()], "stations only")
	assert_between(int(station.surfaces.radar_hull.block_count()), 5, 400, "few enough blocks for every frame")


## The reference line, the target's box, the menu's ring, list and preview, the waypoint and an objective all give the radar's distance.
func test_every_distance_to_the_station_is_to_its_nearest_hull() -> void:
	var out: Vector3 = station.global_basis.x
	var id: int = station.targetable.get_instance_id()
	for gap_m: float in [12000.0, 3000.0]:
		_plot(Vector3.RIGHT, 4000.0, gap_m)
		main.ship.reset_to(Transform3D(Basis.looking_at(-out, station.global_basis.y), eye.global_position))
		main.ship.linear_velocity = main.world.rest_velocity() - 50.0 * out
		await _ticks(2)
		assert_true(main.ship.targeting.select_id(id))
		var own: Vector3 = main.ship.global_position
		var wanted: float = own.distance_to(station.surfaces.radar_hull.nearest(station.radar_places(), own))
		assert_between(wanted, gap_m - 10.0, gap_m + 10.0)
		assert_gt(own.distance_to(station.global_position), wanted + 1000.0, "its middle is far inside")
		main.target_menu.waypoint.set_pick("BABYLON 5", id, null)
		var input: HudInput = main._build_hud_input()
		main.target_menu.fill_hud_input(input)
		var f: HudFrame = HudLayout.compute(input)
		var read: Dictionary[String, float] = {"radar": f.radar_plot.ranges[f.radar_plot.ids.find(id)], "reference": f.reference_range_m, "target": f.target_range_m}
		input.selected_id = 0
		read["waypoint"] = HudLayout.compute(input).waypoint_range_m
		var info: TargetInfo = TargetScan.live_info(get_tree(), id)
		read["menu"] = info.range_from(own)
		read["objective"] = TargetMenu.objective_range({"position": station.global_position, "near": Targetable.near_point_of(id, own, station.global_position)}, own)
		for what: String in read:
			assert_almost_eq(read[what], wanted, 1.0, "%s at %.0f m" % [what, gap_m])
		assert_eq(f.reference_name, "BABYLON 5")
		assert_almost_eq(f.reference_closing_mps, 50.0, 1.0)
		assert_almost_eq(f.target_closing_mps, 50.0, 1.0)
		var menu := TargetMenu.new()
		menu.open([info] as Array[TargetInfo], own, main.combatant.faction, [] as Array[Dictionary])
		menu._open_category(TargetCategories.category_of(info, own, main.combatant.faction))
		assert_true(menu.radial.slots().any(func(slot: Dictionary) -> bool: return slot.get("sub", "") == TargetMenu.range_text(wanted)), "the menu's ring")
		var model: TargetPreviewModel = TargetPreviewModel.contact(info, own, main.ship.linear_velocity, main.combatant.faction, {})
		assert_true(model.rows.any(func(row: Dictionary) -> bool: return row.get("value", "") == TargetMenu.range_text(wanted)), "its preview")


## A place on the station, and any ship, keeps its own point.
func test_the_bays_and_ships_are_measured_to_themselves() -> void:
	var bay: Targetable = station.docking_bay.get_node(^"Targetable") as Targetable
	var own: Vector3 = main.ship.global_position
	assert_almost_eq(bay.to_target_info().range_from(own), own.distance_to(bay.global_position), 0.1)
	assert_eq(Targetable.near_point_of(bay.get_instance_id(), own, Vector3.ONE), Vector3.ONE)
	assert_eq(Targetable.near_point_of(0, own, Vector3.ONE), Vector3.ONE)
