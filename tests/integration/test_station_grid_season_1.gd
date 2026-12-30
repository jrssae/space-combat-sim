extends GutTest
## The season 1 defense grid on the real station: the scenario that asks for it gets it, 15 twin turrets and 2 interceptors; every
## twin is drawn at one size; the ramp's stands on its deck and the skin opens over those in the rapid guns' bays; and each of the
## five that stand in another gun's place comes out and shoots.

const SCENARIO: String = "res://data/scenarios/station_season_1.json"
const RAMP: String = "S3-H"
const IN_RAPID_BAYS: Array[String] = ["S2-Rs", "S2-Rp", "W2-Rs", "W2-Rp"]

var scene: TurretScene
var station: Station


func after_each() -> void:
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null
	station = null
	get_tree().paused = false
	ContactScan.invalidate()


func test_the_scenario_puts_the_season_1_grid_on_the_station() -> void:
	var main: Main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	station = main.far_props.station
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(station.grid_layout, &"season_1")
	var info: ConsoleResult = DebugConsole.registry.execute("grid info")[0]
	assert_true(info.ok)
	assert_string_contains("\n".join(info.lines), "season_1: 15 twin turrets, 0 rapid guns, 0 heavy cannons, 2 interceptors")


# The station alone in a turret scene, with the grid's layout `layout`; false (pending) without its models.
func _build(layout: StringName) -> bool:
	await get_tree().process_frame
	await get_tree().physics_frame
	scene = TurretScene.build(self, &"threaded", 1)
	station = Station.new()
	station.grid_layout = layout
	if not station.build():
		station.free()
		station = null
		pending("the babylon5_station_ref asset is not generated")
		return false
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	station.set_spinning(false)
	if station.grid.mounts.size() != 17:
		pending("the grid's turret models are not generated")
		return false
	return true


# The box of everything a turret draws of its own model, in the mount's frame, and how large the mount draws a metre.
func _drawn(mount: TurretMount) -> AABB:
	var box := AABB()
	for node: Node in mount.find_children("Mesh", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		var at: Transform3D = mount.global_transform.orthonormalized().affine_inverse() * part.global_transform
		box = at * part.get_aabb() if not box.has_volume() else box.merge(at * part.get_aabb())
	return box


func test_every_turret_of_a_kind_is_drawn_at_one_size() -> void:
	if not await _build(&"season_1"):
		return
	var sizes: Dictionary[int, AABB] = {}
	for m: TurretMount in station.grid.mounts:
		m.rig.pose(0.0, 0.0)
		m.turn_to(0.0, deg_to_rad(m.rig.park_elevation_deg))
		assert_almost_eq(m.global_basis.get_scale(), Vector3.ONE, Vector3.ONE * 1e-4, "%s is not scaled" % m.mount_name)
		var box: AABB = _drawn(m)
		assert_true(box.has_volume(), "%s is drawn" % m.mount_name)
		if not sizes.has(m.grid_kind):
			sizes[m.grid_kind] = box
		assert_almost_eq(box.size, sizes[m.grid_kind].size, Vector3.ONE * 0.02, "%s is as large as the first of its kind" % m.mount_name)
	assert_eq(sizes.keys(), [StationGrid.Kind.LIGHT, StationGrid.Kind.INTERCEPTOR], "two kinds")


func test_the_skin_opens_over_the_twins_in_the_rapid_guns_bays_alone() -> void:
	if not await _build(&"season_1"):
		return
	var opened: Dictionary[String, int] = {}
	for section: Dictionary in station.frame_piece.sections.sections:
		var node: MeshInstance3D = station.frame_piece.section_node(String(section["name"]))
		var worn := node.get_active_material(0) as ShaderMaterial if node != null and node.mesh != null else null
		if worn != null and worn.shader == StationSkinOpenings.SHADER:
			opened[String(section["name"])] = int(worn.get_shader_parameter(&"opening_count"))
			assert_not_null(worn.get_shader_parameter(&"albedo_map"), "with the hull's own maps")
			_check_rows(worn.get_shader_parameter(&"opening_rows"), opened[String(section["name"])])
	assert_eq(opened, {"spine_sphere": 2, "radiators": 2} as Dictionary[String, int], "the two sections they stand in")
	assert_not_null(station.grid.mount(RAMP).get_node_or_null(^"Deck"), "the ramp's has its deck instead")


# Each opening takes the skin out over the whole mouth of its twin's housing and none beside it.
func _check_rows(rows: PackedVector4Array, count: int) -> void:
	var found: int = 0
	for mount_name: String in IN_RAPID_BAYS:
		var to_piece: Transform3D = station.grid.mount(mount_name).transform
		for i: int in count:
			var inside: Callable = func(x: float, y: float) -> bool:
				var p: Vector3 = to_piece * Vector3(x, y, 5.0)
				for axis: int in 3:
					var row: Vector4 = rows[3 * i + axis]
					if absf(row.dot(Vector4(p.x, p.y, p.z, 1.0))) >= 1.0:
						return false
				return true
			if not inside.call(0.0, 12.0):
				continue
			found += 1
			for corner: Vector2 in [Vector2(-23.9, -1.9), Vector2(23.9, -1.9), Vector2(-23.9, 27.1), Vector2(23.9, 27.1)]:
				assert_true(inside.call(corner.x, corner.y), "%s: open at %s" % [mount_name, corner])
				assert_false(inside.call(corner.x + signf(corner.x) * 0.3, corner.y), "%s: skin beside %s" % [mount_name, corner])
	assert_eq(found, count, "each over a twin")


func test_todays_grid_opens_no_skin() -> void:
	if not await _build(&"season_2"):
		return
	for section: Dictionary in station.frame_piece.sections.sections:
		var node: MeshInstance3D = station.frame_piece.section_node(String(section["name"]))
		if node != null and node.mesh != null:
			assert_eq((node.get_active_material(0) as ShaderMaterial).shader, StationHullMaterial.SHADER, String(section["name"]))


func test_the_twins_in_the_other_guns_places_come_out_and_shoot() -> void:
	if not await _build(&"season_1"):
		return
	var fired: Dictionary[String, int] = {}
	for m: TurretMount in station.grid.mounts:
		m.take_only(TurretMount.ONLY_NOTHING)
	var others: Array[String] = IN_RAPID_BAYS + ([RAMP] as Array[String])
	for mount_name: String in others:
		var gun: TurretMount = station.grid.mount(mount_name)
		assert_eq(gun.weapon, StationGrid.weapon_of(StationGrid.Kind.LIGHT), "%s fires the twin's bolts" % mount_name)
		var raider: Combatant = scene.ship(&"raider_fighter", Factions.RAIDERS, "Raider " + mount_name,
				gun.global_position + gun.global_basis * Vector3(0.0, 100.0, -600.0))
		raider.damageable.invulnerable = true
		fired[mount_name] = 0
		gun.shot_fired.connect(func(_at: Vector3) -> void: fired[mount_name] += 1)
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)
	for mount_name: String in others:
		station.grid.mount(mount_name).take_only(0)
	station.grid.set_free(Factions.RAIDERS, true)
	for i: int in 900:
		await get_tree().physics_frame
		if fired.values().min() >= 8:
			break
	for mount_name: String in others:
		var gun: TurretMount = station.grid.mount(mount_name)
		assert_eq(int(scene.sim.core.turret_kind(gun.slot())), StationGrid.Kind.LIGHT, "%s is a twin in the core" % mount_name)
		assert_almost_eq(float(gun.rig_state().get("deploy", 0.0)), 1.0, 1e-6, "%s is out of its bay" % mount_name)
		assert_gte(fired[mount_name], 8, "%s fires past the hull" % mount_name)
