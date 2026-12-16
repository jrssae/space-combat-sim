extends "res://tests/integration/test_docking.gd"
## The docking tests on the reference Babylon 5 (`StationModel.REFERENCE`): its turned tunnel, the inner doors in its frames and the
## bay behind them. Skipped while that station is not generated.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	var why: String = StationModel.problem(StationModel.id_of(StationModel.REFERENCE))
	return false if why.is_empty() else "the reference station: %s" % why


func before_each() -> void:
	station_model = StationModel.REFERENCE
	super()


func test_the_inner_doors_slide_open_along_the_turned_tunnel_and_shut_again() -> void:
	assert_true(await _start(), "station_dock starts")
	assert_eq(station.asset_id, StationModel.id_of(StationModel.REFERENCE), "the docking runs on the reference model")
	var lock: StationAirlock = station.airlock
	assert_not_null(lock, "the reference station has inner doors")
	if lock == null:
		return
	assert_eq(lock.leaves.count(), 2, "both leaves are built")
	assert_gte(lock.void_depth_m, 152.0, "the bay behind the doors holds a 131 m hull with room at both ends")
	var shut: Vector3 = lock.leaves.leaf_origin(0)
	lock.doors.mode = AirlockDoors.Mode.OPEN
	await _until(func() -> bool: return lock.doors.is_open(), 10.0)
	await _ticks(2)
	var moved: Vector3 = lock.leaves.leaf_origin(0) - shut
	assert_almost_eq(moved.length(), lock.open_m, 0.05, "the upper leaf slides its whole travel")
	assert_almost_eq(absf(moved.normalized().dot(Vector3(-1.0, 1.0, 0.0).normalized())), 1.0, 1e-3, "along the tunnel's short side")
	lock.doors.mode = AirlockDoors.Mode.AUTO
	await _until(func() -> bool: return lock.doors.is_shut(), 10.0)
	await _ticks(2)
	assert_almost_eq(lock.leaves.leaf_origin(0).distance_to(shut), 0.0, 0.05, "and back shut")


func test_the_list_of_ships_that_dock_is_today_s() -> void:
	for type: StringName in [&"brakiri_bokmai", &"saturn_4_tanker", &"saturn_3_freighter"]:
		assert_false(DockingBayFit.fits(type), "%s does not dock, as on today's station" % type)
	for type: StringName in [&"ea_shuttle", &"ea_panama", &"narn_transport", &"centauri_brezebel"]:
		assert_true(DockingBayFit.fits(type), "%s docks" % type)
	assert_true(DockingBayFit.level_only(&"ea_panama"), "the Panama lies level, as on today's station")


func test_hulls_are_measured_square_to_the_turned_opening_and_the_list_stays_today_s() -> void:
	var bay: DockingBayFit = DockingBayFit.bay()
	assert_almost_eq(bay.turn_deg, 45.0, 0.5, "the opening's up is turned 45 degrees from the drum's")
	assert_almost_eq(DockingBayFit.list_bay().turn_deg, 0.0, 1e-3, "today's opening is level")
	var changed := PackedStringArray()
	for type: StringName in ShipCatalog.types():
		var shapes: Array[Dictionary] = DockingBayFit.docking_shapes(type)
		if shapes.is_empty():
			continue
		var today: DockingBayFit = DockingBayFit.list_bay()
		var today_fits: bool = today.fits_shapes(shapes)
		var today_level: bool = today_fits and not today.fits_shapes(shapes, 90.0)
		if DockingBayFit.fits(type) != today_fits or DockingBayFit.level_only(type) != today_level:
			changed.append("%s (fits %s, level only %s; today %s, %s)" % [type, DockingBayFit.fits(type), DockingBayFit.level_only(type),
					today_fits, today_level])
	gut.p("hulls whose docking changes on the reference model: %s" % (", ".join(changed) if not changed.is_empty() else "none"))
	assert_eq(changed.size(), 0, "the docking list and the level-only hulls are today's: %s" % ", ".join(changed))


func test_the_doors_wear_the_tunnel_s_own_hull_material() -> void:
	assert_true(await _start(), "station_dock starts")
	var leaves: AirlockLeaves = station.airlock.leaves if station.airlock != null else null
	assert_not_null(leaves, "the reference station has inner doors")
	if leaves == null:
		return
	assert_true(leaves.on_hull(), "the leaves are drawn with the station's hull shader, lit by its floods")
	for i: int in leaves.count():
		var node: GeometryInstance3D = leaves.node_of(i)
		var material: ShaderMaterial = node.material_override as ShaderMaterial if node != null else null
		assert_not_null(material, "leaf %d takes its section's hull material" % i)
		if material != null:
			assert_eq(material.shader.resource_path, "res://assets/shaders/station_hull.gdshader", "the station hull shader")
