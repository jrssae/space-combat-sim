extends GutTest
## The station destroyed in the game (`StationDeathDirector`), on the real main scene: made ahead in small steps, out of play from the
## first moment, solid until each section goes, and at the end nothing left of it but its wreckage. A new station can stand after it.

const LONG_FRAMES: int = 900

var main: Main
var director: StationDeathDirector
var station: Station


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_build(false)
	await _ticks(2)


func _build(behind_screen: bool) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	main.behind_screen = behind_screen
	add_child_autofree(main)
	director = main.services.station_death
	station = main.far_props.station


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


# Lets the rest of the death pass at once.
func _run_out() -> void:
	for age: float in [2.0, 5.0, 8.0, director.plan.last_s, 14.0]:
		director.age_s = age
		await _ticks(2)
		await get_tree().process_frame
	director.age_s = director.plan.over_s
	await _ticks(2)
	await get_tree().process_frame
	await get_tree().process_frame


func _open_shapes() -> int:
	var out: int = 0
	for body: Node in [station.frame_body, station.drum_body]:
		for child: Node in body.get_children():
			if child is CollisionShape3D and not (child as CollisionShape3D).disabled:
				out += 1
	return out


# What is still drawn of the station besides its scraps and fire.
func _still_drawn() -> PackedStringArray:
	var out := PackedStringArray()
	for node: Node in station.find_children("*", "GeometryInstance3D", true, false):
		if (node as GeometryInstance3D).is_visible_in_tree() and not director.breakup.is_ancestor_of(node) and not director.fx.is_ancestor_of(node):
			out.append(str(station.get_path_to(node)))
	return out


func test_it_is_made_ahead_a_little_every_frame_with_nothing_of_it_seen() -> void:
	var frames: int = 0
	while director.describe() != "%s ready" % (director.plan.id if director.plan != null else &"") and frames < LONG_FRAMES:
		await get_tree().process_frame
		frames += 1
	assert_lt(frames, LONG_FRAMES, "ready by itself")
	assert_gt(frames, 20, "over many frames")
	await _ticks(8)
	await get_tree().process_frame
	assert_eq(director.breakup.sections.size(), station.frame_piece.sections.sections.size() + station.drum_piece.sections.sections.size(), "every section")
	for node: Node in director.breakup.get_children() + director.fx.get_children():
		assert_false((node as Node3D).visible, "%s waits unseen" % node.name)


# Everything the destruction made ahead is played from, by what it belongs to. Left out: the floodlights of a burning hull, which are off,
# and when the maintenance bots go, as they fly about.
func _made() -> Dictionary[String, Variant]:
	var out: Dictionary[String, Variant] = {"variant": director.plan.id}
	for s: StationBreakup.Section in director.breakup.sections:
		out[s.name] = [s.on_drum, s.node, s.origin, s.opens_s, s.seeds, s.shapes]
		for scrap: StationBreakup.Scrap in s.scraps:
			out["%s %s" % [s.name, scrap.node.name]] = [scrap.pivot, scrap.way, scrap.thrown, scrap.axis, scrap.turn_rad_s, scrap.stays, scrap.hull]
		for i: int in s.materials.size():
			if s.materials[i] == null:
				out["%s material %d" % [s.name, i]] = null
				continue
			for uniform: Dictionary in s.materials[i].shader.get_shader_uniform_list():
				if not String(uniform["name"]).begins_with("flood_") or uniform["name"] == "flood_count":
					out["%s material %d %s" % [s.name, i, uniform["name"]]] = s.materials[i].get_shader_parameter(uniform["name"])
	for fitting: Array in director.breakup._fittings:
		var bot: bool = (fitting[1] as Node).get_parent() is MaintenanceBot
		out["fitting %s" % (fitting[1] as Node).get_path()] = "a bot" if bot else snappedf(float(fitting[0]), 0.001)
	for node: Node in director.fx.get_children():
		if node is MultiMeshInstance3D:
			var many: MultiMesh = (node as MultiMeshInstance3D).multimesh
			out["fire %s" % node.name] = [many.instance_count, many.buffer]
	return out


func test_behind_the_loading_screen_it_is_made_whole_and_the_same_as_in_flight() -> void:
	main.free()
	_build(true)
	await get_tree().process_frame  # the end of the build is deferred
	assert_true(main.loading_done())
	assert_eq(director.describe(), "%s ready" % director.plan.id, "nothing is left to make in flight")
	await _ticks(8)
	await get_tree().process_frame
	assert_eq(director.describe(), "%s ready" % director.plan.id, "and it is kept")
	for node: Node in director.breakup.get_children() + director.fx.get_children():
		assert_false((node as Node3D).visible, "%s waits unseen" % node.name)
	var at_load: Dictionary[String, Variant] = _made()
	await _ticks(120)
	var variant: StringName = director.plan.id
	director._let_go()
	await get_tree().process_frame
	assert_true(director.prepare_now(variant))
	var in_flight: Dictionary[String, Variant] = _made()
	assert_gt((at_load["fire Scrap 0"] as Array)[1].size(), 1000 * StationDeathFx.STRIDE, "its rows can be read back")
	assert_eq(in_flight.keys().filter(func(key: String) -> bool: return not at_load.has(key)), [], "nothing more is found in flight")
	for key: String in at_load:
		assert_true(at_load[key] == in_flight.get(key), "%s is the same" % key)


func test_destroyed_it_is_out_of_play_and_only_its_wreckage_is_left() -> void:
	assert_true(director.prepare_now(&"pullback"))
	var wreckage: int = 0
	for section: StationBreakup.Section in director.breakup.sections:
		assert_gt(section.shapes.size(), 0, "%s has a hull to lose" % section.name)
		wreckage += section.scraps.filter(func(s: StationBreakup.Scrap) -> bool: return s.stays).size()
	var solid: int = _open_shapes()
	StationDeathDirector.destroy(station)
	assert_true(station.is_destroyed())
	assert_true(director.playing, "it comes apart")
	for marker: Node3D in [station.targetable, station.docking_bay, station.cargo_bay]:
		assert_false(marker.is_visible_in_tree(), "%s is no mark any more" % marker.name)
	assert_eq(_open_shapes(), solid, "solid until the fire has a section")
	director.age_s = director.plan.last_s + 0.5
	await _ticks(3)
	assert_eq(_open_shapes(), 0, "every section gone, and its hull with it")
	assert_eq(CapitalWrecks.of(main.world).chunk_count(), wreckage, "the wreckage drifts in the world")
	assert_eq(_still_drawn(), PackedStringArray(), "no turret, lamp, or far mesh of it hangs on")
	await _run_out()
	assert_false(director.playing)
	assert_null(main.far_props.station, "no station")
	assert_false(is_instance_valid(station), "none left in the world")
	assert_eq(main.world.find_children("Breakup", "StationBreakup", true, false).size(), 0)
	assert_eq(main.world.find_children("Fire", "StationDeathFx", true, false).size(), 0)
	assert_eq(CapitalWrecks.of(main.world).chunk_count(), wreckage, "its wreckage stays")
	await _ticks(20)


func test_after_it_another_station_can_stand() -> void:
	StationDeathDirector.destroy(station)
	await _run_out()
	assert_true(main.far_props.toggle_station())
	await _ticks(3)
	assert_not_null(main.far_props.station)
	assert_false(main.far_props.station.is_destroyed(), "a whole one")
	assert_eq(director.describe().contains("s of"), false, "and nothing plays")


func test_the_console_plays_a_variant_with_its_shot_and_refuses_what_there_is_not() -> void:
	assert_true(director.play(&"no_such").contains("pullback"), "it names the ones there are")
	assert_eq(director.play(&"pullback"), "")
	await _ticks(2)
	assert_true(main.camera_rig.is_playing_shot())
	assert_eq(String(main.camera_rig.playing_shot().id), "station_death_pullback")
	assert_true(director.play(&"pullback").contains("already"))
	main.camera_rig.stop_shot()
	await _ticks(2)
	assert_true(director.playing, "a shot cut short leaves the fire burning")


func test_no_scrap_is_drawn_before_its_section_tears_however_soon_it_dies() -> void:
	assert_eq(director.play(&"cuts"), "", "made this very moment")
	await _ticks(4)
	await get_tree().process_frame
	for scrap: Node in director.breakup.get_children():
		assert_false((scrap as Node3D).visible, "%s waits unseen" % scrap.name)


func test_the_shot_never_goes_through_the_hull() -> void:
	for variant: String in StationDeathPlan.names():
		var plan: StationDeathPlan = StationDeathPlan.load_variant(StringName(variant))
		var home: Transform3D = station.global_transform
		for k: int in 200:
			var t: float = plan.shot.duration_s * k / 199.0
			var eye: Vector3 = home.affine_inverse() * plan.shot.pose_at(t, director._actor_pose, Callable()).transform.origin
			for piece: RenderPiece in [station.frame_piece, station.drum_piece]:
				var offset: Vector3 = station.drum_origin if piece == station.drum_piece else Vector3.ZERO
				for entry: Dictionary in piece.sections.sections:
					var node: MeshInstance3D = piece.section_node(String(entry["name"]))
					var box := AABB(node.mesh.get_aabb().position + node.position + offset, node.mesh.get_aabb().size)
					assert_false(box.grow(60.0).has_point(eye), "%s at %.1f s is inside %s" % [variant, t, entry["name"]])
