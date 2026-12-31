extends GutTest
## The front end's backdrop (Q182, Q183): the reference station's Cobra hall behind the menu with a wing's twelve real
## Starfuries hung from its launch carriages in their numbered livery, its seven lamps in the light rig's slots, the key light
## turned into the hall's dim fill, the panel lights dimmed on the backdrop's own material, the camera on its slow loop; without
## the generated station the front end keeps M5's sky drift.

const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const CameraTest: GDScript = preload("res://tests/unit/test_hangar_camera.gd")


func before_each() -> void:
	get_tree().paused = false


func _front_end(asset_root: String = "") -> FrontEnd:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = RecordingGame.new()
	autofree(front.game)
	front.quit_game = func() -> void: pass
	if not asset_root.is_empty():
		(front.get_node(^"%Backdrop") as MenuViews).asset_root = asset_root
	add_child_autofree(front)
	await wait_process_frames(2)
	return front


func test_the_cobra_hall_is_behind_the_menu() -> void:
	var front: FrontEnd = await _front_end()
	var backdrop := front.backdrop().view() as HangarBackdrop
	assert_true(backdrop.is_loaded(), "run scripts/gen_assets.sh, then import")
	var kinds: Array[String] = []
	for prop: MultiMeshInstance3D in backdrop.props():
		kinds.append(String(prop.name))
		assert_gt(prop.multimesh.instance_count, 0, "%s placed" % prop.name)
	for kind: String in ["cobra_hall", "launch_carriage", "launch_arm"]:
		assert_has(kinds, kind, "the hall's %s is drawn" % kind)
	assert_eq(backdrop.camera().hang.size(), 12, "a hang point under each launch carriage")


func test_the_panel_lights_are_dimmed_on_the_backdrops_own_material() -> void:
	var front: FrontEnd = await _front_end()
	var backdrop := front.backdrop().view() as HangarBackdrop
	assert_true(backdrop.is_loaded(), "run scripts/gen_assets.sh, then import")
	var hall: MultiMeshInstance3D = null
	for prop: MultiMeshInstance3D in backdrop.props():
		if prop.name == &"cobra_hall":
			hall = prop
	var shared := hall.multimesh.mesh.surface_get_material(0) as StandardMaterial3D
	var own := hall.material_override as StandardMaterial3D
	assert_not_null(own, "the hall draws with the backdrop's own material")
	assert_ne(own, shared, "not the one the station in play shares")
	var shared_glow: Image = _decompressed(shared.emission_texture.get_image())
	var own_glow: Image = _decompressed(own.emission_texture.get_image())
	var panels: int = 0
	var step: int = maxi(1, shared_glow.get_width() / 64)
	for y: int in range(step / 2, shared_glow.get_height(), step):
		for x: int in range(step / 2, shared_glow.get_width(), step):
			var was: Color = shared_glow.get_pixel(x, y)
			var now: Color = own_glow.get_pixel(x, y)
			if maxf(was.g, was.b) > 0.05 and maxf(was.g, was.b) > 1.5 * was.r:
				panels += 1
				assert_lt(_brightest(now), _brightest(was) * HangarBackdrop.PANEL_GLOW_KEPT + 0.02, "a panel light dimmed")
				assert_lt(_spread(now) / _brightest(now), 0.6 * _spread(was) / _brightest(was), "and grayed")
			elif was.r > 0.3:
				assert_almost_eq(_brightest(now), _brightest(was), 0.02, "the red lamps and markers keep their glow")
	assert_gt(panels, 0, "the generated glow map has blue and green panel lights")
	var again: Image = _decompressed(shared.emission_texture.get_image())
	assert_true(again.get_data() == shared_glow.get_data(), "the shared glow map stays as it is")


static func _decompressed(shared: Image) -> Image:
	var glow := shared.duplicate() as Image
	if glow.is_compressed():
		glow.decompress()
	return glow


static func _brightest(c: Color) -> float:
	return maxf(c.r, maxf(c.g, c.b))


static func _spread(c: Color) -> float:
	return _brightest(c) - minf(c.r, minf(c.g, c.b))


func test_the_camera_tests_starfury_parts_hold_all_of_it() -> void:
	var mesh: Mesh = MeshAssets.for_asset(HangarBackdrop.FIGHTER)
	assert_not_null(mesh, "run scripts/gen_assets.sh, then import")
	var parts: Array[AABB] = []
	for part: AABB in CameraTest.FURY_PARTS:
		parts.append(part.grow(0.01))
	var outside: int = 0
	var checked: int = 0
	for surface: int in mesh.get_surface_count():
		for vertex: Vector3 in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
			checked += 1
			if not parts.any(func(part: AABB) -> bool: return part.has_point(vertex)):
				outside += 1
	assert_gt(checked, 1000, "the Starfury's vertices read")
	assert_eq(outside, 0, "every vertex inside one of the camera test's parts (re-derive them if the Starfury changed)")


func test_twelve_starfuries_hang_from_the_carriages_in_alpha_wings_numbered_livery() -> void:
	var front: FrontEnd = await _front_end()
	var backdrop := front.backdrop().view() as HangarBackdrop
	var fighters: Array[MeshInstance3D] = backdrop.fighters()
	assert_eq(fighters.size(), 12)
	var expected: Mesh = MeshAssets.for_asset(HangarBackdrop.FIGHTER)
	var numbers: Array[int] = []
	for k: int in fighters.size():
		var ship: MeshInstance3D = fighters[k]
		var door: int = floori(k / 2.0) + 1
		var wave: int = k % 2 + 1
		assert_eq(ship.mesh, expected, "the real Starfury, not a copy baked into the hall")
		assert_eq(String(ship.name), "alpha_%d_%d" % [door, wave], "named by its door and wave")
		assert_eq(int(ship.get_instance_shader_parameter(&"livery_number")), door + (wave - 1) * 6, "Alpha 1 to 12")
		assert_true(ship.position.is_equal_approx(backdrop.camera().hang[k]), "hung at its carriage")
		assert_true(ship.basis.is_equal_approx(Basis.IDENTITY), "nose toward the arm's head")
		numbers.append(int(ship.get_instance_shader_parameter(&"livery_number")))
	numbers.sort()
	assert_eq(numbers, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])


func test_each_bay_has_its_own_wing_and_begins_elsewhere() -> void:
	var section: Dictionary = MeshAssets.livery_section(HangarBackdrop.FIGHTER)
	var arms: Array = MeshAssets.read_manifest(HangarBackdrop.ASSET_ID)["hardpoints"]["cobra_arm"]["arms"]
	assert_eq(MenuViewPick.BAYS.size(), arms.size(), "a view for each of the station's arms")
	var front: FrontEnd = await _front_end()
	var paints: Dictionary = {}
	var starts: Array[Vector3] = []
	for id: StringName in MenuViewPick.BAYS:
		var wing: String = MenuViewPick.wing_of(id)
		assert_true(arms.any(func(arm: Dictionary) -> bool: return arm["wing"] == wing), "the station has a %s wing" % wing)
		assert_true(front.backdrop().show_view(id))
		var bay := front.backdrop().view() as HangarBackdrop
		assert_eq(bay.fighters().size(), 12)
		for k: int in 12:
			var ship: MeshInstance3D = bay.fighters()[k]
			var number: int = floori(k / 2.0) + 1 + (k % 2) * 6
			var livery: Livery = Livery.for_wing(wing, number, section)
			assert_true(String(ship.name).begins_with(wing + "_"))
			assert_eq(int(ship.get_instance_shader_parameter(&"livery_number")), number)
			assert_eq(int(ship.get_instance_shader_parameter(&"livery_pattern")), livery.pattern_index)
			assert_eq(ship.get_instance_shader_parameter(&"livery_primary"), Livery.shader_value(livery.primary))
		paints[bay.fighters()[0].get_instance_shader_parameter(&"livery_primary")] = true
		var start: Transform3D = bay.camera_pose()
		for other: Vector3 in starts:
			assert_gt(start.origin.distance_to(other), 10.0, "%s begins at a place of its own" % wing)
		starts.append(start.origin)
		bay.set_time(bay.period())
		assert_true(bay.camera_pose().is_equal_approx(start), "one full round")
	assert_eq(paints.size(), 4, "four colors")


func test_a_wing_the_station_does_not_have_gets_no_bay() -> void:
	var front: FrontEnd = await _front_end()
	var bay := HangarBackdrop.new()
	bay.wing = "gamma"
	front.backdrop().add_child(bay)
	assert_true(bay._dim_glow())
	assert_false(bay._build_hall())
	bay.queue_free()


func test_its_lamps_fit_the_light_rigs_budget() -> void:
	var front: FrontEnd = await _front_end()
	var backdrop := front.backdrop().view() as HangarBackdrop
	assert_eq(backdrop.emitters().size(), HangarBackdrop.LAMPS, "lamps down the hall")
	assert_lte(backdrop.emitters().size(), LightPicker.SLOT_COUNT, "never more than the omni slots")
	var rig: LightRig = LightRig.of(backdrop)
	assert_not_null(rig)
	await wait_process_frames(2)
	assert_lte(rig.active_count(), 8, "the key light and the 7 omni slots")
	assert_almost_eq(rig.key_star.light_energy, HangarBackdrop.FILL_ENERGY, 1e-4, "the key light is the hall's dim fill")
	assert_gt(rig.key_star.global_basis.z.y, 0.5, "shining down from the ceiling (the light travels along its -Z)")
	var environment: Environment = (front.get_node(^"Sky/SpaceEnvironment") as SpaceEnvironment).world_environment.environment
	assert_lte(environment.ambient_light_energy, HangarBackdrop.AMBIENT + 1e-4, "a dark hall: little ambient light")


func test_the_camera_follows_the_loop() -> void:
	var front: FrontEnd = await _front_end()
	var camera: Camera3D = front.get_node(^"%Camera") as Camera3D
	var start: Vector3 = camera.global_position
	await wait_seconds(1.0)
	assert_true(camera.transform.is_equal_approx(front.backdrop().view().camera_pose()), "the camera is where the loop puts it")
	assert_ne(camera.global_position, start, "and it moves")
	assert_almost_eq(camera.global_position.x, HangarCamera.CATWALK.x, 0.5, "starting on the catwalk")


func test_the_console_puts_the_camera_into_its_loop() -> void:
	var front: FrontEnd = await _front_end()
	var loop_s: float = float(DebugConsole.registry.read("backdrop.loop_s").get("value"))
	assert_gt(loop_s, 300.0, "a slow loop")
	assert_eq(int(DebugConsole.registry.read("backdrop.fighters").get("value")), 12)
	var floor_at: float = (front.backdrop().view() as HangarBackdrop).camera().leg_start(HangarCamera.Leg.FLOOR) + 30.0
	var results: Array[ConsoleResult] = DebugConsole.registry.execute("backdrop %.1f" % floor_at)
	assert_true(results[0].ok, results[0].text())
	assert_almost_eq(float(DebugConsole.registry.read("backdrop.time_s").get("value")), floor_at, 0.1)
	assert_eq(DebugConsole.registry.read("backdrop.leg").get("value"), "floor")


func test_without_the_hall_the_sky_drifts_as_before() -> void:
	var front: FrontEnd = await _front_end("res://tests/fixtures/no_such_assets")
	assert_false(front.backdrop().is_loaded())
	assert_null(front.backdrop().view())
	await wait_seconds(0.5)
	var camera: Camera3D = front.get_node(^"%Camera") as Camera3D
	assert_eq(camera.position, Vector3.ZERO, "the sky's camera stays put")
	assert_false(camera.basis.is_equal_approx(Basis.IDENTITY), "and turns with the drift")
