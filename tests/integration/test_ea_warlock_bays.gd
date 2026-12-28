extends GutTest
## The Warlock's three bays in the real main scene, on their generated assets: a whole wing leaves by the bow in quick succession, comes
## home by both flanks at once and leaves again; the shuttles come and go by the flanks; a visiting craft lands in a flank's bay.

const SPEED_UP: float = 4.0
const AHEAD_M: float = 4000.0
const FIGHTER: StringName = &"starfury_ally"
const SIDES: Array[String] = ["bay_side_r", "bay_side_l"]

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	(main.input_source as FakeInputSource).release_all()
	_normal_speed()
	DebugConsole.flags.invulnerable = false


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


# A Warlock beside the player, holding still, with its loadout's craft aboard; it launches by hand.
func _warlock() -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(&"ea_warlock", Factions.EARTH_ALLIANCE, "EAS Warlock", rest)
	assert_not_null(cap, "the Warlock is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var player: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - player.z * AHEAD_M), Basis(player.z, player.y, -player.x))
	cap.set_course(Vector3.ZERO, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	cap.hangar.auto = false
	cap.hangar.prepare_pool()
	return cap


func test_a_wing_leaves_by_the_bow_comes_home_by_both_flanks_and_leaves_again() -> void:
	var cap: CapitalShip = _warlock()
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	assert_eq([int(h.stock[FIGHTER]), int(h.stock[&"ea_shuttle"])], [12, 2], "twelve Starfuries and a shuttle a flank")
	assert_eq(Array(h.bay_names()), ["bay_fore", "bay_side_r", "bay_side_l"])
	var out: Array[Dictionary] = []
	h.launched.connect(func(craft: Ship) -> void:
		out.append({"craft": craft, "t": SimClock.now(), "bay": h.cradles.bays[h.cradle_of(craft)], "at": cap.global_transform.affine_inverse() * craft.global_position}))
	var home: Dictionary = {}  # bay -> craft drawn into it
	var together: Array[bool] = [false]
	var watch: Callable = func() -> void:
		var now: Dictionary = {}
		for held: Ship in h.held_ships():
			if h._rows.phase_of(held.get_instance_id()) == CapitalHangar.PHASE_CAPTURE:
				var bay: String = h.cradles.bays[h.cradle_of(held)]
				now[bay] = true
				if not home.has(bay):
					home[bay] = {}
				home[bay][held.get_instance_id()] = true
		together[0] = together[0] or now.size() == 2
	for round: int in 2:
		out.clear()
		var ordered: float = SimClock.now()
		assert_eq(h.launch_wing(0), 6, "round %d: a wing of six" % round)
		await _fly(60.0, func() -> bool: return out.size() >= 6)
		assert_eq(out.size(), 6, "round %d: the whole wing left" % round)
		for launch: Dictionary in out:
			assert_eq(launch["bay"], "bay_fore", "by the bow")
		if out.size() == 6:
			assert_lt(float(out[5]["t"]) - ordered, 25.0, "in quick succession")
			assert_lt(float(out[2]["t"]) - float(out[0]["t"]), 3.0, "three abreast")
		await _fly(12.0)  # past the upper cannon's muzzle and out of their lanes
		for launch: Dictionary in out:
			assert_eq(Damageable.of(launch["craft"]).hull.fraction(), 1.0, "round %d: it cleared the hull" % round)
		home.clear()
		assert_eq(h.recall_all(), 6)
		await _fly(240.0, func() -> bool:
			watch.call()
			return h.out_count() == 0)
		assert_eq(h.out_count(), 0, "round %d: all home" % round)
		assert_eq(int(h.stock[FIGHTER]), 12, "and aboard")
		var bays: Array = home.keys()
		bays.sort()
		assert_eq(bays, ["bay_side_l", "bay_side_r"], "round %d: by both flanks, none by the bow" % round)
		for bay: String in home:
			assert_eq((home[bay] as Dictionary).size(), 3, "half of them by %s" % bay)
		await _fly(float(HangarRules.DEFAULTS["door_idle_s"]) + 6.0)
		for bay: String in h.bay_names():
			assert_almost_eq(h.door_of(bay).amount, 0.0, 1e-3, "%s is shut again" % bay)
	assert_true(together[0], "craft came in on both sides at once")
	assert_eq(cap.damageable.hull.fraction(), 1.0, "none touched the hull")


func test_the_shuttles_come_and_go_by_the_flanks() -> void:
	var cap: CapitalShip = _warlock()
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	var from: Dictionary = {}
	h.launched.connect(func(craft: Ship) -> void: from[h.cradles.bays[h.cradle_of(craft)]] = true)
	assert_eq(h.launch(&"ea_shuttle", 2), 2)
	await _fly(60.0, func() -> bool: return from.size() == 2)
	var bays: Array = from.keys()
	bays.sort()
	assert_eq(bays, ["bay_side_l", "bay_side_r"], "one from each flank")
	await _fly(5.0)
	h.recall_all()
	await _fly(240.0, func() -> bool: return h.out_count() == 0)
	assert_eq(int(h.stock[&"ea_shuttle"]), 2, "both home")
	assert_eq(cap.damageable.hull.fraction(), 1.0, "and none touched the hull")


func test_a_visitor_lands_in_a_flanks_bay_and_never_in_the_bow() -> void:
	var cap: CapitalShip = _warlock()
	if cap == null:
		return
	var dock: ShipDock = cap.dock
	assert_not_null(dock, "it takes visitors")
	if dock == null:
		return
	var bays: Dictionary = {}
	for i: int in dock.ports.count():
		bays[dock.ports.bays[i]] = true
	assert_eq(bays.keys(), SIDES, "in its flanks alone")
	assert_eq(dock.free_berths(), 2, "the visitors' berth of each")
	for type: StringName in [&"starfury_aurora", &"ea_thunderbolt", &"ea_shuttle", &"ea_atmo_shuttle"]:
		assert_eq(dock.refusal_for(String(type), false), "", "a %s fits" % type)
	for type: StringName in [&"ea_thunderbolt", &"ea_atmo_shuttle"]:
		var why: Array[String] = []
		var guest: Combatant = main.ship_docks.send_craft(dock, type, -1, why)
		assert_not_null(guest, "a %s is sent in: %s" % [type, why])
		if guest == null:
			continue
		await _fly(300.0, func() -> bool: return dock.docked_count() > 0)
		var visit: DockVisit = dock.visit_of(guest.ship)
		assert_true(visit != null and visit.state == DockVisit.State.INSIDE, "the %s rests in the bay: %s" % [type, dock.describe_visits()])
		assert_eq(dock.undock(guest.ship), "", "and is sent out")
		await _fly(120.0, func() -> bool: return not dock.is_busy())
		assert_false(dock.is_busy(), "and leaves")
	assert_eq(cap.damageable.hull.fraction(), 1.0, "none touched the hull")
