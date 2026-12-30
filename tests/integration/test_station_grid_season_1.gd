extends GutTest
## The season 1 defense grid on the real station: the scenario that asks for it gets it, with 5 rapid guns and no heavy cannon, and
## the ramp's rapid gun, on its deck, comes out, binds to the core as its kind and shoots a raider over the ramp.

const SCENARIO: String = "res://data/scenarios/station_season_1.json"
const RAMP: String = "S3-H"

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
	assert_eq(station.grid.of_kind(StationGrid.Kind.HEAVY).size(), 0, "no heavy cannon")
	var info: ConsoleResult = DebugConsole.registry.execute("grid info")[0]
	assert_true(info.ok)
	assert_string_contains("\n".join(info.lines), "season_1: 10 twin turrets, 5 rapid guns, 0 heavy cannons, 2 interceptors")


func test_the_ramps_rapid_gun_stands_on_its_deck_and_shoots_a_raider() -> void:
	await get_tree().process_frame
	await get_tree().physics_frame
	scene = TurretScene.build(self, &"threaded", 1)
	station = Station.new()
	station.grid_layout = &"season_1"
	if not station.build():
		station.free()
		station = null
		pending("the babylon5_station_ref asset is not generated")
		return
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	station.set_spinning(false)
	if station.grid.mounts.size() != 17:
		pending("the grid's turret models are not generated")
		return
	assert_eq(station.grid.of_kind(StationGrid.Kind.RAPID).size(), 5)
	var gun: TurretMount = station.grid.mount(RAMP)
	assert_eq(gun.rig.asset_id, "grid_rapid_gun", "it wears the rapid gun")
	assert_eq(gun.weapon, StationGrid.weapon_of(StationGrid.Kind.RAPID))
	var deck := gun.get_node_or_null(^"Deck") as MeshInstance3D
	assert_not_null(deck, "with the deck round it")
	assert_not_null(deck.mesh if deck != null else null, "drawn")
	assert_null(station.grid.mount("W2-Rs").get_node_or_null(^"Deck"), "a rapid gun in a bay of its own needs none")
	for m: TurretMount in station.grid.mounts:
		m.take_only(TurretMount.ONLY_NOTHING)
	var at: Vector3 = gun.global_position + gun.global_basis * Vector3(0.0, 100.0, -600.0)
	var raider: Combatant = scene.ship(&"raider_fighter", Factions.RAIDERS, "Raider", at)
	raider.damageable.invulnerable = true
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)
	assert_eq(int(scene.sim.core.turret_kind(gun.slot())), StationGrid.Kind.RAPID, "a rapid gun in the core")
	gun.take_only(0)
	station.grid.set_free(Factions.RAIDERS, true)
	var fired: Array[int] = [0]
	gun.shot_fired.connect(func(_at: Vector3) -> void: fired[0] += 1)
	for i: int in 900:
		await get_tree().physics_frame
		if fired[0] >= 8:
			break
	assert_almost_eq(float(gun.rig_state().get("deploy", 0.0)), 1.0, 1e-6, "out of its bay")
	assert_gte(fired[0], 8, "it fires past its own deck and the hull")
