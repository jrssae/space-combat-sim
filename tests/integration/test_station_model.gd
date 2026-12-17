extends GutTest
## The station's models: the setting picks the asset, the reference station stands in for a missing one, the console names and
## changes it, and each model that is generated stands in free flight with its drum turning at its manifest's rate and bolts
## landing on both pieces.

const NO_ASSETS: String = "res://tests/no_such_assets"

var _before: Variant = null
var main: Main


func before_each() -> void:
	_before = Settings.get_value(StationModel.SETTING)
	StationModel.reset()


func after_each() -> void:
	Settings.set_value(StationModel.SETTING, _before)
	StationModel.reset()
	DockingBayFit.reset()
	CargoLoadTime.reset()
	ContactScan.invalidate()


func test_the_reference_is_the_default_and_the_setting_names_each_asset() -> void:
	assert_eq(SettingsSchema.ENTRIES[StationModel.SETTING]["default"], StationModel.REFERENCE)
	assert_eq(SettingsSchema.ENTRIES[StationModel.SETTING]["choices"], StationModel.ASSET_IDS.keys())
	var ids: Dictionary = {&"procgen": "babylon5_station", &"procgen_scaled": "babylon5_station_scaled", &"reference": "babylon5_station_ref"}
	for model: StringName in ids:
		assert_eq(StationModel.id_of(model), ids[model])
		assert_eq(StationModel.model_of(ids[model]), model)
		assert_eq(Settings.set_value(StationModel.SETTING, model), OK)
		assert_eq(StationModel.current_id(), ids[model] if _usable(model) else Station.ASSET_ID)


func test_a_missing_asset_falls_back_to_the_reference_one() -> void:
	for model: StringName in [StationModel.PROCGEN, StationModel.PROCGEN_SCALED]:
		Settings.set_value(StationModel.SETTING, model)
		assert_eq(StationModel.problem(StationModel.id_of(model), NO_ASSETS), "not generated")
		assert_eq(StationModel.current_id(NO_ASSETS), Station.ASSET_ID)


func test_the_procgen_model_stands_turns_and_is_hit() -> void:
	await _check_model(StationModel.PROCGEN)


func test_the_scaled_procgen_model_stands_turns_and_is_hit() -> void:
	await _check_model(StationModel.PROCGEN_SCALED)


func test_the_reference_model_stands_turns_and_is_hit() -> void:
	await _check_model(StationModel.REFERENCE)


func test_the_console_names_the_model_and_takes_a_new_one() -> void:
	if not _usable(StationModel.PROCGEN):
		pending("the station is not generated")
		return
	await _start(StationModel.PROCGEN)
	var told: ConsoleResult = _run("station model")
	assert_true(told.ok)
	assert_string_contains("".join(told.lines), "procgen (babylon5_station, 8000 m)")
	assert_eq(DebugConsole.registry.read("station.model")["value"], "procgen")
	assert_almost_eq(float(DebugConsole.registry.read("station.length_m")["value"]), 8000.0, 0.1)
	assert_false(_run("station model lego").ok)
	# The test has no current scene, so the setting changes and nothing reloads; an unusable model changes nothing.
	assert_true(_run("station model procgen").ok)
	var usable: bool = _usable(StationModel.REFERENCE)
	assert_eq(_run("station model reference").ok, usable)
	assert_eq(StringName(Settings.get_value(StationModel.SETTING)), StationModel.REFERENCE if usable else StationModel.PROCGEN)


func _usable(model: StringName) -> bool:
	return StationModel.problem(StationModel.id_of(model)).is_empty()


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _start(model: StringName) -> Station:
	Settings.set_value(StationModel.SETTING, model)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	return main.far_props.station


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check_model(model: StringName) -> void:
	if not _usable(model):
		pending("%s: %s" % [model, StationModel.problem(StationModel.id_of(model))])
		return
	var station: Station = await _start(model)
	var manifest: Dictionary = MeshAssets.read_manifest(StationModel.id_of(model))
	assert_eq(station.asset_id, StationModel.id_of(model))
	assert_almost_eq(station.length_m, float(manifest["length_m"]), 0.1)
	var rate: float = float(((manifest["pieces"] as Dictionary)["drum"] as Dictionary)["spin_rad_s"])
	var angle: float = station.drum_angle
	var time: float = main.world.system_time()
	await _ticks(30)
	var expected: float = rate * (main.world.system_time() - time)
	assert_gt(expected, 0.0)
	assert_almost_eq(angle_difference(angle, station.drum_angle), expected, 0.1 * expected, "the drum turns at the manifest's rate")
	station.set_spinning(false)
	await _ticks(2)
	for battery: TurretMount in station.grid.of_kind(StationGrid.Kind.INTERCEPTOR):
		battery.process_mode = Node.PROCESS_MODE_DISABLED  # they would shoot the bolts down
	await _check_bolt(station, "drum", station.drum_body)
	await _check_bolt(station, "frame", station.frame_body)


# A raider's bolt fired from 300 m off the piece's skin costs the station hull points.
func _check_bolt(station: Station, piece: String, body: AnimatableBody3D) -> void:
	var skin: Dictionary = _skin(station, body)
	assert_false(skin.is_empty(), "%s: its skin is met from outside" % piece)
	if skin.is_empty():
		return
	var before: float = station.hull.fraction()
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	main.projectiles.add_child(bolt)
	var weapon := WeaponSpec.new()
	weapon.damage = 6.0
	weapon.lifetime_s = 8.0
	bolt.configure(weapon)
	bolt.shooter_id = 1
	bolt.faction = Factions.RAIDERS
	var out: Vector3 = skin["out"]
	bolt.launch((skin["position"] as Vector3) + out * 300.0, -out * 900.0, SimClock.now())
	await _ticks(40)
	assert_lt(station.hull.fraction(), before, "%s: the bolt cost the hull" % piece)


# Where a ray from far outside first meets `body`, aimed at the middle of one of its shapes, and the way out.
func _skin(station: Station, body: AnimatableBody3D) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = station.get_world_3d().direct_space_state
	for child: Node in body.get_children():
		if not child is CollisionShape3D:
			continue
		var middle := Vector3.ZERO  # a box's own origin; a hull's points' middle
		var hull := (child as CollisionShape3D).shape as ConvexPolygonShape3D
		for p: Vector3 in hull.points if hull != null else PackedVector3Array():
			middle += p / float(hull.points.size())
		var aim: Vector3 = (child as CollisionShape3D).global_transform * middle
		for out: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.LEFT, Vector3.DOWN]:
			var found: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(aim + out * station.length_m, aim,
					body.collision_layer))
			if not found.is_empty() and found["collider"] == body:
				return found.merged({"out": out})
	return {}
