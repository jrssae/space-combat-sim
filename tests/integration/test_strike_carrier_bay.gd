extends StrikeCarrierCase
## The raiders' strike carrier's docking bay: the door across its mouth and the lamp in its hall.


func test_its_bay_door_opens_while_its_fighters_launch_and_come_home_and_shuts_after() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	run.options["recall_left"] = 0  # only the test calls a fighter home
	var door: BayDoorNode = cap.bay_doors.get("bay_dock")
	assert_not_null(door, "its bay has a door")
	assert_not_null(cap.pad_doors, "held open for its cradles' craft")
	if door == null or cap.pad_doors == null:
		return
	assert_eq(door.bay, "bay_dock")
	assert_eq(door.amount, 0.0, "shut as it comes in with its fighters on their pads")
	assert_not_null(door.glow, "its hall has a glow for its corners")
	if door.glow == null:
		return
	assert_false(door.glow.visible, "dark while the door is shut")
	assert_eq(door.glow.get_parent(), door.get_parent(), "on the hull, beside the door")
	assert_string_contains(_run("carrier status").lines[0], "bay door shut")
	await _fly(60.0, func() -> bool: return cap.pad_doors.is_open())
	assert_gt(cap.pads.busy_count(), 0, "it opens as the first fighter lifts off")
	var t0: float = SimClock.now()
	var away_s: Array[float] = [INF]  # when the last fighter was away
	var watch: Callable = func() -> void:
		if away_s[0] == INF and cap.pads.busy_count() == 0:
			away_s[0] = SimClock.now()
	await _fly(20.0, func() -> bool:
		watch.call()
		return door.amount >= 1.0)
	assert_almost_eq(SimClock.now() - t0, 8.0, 0.5, "a door that tall takes 8 s on the sim's clock")
	await _fly(0.1)  # a frame draws the door where it stopped, and its glow with it
	assert_true(door.glow.visible, "open: its hall's corners glow")
	assert_almost_eq(door.glow.level, 1.0, 1e-6)
	var red: Color = door.glow.shown_colour()
	assert_true(red.r > 4.0 * maxf(red.g, red.b) and red.r < 0.4, "dim and red (%s)" % red)
	assert_eq(cap.bay_lamps.emitters.size(), 1, "with no lamp of its own: the hall's white lamp is its only light")
	assert_string_contains(_run("carrier status").lines[0], "bay door open")
	assert_almost_eq(float(DebugConsole.registry.read("carriers.bay_door")["value"]), 1.0, 1e-6)
	await _fly(60.0, func() -> bool:
		watch.call()
		return away_s[0] < INF)
	assert_eq(cap.pads.busy_count(), 0, "every fighter is away")
	assert_true(cap.pad_doors.is_open(), "it stays open a while after the last one")
	await _fly(30.0, func() -> bool: return door.amount <= 0.0)
	assert_eq(door.amount, 0.0, "then it shuts")
	assert_almost_eq(SimClock.now() - away_s[0], CarrierBayDoors.LINGER_S + 8.0, 1.0, "after its wait and its roll")
	await _fly(0.1)
	assert_false(door.glow.visible, "and the glow is gone with it")
	assert_true(cap.pads.recall(run.fighters[0] as Ship), "a fighter called home")
	await _fly(2.0)
	assert_true(cap.pad_doors.is_open(), "it opens again for one coming home")


func test_its_hall_is_lit_dim_and_white_with_the_door_shut() -> void:
	assert_true(_run("transit docked").ok)
	var cap := carriers.runs()[0].carrier as CapitalShip
	assert_not_null(cap.bay_lamps, "its hall has a lamp")
	var door: BayDoorNode = cap.bay_doors.get("bay_dock")
	if cap.bay_lamps == null or door == null:
		return
	assert_eq(door.amount, 0.0, "the door is shut")
	assert_null(door.emitter, "the door lights nothing: the lamp is steady")
	assert_eq(cap.bay_lamps.emitters.size(), 1)
	var lamp: LightEmitter = cap.bay_lamps.emitters[0]
	assert_gt(lamp.energy, 0.0, "lit all the same: the bridge's gallery looks into the hall")
	assert_eq(lamp.specular, 0.0, "soft: no hot spot on a wall")
	assert_lt(lamp.attenuation, 1.0, "and little falloff across the hall")
	assert_gt(minf(lamp.color.r, minf(lamp.color.g, lamp.color.b)), 0.9, "white")
	assert_true(lamp.interior_only, "it lights the hall, never the hull's outside")


# A carrier on its own, held where it is (a dock takes nobody while its ship is under way), with no fighters of its own
# aboard: they would launch at the player and hunt the visitor.
func _held_carrier() -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(&"raider_strike_carrier", Factions.RAIDERS, "STRIKE 1", main.world.rest_velocity())
	CarrierComplement.of(cap).empty()
	main.world.spawn(cap, main.world.to_universe(Vector3(0.0, 3000.0, 0.0)), Basis.IDENTITY)
	await wait_physics_frames(2)
	cap.dock.hold_station()
	return cap


# Whether `craft` lies inside the bay's hall (its origin, in the carrier's frame).
func _in_hall(cap: CapitalShip, craft: Ship) -> bool:
	var bay: Dictionary = cap.hardpoints()["bays"][0]
	var at: Vector3 = cap.global_transform.affine_inverse() * craft.global_position
	var exit: Array = bay["exit"]
	var mouth: Array = bay["mouth_m"]
	return absf(at.x) < 0.5 * float(mouth[0]) and absf(at.y - float(exit[1])) < float(mouth[1]) \
			and at.z > float(exit[2]) and at.z < float(exit[2]) + float(bay["depth_m"])


func test_a_brezebel_docks_inside_its_bay_and_leaves_again() -> void:
	var cap: CapitalShip = await _held_carrier()
	var dock: ShipDock = cap.dock
	assert_not_null(dock, "its bay takes visitors: the framework's dock")
	if dock == null:
		return
	assert_gt(dock.free_berths(), 0, "a berth in the bay")
	assert_eq(dock.refusal_for("raider_fighter", false), "a raider_fighter has no docking lock (it lands in bays)", "its own fighters ride its cradles, not the bay")
	var why: Array[String] = []
	# Centauri and raiders are no allies: the Brezebel sent to this bay flies for the raiders, the carrier's own side.
	var liner: Combatant = main.ship_docks.send_craft(dock, &"centauri_brezebel", -1, why)
	assert_not_null(liner, "a Brezebel is sent to the bay: %s" % [why])
	if liner == null:
		return
	assert_eq(liner.faction, Factions.RAIDERS, "flying for the carrier's side")
	var craft: Ship = liner.ship
	assert_eq(dock.ports.names[dock.port_of(craft)], "bay_dock_0")
	var door_opened: Array[bool] = [false]
	await _fly(600.0, func() -> bool:
		door_opened[0] = door_opened[0] or cap.bay_door_open("bay_dock")
		return dock.docked_count() == 1)
	assert_eq(dock.docked_count(), 1, "it rests in its berth: %s" % [dock.describe_visits()])
	if dock.docked_count() != 1:
		return
	assert_true(door_opened[0], "the door opened for it")
	await wait_physics_frames(5)
	assert_true(_in_hall(cap, craft), "inside the hall")
	assert_eq(liner.damageable.hull.fraction(), 1.0, "and it never touched the hull")
	assert_eq(cap.damageable.hull.fraction(), 1.0)
	assert_almost_eq(craft.linear_velocity, cap.linear_velocity, Vector3.ONE * 0.01, "moving with the carrier")
	await _fly(12.0, func() -> bool: return not cap.bay_door_open("bay_dock"))
	assert_false(cap.bay_door_open("bay_dock"), "the door shut behind it")
	assert_eq(main.ship_docks.undock_ship(liner.display_name), "")
	await _fly(300.0, func() -> bool: return dock.undockings == 1)
	assert_eq(dock.undockings, 1, "it left through the mouth: %s" % [dock.describe_visits()])
	assert_false(_in_hall(cap, craft))
	assert_eq(liner.damageable.hull.fraction(), 1.0)
	assert_eq([dock.dockings, dock.undockings, dock.given_up], [1, 1, 0])


# A pooled craft of `type` for `faction`, holding still 600 m off the carrier's bow.
func _visitor(cap: CapitalShip, type: StringName, faction: StringName, label: String) -> Combatant:
	main.ships.prepare(type, 1)
	var at: UniversePos = main.world.to_universe(cap.global_position - cap.global_basis.z * 600.0)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle", "hold": true}, at, 3)
	var c: Combatant = main.ships.acquire(label, at, Basis.IDENTITY, main.world.rest_velocity(), made["brain"] as PilotBrain, type)
	assert_not_null(c, "a %s from the pool" % type)
	if c != null:
		HangarCraft.give_faction(c, faction)
	return c


func test_its_bay_takes_its_own_side_only() -> void:
	var cap: CapitalShip = await _held_carrier()
	var dock: ShipDock = cap.dock
	assert_eq(dock.options["accepts"], ShipDockRules.ACCEPTS_ALLIED, "its bay takes allies only")
	assert_ne(Factions.relation(Factions.RAIDERS, &"centauri"), Factions.Relation.FRIENDLY, "Centauri and raiders are no allies")
	var refusal: String = "STRIKE 1 takes only craft of its own side"
	var centauri: Combatant = _visitor(cap, &"centauri_brezebel", &"centauri", "VALERIUS")
	var hostile: Combatant = _visitor(cap, &"ea_shuttle", Factions.EARTH_ALLIANCE, "SHUTTLE 7")
	var neutral: Combatant = _visitor(cap, &"ea_shuttle", Factions.NEUTRAL, "SHUTTLE 8")
	var raider: Combatant = _visitor(cap, &"centauri_brezebel", Factions.RAIDERS, "PRIZE")
	if centauri == null or hostile == null or neutral == null or raider == null:
		return
	assert_true(Factions.is_hostile(Factions.EARTH_ALLIANCE, Factions.RAIDERS))
	assert_eq(dock.start(centauri.ship), refusal, "a Centauri's own Brezebel is refused")
	assert_eq(main.ship_docks.dock_ship("SHUTTLE 7", "STRIKE 1"), refusal, "a hostile's craft is refused")
	assert_eq(dock.start(neutral.ship), refusal, "and a neutral's: allies only")
	assert_eq(dock.visits().size(), 0, "nobody is on the way in")
	assert_eq(dock.refusal(raider.ship), "", "a craft of the raiders' own may dock")
	assert_true(dock.accepts(Factions.RAIDERS))
	assert_false(dock.accepts(Factions.NEUTRAL))


func test_a_hostile_player_in_a_shuttle_is_refused_and_never_sees_its_bay() -> void:
	var cap: CapitalShip = await _held_carrier()
	var dock: ShipDock = cap.dock
	var flown: Variant = Settings.get_value(FreeFlightShips.SETTING)
	assert_eq(main.ship_swap.swap_to(&"ea_shuttle"), "", "the player flies an Earth Alliance shuttle, a craft the bay has a berth for")
	await _fly(1.0)
	assert_true(Factions.is_hostile(main.combatant.faction, cap.faction))
	assert_eq(dock.refusal_for("ea_shuttle", true, dock.place_named("bay", "ea_shuttle")), "", "the berth would take the hull")
	assert_false(dock.bay_nav.visible, "its SHUTTLE BAY point is hidden from a hostile player")
	assert_false(dock.bay_nav.targetable.is_active())
	assert_false(main.ship.targeting.select_id(dock.bay_nav.targetable.get_instance_id()), "and cannot be selected")
	assert_eq(main.ship_docks.start_player(dock, "bay"), "STRIKE 1 takes only craft of its own side", "the docking is refused")
	assert_null(main.ship_docks.player_visit())
	assert_false(main.controls_locked())
	# The same player on the carrier's side sees the point and may dock.
	HangarCraft.give_faction(main.combatant, Factions.RAIDERS)
	await _fly(1.0)
	assert_true(dock.bay_nav.visible, "an allied player is shown the bay")
	assert_true(main.ship.targeting.select_id(dock.bay_nav.targetable.get_instance_id()))
	assert_eq(dock.refusal(main.ship, dock.place_named("bay", "ea_shuttle")), "", "its berth is open to them")
	Settings.set_value(FreeFlightShips.SETTING, flown)


func test_its_door_stays_open_for_a_visitor_while_its_cradles_are_quiet_and_for_its_cradles_while_the_bay_is() -> void:
	var cap: CapitalShip = await _held_carrier()
	assert_true(cap.set_bay_door("bay_dock", true, true), "the hangar opens it for a craft through the mouth")
	cap.pad_doors.reset()
	await wait_physics_frames(3)
	assert_true(cap.bay_door_open("bay_dock"), "the cradles, with nobody to hold it for, do not shut it on the visitor")
	cap.set_bay_door("bay_dock", false, true)
	assert_false(cap.bay_door_open("bay_dock"))
