extends GutTest
## Orders for an allied capital (M10-T77, Q74, Q100) on the real main scene: with an Earth Alliance capital targeted the comms
## menu shows its orders instead of the wing's (a renegade's never, another faction's by its relation or the scenario's word);
## attack my target hands the player's last target and subsystem kind to its native brain; a carrier launches the wing picked
## from the ring and recalls its fighters; escort, hold and jump out go to its brain and helm; the sitrep reports; the captain
## answers on the comms panel under the ship's name; the console gives the same orders.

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


# A capital of `type` for `faction` `ahead_m` along the player's nose, across it, at rest and held there.
func _capital(type: StringName, faction: StringName, label: String, ahead_m: float) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, label, rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var player: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - player.z * ahead_m), Basis(player.z, player.y, -player.x))
	cap.set_course(Vector3.ZERO, rest)
	return cap


func _select(label: String) -> void:
	await _ticks(1)
	assert_true(main.ship.targeting.select_by_name(label), "%s selected" % label)
	await _ticks(2)


func test_the_menu_shows_an_allied_capitals_orders_by_the_rule() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	var renegade: CapitalShip = _capital(&"ea_omega", &"renegades", "BLACK OMEGA", 6000.0)
	var narn: CapitalShip = _capital(&"ea_omega", &"narn", "GQUAN", 9000.0)
	if ally == null or renegade == null or narn == null:
		return
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "WING ORDERS", "nothing targeted: the wing orders")
	await _press(InputAdapter.RADIAL_BACK)
	await _select("AGAMEMNON")
	assert_true(_read("capital_orders.targeted"), "an Earth Alliance capital always complies")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "AGAMEMNON", "its orders, under its name")
	assert_eq(_read("comms_menu.entries"),
			PackedStringArray(["attack", "launch wing", "recall", "escort", "hold position", "jump out", "sitrep"]))
	await _press(InputAdapter.RADIAL_BACK)
	await _select("BLACK OMEGA")
	assert_false(main.capital_orders.targeted(), "a renegade never takes orders, whatever it broadcasts")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "WING ORDERS")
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


func test_attack_my_target_hands_the_last_target_to_its_brain() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	var foe: CapitalShip = _capital(&"ea_omega", Factions.RAIDERS, "SCAVENGER", 7000.0)
	if ally == null or foe == null:
		return
	CapitalGuns.of(main.world).hold(ally, true)
	CapitalBeams.of(main.world).hold(ally, true)
	await _select("AGAMEMNON")
	assert_false(_run("capcmd attack").ok, "nothing designated yet")
	assert_eq(main.capital_orders.last_line, "NEGATIVE, DESIGNATE A TARGET FIRST")
	await _select("SCAVENGER")
	assert_true(main.ship.targeting.select_subsystem("engines"), "its engines picked (Q60)")
	await _ticks(1)
	await _select("AGAMEMNON")
	assert_eq(_read("capital_orders.designated"), "SCAVENGER ENGINES", "the last target and its kind")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.radial.slots()[0]["sub"], "scavenger engines")
	await _press(InputAdapter.RADIAL_ENTRIES[0])  # key 1: ATTACK
	assert_false(main.comms.is_open())
	assert_eq(main.capital_orders.last_line, "COPY. ENGAGING SCAVENGER, TARGETING ITS ENGINES")
	assert_eq(_read("capital_orders.brain_orders"), "attack SCAVENGER part 3", "the order is the native brain's")
	await _fly(2.0)
	var state: Dictionary = CapitalBrains.of(main.world).brain_state(ally)
	assert_eq(int(state["target"]), foe.get_instance_id(), "its brain fights the ordered target")
	assert_false(bool(state["held"]), "its helm is its brain's again")
	# A ship that is not hostile, designated, is refused.
	Factions.table().set_relation(Factions.EARTH_ALLIANCE, &"narn", Factions.Relation.NEUTRAL)
	if _capital(&"ea_omega", &"narn", "GQUAN", 9000.0) == null:
		return
	await _select("GQUAN")
	await _select("AGAMEMNON")
	assert_false(_run("capcmd attack").ok)
	assert_eq(main.capital_orders.last_line, "NEGATIVE, GQUAN IS NOT HOSTILE")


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
	assert_eq(main.capital_orders.last_line, "LAUNCHING ECHO WING")
	assert_false(_run("capcmd launch echo").ok, "not twice")
	assert_eq(main.capital_orders.last_line, "NEGATIVE, ECHO WING IS ALREADY OUT")
	assert_false(_run("capcmd launch omega").ok)
	await _fly(60.0, func() -> bool: return nova.hangar.out_count() >= 3)
	assert_gt(nova.hangar.out_count(), 0, "craft out")
	for entry: Dictionary in nova.hangar.craft_out():
		assert_true((entry["combatant"] as Combatant).display_name.begins_with("Echo"), "the picked wing's callsign")
	var sitrep: PackedStringArray = main.capital_orders.run(&"sitrep")["lines"]
	assert_true(sitrep[1].begins_with("WINGS OUT: ECHO"), sitrep[1])
	assert_true(_run("capcmd recall").ok)
	assert_eq(main.capital_orders.last_line, "ALL FIGHTERS, RETURN TO NOVA")
	assert_true(nova.hangar.recalling, "every craft called home")
	assert_false(nova.hangar.auto, "and nothing of its own launched until told to again")


func test_escort_hold_and_jump_out_go_to_its_brain() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	if ally == null:
		return
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _select("AGAMEMNON")
	assert_true(_run("capcmd escort").ok)
	assert_eq(main.capital_orders.last_line, "COPY. WE'LL COVER YOU")
	assert_eq(int(ally.get_meta(&"capital_charge", 0)), main.ship.get_instance_id(), "the player's ship is its charge")
	await _fly(1.0)
	assert_eq(brains.brain_state(ally)["state"], &"screen", "it screens the player")
	assert_true(_run("capcmd hold").ok)
	assert_eq(main.capital_orders.last_line, "COPY. HOLDING POSITION")
	assert_false(ally.has_meta(&"capital_charge"), "the escort ended")
	await _fly(1.0)
	assert_eq(brains.brain_state(ally)["state"], &"hold", "held on orders")
	assert_true(_run("capcmd jump").ok)
	assert_eq(main.capital_orders.last_line, "OPENING A JUMP POINT")
	await _fly(2.0, func() -> bool: return not brains.withdrawing_via(ally).is_empty())
	assert_eq(brains.withdrawing_via(ally), CapitalWithdraw.VIA_OWN_POINT, "out through its own point (Q22)")
	assert_eq(brains.brain_state(ally)["state"], &"withdraw", "a whole hull withdraws on orders")


func test_the_sitrep_and_the_captain_on_the_comms_panel() -> void:
	var ally: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, "AGAMEMNON", 3000.0)
	if ally == null:
		return
	await _select("AGAMEMNON")
	var said: PackedStringArray = main.capital_orders.run(&"sitrep")["lines"]
	assert_eq(said.size(), 3, "hull, wings, threats: %s" % [said])
	assert_eq(said[0], "SITREP. HULL 100%, ALL SYSTEMS WORKING")
	assert_eq(said[1], "WINGS OUT: NONE")
	var near: Vector2i = main.capital_orders.threats_near(ally)
	assert_eq(said[2], "%d HOSTILE FIGHTERS AND 0 WARSHIPS WITHIN 15 KM" % near.x)
	var engine: String = ally.damage.engines.keys()[0]
	ally.damage.hit_part("engine:%s" % engine, 1.0e9)
	said = main.capital_orders.run(&"sitrep")["lines"]
	assert_string_contains(said[0], "ENGINES %d/%d" % [ally.damage.engines.size() - 1, ally.damage.engines.size()])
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
