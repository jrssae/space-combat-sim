extends GutTest
## Orders for an allied capital (M10-T77, Q74, Q100, Q101) on the real main scene: with an Earth Alliance capital targeted the
## comms menu shows its orders instead of the wing's (a disguised renegade's too, whose captain only says it complies; a revealed
## one's never; another faction's by its relation or the scenario's word); attack follows the player's hostile target live, else
## the hostile nearest the capital, a fighter included; a carrier launches the wing picked from the ring, recalls its fighters
## and launches on its own again only for a new threat; escort, hold and jump out go to its brain and helm; the sitrep reports;
## the captain answers on the comms panel under the ship's name; the console gives the same orders.

const SPEED_UP: float = 4.0

var main: Main
var source: FakeInputSource
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false  # lone capitals unless a test stocks one
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await _ticks(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	source.release_all()
	CapitalHangar.stocked_on_spawn = true
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false
	Factions.reset()
	ContactScan.invalidate()


# A capital of `type` for `faction` `ahead_m` along the player's nose, across it, at rest and held there: its bow to the player's
# right, where Babylon 5 is, or to the left (`off_station`).
func _capital(type: StringName, faction: StringName, label: String, ahead_m: float, off_station: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, label, rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var player: Basis = main.ship.global_basis
	var facing: Basis = Basis(-player.z, player.y, player.x) if off_station else Basis(player.z, player.y, -player.x)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - player.z * ahead_m), facing)
	cap.set_course(Vector3.ZERO, rest)
	return cap


func _select(label: String) -> void:
	await _ticks(1)
	assert_true(main.ship.targeting.select_by_name(label), "%s selected" % label)
	await _ticks(2)


func test_a_civilian_liner_is_no_ally_capital_and_takes_no_orders() -> void:
	var liner: CapitalShip = _capital(&"ea_asimov", Factions.EARTH_ALLIANCE, "ODYSSEY", 3000.0)
	if liner == null:
		return
	assert_eq(liner.targetable.role, Targetable.Role.CIVILIAN, "the HUD reads it as a civilian, not an ally")
	assert_eq(TargetCategories.color_for(Factions.Relation.FRIENDLY, liner.targetable.role), TargetCategories.COLORS[TargetCategories.Category.CIVILIAN])
	await _select("ODYSSEY")
	assert_false(main.capital_orders.targeted(), "no capital orders for a liner")
	await _press(InputAdapter.COMMS_MENU)
	assert_ne(main.comms.menu.page_title(), "ODYSSEY", "no page of its own")
	assert_false(_read("comms_menu.entries").has("escort"), "no orders for it")


func test_the_menu_shows_an_allied_capitals_orders_by_the_rule() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	var renegade: CapitalShip = _capital(&"ea_omega", &"renegades", "BLACK OMEGA", 6000.0)
	var narn: CapitalShip = _capital(&"ea_omega", &"narn", "GQUAN", 9000.0)
	if ally == null or renegade == null or narn == null:
		return
	CapitalGuns.of(main.world).hold(renegade, true)  # a shot would give it away
	CapitalBeams.of(main.world).hold(renegade, true)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), CommsMenuDirector.CALL_TITLE, "nothing targeted: his own ring")
	await _press(InputAdapter.RADIAL_BACK)
	await _select("AGAMEMNON")
	assert_true(_read("capital_orders.targeted"), "an Earth Alliance capital always complies")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "AGAMEMNON", "its orders, under its name")
	assert_eq(_read("comms_menu.entries"),
			PackedStringArray(["attack", "launch wing", "recall", "escort", "hold position", "jump out", "sitrep"]))
	await _press(InputAdapter.RADIAL_BACK)
	# Q101: a disguised renegade shows its orders as an Earth Alliance capital would; its captain acknowledges and does nothing.
	await _select("BLACK OMEGA")
	assert_true(main.capital_orders.targeted(), "it passes for the Earth Alliance")
	renegade.release_helm()
	assert_true(_run("capcmd escort").ok)
	assert_eq(main.capital_orders.last_line, "Copy. Covering you.", "the captain says it will")
	assert_false(_read("capital_orders.complied"), "but does not")
	assert_false(renegade.has_meta(&"capital_charge"), "no escort")
	assert_true(_run("capcmd attack").ok)
	assert_eq(_read("capital_orders.attacking"), 0, "no attack")
	renegade.targetable.reveal()
	await _ticks(1)
	assert_false(main.capital_orders.targeted(), "revealed, a renegade never takes orders")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), CommsMenuDirector.CALL_TITLE)
	await _press(InputAdapter.RADIAL_BACK)
	await _select("GQUAN")
	Factions.table().set_relation(Factions.EARTH_ALLIANCE, &"narn", Factions.Relation.NEUTRAL)
	assert_false(main.capital_orders.targeted(), "a neutral faction's does not")
	Factions.table().set_relation(Factions.EARTH_ALLIANCE, &"narn", Factions.Relation.FRIENDLY)
	assert_true(main.capital_orders.targeted(), "an ally's does")
	assert_true(_run("capcmd allow narn off").ok)
	assert_false(main.capital_orders.targeted(), "unless the scenario says no")
	main.capital_orders.rule.per_faction.clear()
	assert_true(main.capital_orders.targeted())


func test_attack_follows_the_players_hostile_target_live_else_the_nearest_hostile() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	var near: CapitalShip = _capital(&"ea_omega", Factions.RAIDERS, "SCAVENGER", 7000.0)
	var far: CapitalShip = _capital(&"ea_omega", Factions.RAIDERS, "MARAUDER", 12000.0)
	Factions.table().set_relation(Factions.EARTH_ALLIANCE, &"narn", Factions.Relation.NEUTRAL)
	var narn: CapitalShip = _capital(&"ea_omega", &"narn", "GQUAN", 9000.0)
	if ally == null or near == null or far == null or narn == null:
		return
	for cap: CapitalShip in [ally, near, far]:
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _select("AGAMEMNON")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "my target")
	await _press(InputAdapter.RADIAL_ENTRIES[0])  # key 1: ATTACK
	assert_eq(main.capital_orders.last_line, "Copy. Engaging your target.")
	assert_eq(_read("capital_orders.brain_orders"), "attack nearest hostile part 0", "the capital itself selected: no hostile target")
	await _fly(2.0)
	assert_eq(int(brains.brain_state(ally)["target"]), near.get_instance_id(), "the hostile nearest to itself")
	assert_false(bool(brains.brain_state(ally)["held"]), "its helm is its brain's")
	# The player selects another hostile, one it knows from there, and picks its engines: the order follows at once.
	far.targetable.transponder_on = true
	await _select("MARAUDER")
	assert_true(main.ship.targeting.select_subsystem("engines"))
	await _ticks(2)
	assert_eq(_read("capital_orders.player_target"), "MARAUDER ENGINES")
	var raw: Array = main.capital_orders._core().capital_brain_state(ally.get_instance_id())
	assert_eq([int(raw[11]), int(raw[12])], [far.get_instance_id(), 3], "the order its native brain holds: the target and its engines")
	await _fly(2.0)
	assert_eq(int(brains.brain_state(ally)["target"]), far.get_instance_id(), "the player's target, though further")
	# A ship that is not hostile selected: back to the nearest hostile.
	await _select("GQUAN")
	assert_eq(_read("capital_orders.player_target"), "nearest hostile")
	await _fly(2.0)
	assert_eq(int(brains.brain_state(ally)["target"]), near.get_instance_id())


func test_a_fighter_target_is_the_capitals_and_its_other_guns_keep_firing() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 2500.0)
	if ally == null:
		return
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)  # free flight keeps no raiders
	var spawned: ConsoleResult = _run("spawn raider idle 1500")
	assert_true(spawned.ok, spawned.text())
	if not spawned.ok:
		return
	var raider: String = spawned.lines[0].split(" (")[0]
	await _select("AGAMEMNON")
	assert_true(_run("capcmd attack").ok)
	await _select(raider)
	var fighter: Node = (instance_from_id(main.ship.targeting.selected_id()) as Targetable).get_parent()
	await _fly(2.0)
	assert_eq(int(CapitalBrains.of(main.world).brain_state(ally)["target"]), fighter.get_instance_id(),
			"the player's fighter target is the capital's (its guns take it where they bear; the rest the nearest, cargo tests)")


func test_a_carrier_launches_the_wing_picked_and_recalls_its_fighters() -> void:
	CapitalHangar.stocked_on_spawn = true
	var nova: CapitalShip = _capital(&"ea_nova", Factions.EARTH_ALLIANCE, "NOVA", 2500.0)
	if nova == null:
		return
	CapitalGuns.of(main.world).hold(nova, true)
	CapitalBeams.of(main.world).hold(nova, true)
	nova.hangar.auto = false
	nova.hangar.prepare_pool()
	await _select("NOVA")
	await _press(InputAdapter.COMMS_MENU)
	await _press(InputAdapter.RADIAL_ENTRIES[1])  # key 2: LAUNCH WING
	assert_eq(main.comms.menu.page_title(), "LAUNCH WING")
	assert_eq(_read("comms_menu.entries"), PackedStringArray(["delta", "echo", "all"]), "the Nova's two wings (Q73)")
	await _press(InputAdapter.RADIAL_ENTRIES[1])  # key 2: ECHO
	assert_false(main.comms.is_open())
	assert_true(nova.hangar.wing_is_out(1), "the second wing goes")
	assert_false(nova.hangar.wing_is_out(0), "the first stays aboard")
	assert_eq(main.capital_orders.last_line, "Copy. Launching Echo Wing.")
	await _ticks(20)
	assert_string_starts_with(_fighter_row(), "LAUNCHING 0 OF ")
	assert_false(_run("capcmd launch echo").ok, "not twice")
	assert_eq(main.capital_orders.last_line, "Negative. Echo Wing is already out.")
	assert_false(_run("capcmd launch omega").ok)
	await _fly(60.0, func() -> bool: return nova.hangar.out_count() >= 3)
	assert_gt(nova.hangar.out_count(), 0, "craft out")
	for entry: Dictionary in nova.hangar.craft_out():
		assert_true((entry["combatant"] as Combatant).display_name.begins_with("Echo"), "the picked wing's callsign")
	var sitrep: PackedStringArray = main.capital_orders.run(&"sitrep")["lines"]
	assert_true(sitrep[1].begins_with("Wings out: Echo"), sitrep[1])
	nova.hangar.auto = true
	nova.hangar.on_threat(4, 0)
	assert_true(_run("capcmd recall").ok)
	assert_eq(main.capital_orders.last_line, "All fighters: return to the NOVA.")
	assert_true(nova.hangar.recalling, "every craft called home")
	await _ticks(20)
	var called: int = nova.hangar.out_count()
	assert_eq(_fighter_row(), "RECALLED 0 OF %d" % called, "counted for the player who gave the order, in a fighter too")
	assert_true(nova.hangar.launch_held, "nothing of its own launched")
	nova.hangar.on_threat(4, 0)
	assert_true(nova.hangar.launch_held, "the hostiles counted at the recall are no new threat")
	nova.hangar.on_threat(2, 0)
	nova.hangar.on_threat(3, 0)
	assert_false(nova.hangar.launch_held, "one more than the fewest since: a new threat, it may launch again (Q101)")
	nova.hangar.on_threat(0, 0)
	assert_true(_run("capcmd recall").ok)
	await _fly(150.0, func() -> bool: return nova.hangar.out_count() == 0)
	await _ticks(20)
	assert_string_starts_with(_fighter_row(), "RECALLED ")
	var words: PackedStringArray = _fighter_row().split(" ")
	assert_eq(words[1], words[3], "the count ends with all of them home")


# What the HUD says of the selected carrier's one wing out.
func _fighter_row() -> String:
	var rows: Array[Dictionary] = main._build_hud_input().ship_rows
	return rows[0]["state"] if rows.size() == 1 else str(rows)


func test_a_capital_refuses_an_order_it_cannot_carry_out() -> void:
	var nova: CapitalShip = _capital(&"ea_nova", Factions.EARTH_ALLIANCE, "NOVA", 2500.0)
	var cruiser: CapitalShip = _capital(&"capital_test_cruiser", Factions.EARTH_ALLIANCE, "TESTER", 6000.0)
	if nova == null or cruiser == null:
		return
	await _select("NOVA")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(_read("comms_menu.entries"), PackedStringArray(["attack", "launch wing", "recall", "escort", "hold position", "sitrep"]),
			"no jump out: the Nova uses gates (Q171)")
	await _press(InputAdapter.RADIAL_BACK)
	var refused: ConsoleResult = _run("capcmd jump")
	assert_false(refused.ok)
	assert_string_contains(refused.error, "Negative. We cannot open our own jump point.")
	assert_true(CapitalBrains.of(main.world).withdrawing_via(nova).is_empty(), "it stays")
	await _select("TESTER")
	assert_eq(_read("capital_orders.orders"), "attack, escort, hold, jump, sitrep", "no fighters aboard: no launch or recall")
	refused = _run("capcmd launch all")
	assert_false(refused.ok)
	assert_string_contains(refused.error, "Negative. We carry no fighters.")


func test_escort_hold_and_jump_out_go_to_its_brain() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0, true)
	if ally == null:
		return
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _select("AGAMEMNON")
	assert_true(_run("capcmd escort").ok)
	assert_eq(main.capital_orders.last_line, "Copy. Covering you.")
	assert_eq(int(ally.get_meta(&"capital_charge", 0)), main.ship.get_instance_id(), "the player's ship is its charge")
	await _fly(1.0)
	assert_eq(brains.brain_state(ally)["state"], &"screen", "it screens the player")
	assert_true(_run("capcmd hold").ok)
	assert_eq(main.capital_orders.last_line, "Copy. Holding position.")
	assert_false(ally.has_meta(&"capital_charge"), "the escort ended")
	await _fly(1.0)
	assert_eq(brains.brain_state(ally)["state"], &"hold", "held on orders")
	assert_true(_run("capcmd jump").ok)  # its way is clear: the station is astern
	assert_eq(main.capital_orders.last_line, "Copy. Opening a jump point.")
	await _fly(2.0, func() -> bool: return not brains.withdrawing_via(ally).is_empty())
	assert_eq(brains.withdrawing_via(ally), CapitalWithdraw.VIA_OWN_POINT, "out through its own point (Q22)")
	assert_eq(brains.brain_state(ally)["state"], &"withdraw", "a whole hull withdraws on orders")


func test_after_a_fight_it_rests_where_it_was_told_to_hold_else_it_takes_up_its_course(held: bool = use_parameters([true, false])) -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0, true)
	if ally == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var before: Vector3 = -ally.global_basis.z * 80.0
	ally.set_course(-ally.global_basis.z, rest + before)
	var enemy: CapitalShip = _capital(&"ea_omega", Factions.RAIDERS, "SCAVENGER", 9000.0)
	for cap: CapitalShip in [ally, enemy]:
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var fights := func() -> bool: return brains.brain_state(ally)["state"] in [&"approach", &"engage"]
	await _select("AGAMEMNON")
	assert_true(_run("capcmd attack").ok)
	await _fly(5.0, fights)
	assert_true(fights.call(), "it fights")
	if held:
		assert_true(_run("capcmd hold").ok)
		await _fly(1.0)
		assert_eq(brains.brain_state(ally)["state"], &"hold")
		await _select("AGAMEMNON")
		assert_true(_run("capcmd attack").ok)
		await _fly(5.0, fights)
		assert_true(fights.call(), "and again")
	enemy.queue_free()
	await _fly(5.0, func() -> bool: return brains.brain_state(ally)["state"] == &"idle")
	await _fly(1.0)
	assert_eq(brains.brain_state(ally)["state"], &"idle")
	var told: Vector3 = main.capital_orders._core().capital_helm_state(ally.get_instance_id())[1]
	assert_almost_eq(told - main.world.rest_velocity(), Vector3.ZERO if held else before, Vector3.ONE * 0.5)


func test_the_sitrep_and_the_captain_on_the_comms_panel() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	if ally == null:
		return
	await _select("AGAMEMNON")
	var said: PackedStringArray = main.capital_orders.run(&"sitrep")["lines"]
	assert_eq(said.size(), 3, "hull, wings, threats: %s" % [said])
	assert_eq(said[0], "Ship status. Hull 100%, all systems working.")
	assert_eq(said[1], "Wings out: none.")
	var near: Vector2i = main.capital_orders.threats_near(ally)
	assert_eq(said[2], "Hostiles within 15 kilometers: %d fighters, 0 warships." % near.x)
	var engine: String = ally.damage.engines.keys()[0]
	ally.damage.hit_part("engine:%s" % engine, 1.0e9)
	said = main.capital_orders.run(&"sitrep")["lines"]
	assert_string_contains(said[0], "engines %d/%d" % [ally.damage.engines.size() - 1, ally.damage.engines.size()])
	var queue: DialogQueue = main.mission.api.dialog if main.mission != null else main.capital_orders.queue
	assert_not_null(queue.current, "the captain's answer is a comms line")
	if queue.current != null:
		assert_eq(String(queue.current.speaker), "captain_%d" % ally.get_instance_id())
	var panel: CommsPanel = main.capital_orders._panel
	if main.mission == null:
		assert_eq(panel.callsign(), "AGAMEMNON", "under the ship's name")
	assert_eq(_read("capital_orders.given"), 2)
	main.ship.targeting.clear_selection()
	await _ticks(1)
	assert_false(_run("capcmd sitrep").ok, "no capital targeted")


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


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _press(action: StringName) -> void:
	source.hold(action, 1.0)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _read(path: String) -> Variant:
	var read: Dictionary = DebugConsole.registry.read(path)
	assert_true(read["ok"], "%s: %s" % [path, read["error"]])
	return read["value"]
