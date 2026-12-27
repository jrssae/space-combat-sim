extends GutTest
## The liner's berth for visitors in the real main scene (`liner_dock`: the player in a Starfury off an Asimov with its own shuttles
## aboard): the player docks in the bay with a hold of X, rides on the cradle arm and leaves; the widest fighter does too; a hauler is
## refused for its size; the liner's own shuttles come and go past a berthed visitor; a second visitor waits its turn.

const SCENARIO: String = "res://data/scenarios/liner_dock.json"
const SPEED_UP: float = 4.0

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
	main.scenario_path = SCENARIO
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(3)


func after_each() -> void:
	(main.input_source as FakeInputSource).release_all()
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


# The scene's liner, its shuttles kept aboard until a test sends them.
func _liner() -> CapitalShip:
	var found: CapitalShip = main.scenario_capitals[0] as CapitalShip if not main.scenario_capitals.is_empty() else null
	assert_not_null(found, "the scene's liner is generated (scripts/gen_assets.sh)")
	if found != null:
		found.hangar.auto = false
	return found


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func test_the_player_in_a_starfury_docks_with_the_liners_own_shuttles_aboard_and_leaves() -> void:
	var liner: CapitalShip = _liner()
	if liner == null:
		return
	var dock: ShipDock = liner.dock
	assert_true(Main.SCENARIO_CHOICES.has(&"liner_dock"), "the scene is in the scenario list")
	assert_eq(main.ship.spec.asset_id, "starfury_aurora", "the player flies a Starfury")
	assert_eq([int(liner.hangar.stock.get(&"ea_shuttle", 0)), int(liner.hangar.stock.get(&"ea_atmo_shuttle", 0))], [1, 1],
			"the liner's own shuttles are aboard")
	assert_eq([dock.ports.bay_count(), dock.free_berths()], [3, 1], "they keep their berths; the visitors' is free")
	assert_true(main.ship.targeting.select_id(dock.bay_nav.targetable.get_instance_id()), "the bay can be selected")
	assert_string_ends_with(dock.bay_nav.targetable.display_name, "SHUTTLE BAY")
	await wait_physics_frames(2)
	assert_eq(main.interactions.prompt_line(), "HOLD X / TAB / MOUSE 4: DOCK")
	assert_eq(main.interactions.run_offered(), "", "the hold starts the docking")
	assert_eq(dock.ports.names[dock.port_of(main.ship)], "bay_shuttle_2", "bound for the visitors' berth")
	await _fly(300.0, func() -> bool: return main.ship_docks.undock_offered())
	var visit: DockVisit = main.ship_docks.player_visit()
	assert_true(visit != null and visit.state == DockVisit.State.INSIDE, "the Starfury rests in the bay: %s" % [dock.describe_visits()])
	if visit == null or visit.state != DockVisit.State.INSIDE:
		return
	await wait_physics_frames(3)
	var bay: Dictionary = liner.hardpoints()["bays"][0]
	var fit: Dictionary = dock.ports.mouths[dock.port_of(main.ship)].of_craft("starfury_aurora")
	var at: Vector3 = liner.global_transform.affine_inverse() * main.ship.global_position
	var exit: Array = bay["exit"]
	assert_almost_eq(at.x, 0.0, 0.05, "on the bay's middle line")
	assert_almost_eq(at.y, float(exit[1]) - float((bay["mouth_m"] as Array)[1]) / 3.0 + float(fit["height_m"]), 0.05, "at the height it flew in at")
	assert_almost_eq(at.z + float(fit["aft_m"]), float(exit[2]) + float((bay["berth_run_m"] as Array)[2]), 0.05, "its stern at the cradle arm")
	assert_almost_eq(main.ship.linear_velocity, liner.linear_velocity, Vector3.ONE * 0.01, "moving with the liner")
	(main.input_source as FakeInputSource).hold(InputAdapter.AUTOTRACK)
	await _fly(20.0, func() -> bool: return visit.state == DockVisit.State.LAUNCHING)
	(main.input_source as FakeInputSource).release_all()
	assert_eq(visit.state, DockVisit.State.LAUNCHING, "the held X sends it out")
	await _fly(120.0, func() -> bool: return not main.controls_locked())
	assert_false(main.controls_locked(), "clear of the bowl the controls come back")
	assert_eq([dock.dockings, dock.undockings], [1, 1])
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "without a scratch")
	assert_eq(dock.free_berths(), 1)


func test_the_widest_fighter_docks_and_a_hauler_is_refused_for_its_size() -> void:
	var liner: CapitalShip = _liner()
	if liner == null:
		return
	var dock: ShipDock = liner.dock
	assert_eq(dock.refusal_for("skylark_transport", false), "the %s is too big for the shuttle bay" % ShipCatalog.entry_text(&"skylark_transport", "name"))
	assert_eq(dock.place_named("bay", "skylark_transport"), -1)
	assert_string_contains(dock.no_place_text("bay", "skylark_transport"), "too big for the shuttle bay")
	var why: Array[String] = []
	var sentri: Combatant = main.ship_docks.send_craft(dock, &"centauri_sentri", -1, why)
	assert_not_null(sentri, "a Sentri is sent in: %s" % [why])
	if sentri == null:
		return
	assert_eq(dock.ports.names[dock.port_of(sentri.ship)], "bay_shuttle_2")
	await _fly(300.0, func() -> bool: return dock.docked_count() == 1)
	assert_eq(dock.docked_count(), 1, "it rests in the bay: %s" % [dock.describe_visits()])
	assert_eq(main.ship_docks.undock_ship(sentri.display_name), "")
	await _fly(120.0, func() -> bool: return dock.undockings == 1)
	assert_eq([dock.dockings, dock.undockings, dock.given_up], [1, 1, 0], "and left again: %s" % [dock.describe_visits()])
	assert_eq(sentri.damageable.hull.fraction(), 1.0, "without a scratch")


func test_the_liners_own_shuttles_come_and_go_past_a_berthed_visitor() -> void:
	var liner: CapitalShip = _liner()
	if liner == null:
		return
	var dock: ShipDock = liner.dock
	var hangar: CapitalHangar = liner.hangar
	assert_eq(main.ship_docks.start_player(dock, ShipDockPorts.BAY), "")
	await _fly(300.0, func() -> bool: return main.ship_docks.undock_offered())
	assert_eq(dock.docked_count(), 1, "the player rests in the visitors' berth: %s" % [dock.describe_visits()])
	hangar.prepare_pool()
	assert_eq(hangar.launch(&"ea_shuttle", 1) + hangar.launch(&"ea_atmo_shuttle", 1), 2)
	await _fly(60.0, func() -> bool: return hangar.out_count() == 2 and not hangar.is_launching())
	assert_eq([hangar.sent, hangar.out_count(), hangar.refused], [2, 2, 0], "both flew out past it")
	hangar.recall_all()
	await _fly(300.0, func() -> bool: return hangar.recoveries == 2)
	assert_eq(hangar.recoveries, 2, "and both came home (out %d)" % hangar.out_count())
	assert_eq([int(hangar.stock[&"ea_shuttle"]), int(hangar.stock[&"ea_atmo_shuttle"])], [1, 1])
	assert_eq(dock.docked_count(), 1, "the visitor still rests")
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "and nobody touched it")


func test_a_second_visitor_waits_and_takes_the_berth_when_it_frees() -> void:
	var liner: CapitalShip = _liner()
	if liner == null:
		return
	var dock: ShipDock = liner.dock
	var why: Array[String] = []
	var first: Combatant = main.ship_docks.send_craft(dock, &"ea_atmo_shuttle", -1, why)
	var second: Combatant = main.ship_docks.send_craft(dock, &"starfury_ally", -1, why)
	assert_true(first != null and second != null, "both are sent: %s" % [why])
	if first == null or second == null:
		return
	assert_eq(dock.ports.names[dock.port_of(first.ship)], "bay_shuttle_2", "the liner's own Kestrel keeps its berth")
	assert_true(dock.is_waiting(second.ship), "the second waits")
	await _fly(300.0, func() -> bool: return dock.docked_count() == 1)
	assert_eq(dock.docked_count(), 1, "the first rests in the bay: %s" % [dock.describe_visits()])
	var fold: WingFoldNode = WingFoldNode.of(first.ship)
	assert_true(fold == null or fold.is_folded(), "its wings folded")
	assert_true(dock.is_waiting(second.ship))
	assert_eq(main.ship_docks.undock_ship(first.display_name), "")
	await _fly(400.0, func() -> bool:
		var visit: DockVisit = dock.visit_of(second.ship)
		return visit != null and visit.state == DockVisit.State.INSIDE)
	var after: DockVisit = dock.visit_of(second.ship)
	assert_true(after != null and after.state == DockVisit.State.INSIDE, "the second docked after: %s" % [dock.describe_visits()])
	assert_eq([first.damageable.hull.fraction(), second.damageable.hull.fraction()], [1.0, 1.0], "nobody touched")
