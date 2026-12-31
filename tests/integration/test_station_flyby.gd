extends GutTest
## The main menu's station flybys: Babylon 5's drawn pieces with their lights under the true sky, a camera that stays clear of the
## hull all the way whatever the drum's angle, the view forced from the console and handed back in good order, and a cut that the
## motion blur knows of.

const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
## No part of the station comes nearer to the camera than this, m.
const CLEAR_M: float = 300.0
## The fourth season's flight skims the spine: this near, and no nearer.
const SKIM_CLEAR_M: float = 120.0
const DRUM_ANGLES: int = 24

var game: RecordingGame


func before_each() -> void:
	get_tree().paused = false
	game = RecordingGame.new()
	autofree(game)


func _front_end(view: StringName = MenuViewPick.SEASON_3, asset_root: String = "") -> FrontEnd:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	front.quit_game = func() -> void: pass
	front.menu_view = view
	if not asset_root.is_empty():
		(front.get_node(^"%Backdrop") as MenuViews).asset_root = asset_root
	add_child_autofree(front)
	await wait_process_frames(2)
	return front


func _space(front: FrontEnd) -> SpaceEnvironment:
	return front.get_node(^"Sky/SpaceEnvironment") as SpaceEnvironment


func test_the_station_is_behind_the_menu_under_its_own_sky() -> void:
	var front: FrontEnd = await _front_end()
	var flyby := front.backdrop().view() as StationFlyby
	assert_not_null(flyby, "run scripts/gen_assets.sh, then import")
	assert_eq(flyby.pieces().find_children("*", "Light3D", true, false).size(), 0, "no light of its own")
	var sky: ScaledSpace = _space(front).scaled_space
	assert_true(sky.has_sun(), "the star lights it")
	assert_gt(sky.placement_of(StationFlyby.PLANET).angular_size_deg(), 15.0, "Epsilon III, as large as from the station")
	assert_lt(rad_to_deg(sky.placement_of(StationFlyby.PLANET).direction.angle_to(flyby.basis * StationFlyby.TO_PLANET)), 1.0,
			"where the flight wants the planet")
	assert_lt(rad_to_deg(sky.sun_direction().angle_to(flyby.basis * StationFlyby.TO_STAR)), 10.0, "and the star")
	assert_almost_eq(sky.key_light(), 1.0, 1e-3, "in full light")
	var camera := front.get_node(^"%Camera") as Camera3D
	assert_true(camera.transform.is_equal_approx(flyby.camera_pose()), "the camera is where the flight puts it")
	assert_almost_eq(camera.fov, StationFlybyPath.FOV_DEG, 1e-3)
	var turned: Basis = flyby.pieces().drum_pivot.basis
	await wait_process_frames(5)
	assert_false(flyby.pieces().drum_pivot.basis.is_equal_approx(turned), "the drum turns")


func test_the_fourth_seasons_flight_has_its_own_sky() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.SEASON_4)
	var dive := front.backdrop().view() as StationDive
	assert_not_null(dive, "run scripts/gen_assets.sh, then import")
	var sky: ScaledSpace = _space(front).scaled_space
	assert_lt(rad_to_deg(sky.placement_of(StationFlyby.PLANET).direction.angle_to(dive.basis * StationDive.DIVE_TO_PLANET)), 1.0,
			"where this flight wants the planet")
	assert_lt(rad_to_deg(sky.sun_direction().angle_to(dive.basis * StationDive.DIVE_TO_STAR)), 10.0, "and the star")
	assert_almost_eq(sky.key_light(), 1.0, 1e-3, "in full light")
	assert_true((front.get_node(^"%Camera") as Camera3D).transform.is_equal_approx(dive.camera_pose()))
	assert_eq(DebugConsole.registry.read("backdrop.loop_s").get("value"), snappedf(StationDivePath.period(), 0.01))
	assert_eq(DebugConsole.registry.read("backdrop.leg").get("value"), "dive")
	watch_signals(front.backdrop())
	dive.set_time(StationDivePath.period() - 0.01)
	await wait_seconds(0.2)
	assert_signal_emit_count(front.backdrop(), "cut", 1, "the end is a cut")


func test_the_files_read_ahead_are_all_the_station_is_built_from() -> void:
	var files: PackedStringArray = StationFlyby.mesh_files(MeshAssets.read_manifest(Station.ASSET_ID))
	var front: FrontEnd = await _front_end()
	var used: Dictionary = {}
	for node: Node in (front.backdrop().view() as StationFlyby).pieces().find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh = (node as MeshInstance3D).mesh if node is MeshInstance3D else null
		if node is MultiMeshInstance3D:
			mesh = (node as MultiMeshInstance3D).multimesh.mesh
		var path: String = mesh.resource_path.get_slice("::", 0) if mesh != null else ""
		if path.get_extension() == "glb":
			used[path.get_file()] = true
	assert_gt(used.size(), 30, "sections, bays and props")
	for file: String in used:
		assert_true(files.has(file), file)
	for file: String in files:
		assert_true(ResourceLoader.exists(ShipSpec.ASSET_ROOT.path_join(Station.ASSET_ID).path_join(file)), file)


func test_the_camera_stays_clear_of_the_hull_all_the_way() -> void:
	assert_eq(await _touched(StationFlybyPath.pose, StationFlybyPath.period(), CLEAR_M), PackedStringArray(),
			"nothing within %.0f m of the camera" % CLEAR_M)


func test_the_skim_is_close_but_never_touches() -> void:
	assert_eq(await _touched(StationDivePath.pose, StationDivePath.period(), SKIM_CLEAR_M), PackedStringArray(),
			"nothing within %.0f m of the camera" % SKIM_CLEAR_M)
	assert_gt((await _touched(StationDivePath.pose, StationDivePath.period(), CLEAR_M)).size(), 40, "but it skims")


# The moments of a flight at which a ball of `clear_m` round the camera meets the shapes ships collide with. The drum turns, so
# the ball is tried all round it.
func _touched(pose: Callable, period: float, clear_m: float) -> PackedStringArray:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	var collision: CollisionPieces = CollisionPieces.from_manifest(manifest)
	assert_true(collision.valid, "run scripts/gen_assets.sh, then import")
	var pivot: Vector3 = JsonFile.vec3(manifest["pieces"]["drum"]["pivot"])
	var frame: PhysicsBody3D = CollisionBodies.build(collision.piece("frame"), true)
	var drum: PhysicsBody3D = CollisionBodies.build(collision.piece("drum"), true)
	drum.position = pivot
	add_child(frame)
	add_child(drum)
	await wait_physics_frames(2)
	var ball := SphereShape3D.new()
	ball.radius = clear_m
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	query.collision_mask = 0xFFFFFFFF
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state
	query.transform.origin = Vector3(0.0, 1175.0 + clear_m * 0.9, -3000.0)
	assert_false(space.intersect_shape(query).is_empty(), "the query sees the station")
	var touched := PackedStringArray()
	var t: float = 0.0
	while t < period:
		var at: Vector3 = (pose.call(t) as Transform3D).origin
		for k: int in DRUM_ANGLES:
			query.transform.origin = at.rotated(Vector3.BACK, TAU * k / DRUM_ANGLES)
			query.exclude = [frame.get_rid()] if k > 0 else []
			if not space.intersect_shape(query, 1).is_empty():
				touched.append("%.1f s" % t)
				break
		t += 0.25
	frame.free()
	drum.free()
	return touched


func test_the_console_changes_the_view_and_the_menu_keeps_it() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.HALL)
	var space: SpaceEnvironment = _space(front)
	assert_eq(DebugConsole.registry.read("backdrop.view").get("value"), "hall")
	var hall_lamps: int = space.light_rig.candidate_count()
	assert_gt(hall_lamps, 0)
	var results: Array[ConsoleResult] = DebugConsole.registry.execute("menuview season3")
	assert_true(results[0].ok, results[0].text())
	await wait_process_frames(2)
	assert_true(front.backdrop().view() is StationFlyby)
	assert_eq(DebugConsole.registry.read("backdrop.view").get("value"), "season3")
	assert_eq(DebugConsole.registry.read("backdrop.loop_s").get("value"), StationFlybyPath.period())
	assert_eq(game.menu_view, MenuViewPick.SEASON_3, "back at the menu it is the same view")
	assert_eq(space.light_rig.candidate_count(), 0, "the hall's lamps are gone")
	assert_almost_eq(space.world_environment.environment.ambient_light_energy, float(Settings.get_value(&"ambient_level")), 1e-4,
			"and its darkness")
	assert_gt(space.key_star.light_energy, 1.0, "the star shines")
	results = DebugConsole.registry.execute("menuview season4")
	assert_true(results[0].ok, results[0].text())
	await wait_process_frames(2)
	assert_true(front.backdrop().view() is StationDive, "the other flight")
	assert_eq(game.menu_view, MenuViewPick.SEASON_4)
	results = DebugConsole.registry.execute("menuview hall")
	assert_true(results[0].ok, results[0].text())
	await wait_process_frames(2)
	assert_true(front.backdrop().view() is HangarBackdrop, "and back")
	assert_false(space.scaled_space.has_sun(), "no star in the hall")
	assert_eq(space.light_rig.candidate_count(), hall_lamps)
	assert_almost_eq(space.key_star.light_energy, HangarBackdrop.FILL_ENERGY, 1e-4)


func test_the_cut_blanks_the_motion_blur() -> void:
	var front: FrontEnd = await _front_end()
	watch_signals(front.backdrop())
	front.backdrop().view().set_time(StationFlybyPath.period() - 0.01)
	await wait_seconds(0.2)
	assert_signal_emit_count(front.backdrop(), "cut", 1)
	assert_true(front.backdrop().cut.is_connected(_space(front).post_effects.note_cut))


func test_without_the_station_the_sky_drifts() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.SEASON_3, "res://tests/fixtures/no_such_assets")
	assert_false(front.backdrop().is_loaded())
	assert_eq((front.get_node(^"%Camera") as Camera3D).position, Vector3.ZERO)
