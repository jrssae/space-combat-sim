extends GutTest
## The bays' red lamps (M7-T25, M7-T32) on the real main scene: two emitters at the manifest's `main_docking_bay_red_*` lights,
## down the bay on its axis, and two at its `cargo_bay_red_*` lights, in the cargo bay; red, in the light rig's competition: in
## each bay its own two win slots. The docking bay's inner doors wear the walls' panelling.
## A craft in the docking bay also has lamps that light it alone, dark while none is there.

const SCENARIO: String = "res://data/scenarios/station_launch.json"

var main: Main


func _start() -> Station:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	return main.far_props.station


func test_red_lamps_light_each_bay_up_close() -> void:
	var station: Station = await _start()
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_not_null(station.bay_lights, "the bays have their lamps")
	var mouth_lamps: Array[LightEmitter] = []
	var cargo_lamps: Array[LightEmitter] = []
	for lamp: LightEmitter in station.bay_lights.emitters:
		(mouth_lamps if lamp.label.begins_with("main_docking_bay_red_") else cargo_lamps).append(lamp)
	assert_eq(mouth_lamps.size(), 2, "two down the docking bay's mouth")
	assert_eq(cargo_lamps.size(), 2, "two in the cargo bay (M7-T32)")
	var lock: StationAirlock = station.airlock
	var mouth: Vector3 = (station.hardpoints.main_docking_bay["main_docking_bay_mouth"] as Vector3) + station.drum_origin
	var rig: LightRig = LightRig.of(station)
	for lamp: LightEmitter in station.bay_lights.emitters:
		assert_true(rig.has_emitter(lamp), "%s competes for the rig's slots" % lamp.label)
		assert_gt(lamp.color.r, 4.0 * lamp.color.g, "%s is red" % lamp.label)
		lamp.follow()
	for lamp: LightEmitter in mouth_lamps:
		var local: Vector3 = station.to_local(lamp.position)
		assert_lt(Vector2(local.x, local.y).length(), 0.01, "%s on the bay's axis" % lamp.label)
		var airlock: Vector3 = (station.hardpoints.main_docking_bay["main_docking_bay_airlock"] as Vector3) + station.drum_origin
		assert_between(lock.depth_of(local), mouth.z - lock.doors_at.z, airlock.z - lock.doors_at.z,
				"%s down the bay, short of the airlock" % lamp.label)
	var cargo: Dictionary = station.hardpoints.cargo_bay
	var box := AABB(cargo["cargo_bay_clear_min"], (cargo["cargo_bay_clear_max"] as Vector3) - (cargo["cargo_bay_clear_min"] as Vector3))
	for lamp: LightEmitter in cargo_lamps:
		assert_true(box.has_point(station.to_local(lamp.position)), "%s inside the cargo bay" % lamp.label)
	# Each bay's own two win slots when the camera is in it; the other bay's, 340 m off, do not take them from it.
	for case: Array in [[station.to_global(mouth + Vector3(0.0, 0.0, 20.0)), mouth_lamps, "the docking bay's mouth"],
			[station.to_global(cargo["cargo_bay_entry"] as Vector3), cargo_lamps, "the cargo bay"]]:
		rig.update(case[0])
		var picked: int = 0
		for emitter: LightEmitter in rig.picked():
			picked += 1 if emitter != null and (case[1] as Array).has(emitter) else 0
		assert_eq(picked, 2, "inside %s both its lamps hold slots" % case[2])
	assert_eq(DebugConsole.registry.read("bay_lights.lamps").get("value"), 4)
	# The inner doors lie among the bay's plating, built of the hull's own panelled surface; the Cobra bays' doors keep their own face.
	assert_true(AirlockLeaves.find(station.drum_piece).on_hull(), "the docking bay's doors wear the walls' panelling")
	var leaves: Dictionary = {}
	for node: MultiMeshInstance3D in station.drum_piece.prop_nodes():
		leaves[String(node.name)] = (node.multimesh.mesh.surface_get_material(0) as StandardMaterial3D).detail_enabled
	assert_false(bool(leaves.get("Props_DoorLeaf1R", true)), "a Cobra door keeps its own face")


# The player put on the docking bay's axis `depth` metres in from the mouth, and held there until the engine has seen it.
func _fly_to(station: Station, depth: float) -> void:
	var mouth: Vector3 = (station.hardpoints.main_docking_bay["main_docking_bay_mouth"] as Vector3) + station.drum_origin
	main.ship.global_transform = Transform3D(main.ship.global_basis, station.to_global(mouth + Vector3(0.0, 0.0, depth)))
	main.ship.linear_velocity = main.world.rest_velocity()
	main.ship.angular_velocity = Vector3.ZERO
	for i: int in 4:
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _out_of_the_hall() -> void:
	DebugConsole.flags.invulnerable = true
	main.launches.skip()
	for i: int in 240:
		if main.launches.player_launch().is_empty():
			break
		await get_tree().physics_frame


func _lit_craft_lamps(station: Station) -> Array[LightEmitter]:
	return station.bay_lights.craft_lamps.filter(func(lamp: LightEmitter) -> bool: return lamp.energy > 0.0)


func test_the_docking_bay_lights_the_craft_in_it_and_nothing_else() -> void:
	var station: Station = await _start()
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	await _out_of_the_hall()
	var lamps: Array[LightEmitter] = station.bay_lights.craft_lamps
	var bay: Dictionary = station.hardpoints.main_docking_bay
	var mouth: Vector3 = bay["main_docking_bay_mouth"]
	assert_gt(lamps.size(), 0, "the bay has lamps for its craft")
	assert_eq(_lit_craft_lamps(station).size(), 0, "dark while the bay is empty")
	for lamp: LightEmitter in lamps:
		assert_true(lamp.craft_only, "%s lights craft alone" % lamp.label)
		assert_gt(lamp.color.r, 2.0 * lamp.color.g, "%s is red" % lamp.label)
		assert_lte(lamp.omni_range, lamp.offset.z - mouth.z + BayLights.MOUTH_SPILL_M, "%s is all but gone at the mouth" % lamp.label)

	var rig: LightRig = LightRig.of(station)
	for depth: float in [65.0, (bay["main_docking_bay_airlock"] as Vector3).z - mouth.z - 20.0]:
		await _fly_to(station, depth)
		var at: Vector3 = main.ship.global_position
		var reaching: Array = _lit_craft_lamps(station).filter(func(l: LightEmitter) -> bool: return l.position.distance_to(at) < l.omni_range)
		assert_gte(reaching.size(), 2, "%d m in, lamps reach the craft" % roundi(depth))
		var hull: Array = main.ship.find_children("*", "GeometryInstance3D", true, false)
		assert_gt(hull.size(), 0)
		for node: GeometryInstance3D in hull:
			assert_ne(node.layers & LightRig.BAY_CRAFT_LAYER, 0, "%s takes the bay's light" % node.name)
			assert_eq(node.layers & rig.key_star.light_cull_mask, 0, "%s stays out of the sun's" % node.name)
		rig.update(at)
		var slots: int = 0
		for i: int in LightPicker.SLOT_COUNT:
			if rig.picked()[i] != null and lamps.has(rig.picked()[i]):
				slots += 1
				assert_eq((rig.slots()[i + 1] as OmniLight3D).light_cull_mask, LightRig.BAY_CRAFT_LAYER, "a slot of craft light only")
		assert_gte(slots, 2)
	for node: GeometryInstance3D in station.find_children("*", "GeometryInstance3D", true, false):
		assert_eq(node.layers & LightRig.BAY_CRAFT_LAYER, 0, "%s of the station keeps its look" % node.name)

	await _fly_to(station, -200.0)
	assert_eq(_lit_craft_lamps(station).size(), 0, "dark again")
	assert_false(InteriorLight.is_inside(main.ship))
	for node: GeometryInstance3D in main.ship.find_children("*", "GeometryInstance3D", true, false):
		assert_eq(node.layers & LightRig.BAY_CRAFT_LAYER, 0, "%s out of the bay's light" % node.name)

	station._set_power(false)
	await _fly_to(station, 65.0)
	assert_eq(_lit_craft_lamps(station).size(), 0, "a dead station lights nothing")
	DebugConsole.flags.invulnerable = false


func test_a_hull_that_starts_in_the_docking_bay_starts_in_its_light() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.waves_auto_start = false
	main.player_ship = &"ea_shuttle"
	main.start_by_hull = true
	add_child_autofree(main)
	var station: Station = main.far_props.station
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	for i: int in 600:  # hidden behind the shut doors until the bay lets it into the void
		await get_tree().physics_frame
		if main.ship.visible:
			break
	assert_true(main.ship.visible, "in the void, ready to fly out")
	for i: int in 4:
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(InteriorLight.is_inside(main.ship), "in the bay, out of the sun")
	assert_gt(_lit_craft_lamps(station).size(), 0, "with the bay's lamps on")
	var reached: bool = _lit_craft_lamps(station).any(
			func(lamp: LightEmitter) -> bool: return lamp.position.distance_to(main.ship.global_position) < lamp.omni_range)
	assert_true(reached, "one of them reaches it")
