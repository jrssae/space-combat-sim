extends GutTest
## The Sharlin's one docking bay on the generated ship in the real main scene: a hexagonal mouth ahead, among its forward prongs and beams.
## Its lanes are free of its own hull; its fifteen Nials wait in sight, all leave by it and come home to it; a Flyer and the player come in and
## leave again; nothing flies at the flanks; and no beam of the ship's own ever burns through a lane with a craft in it.

const SHARLIN: StringName = &"minbari_sharlin"
const MINBARI: StringName = &"minbari"
const NIAL: StringName = &"minbari_nial"
const BAY: String = "bay_fore"
const NIAL_M := Vector3(7.4, 7.6, 16.0)
const FLYER_M := Vector3(18.4, 8.2, 40.0)
const NIAL_ROOM_M: float = 3.0  # kept between a craft in its lane and the ship, at each side
const FLYER_ROOM_M: float = 2.5
const VISITOR: int = 15  # the visitors' berth; the fifteen before it are the Nials'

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


# A Sharlin that holds still ahead of the player, its hangar sending nobody by itself.
func _sharlin(ahead_m: float = 4500.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(SHARLIN, MINBARI, "Sharlin", rest)
	assert_not_null(cap, "the Sharlin is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * ahead_m), main.ship.global_basis)
	cap.set_course(-main.ship.global_basis.z, rest)
	cap.hangar.auto = false
	await wait_physics_frames(3)
	return cap


# A hostile hull that cannot die and does not shoot, at `at` in `cap`'s frame.
func _target(cap: CapitalShip, at: Vector3) -> CapitalShip:
	var foe: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "Target", main.world.rest_velocity())
	main.world.spawn(foe, main.world.to_universe(cap.global_transform * at), cap.global_basis)
	foe.set_course(-foe.global_basis.z, main.world.rest_velocity())
	foe.hangar.auto = false
	foe.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(foe, true)
	CapitalGuns.of(main.world).hold_interceptors(foe, true)
	CapitalBeams.of(main.world).hold(foe, true)
	return foe


# What of the ship's own hull a box as big as `craft_m` meets on lane `index`, from `start_m` before its berth to where craft are let go; "" for
# nothing.
func _met(cap: CapitalShip, index: int, craft_m: Vector3, lift_m: float = 0.0, start_m: float = 0.0) -> String:
	var cradles: CarrierCradles = cap.hangar.cradles
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = craft_m
	query.shape = box
	query.collision_mask = 0xFFFFFFFF
	for step: int in int((cradles.launch_m[index] + 260.0) / 4.0):
		var out_m: float = start_m + 4.0 * step
		query.transform = cap.global_transform * Transform3D(cradles.bases[index], cradles.lane_point(index, out_m) + Vector3.UP * lift_m)
		for hit: Dictionary in cap.get_world_3d().direct_space_state.intersect_shape(query):
			if hit["collider"] == cap:
				return "%s, %.0f m out" % [cradles.names[index], out_m]
	return ""


func test_one_bay_ahead_with_every_lane_free_of_the_ship_and_none_at_the_flanks() -> void:
	var cap: CapitalShip = await _sharlin()
	if cap == null:
		return
	var bays: Array = cap.hardpoints()["bays"]
	assert_eq(bays.map(func(b: Dictionary) -> String: return b["name"]), [BAY], "one bay in all")
	var cradles: CarrierCradles = cap.hangar.cradles
	assert_eq(cradles.count(), VISITOR + 1)
	assert_eq(range(cradles.count()).filter(cap.dock.ports.is_visitors), [VISITOR], "and one place for visitors")
	for i: int in cradles.count():
		assert_almost_eq(cradles.out_axis(i), Vector3.FORWARD, Vector3.ONE * 1e-4, "out ahead")
	assert_ne(_met(cap, 0, NIAL_M), "", "its door shuts the lane")
	(cap.bay_doors[BAY] as BayDoorNode).snap(true)
	await wait_physics_frames(2)
	for i: int in VISITOR:
		assert_eq(_met(cap, i, NIAL_M + Vector3(2.0, 2.0, 0.0) * NIAL_ROOM_M), "", "a Nial's lane")
	var fit: Dictionary = BayMouthFit.of_bay(bays[0]).of_craft("minbari_flyer")
	assert_true(bool(fit["fits"]), "a Flyer fits: %s" % fit)
	assert_gte(float(fit["clear_m"]), 3.5)
	# Its berth is the place of its stern on the deck, and half its length lies before that.
	assert_eq(_met(cap, VISITOR, FLYER_M + Vector3(2.0, 2.0, 0.0) * FLYER_ROOM_M, float(fit["height_m"]), 0.5 * FLYER_M.z + 1.0), "", "a Flyer's lane")


func test_fifteen_nials_leave_by_the_one_mouth_and_come_home_to_places_of_their_own() -> void:
	var cap: CapitalShip = await _sharlin()
	if cap == null:
		return
	CapitalBeams.of(main.world).hold(cap, true)
	var h: CapitalHangar = cap.hangar
	assert_eq(h.stock_from_loadout(), 15)
	h.prepare_pool()
	assert_eq(h.stands.count(), 15, "every Nial aboard is seen")
	var let_go: Array[Vector3] = []
	h.launched.connect(func(craft: Ship) -> void: let_go.append(cap.global_transform.affine_inverse() * craft.global_position))
	var t0: float = SimClock.now()
	for wing: int in 3:
		assert_eq(h.launch_wing(), 5, "wing %d of five" % wing)
		await _fly(cap, 90.0, func() -> bool: return h.out_count() == 5 * (wing + 1) and not h.is_launching())
	gut.p("fifteen out in %.0f s" % (SimClock.now() - t0))
	assert_eq([h.out_count(), h.stands.count()], [15, 0], "all out, no place taken")
	for at: Vector3 in let_go:
		assert_true(absf(at.x) < 15.0 and at.z < -576.0, "let go ahead of the small prongs: %s" % at)
	await _fly(cap, 10.0)
	assert_eq(h.recall_all(), 15)
	t0 = SimClock.now()
	await _fly(cap, 600.0, func() -> bool: return h.out_count() == 0, 8)
	gut.p("home again after %.0f s" % (SimClock.now() - t0))
	assert_eq([h.out_count(), h.recoveries, h.stands.count()], [0, 15, 15], "all home, each in a place")
	assert_eq(_lowest, 1.0, "without a scratch")


func test_the_player_docks_in_the_hall_and_leaves() -> void:
	var cap: CapitalShip = await _sharlin()
	if cap == null:
		return
	var dock: ShipDock = cap.dock
	var join: Vector3 = dock.ports.lane_point(VISITOR, {}, 0.0, float(dock.options["join_out_m"]))
	assert_eq(ShipDockRules.keep_out(dock.options, join).inside(join), -1, "its lane begins clear of the hull")
	assert_string_ends_with(dock.bay_nav.targetable.display_name, "DOCKING BAY")
	assert_eq(dock.bay_nav.class_text, "Docking bay")
	assert_string_ends_with(dock.no_place_text(ShipDockPorts.BAY, "skylark_transport"), "too big for the docking bay")
	assert_eq(main.ship_docks.start_player(dock, ShipDockPorts.BAY), "")
	await _fly(cap, 400.0, func() -> bool: return main.ship_docks.undock_offered())
	var visit: DockVisit = main.ship_docks.player_visit()
	assert_true(visit != null and visit.state == DockVisit.State.INSIDE, "it rests in the hall: %s" % [dock.describe_visits()])
	if visit == null or visit.state != DockVisit.State.INSIDE:
		return
	assert_true(InteriorLight.is_inside(main.ship), "in the hall's light")
	(main.input_source as FakeInputSource).hold(InputAdapter.AUTOTRACK)
	await _fly(cap, 20.0, func() -> bool: return visit.state == DockVisit.State.LAUNCHING)
	(main.input_source as FakeInputSource).release_all()
	await _fly(cap, 200.0, func() -> bool: return not main.controls_locked())
	assert_false(main.controls_locked(), "out ahead the controls come back")
	assert_eq([dock.dockings, dock.undockings], [1, 1])
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "without a scratch")


# How many of the ship's beams went off or burn, since `was` (beam -> phase) was last filled in, within `near_m` of the bay's lane.
func _shots_through_lane(cap: CapitalShip, near_m: float, was: Dictionary[int, int]) -> int:
	var lane: PackedVector3Array = BayBeamLane.line_of(cap, cap.hangar.options)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var n: int = 0
	for k: int in beams.beams_of(cap):
		var s: Dictionary = beams.state(k)
		var phase: int = int(s["phase"])
		var before: int = was.get(k, CapitalBeams.PHASE_COOLING)
		was[k] = phase
		if phase != CapitalBeams.PHASE_FIRING and (phase != CapitalBeams.PHASE_COOLING or before == CapitalBeams.PHASE_COOLING):
			continue
		var from: Vector3 = (s["mount"] as Dictionary)["position"]
		var aim: Vector3 = cap.global_basis.inverse() * (s["aim"] as Vector3)
		var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(from, from + aim * 3000.0, lane[0], lane[1])
		n += 1 if near[0].distance_to(near[1]) < near_m else 0
	return n


func test_no_beam_burns_through_a_lane_with_a_craft_in_it_and_the_wing_is_not_kept_waiting() -> void:
	var cap: CapitalShip = await _sharlin()
	if cap == null:
		return
	# Ahead and far below: the lower main beam of the bow reaches it down across the lane's end.
	_target(cap, Vector3(0.0, -700.0, -2100.0))
	var crossed: Array[int] = [0, 0]  # shots through the lane: while it is free, and with a craft in it
	var was: Dictionary[int, int] = {}
	var h: CapitalHangar = cap.hangar
	var watch: Callable = func() -> bool:
		crossed[1 if h.lane_in_use(BAY) else 0] += _shots_through_lane(cap, 18.0, was)
		return false
	h.stock_from_loadout()
	h.prepare_pool()
	await _fly(cap, 20.0, watch, 2)
	assert_gt(crossed[0], 0, "with nobody in it they fire through it")
	assert_eq(h.launch_wing(), 5)
	var t0: float = SimClock.now()
	await _fly(cap, 60.0, func() -> bool:
		watch.call()
		return h.out_count() == 5 and not h.is_launching(), 2)
	assert_eq(h.out_count(), 5, "the wing is out in the middle of the fight")
	assert_lt(SimClock.now() - t0, 20.0, "in its usual time")
	assert_eq(crossed[1], 0, "and no beam burned where one flew")
	crossed[0] = 0
	await _fly(cap, 20.0, watch, 2)
	assert_gt(crossed[0], 0, "behind them they fire again")
