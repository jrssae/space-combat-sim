extends TestSteps
## Free flight's change of livery or ship with wingmen out: a livery of another wing takes the player to that wing, while the
## one left keeps its name and paint and goes to defend the station. A hull that would come down on the wing sends it home
## unharmed first, and past any other ship the new hull starts where there is room.

const STARFURY: StringName = &"starfury_aurora"
const THUNDERBOLT: StringName = &"ea_thunderbolt"
const BATTLECRAB: StringName = &"shadow_battlecrab"
const OMEGA: StringName = &"ea_omega"

var main: Main = null
var _saved: Variant = null
var _saved_liveries: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(STARFURY))
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)


func _main(allies: int = 12) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = allies
	main.player_ship = StringName(Settings.get_value(FreeFlightShips.SETTING))
	add_child_autofree(main)
	await _ticks(2)


func _names(ships: Array[Combatant]) -> PackedStringArray:
	var out := PackedStringArray()
	for ship: Combatant in ships:
		out.append(ship.display_name)
	out.sort()
	return out


func _swap(type: StringName, livery: String = "") -> void:
	_pick_ship(main, type, livery)
	await _ticks(2)


func _route_of(ship: Combatant) -> Route:
	return (ship.driver.brain as AiPilot).context.route


# The whole of Alpha out, each wingman in its slot by the player.
func _alpha_out() -> Array[Combatant]:
	var wing: Wing = main.wings.player_wing()
	wing.resize(LaunchDirector.WING_SIZE - 1)
	main.wings.replenish()
	var ship: Ship = main.ship
	for member: Combatant in wing.members():
		member.ship.global_position = ship.global_transform * wing.slot_offset(wing.slot_of(member))
		member.ship.linear_velocity = ship.linear_velocity
		member.ship.reset_physics_interpolation()
	await _ticks(2)
	assert_eq(wing.members().size(), 11)
	return wing.members()


func _assert_unharmed(ships: Array[Combatant]) -> void:
	for ship: Combatant in ships:
		assert_false(ship.damageable.hull.destroyed, ship.display_name)
		assert_eq(ship.damageable.hull.fraction(), 1.0, "%s took no damage" % ship.display_name)
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "nor did the player")


func _assert_left_to_defend(wing: Wing, wing_name: String, names: PackedStringArray) -> void:
	assert_eq(wing.name, wing_name, "it keeps its name")
	assert_false(wing.leader.is_player, "its first wingman leads it")
	var ships: Array[Combatant] = wing.members()
	ships.append(wing.leader)
	assert_eq(_names(ships), names, "and its callsigns")
	for ship: Combatant in ships:
		assert_eq(ship.ship.livery.wing, wing_name.to_lower(), "and its paint")
	assert_eq(wing.order, AiContext.Order.ENGAGE_AT_WILL)
	var route: Route = _route_of(wing.leader)
	assert_not_null(route, "it patrols")
	assert_true(route.loop and route.yield_to_attack and route.count() == 4)
	var station: Station = main.launches.station()
	for i: int in route.count():
		var at: Vector3 = main.world.universe_to_local(route.waypoint(i).position)
		assert_between(at.distance_to(station.global_position), 0.0, 12000.0, "by the station")


func test_another_livery_leads_another_wing_and_the_old_one_defends_the_station() -> void:
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	await _swap(STARFURY, "zeta")
	_assert_left_to_defend(alpha, "ALPHA", PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	var zeta: Wing = main.wings.player_wing()
	assert_eq([zeta.name, zeta.leader, zeta.members().size()], ["ZETA", main.combatant, 0], "Zeta is not out: nobody appears")
	assert_eq(main.wings.player_wing_name, "ZETA")
	await _ticks(60)
	assert_eq((alpha.leader.driver.brain as AiPilot).current.id, &"follow_path", "it is flying its patrol")
	assert_eq(main.launches.launch_wing("zeta"), "")
	assert_eq(zeta.members().size(), 11, "it forms on the player when it launches")
	assert_eq(zeta.members()[0].ship.livery.wing, "zeta")


func test_the_old_wing_picked_again_forms_up_again() -> void:
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	await _swap(STARFURY, "beta")
	await _swap(STARFURY, "alpha")
	assert_same(main.wings.player_wing(), alpha)
	assert_eq(alpha.leader, main.combatant)
	assert_eq(_names(alpha.members()), PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	assert_eq(alpha.order, AiContext.Order.FORM_ON_ME)
	assert_null(alpha.patrol)
	for member: Combatant in alpha.members():
		assert_null(_route_of(member), "%s is off the patrol" % member.display_name)


func test_the_same_livery_again_changes_nothing() -> void:
	await _main()
	main.wings.replenish()
	var wing: Wing = main.wings.player_wing()
	var members: Array[Combatant] = wing.members()
	var order: AiContext.Order = wing.order
	await _swap(STARFURY, "alpha")
	assert_same(main.wings.player_wing(), wing)
	assert_eq([wing.leader, wing.members(), wing.order, wing.patrol], [main.combatant, members, order, null])


func test_a_wing_in_space_forms_up_on_the_player_who_is_its_number_one() -> void:
	await _main(20)
	main.wings.replenish()
	assert_eq(main.launches.launch_wing("beta", 7), "")
	assert_eq(main.launches.wing_strength("beta"), 7)
	assert_gt(main.wings.flights_of("beta").size(), 1, "the station flies it as flights")
	var alpha: Wing = main.wings.player_wing()
	await _swap(STARFURY, "beta")
	var beta: Wing = main.wings.player_wing()
	assert_eq([beta.name, beta.leader, beta.flight], ["BETA", main.combatant, 0])
	assert_eq(beta.order, AiContext.Order.FORM_ON_ME)
	assert_eq(beta.members().size(), 7, "all of it")
	assert_false(_names(beta.members()).has("BETA 1"), "its lead gave the player number 1")
	var seen: Dictionary = {}
	for member: Combatant in beta.members():
		seen[member.display_name] = true
		assert_eq(member.ship.livery.number, int(member.display_name.get_slice(" ", 1)), "painted with its callsign's number")
	assert_eq(seen.size(), 7, "no callsign twice")
	assert_eq(main.launches.wing_strength("beta"), 7, "the station still counts them")
	assert_eq(main.wings.wings.filter(func(w: Wing) -> bool: return w.name == "BETA").size(), 1)
	_assert_left_to_defend(alpha, "ALPHA", PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))


func test_a_thunderbolt_brings_its_wing_the_same_way() -> void:
	FreeFlightLivery.store(THUNDERBOLT, "delta")
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	await _swap(THUNDERBOLT)
	_assert_left_to_defend(alpha, "ALPHA", PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	var delta: Wing = main.wings.player_wing()
	assert_eq([delta.name, delta.leader, delta.members().size()], ["DELTA", main.combatant, 0])


func test_a_hull_that_flies_alone_and_back_with_another_livery() -> void:
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	await _swap(&"ea_shuttle")
	assert_null(main.wings.player_wing())
	await _swap(STARFURY, "beta")
	_assert_left_to_defend(alpha, "ALPHA", PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	assert_eq(main.wings.player_wing().name, "BETA")


func test_a_wingman_docking_stays_with_the_wing_it_was_in() -> void:
	await _main()
	main.wings.replenish()
	var member: Combatant = main.wings.player_wing().members()[1]
	assert_eq(main.docking.start_wingman(member), "")
	await _swap(STARFURY, "delta")
	assert_eq(member.display_name, "ALPHA 3")
	assert_not_null(main.docking.visit_of("ALPHA 3"))


func test_a_battlecrab_in_the_middle_of_the_wing_sends_it_home_unharmed() -> void:
	await _main()
	var ships: Array[Combatant] = await _alpha_out()
	await _swap(BATTLECRAB)
	await _ticks(60)
	_assert_unharmed(ships)
	for ship: Combatant in ships:
		assert_false(main.ships.alive().has(ship), "%s is home" % ship.display_name)
	for wing: Wing in main.wings.wings:
		assert_true(wing.members().is_empty(), "nobody is left out")
		assert_eq(range(1, wing.size + 1).filter(func(slot: int) -> bool: return wing.is_lost(slot)), [], "nobody is lost")


func test_an_omega_over_a_thunderbolts_wing_sends_it_home_unharmed() -> void:
	Settings.set_value(FreeFlightShips.SETTING, String(THUNDERBOLT))
	await _main()
	var ships: Array[Combatant] = await _alpha_out()
	await _swap(OMEGA)
	await _ticks(60)
	_assert_unharmed(ships)
	for ship: Combatant in ships:
		assert_false(main.ships.alive().has(ship), "%s is home" % ship.display_name)


func test_a_new_hull_that_touches_no_wingman_leaves_the_wing_out() -> void:
	await _main()
	main.wings.replenish()  # they enter far behind
	var alpha: Wing = main.wings.player_wing()
	var members: Array[Combatant] = alpha.members()
	for member: Combatant in members:
		member.ship.global_position += main.ship.global_basis.x * 4000.0
	await _swap(&"ea_shuttle")
	assert_eq(alpha.members().size(), 2, "its first wingman leads it")
	for member: Combatant in members:
		assert_true(main.ships.alive().has(member))


func test_the_new_hull_starts_clear_of_a_ship_that_is_no_wingman() -> void:
	await _main()
	var ship: Ship = main.ship
	var at: Vector3 = ship.global_position
	var entry: HullEntry = HullEntry.of_type(OMEGA)
	var inside: Vector3 = ship.global_transform * entry.volumes[entry.volumes.size() / 2].transform.origin
	var bystander: Combatant = main.ships.acquire("BYSTANDER 1", main.world.to_universe(main.world.global_transform.affine_inverse() * inside),
			ship.global_basis, ship.linear_velocity + ship.global_basis.x * 8.0, null, ShipPool.ALLY_TYPE)
	await _ticks(1)
	await _swap(OMEGA)
	await _ticks(60)
	assert_gt(main.ship.global_position.distance_to(at), 25.0, "the hull started elsewhere")
	assert_false(entry.touches(main.ship.global_transform, main.ship.linear_velocity, bystander))
	_assert_unharmed([bystander] as Array[Combatant])


func test_a_ship_coming_within_the_next_second_is_touched() -> void:
	await _main()
	var entry: HullEntry = HullEntry.of_type(STARFURY)
	var pose: Transform3D = main.ship.global_transform
	var other: Combatant = main.ships.acquire("BYSTANDER 1", UniversePos.new(), Basis.IDENTITY, Vector3.ZERO, null, ShipPool.ALLY_TYPE)
	other.ship.global_position = pose * Vector3(60.0, 0.0, 0.0)
	other.ship.linear_velocity = Vector3.ZERO
	assert_false(entry.touches(pose, Vector3.ZERO, other), "60 m off and still")
	other.ship.linear_velocity = pose.basis.x * -80.0
	assert_true(entry.touches(pose, Vector3.ZERO, other), "but it is here within the second")
	other.ship.linear_velocity = Vector3.ZERO
	assert_true(entry.touches(pose, pose.basis.x * 80.0, other), "and so is one the hull runs into")


func test_the_launch_bay_shows_the_wing_the_livery_picks() -> void:
	await _main()
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)
	main.launches.skip()
	await _ticks(2)
	assert_false(main.services.controls_locked())
	main.wings.replenish()
	await _swap(STARFURY, "beta")
	var rack := main.services.scene_root.get_node(NodePath(LaunchRackWing.NODE_NAME)) as LaunchRackWing
	assert_eq(rack.parked().size(), 11)
	var beta: Vector4 = Livery.shader_value(FreeFlightLivery.paint(STARFURY, "beta").primary)
	for one: MeshInstance3D in rack.parked():
		assert_eq(one.get_instance_shader_parameter(&"livery_primary"), beta)
	await _swap(THUNDERBOLT, "delta")
	assert_eq(rack.parked().size(), 11)
	for one: MeshInstance3D in rack.parked():
		assert_eq(one.mesh, MeshAssets.for_asset(ShipCatalog.hull_spec(STARFURY).asset_id), "changed in the pause menu into a Thunderbolt: the bay stays Starfuries")


func test_with_no_station_the_old_wing_holds_and_a_touched_wing_moves_clear() -> void:
	await _main()
	var ships: Array[Combatant] = await _alpha_out()
	main.services.far_props.station = null
	await _swap(BATTLECRAB)
	await _ticks(30)
	_assert_unharmed(ships)
	var entry: HullEntry = HullEntry.of_type(BATTLECRAB)
	for ship: Combatant in ships:
		assert_true(main.ships.alive().has(ship), "%s stays out" % ship.display_name)
		assert_false(entry.touches(main.ship.global_transform, main.ship.linear_velocity, ship), "clear of the hull")
	await _swap(STARFURY, "beta")
	var alpha: Wing = main.wings.wing_named("ALPHA")
	var route: Route = _route_of(alpha.leader)
	assert_eq(route.count(), 1, "it holds its place")
	assert_between(main.world.universe_to_local(route.waypoint(0).position).distance_to(alpha.leader.ship.global_position), 0.0, 50.0)


func test_a_flight_wingman_docked_stays_docked_in_the_wing_picked() -> void:
	await _main(20)
	assert_eq(main.launches.launch_wing("beta", 6), "")
	var flights: Array[Wing] = main.wings.flights_of("beta")
	var member: Combatant = flights[1].members()[0]
	flights[1].set_away(member, true)
	await _swap(STARFURY, "beta")
	var beta: Wing = main.wings.player_wing()
	assert_gt(beta.slot_of(member), 0)
	assert_true(beta.is_away(member))


func test_a_left_wing_with_nobody_alive_is_not_sent_anywhere() -> void:
	await _main()
	main.wings.replenish()
	await _swap(&"ea_shuttle")
	for wing: Wing in main.wings.wings:
		for ship: Combatant in wing.members() + [wing.leader]:
			main.ships.release(ship)
	await _swap(STARFURY, "beta")
	assert_eq(main.wings.player_wing().name, "BETA")


# The player leads `names` of `wing_name`, which form on it and take its orders.
func _assert_mine(wing_name: String, names: PackedStringArray) -> void:
	var wing: Wing = main.wings.player_wing()
	assert_eq([wing.name, wing.leader, wing.callsign(0)], [wing_name, main.combatant, "%s 1" % wing_name])
	assert_eq(_names(wing.members()), names, "their callsigns")
	assert_eq(wing.order, AiContext.Order.FORM_ON_ME, "forming up")
	assert_eq(main.wings.roster().size(), names.size(), "on the roster")
	assert_eq(main.wings.hud_roster().size(), names.size(), "and on the HUD's")
	for member: Combatant in wing.members():
		assert_eq((member.driver.brain as AiPilot).context.leader_id, main.combatant.targetable.get_instance_id(), member.display_name)
	assert_true(main.wings.give_order(AiContext.Order.ENGAGE_AT_WILL)["ok"], "the wing takes orders")
	var said: Dictionary = main.wings.give_order(AiContext.Order.FORM_ON_ME)
	assert_true(String(said["line"]).begins_with(wing_name), String(said["line"]))


func test_wingmen_left_for_a_white_star_come_back_in_a_starfury_and_a_thunderbolt() -> void:
	await _main()
	main.wings.replenish()
	var wing: Wing = main.wings.player_wing()
	var spare: Combatant = wing.members()[2]
	main.wings.leave(wing, spare)
	main.ships.release(spare)
	for member: Combatant in wing.members():
		member.ship.global_position += main.ship.global_basis.x * 4000.0  # clear of the White Star
	var names := PackedStringArray(["ALPHA 2", "ALPHA 3"])
	await _swap(&"isa_whitestar")
	assert_null(main.wings.player_wing())
	var left: Wing = main.wings.wing_named("ALPHA")
	left.leader.ship.park_for_tier()  # far off, its lead is flown by the low-attention tier
	await _swap(STARFURY)
	_assert_mine("ALPHA", names)
	await _swap(THUNDERBOLT)
	_assert_mine("ALPHA", names)


func test_an_unaffiliated_fighter_starts_alone() -> void:
	for type: StringName in [STARFURY, THUNDERBOLT]:
		Settings.set_value(FreeFlightShips.SETTING, String(type))
		FreeFlightLivery.store(type, "unaffiliated")
		await _main()
		assert_null(main.wings.player_wing(), "%s leads none" % type)
		assert_true(main.wings.player_flies_alone)
		assert_eq(main.services.launch_arm(&"delta"), &"delta", "it leaves from the usual arm")
		assert_eq(main.services.start_with_hull_launch(), "")
		await _ticks(2)
		var rack := main.services.scene_root.get_node_or_null(NodePath(LaunchRackWing.NODE_NAME)) as LaunchRackWing
		assert_true(rack == null or rack.parked().is_empty(), "no wing hangs behind it")
		assert_null(main.wings.player_wing())
		for wing: Wing in main.wings.wings:
			assert_true(wing.leader == null or not wing.leader.is_player, "no wing follows it")
		main.free()


func test_unaffiliated_sends_the_wing_to_defend_and_back_takes_it_again() -> void:
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	await _swap(STARFURY, "unaffiliated")
	assert_null(main.wings.player_wing())
	_assert_left_to_defend(alpha, "ALPHA", PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	assert_eq(main.ship.livery.wing, "")
	await _swap(STARFURY, "alpha")
	assert_same(main.wings.player_wing(), alpha)
	assert_eq(alpha.leader, main.combatant)
	assert_eq(_names(alpha.members()), PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	assert_eq(alpha.order, AiContext.Order.FORM_ON_ME)


func test_another_hull_in_no_wing_leaves_the_wing_too() -> void:
	FreeFlightLivery.store(THUNDERBOLT, "unaffiliated")
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	await _swap(THUNDERBOLT)
	assert_null(main.wings.player_wing())
	_assert_left_to_defend(alpha, "ALPHA", PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	await _swap(THUNDERBOLT, "beta")
	assert_eq([main.wings.player_wing().name, main.wings.player_wing().leader], ["BETA", main.combatant])


func test_a_wing_that_left_a_renegade_stays_away_in_another_ship() -> void:
	await _main()
	main.wings.replenish()
	var alpha: Wing = main.wings.player_wing()
	assert_eq(main.services.standing.turn(Factions.EARTH_ALLIANCE), "")
	assert_null(main.wings.player_wing())
	await _swap(THUNDERBOLT, "alpha")
	var mine: Wing = main.wings.player_wing()
	assert_ne(mine, alpha, "an empty one of its own")
	assert_eq([mine.name, mine.leader, mine.members().size()], ["ALPHA", main.combatant, 0])
	assert_false(alpha.leader.is_player)
	assert_eq(alpha.members().size(), 2, "they keep to themselves")


# Orders Babylon 5 to launch `wing` as the player does: the station selected, the comms menu, LAUNCH WING, the wing.
func _order_launch(wing: String) -> void:
	assert_true(main.ship.targeting.select_id(main.station_commands.station().targetable.get_instance_id()))
	assert_eq(main.comms.open(), "")
	assert_eq(main.comms.menu.page_title(), CommsMenuDirector.STATION_TITLE)
	assert_true(_exec('commsmenu pick "launch wing"').ok)
	assert_true(_exec("commsmenu pick %s" % wing).ok and (not main.comms.is_open() or _exec("commsmenu pick all").ok))
	await _ticks(3)


# Alpha launched by the player's own order, `lost` of it shot down since.
func _alpha_launched(lost: int = 0) -> PackedStringArray:
	await _order_launch("alpha")
	var alpha: Wing = main.wings.player_wing()
	assert_eq(alpha.members().size(), 11)
	for i: int in lost:
		main.ships.release(alpha.member_at(alpha.size - i))
	await _ticks(2)
	return _names(alpha.members())


# Puts the wing where the next hull comes down on it.
func _gather() -> void:
	main.launches.launches.clear()
	for member: Combatant in main.wings.player_wing().members():
		main.launches.let_go(member.ship)
		member.ship.global_position = main.ship.global_transform * main.wings.player_wing().slot_offset(main.wings.player_wing().slot_of(member))
		member.ship.linear_velocity = main.ship.linear_velocity
		member.ship.reset_physics_interpolation()
	await _ticks(2)


func test_the_whole_wing_comes_when_ordered_after_a_change_of_livery() -> void:
	for type: StringName in [STARFURY, THUNDERBOLT]:
		for pick: String in ["beta", "delta", "zeta"]:
			Settings.set_value(FreeFlightShips.SETTING, String(type))
			Settings.set_value(FreeFlightLivery.SETTING, "")
			await _main(24)
			var alpha: PackedStringArray = await _alpha_launched()
			await _swap(type, pick)
			assert_eq(main.wings.wing_named("ALPHA").members().size(), alpha.size() - 1, "Alpha stays one wing")
			await _order_launch(pick)
			await _ticks(2)
			_assert_all_out(pick.to_upper(), 11)
			main.free()


func test_the_whole_wing_comes_when_it_was_out_already_as_flights() -> void:
	Settings.set_value(FreeFlightShips.SETTING, String(THUNDERBOLT))
	await _main(48)
	await _order_launch("all")
	await _swap(THUNDERBOLT, "delta")
	_assert_all_out("DELTA", 12)
	assert_eq(main.wings.wings.filter(func(w: Wing) -> bool: return w.name == "DELTA").size(), 1)
	await _swap(THUNDERBOLT, "alpha")
	_assert_all_out("ALPHA", 11)


# `count` wingmen of wing `wing_name` follow the player, on the roster and in their slots' brief.
func _assert_all_out(wing_name: String, count: int) -> void:
	var wing: Wing = main.wings.player_wing()
	assert_eq([wing.name, wing.leader, wing.members().size()], [wing_name, main.combatant, count])
	var rows: Array[Dictionary] = main.wings.hud_roster()
	assert_eq(rows.filter(func(r: Dictionary) -> bool: return not bool(r["down"])).size(), count, "on the HUD")
	for member: Combatant in wing.members():
		assert_eq((member.driver.brain as AiPilot).context.leader_id, main.combatant.targetable.get_instance_id(), member.display_name)


func test_the_wing_left_out_rejoins_in_either_fighter_after_several_changes() -> void:
	await _main(12)
	var names: PackedStringArray = await _alpha_launched()
	for hull: StringName in [&"ea_shuttle", OMEGA]:
		for back: StringName in [STARFURY, THUNDERBOLT]:
			await _swap(hull)
			assert_null(main.wings.player_wing())
			await _swap(&"saturn_4_transport")
			await _ticks(30)
			await _swap(back)
			_assert_all_out("ALPHA", 11)
			assert_eq(_names(main.wings.player_wing().members()), names, "the same ships")
			assert_eq(main.wings.player_wing().order, AiContext.Order.FORM_ON_ME)
			assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), 11, "nobody is launched twice")


func test_a_wing_sent_home_launches_by_itself_when_the_player_is_back() -> void:
	for back: StringName in [STARFURY, THUNDERBOLT]:
		Settings.set_value(FreeFlightShips.SETTING, String(STARFURY))
		await _main(12)
		var names: PackedStringArray = await _alpha_launched(3)
		await _gather()
		await _swap(BATTLECRAB)
		assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), 0, "home")
		await _ticks(60)
		assert_eq(main.launches.last_launch_size("alpha"), 0, "it waits while the player flies the big ship")
		await _swap(back)
		assert_eq(main.station_commands.last_line, "Alpha Wing, cleared to launch.")
		assert_eq(main.launches.last_launch_size("alpha"), 8, "from its bay")
		_assert_all_out("ALPHA", 8)
		assert_eq(_names(main.wings.player_wing().members()), names, "those lost stay lost")
		assert_eq(main.wings.player_wing().order, AiContext.Order.FORM_ON_ME)
		await _ticks(5)
		for member: Combatant in main.wings.player_wing().members():
			assert_true(member.ship.clamped, "%s is on its rack: nobody pops up by the player" % member.display_name)
		main.free()


func test_changes_during_the_launch_neither_launch_twice_nor_lose_the_wing() -> void:
	await _main(12)
	await _alpha_launched()
	await _gather()
	await _swap(BATTLECRAB)
	await _swap(STARFURY)
	for hull: StringName in [BATTLECRAB, OMEGA, &"ea_shuttle"]:
		await _swap(hull)
		await _swap(STARFURY)
		_assert_all_out("ALPHA", 11)
		assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), 11)
	# And with a big hull over it once more before the launch is through.
	for member: Combatant in main.wings.player_wing().members():
		main.launches.let_go(member.ship)
		member.ship.global_position = main.ship.global_position + main.ship.global_basis.x * 40.0
	await _swap(BATTLECRAB)
	assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), 0, "home again")
	assert_false(main.launches.is_launching("alpha"), "the launch ended with it")
	await _swap(THUNDERBOLT, "alpha")
	_assert_all_out("ALPHA", 11)
	assert_eq(main.launches.last_launch_size("alpha"), 11)


func test_a_wing_sent_home_waits_while_another_or_none_is_picked() -> void:
	await _main(12)
	await _alpha_launched()
	await _gather()
	await _swap(BATTLECRAB)
	await _swap(STARFURY, "beta")
	assert_eq(main.launches.launches.size(), 0, "Beta was not sent home")
	assert_eq(main.wings.player_wing().members().size(), 0)
	await _swap(STARFURY, "unaffiliated")
	assert_eq(main.launches.launches.size(), 0)
	await _swap(STARFURY, "alpha")
	assert_eq(main.launches.last_launch_size("alpha"), 11, "Alpha comes once it is picked")
	_assert_all_out("ALPHA", 11)


func test_a_wing_told_to_dock_stays_docked() -> void:
	await _main(12)
	await _alpha_launched()
	await _gather()
	assert_true(bool(main.station_commands.run(&"recall")["ok"]))
	await _swap(BATTLECRAB)
	await _swap(STARFURY)
	assert_eq(main.launches.launches.size(), 0, "it was the player who sent it in")
	await _order_launch("alpha")
	_assert_all_out("ALPHA", 11)


func test_a_wing_babylon_5_cannot_launch_is_refused_as_to_the_players_order() -> void:
	await _main(12)
	await _alpha_launched()
	await _gather()
	await _swap(BATTLECRAB)
	var profile: LaunchProfile = main.launches.profile
	main.launches.profile = null
	await _swap(STARFURY)
	assert_eq(main.station_commands.last_line, "Unable to launch Alpha Wing.")
	assert_eq(main.wings.player_wing().members().size(), 0)
	main.launches.profile = profile
	await _order_launch("alpha")
	_assert_all_out("ALPHA", 11)
	await _swap(STARFURY)
	assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), 11, "and is not called a second time")


func test_a_change_of_ship_while_the_launch_is_still_filmed_leaves_no_errors() -> void:
	await _main()
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)
	main.launches.skip()
	await _ticks(10)
	await _swap(THUNDERBOLT, "beta")
	await _ticks(10)
	assert_eq(main.wings.player_wing().name, "BETA")
	assert_engine_error_count(0)
