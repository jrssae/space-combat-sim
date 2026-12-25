extends GutTest
## The Victory's hangar on the generated ship in the real main scene: its lanes are free of its own hull; its twelve Starfuries stand in sight on
## the covered deck, leave a place empty each and fill it again; a Kestrel comes and goes through the door; the player docks behind it and
## leaves; and nobody goes out while the big gun takes the ship's power.

const VICTORY: StringName = &"isa_victory"
const ISA: StringName = &"isa"
const FURY: StringName = &"starfury_ally"
const KESTREL: StringName = &"ea_atmo_shuttle"
const BAY: String = "bay_fore"
const KESTREL_BERTH: int = 6  # the six before it are the fighters', the one after it a visitor's

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _lowest: float = 1.0


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_lowest = 1.0
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 2
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	(main.input_source as FakeInputSource).release_all()
	_run_at(1)


func _run_at(faster: int) -> void:
	Engine.physics_ticks_per_second = _rate_backup * faster
	Engine.time_scale = _scale_backup * float(faster)
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, faster)


# Lets `seconds` pass, or until `done`; notes the least hull any of `cap`'s craft had.
func _fly(cap: CapitalShip, seconds: float, done: Callable = Callable(), faster: int = 6) -> void:
	_run_at(faster)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		for entry: Dictionary in cap.hangar.craft_out():
			_lowest = minf(_lowest, (entry["combatant"] as Combatant).damageable.hull.fraction())
		if done.is_valid() and bool(done.call()):
			break
	_run_at(1)


# A Victory that holds still ahead of the player, its hangar sending nobody by itself.
func _victory(ahead_m: float = 4500.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(VICTORY, ISA, "Victory", rest)
	assert_not_null(cap, "the Victory is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * ahead_m), main.ship.global_basis)
	cap.set_course(-main.ship.global_basis.z, rest)
	cap.hangar.auto = false
	await wait_physics_frames(3)
	return cap


# A box as big as `craft_m` pushed along lane `index` hits nothing of the ship's from its berth to where craft are let go.
func _assert_lane_free(cap: CapitalShip, index: int, craft_m: Vector3, lift_m: float = 0.0) -> void:
	var cradles: CarrierCradles = cap.hangar.cradles
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = craft_m
	query.shape = box
	query.collision_mask = 0xFFFFFFFF
	var bend: LaneBend = cradles.bend_of(index)
	var out_m: float = 0.0
	while out_m < cradles.launch_m[index] + 300.0:
		var turn: Basis = bend.at(cradles.out_axis(index), out_m).basis
		query.transform = cap.global_transform * Transform3D(turn, cradles.lane_point(index, out_m) + Vector3.UP * lift_m)
		for hit: Dictionary in cap.get_world_3d().direct_space_state.intersect_shape(query):
			assert_ne(hit["collider"], cap, "%s, %.0f m out" % [cradles.names[index], out_m])
			if hit["collider"] == cap:
				return
		out_m += 5.0


func test_every_lane_is_free_of_the_ship_all_the_way_out() -> void:
	var cap: CapitalShip = await _victory()
	if cap == null:
		return
	var cradles: CarrierCradles = cap.hangar.cradles
	assert_eq(cradles.count(), 8)
	for i: int in cradles.count():
		# The visitor's berth is on the deck, and a visitor flies at a height of its own: a Kestrel at the hangar's Kestrel's.
		var lift_m: float = cradles.positions[KESTREL_BERTH].y - cradles.positions[i].y if i > KESTREL_BERTH else 0.0
		_assert_lane_free(cap, i, Vector3(15.4, 7.5, 9.9) if i < KESTREL_BERTH else Vector3(23.3, 19.5, 30.0), lift_m)
	assert_eq(Array(cap.bay_doors.keys()), [BAY], "one door, and none astern")
	assert_eq(cap.hardpoints()["bays"].size(), 1)


func test_two_wings_and_a_kestrel_go_out_and_come_home_to_places_of_their_own() -> void:
	var cap: CapitalShip = await _victory()
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	assert_eq(h.stock_from_loadout(), 14)
	h.prepare_pool()
	assert_eq(h.stands.count(), 12, "every Starfury aboard is seen")
	assert_false(cap.bay_door_open(BAY), "shut in peace")
	assert_eq(h.launch_wing(), 6)
	assert_eq(h.stands.count(), 12, "until they go")
	await _fly(cap, 60.0, func() -> bool: return h.out_count() == 6 and not h.is_launching())
	assert_eq([h.out_count(), h.stands.count()], [6, 6], "each left its place empty")
	assert_eq(h.launch_wing(), 6)
	await _fly(cap, 60.0, func() -> bool: return h.out_count() == 12 and not h.is_launching())
	assert_eq([h.out_count(), h.stands.count()], [12, 0])
	assert_eq(h.launch(KESTREL, 1), 1)
	await _fly(cap, 60.0, func() -> bool: return h.out_count() == 13 and not h.is_launching())
	assert_eq(h.out_count(), 13, "the Kestrel too")
	await _fly(cap, 10.0)
	assert_eq(h.recall_all(), 13)
	await _fly(cap, 600.0, func() -> bool: return h.out_count() == 0, 8)
	assert_eq([h.out_count(), h.recoveries, h.stands.count()], [0, 13, 12], "all home, each in a place")
	assert_gt(_lowest, 0.95, "none hit the ship, its door, or another")
	await _fly(cap, 30.0, func() -> bool: return not cap.bay_door_open(BAY))
	assert_false(cap.bay_door_open(BAY), "and the door shuts behind them")


func test_the_player_docks_behind_the_door_and_leaves() -> void:
	var cap: CapitalShip = await _victory()
	if cap == null:
		return
	var dock: ShipDock = cap.dock
	for type: String in ["starfury_aurora", "ea_atmo_shuttle", "centauri_sentri", "minbari_nial"]:
		assert_ne(dock.place_named("bay", type), -1, "%s fits" % type)
	var join: Vector3 = dock.ports.lane_point(KESTREL_BERTH + 1, {}, 0.0, float(dock.options["join_out_m"]))
	assert_eq(ShipDockRules.keep_out(dock.options, join).inside(join), -1, "its lane begins clear of the hull")
	assert_eq(main.ship_docks.start_player(dock, ShipDockPorts.BAY), "")
	await _fly(cap, 400.0, func() -> bool: return main.ship_docks.undock_offered())
	var visit: DockVisit = main.ship_docks.player_visit()
	assert_true(visit != null and visit.state == DockVisit.State.INSIDE, "it rests in the hall: %s" % [dock.describe_visits()])
	if visit == null or visit.state != DockVisit.State.INSIDE:
		return
	var at: Vector3 = cap.global_transform.affine_inverse() * main.ship.global_position
	assert_true(cap.bay_zones.area(InteriorZones.BAYS) != null and at.z > float((cap.hardpoints()["bays"][0]["exit"] as Array)[2]), "behind the door")
	assert_true(InteriorLight.is_inside(main.ship), "in the hall's light")
	(main.input_source as FakeInputSource).hold(InputAdapter.AUTOTRACK)
	await _fly(cap, 20.0, func() -> bool: return visit.state == DockVisit.State.LAUNCHING)
	(main.input_source as FakeInputSource).release_all()
	await _fly(cap, 200.0, func() -> bool: return not main.controls_locked())
	assert_false(main.controls_locked(), "out ahead the controls come back")
	assert_eq([dock.dockings, dock.undockings], [1, 1])
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "without a scratch")


func test_nobody_goes_out_while_the_big_gun_takes_the_ships_power() -> void:
	var cap: CapitalShip = await _victory()
	var nova: CapitalShip = CapitalShip.create(&"ea_nova", Factions.RAIDERS, "Nova", main.world.rest_velocity())
	if cap == null or nova == null:
		return
	var h: CapitalHangar = cap.hangar
	h.stock_from_loadout()
	h.prepare_pool()
	var gun: MainGun = MainGun.of(cap)
	assert_false(h.held_back())
	main.world.spawn(nova, main.world.to_universe(cap.global_transform * Vector3(0.0, -60.0, -8000.0)), cap.global_basis)
	nova.set_course(-nova.global_basis.z, main.world.rest_velocity())
	CapitalGuns.of(main.world).hold(nova, true)
	CapitalBeams.of(main.world).hold(nova, true)
	await _fly(cap, 20.0, func() -> bool: return gun.charge > 0.0, 1)
	assert_true(gun.is_firing(), "it is set off")
	h.launch_wing()
	var went: Array[int] = [0]
	await _fly(cap, 20.0, func() -> bool:
		went[0] += h.sent if h.held_back() else 0
		return cap.in_shock, 2)
	assert_true(cap.in_shock, "the shot is gone and the power with it")
	await _fly(cap, 10.0, func() -> bool:
		went[0] += h.sent
		return false)
	assert_eq(went[0], 0, "and nobody has left")
