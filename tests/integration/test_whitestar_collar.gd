extends GutTest
## The White Star's docking collar in the real main scene, on its generated asset: nothing of it is drawn until a craft is cleared to it, it is
## all the way out before one mates, and it is in again once the craft is let go. A crew shuttle and a Minbari Flyer dock and leave,
## flown by the computer and by the player. The ship casts a mated craft off before it turns, flies or jumps, and the craft comes
## away whole; the collar goes with its section, and a dead ship lets its visitor go.

const STAR: StringName = &"isa_whitestar"
const ISA: StringName = &"isa"
const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	_normal_speed()
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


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


# A White Star that holds still 1500 m ahead of the player, and its dock.
func _star() -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(STAR, ISA, "White Star 9", rest)
	assert_not_null(cap, "the White Star is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * 1500.0), nose)
	cap.set_course(nose.z * -1.0, rest)
	await wait_physics_frames(3)
	return cap


func _collar(cap: CapitalShip) -> DockCollarNode:
	return cap.dock.collars.nodes[0]


func _is_drawn(cap: CapitalShip) -> bool:
	return _collar(cap).sleeve_nodes.any(func(sleeve: MeshInstance3D) -> bool: return sleeve.is_visible_in_tree())


# A craft of `type` sent in and mated, or null.
func _mated(cap: CapitalShip, type: StringName) -> Combatant:
	var why: Array[String] = []
	var visitor: Combatant = main.ship_docks.send_craft(cap.dock, type, -1, why)
	assert_not_null(visitor, "the %s is sent: %s" % [type, why])
	if visitor == null:
		return null
	await _fly(300.0, func() -> bool: return cap.dock.docked_count() == 1)
	assert_eq(cap.dock.docked_count(), 1, "the %s is on the collar: %s" % [type, cap.dock.describe_visits()])
	return visitor if cap.dock.docked_count() == 1 else null


# How far `craft` hangs from the belly's skin at the port, m, along the way out.
func _out_m(cap: CapitalShip, craft: Ship) -> float:
	return (craft.global_position - cap.global_transform * cap.dock.ports.positions[0]).dot(cap.global_basis * cap.dock.ports.outs[0])


func test_the_collar_shows_only_for_the_craft_that_docks(type: StringName = use_parameters([&"ea_shuttle", &"minbari_flyer"])) -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var node: DockCollarNode = _collar(cap)
	assert_not_null(node, "its port has a collar that moves")
	if node == null:
		return
	assert_eq([node.sleeve_nodes.size(), node.amount, _is_drawn(cap)], [3, 0.0, false], "in, nothing of it is drawn")
	await _fly(5.0)
	assert_false(_is_drawn(cap), "and nobody coming, it stays so")
	var least_out: Array[float] = [1.0]
	var watch: Callable = func(_craft: Ship, _port: int) -> void: least_out[0] = minf(least_out[0], node.amount)
	cap.dock.docked.connect(watch)
	var visitor: Combatant = await _mated(cap, type)
	if visitor == null:
		return
	assert_true(_is_drawn(cap), "out for its visitor")
	assert_eq(least_out[0], 1.0, "all the way, before it mated")
	var face: Vector3 = cap.global_transform * cap.dock.ports.positions[0]
	var lock: Vector3 = visitor.ship.global_transform * (ShipDock.lock_of(visitor.ship)["position"] as Vector3)
	assert_almost_eq(lock.distance_to(face), float(cap.dock.options["gap_m"]), 0.02, "lock to lock")
	assert_lt(lock.distance_to(face), 0.05, "and no gap to see between them")
	var nose: Vector3 = cap.global_basis.inverse() * -visitor.ship.global_basis.z
	assert_gt(nose.dot(Vector3.FORWARD if type == &"minbari_flyer" else Vector3.DOWN), 0.999, "the Flyer level under the belly, the shuttle nose down")
	assert_eq(main.ship_docks.undock_ship(visitor.display_name), "")
	await _fly(200.0, func() -> bool: return cap.dock.undockings == 1)
	assert_eq([cap.dock.dockings, cap.dock.undockings, cap.dock.given_up], [1, 1, 0], "on and off again")
	await _fly(5.0)
	assert_false(_is_drawn(cap), "gone again behind it")
	assert_eq([node.amount, visitor.damageable.hull.fraction()], [0.0, 1.0], "without a scratch")


func test_a_craft_waits_until_the_collar_is_all_the_way_out() -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	_collar(cap)._roll_s = 90.0  # slower than any approach
	var mated_at: Array[float] = [0.0]
	cap.dock.docked.connect(func(_craft: Ship, _port: int) -> void: mated_at[0] = _collar(cap).amount)
	var visitor: Combatant = await _mated(cap, &"minbari_flyer")
	if visitor == null:
		return
	assert_eq(mated_at[0], 1.0, "it held off until then")
	assert_eq(visitor.damageable.hull.fraction(), 1.0)


func test_a_docking_called_off_puts_the_collar_away() -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var why: Array[String] = []
	var visitor: Combatant = main.ship_docks.send_craft(cap.dock, &"minbari_flyer", -1, why)
	assert_not_null(visitor, "sent: %s" % [why])
	if visitor == null:
		return
	await _fly(1.0)
	assert_true(_is_drawn(cap), "cleared: it comes out")
	assert_eq(main.ship_docks.cancel_ship(visitor.display_name), "")
	await _fly(5.0)
	assert_false(_is_drawn(cap))
	assert_eq(_collar(cap).amount, 0.0)


func test_the_player_docks_and_leaves(type: StringName = use_parameters([&"ea_shuttle", &"minbari_flyer"])) -> void:
	var changed: ConsoleResult = DebugConsole.registry.execute("changeship %s" % type)[0]
	assert_true(changed.ok, str(changed.lines))
	await wait_physics_frames(5)
	assert_eq(main.player_type(), type)
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	assert_eq(main.ship_docks.start_player(cap.dock), "", "the hold of X starts it")
	await _fly(300.0, func() -> bool: return main.ship_docks.undock_offered())
	assert_true(main.ship_docks.undock_offered(), "the player is mated: %s" % [cap.dock.describe_visits()])
	assert_true(_is_drawn(cap))
	if not main.ship_docks.undock_offered():
		return
	assert_eq(main.ship_docks.undock_player(), "")
	await _fly(200.0, func() -> bool: return not main.controls_locked())
	assert_false(main.controls_locked(), "the controls come back")
	await _fly(5.0)
	assert_eq([cap.dock.undockings, _is_drawn(cap), main.combatant.damageable.hull.fraction()], [1, false, 1.0])


func test_it_casts_its_visitor_off_before_it_turns(type: StringName = use_parameters([&"ea_shuttle", &"minbari_flyer"])) -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var visitor: Combatant = await _mated(cap, type)
	if visitor == null:
		return
	var nose: Vector3 = -cap.global_basis.z
	var way: Vector3 = cap.global_basis.y  # a pitch: its bow would sweep down through the craft
	cap.set_course(way, main.world.rest_velocity() + way * 100.0)
	var most_turned: Array[float] = [0.0]
	var least_m: Array[float] = [0.0]
	var t0: float = SimClock.now()
	await _fly(60.0, func() -> bool:
		most_turned[0] = maxf(most_turned[0], rad_to_deg((-cap.global_basis.z).angle_to(nose)))
		least_m[0] = _out_m(cap, visitor.ship)
		return cap.dock.undockings == 1)
	assert_eq([cap.dock.undockings, cap.dock.collars.cast_offs], [1, 1], "sent off")
	gut.p("%s: clear after %.1f s, the ship turned %.2f deg meanwhile" % [type, SimClock.now() - t0, most_turned[0]])
	assert_lt(most_turned[0], 3.0, "the ship kept still until it was clear")
	assert_gt(least_m[0], 130.0, "past the reach of its fins")
	await _fly(10.0)
	assert_gt(rad_to_deg((-cap.global_basis.z).angle_to(nose)), 60.0, "then it turned")
	assert_false(_is_drawn(cap))
	assert_eq([visitor.damageable.hull.fraction(), cap.damageable.hull.fraction()], [1.0, 1.0], "nobody touched")


func test_it_casts_its_visitor_off_before_it_opens_a_jump_point() -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var visitor: Combatant = await _mated(cap, &"minbari_flyer")
	if visitor == null:
		return
	assert_false(DebugConsole.registry.execute("capital jump")[0].ok, "not with a craft on its belly")
	assert_eq(cap.dock.collars.cast_offs, 1, "it sends it off")
	assert_true(cap.stands_open())
	await _fly(60.0, func() -> bool: return cap.dock.undockings == 1)
	assert_eq(cap.dock.undockings, 1)
	await wait_physics_frames(2)
	assert_false(cap.stands_open(), "free to go")
	var opened: ConsoleResult = DebugConsole.registry.execute("capital jump")[0]
	assert_true(opened.ok, str(opened.lines))
	assert_eq(visitor.damageable.hull.fraction(), 1.0)


func test_the_collar_goes_with_its_section_and_the_craft_drifts_free() -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var visitor: Combatant = await _mated(cap, &"minbari_flyer")
	if visitor == null:
		return
	var section: CapitalSection = cap.damage.sections["reactor"]
	section.state = CapitalSection.State.DESTROYED
	await wait_physics_frames(3)
	assert_false(_is_drawn(cap), "gone with its section")
	assert_null(cap.dock.visit_of(visitor.ship), "the craft is free")
	assert_false(visitor.driver.in_passage, "its pilot has it")
	assert_eq(cap.dock.refusal(visitor.ship), "White Star 9 has lost its docking collar")
	section.state = CapitalSection.State.INTACT
	await _fly(5.0, func() -> bool: return cap.dock.closed_reason().is_empty())
	assert_eq(cap.dock.closed_reason(), "", "whole again, it takes craft again")
	assert_false(_is_drawn(cap), "and the collar is in")


# The White Star with a second collar like its own on its core, 40 m aft, in a dock made anew; with `bay` its hangar bay has a visitors' berth.
func _twin_star(bay: bool = false) -> CapitalShip:
	var cap: CapitalShip = await _star()
	if cap == null:
		return null
	cap._hardpoints = cap._hardpoints.duplicate(true)
	var ports: Array = cap._hardpoints["docking_ports"]
	if bay:
		cap._hardpoints["bays"][0]["visitors"] = true
	else:
		var twin: Dictionary = (ports[0] as Dictionary).duplicate(true)
		twin["name"] = "belly_port_aft"
		twin["section"] = "core"
		twin["position"][2] += 40.0
		ports.append(twin)
	cap.dock.free()
	cap.dock = ShipDock.make(cap)
	cap.add_child(cap.dock)
	await wait_physics_frames(2)
	return cap


func test_one_lost_collar_of_two_is_refused_and_the_other_taken() -> void:
	var cap: CapitalShip = await _twin_star()
	if cap == null:
		return
	assert_eq(cap.dock.free_count(), 2)
	cap.damage.sections["reactor"].state = CapitalSection.State.DESTROYED
	assert_eq(cap.dock.closed_reason(), "", "the ship still takes craft")
	assert_eq(cap.dock.free_count(), 1, "a lost collar is not free")
	assert_eq(cap.dock.refusal_for("ea_shuttle", true, 0), "White Star 9 has lost its docking collar")
	assert_eq(cap.dock.refusal_for("ea_shuttle", true, 1), "")
	var why: Array[String] = []
	assert_null(main.ship_docks.send_craft(cap.dock, &"ea_shuttle", 0, why), "nobody is sent to it")
	assert_eq(why, ["White Star 9 has lost its docking collar"] as Array[String])
	assert_eq(cap.dock.place_for("ea_shuttle", true, cap.dock.ports.positions[0]), 1, "the nearest is the one that is left")
	assert_eq(cap.dock.rules.place_wanted("ea_shuttle", true, cap.dock.ports.positions[0]), 1)
	var visitor: Combatant = main.ship_docks.send_craft(cap.dock, &"ea_shuttle", -1, why)
	assert_not_null(visitor)
	if visitor == null:
		return
	await wait_physics_frames(5)
	assert_eq([cap.dock.port_of(visitor.ship), cap.dock.given_up], [1, 0], "it goes there, and is not dropped")


func test_craft_waiting_for_a_collar_that_is_lost_go_to_the_other_or_are_told() -> void:
	var cap: CapitalShip = await _twin_star()
	if cap == null:
		return
	var why: Array[String] = []
	var crafts: Array[Combatant] = []
	for port: int in [0, 1, 0, -1] as Array[int]:  # two on their way in, one waits for the first by name, one for whichever frees
		crafts.append(main.ship_docks.send_craft(cap.dock, &"ea_shuttle", port, why))
	assert_false(crafts.has(null), "all sent: %s" % [why])
	if crafts.has(null):
		return
	var any_place: Dictionary = cap.dock._entry_of(crafts[3].ship)
	any_place["named"] = false
	any_place["port"] = 0
	assert_true(cap.dock.is_waiting(crafts[2].ship) and cap.dock.is_waiting(crafts[3].ship))
	var said: Dictionary[Ship, String] = {}
	cap.dock.gave_up.connect(func(craft: Ship, reason: String) -> void: said[craft] = reason)
	cap.damage.sections["reactor"].state = CapitalSection.State.DESTROYED
	await wait_physics_frames(3)
	assert_eq(said, {crafts[0].ship: "the docking collar is lost", crafts[2].ship: "the docking collar is lost"} as Dictionary[Ship, String])
	assert_true(cap.dock.is_waiting(crafts[3].ship), "it waits on")
	assert_eq([cap.dock.port_of(crafts[1].ship), cap.dock.port_of(crafts[3].ship)], [1, 1], "for the collar that is left")


func test_a_lost_collar_beside_a_bay_is_refused() -> void:
	var cap: CapitalShip = await _twin_star(true)
	if cap == null:
		return
	assert_gt(cap.dock.ports.bay_count(), 0, "it has berths too")
	cap.damage.sections["reactor"].state = CapitalSection.State.DESTROYED
	assert_eq(cap.dock.closed_reason(), "", "its bay is open")
	for port: int in [0, -1] as Array[int]:
		assert_eq(cap.dock.refusal_for("ea_shuttle", true, port), "White Star 9 has lost its docking collar", "place %d" % port)


func test_a_hulk_keeps_its_visitor_until_it_leaves_and_the_collar_goes_in_without_power() -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var visitor: Combatant = await _mated(cap, &"minbari_flyer")
	if visitor == null:
		return
	assert_true(cap.scuttle())
	await wait_physics_frames(3)
	assert_true(cap.is_hulk())
	assert_eq(cap.dock.docked_count(), 1, "it hangs on")
	assert_eq(main.ship_docks.undock_ship(visitor.display_name), "")
	await _fly(200.0, func() -> bool: return cap.dock.undockings == 1)
	await _fly(5.0)
	assert_eq([cap.dock.undockings, _is_drawn(cap), visitor.damageable.hull.fraction()], [1, false, 1.0])


func test_a_ship_that_breaks_up_lets_its_visitor_go() -> void:
	var cap: CapitalShip = await _star()
	if cap == null:
		return
	var visitor: Combatant = await _mated(cap, &"minbari_flyer")
	if visitor == null:
		return
	var node: DockCollarNode = _collar(cap)
	var craft: Ship = visitor.ship
	DebugConsole.registry.execute("capital focus %s" % String(cap.name))
	var blown: ConsoleResult = DebugConsole.registry.execute("capital damage reactor %.0f" % (2.0 * cap.damage.sections["reactor"].max_hp))[0]
	assert_true(blown.ok, str(blown.lines))
	await wait_physics_frames(3)
	assert_true(cap.damage.is_destroyed)
	assert_null(main.ship_docks.dock_of(craft), "nothing holds the craft")
	assert_false(craft.get_collision_exceptions().has(cap))
	assert_false(is_instance_valid(node) and node.is_visible_in_tree(), "the collar is gone with the ship")


func test_a_flyer_still_goes_to_a_hangar_where_no_collar_takes_it() -> void:
	assert_true(ShipDockPorts.lies_across("minbari_flyer"), "its lock is on its back")
	assert_false(ShipDockPorts.lies_across("ea_shuttle"), "the shuttle's is at its stern")
	var hull: Hardpoints = Hardpoints.load_file(ShipSpec.ASSET_ROOT.path_join("minbari_sharlin/hardpoints.json"))
	var ports: ShipDockPorts = ShipDockPorts.of(hull.raw)
	ports.add_berths(hull.raw, BayBerths.of(hull.raw, HangarRules.options(&"minbari_sharlin")))
	assert_false(ports.mates("minbari_flyer", true))
	var taken: Array[bool] = []
	taken.resize(ports.count())
	assert_true(ports.is_berth(ports.place_for("minbari_flyer", true, Vector3.ZERO, taken)))
