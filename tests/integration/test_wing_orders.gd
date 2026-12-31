extends GutTest
## AC11 without the replenish (M3-T07, architecture §16 D36): on the real main scene, keys 1-4 (as `UiCommand` edges from the
## input source, never `Input`) and `wing order <attack|form|engage|cover>` change every member's order and post one
## acknowledgement line; ATTACK MY TARGET with no hostile selected is refused with a message; `wing.members` lists callsigns,
## hull and behaviour. Three allied Starfuries on the `ally_starfury` profile join the player's wing ALPHA in their slots
## (T08 brings them from a pool; here they are built as T06's tests build them).

const STARFURY_SPEC: String = "res://assets/ships/starfury_aurora.tres"

var main: Main
var source: FakeInputSource
var allies: Array[Combatant] = []
var wing: Wing = null
var _scale_backup: float = 1.0


func before_each() -> void:
	get_tree().paused = false
	_scale_backup = Engine.time_scale
	ContactScan.invalidate()
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 1  # for a hostile to select
	add_child_autofree(main)
	await _ticks(2)
	wing = main.wings.player_wing()
	allies = []
	var spec := load(STARFURY_SPEC) as ShipSpec
	var basis: Basis = main.ship.global_basis
	for slot: int in range(1, 4):
		var ally: Combatant = ShipAssembly.build(spec, main.world, main.projectiles, {
			ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
			ShipAssembly.OPT_DISPLAY_NAME: wing.callsign(slot),
			ShipAssembly.OPT_FORCE_ASSIST: true,
			ShipAssembly.OPT_AI: true,
		})
		var at: Vector3 = Formation.slot_point(main.ship.global_position, -basis.z, basis.y, wing.slot_offset(slot))
		main.world.spawn(ally.ship, main.world.to_universe(at), basis)
		ally.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, UniversePos.new(),
				slot)["brain"] as AiPilot
		assert_eq(main.wings.add_member(wing, ally), slot)
		allies.append(ally)
	watch_signals(main.wings)


func after_each() -> void:
	Engine.time_scale = _scale_backup
	get_tree().paused = false
	ContactScan.invalidate()


func test_the_player_leads_alpha_and_its_members_cover_it_in_a_finger_four() -> void:
	assert_eq(wing.name, "ALPHA")
	assert_eq(wing.leader, main.combatant)
	await _ticks(10)
	for ally: Combatant in allies:
		var pilot := ally.driver.brain as AiPilot
		assert_eq(pilot.context.order, AiContext.Order.COVER_ME, "%s: the default order" % ally.display_name)
		assert_eq(pilot.context.leader_id, main.combatant.targetable.get_instance_id())
		assert_true(pilot.context.has_slot)
		assert_eq(pilot.context.slot_offset, Formation.new().offset(wing.slot_of(ally)))
		assert_not_null(pilot.behaviour(&"formation"), "joining the wing gave it the formation behaviour")
		assert_eq(pilot.current.id, &"formation", "%s flies formation" % ally.display_name)
	assert_eq(main.wings.process_physics_priority, 290)


func test_keys_one_to_four_order_every_member_and_post_one_line_each() -> void:
	var lines: Array[String] = []
	main.wings.acknowledged.connect(func(line: String) -> void: lines.append(line))
	await _press(InputAdapter.WING_FORM)
	_assert_orders(AiContext.Order.FORM_ON_ME, "key 2")
	assert_eq(lines, ["ALPHA 2: COPY, FORMING UP"] as Array[String], "one line for the order")
	assert_eq(main.wings.ack_text(), "ALPHA 2: COPY, FORMING UP", "the HUD's line")
	await _press(InputAdapter.WING_ENGAGE)
	_assert_orders(AiContext.Order.ENGAGE_AT_WILL, "key 3")
	await _press(InputAdapter.WING_COVER)
	_assert_orders(AiContext.Order.COVER_ME, "key 4")
	assert_eq(lines.size(), 3)
	assert_eq(lines[2], "ALPHA 2: COPY, COVERING YOU")

	await _press(InputAdapter.WING_ATTACK)
	_assert_orders(AiContext.Order.COVER_ME, "key 1 with nothing selected is refused")
	assert_eq(lines.size(), 4)
	assert_eq(lines[3], "ALPHA 2: UNABLE, NO HOSTILE SELECTED", "refused with a message")

	DebugConsole.registry.execute("spawn raider idle 1500")
	await _ticks(2)
	assert_true(main.ship.targeting.select_nearest_hostile(), "the player selects the raider")
	var raider_id: int = main.ship.targeting.selected_id()
	await _press(InputAdapter.WING_ATTACK)
	_assert_orders(AiContext.Order.ATTACK_MY_TARGET, "key 1 with a hostile selected")
	assert_eq(lines.size(), 5)
	assert_eq(lines[4], "ALPHA 2: COPY, ATTACKING RAIDER 1")
	for ally: Combatant in allies:
		assert_eq((ally.driver.brain as AiPilot).context.leader_target_id, raider_id, "%s knows the target" % ally.display_name)
	await _ticks(90)
	for ally: Combatant in allies:
		assert_eq((ally.driver.brain as AiPilot).wanted_target_id, raider_id, "%s attacks it" % ally.display_name)


func test_a_buoy_is_no_hostile_to_attack() -> void:
	assert_true(main.ship.targeting.select_by_name("NAV ALPHA"))
	var result: Dictionary = main.wings.give_order(AiContext.Order.ATTACK_MY_TARGET)
	assert_false(result["ok"])
	assert_eq(result["line"], "ALPHA 2: UNABLE, NO HOSTILE SELECTED")
	_assert_orders(AiContext.Order.COVER_ME, "a neutral buoy selected")


func test_an_order_taken_is_counted_and_passes_its_control_check_and_a_refusal_does_not() -> void:
	var check: ControlCheck = (ControlCheckBook.load_file()["book"] as ControlCheckBook).make(&"wing_form")
	check.observe(ControlCheckProbe.sample(main.services), 1.0 / 60.0)
	var before: int = main.wings.orders_given
	assert_true(main.ship.targeting.select_by_name("NAV ALPHA"))
	main.wings.give_order(AiContext.Order.ATTACK_MY_TARGET)
	assert_eq(main.wings.orders_given, before, "a refused order is not one the wing took")
	assert_false(check.observe(ControlCheckProbe.sample(main.services), 1.0 / 60.0))
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	assert_eq(main.wings.orders_given, before + 1)
	assert_true(check.observe(ControlCheckProbe.sample(main.services), 1.0 / 60.0), "M8's check reads the wing's order, however it was given")


func test_the_console_orders_the_wing_and_changes_its_formation() -> void:
	var form: ConsoleResult = _run("wing order form")
	assert_true(form.ok, form.error)
	assert_eq(form.text(), "ALPHA 2: COPY, FORMING UP")
	_assert_orders(AiContext.Order.FORM_ON_ME, "wing order form")
	assert_signal_emit_count(main.wings, "acknowledged", 1)
	assert_true(_run("wing order engage").ok)
	_assert_orders(AiContext.Order.ENGAGE_AT_WILL, "wing order engage")
	assert_true(_run("wing order COVER").ok, "any case")
	_assert_orders(AiContext.Order.COVER_ME, "wing order cover")
	assert_signal_emit_count(main.wings, "acknowledged", 3)

	var refused: ConsoleResult = _run("wing order attack")
	assert_false(refused.ok, "nothing selected")
	assert_eq(refused.error, "ALPHA 2: UNABLE, NO HOSTILE SELECTED")
	_assert_orders(AiContext.Order.COVER_ME, "the refused order changes nothing")
	assert_eq(_read("wing.last_ack"), "ALPHA 2: UNABLE, NO HOSTILE SELECTED")

	var bad: ConsoleResult = _run("wing order dance")
	assert_false(bad.ok)
	assert_string_contains(bad.error, "wing order expects one of attack|form|engage|cover|form_hold|hold, got 'dance'")
	assert_false(_run("wing dance").ok, "only order and formation")
	assert_signal_emit_count(main.wings, "acknowledged", 4, "bad words post nothing")

	assert_eq(_read("wing.formation"), "finger_four")
	var wedge: ConsoleResult = _run("wing formation wedge")
	assert_true(wedge.ok, wedge.error)
	assert_eq(wedge.text(), "ALPHA formation: finger_four -> wedge")
	assert_eq(_read("wing.formation"), "wedge")
	for ally: Combatant in allies:
		assert_eq((ally.driver.brain as AiPilot).context.slot_offset, Formation.new(Formation.Shape.WEDGE).offset(
				wing.slot_of(ally)), "%s takes its wedge slot" % ally.display_name)
	assert_false(_run("wing formation box").ok)
	assert_eq(_run("wing").text(), "ALPHA: order cover, formation wedge, members ALPHA 2, ALPHA 3, ALPHA 4")
	assert_eq(_run("wing order").text(), "ALPHA order: cover")


func test_keys_seven_and_eight_and_the_console_give_the_hold_fire_orders_and_any_other_order_lifts_them() -> void:
	# M8-T19 (D85): form up and hold fire, hold position and hold fire.
	var lines: Array[String] = []
	main.wings.acknowledged.connect(func(line: String) -> void: lines.append(line))
	await _press(InputAdapter.WING_FORM_HOLD)
	_assert_orders(AiContext.Order.FORM_HOLD_FIRE, "key 7")
	assert_eq(lines, ["ALPHA 2: COPY, FORMING UP, HOLDING FIRE"] as Array[String])
	await _press(InputAdapter.WING_HOLD)
	_assert_orders(AiContext.Order.HOLD_POSITION, "key 8")
	assert_eq(lines[1], "ALPHA 2: COPY, HOLDING POSITION, HOLDING FIRE")
	await _press(InputAdapter.WING_COVER)
	_assert_orders(AiContext.Order.COVER_ME, "key 4 lifts the hold")
	var held: ConsoleResult = _run("wing order form_hold")
	assert_true(held.ok, held.error)
	assert_eq(held.text(), "ALPHA 2: COPY, FORMING UP, HOLDING FIRE")
	_assert_orders(AiContext.Order.FORM_HOLD_FIRE, "wing order form_hold")
	assert_eq(_read("wing.order"), "form_hold")
	assert_true(_run("wing order hold").ok)
	_assert_orders(AiContext.Order.HOLD_POSITION, "wing order hold")
	assert_eq(_run("wing order").text(), "ALPHA order: hold")
	assert_true(_run("wing order engage").ok)
	_assert_orders(AiContext.Order.ENGAGE_AT_WILL, "another order lifts it")


func test_in_formation_every_ship_fires_at_a_hostile_in_reach_and_keeps_its_slot_and_hold_fire_silences_it() -> void:
	# M8-T19 (D85): under FORM ON ME the wingmen shoot from their slots; under form up, hold fire they only hold them.
	var shots: Dictionary = {}
	for ally: Combatant in allies:
		shots[ally] = 0
		ally.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[ally] += 1)
	main.wings.give_order(AiContext.Order.FORM_HOLD_FIRE)
	DebugConsole.registry.execute("spawn raider idle 900")
	await _ticks(240)
	for ally: Combatant in allies:
		var pilot := ally.driver.brain as AiPilot
		assert_eq(pilot.current.id, &"formation", "%s holds its slot" % ally.display_name)
		assert_eq(shots[ally], 0, "%s holds its fire" % ally.display_name)
		assert_eq(pilot.wanted_target_id, PilotBrain.TARGET_NONE, "%s shows no target" % ally.display_name)
		assert_lt(_slot_error(ally), 30.0, "%s is on its slot" % ally.display_name)
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	await _ticks(240)
	for ally: Combatant in allies:
		var pilot := ally.driver.brain as AiPilot
		assert_eq(pilot.current.id, &"formation", "%s still flies formation" % ally.display_name)
		assert_gt(shots[ally], 0, "%s fired from its slot" % ally.display_name)
		assert_lt(_slot_error(ally), 30.0, "%s kept its slot while it fired" % ally.display_name)
	# Back to hold fire: the guns stop.
	main.wings.give_order(AiContext.Order.FORM_HOLD_FIRE)
	await _ticks(30)
	var before: Dictionary = shots.duplicate()
	await _ticks(120)
	for ally: Combatant in allies:
		assert_eq(shots[ally], before[ally], "%s stopped firing" % ally.display_name)


func test_hold_position_stops_the_wing_where_it_is_without_firing_and_another_order_brings_it_back() -> void:
	var shots: Array[int] = [0]
	for ally: Combatant in allies:
		ally.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[0] += 1)
	main.wings.give_order(AiContext.Order.HOLD_POSITION)
	DebugConsole.registry.execute("spawn raider idle 900")
	await _ticks(120)
	var held_at: Array[Vector3] = []
	for ally: Combatant in allies:
		held_at.append(ally.ship.global_position)
	# The player goes solo: it flies off and the wing stays.
	main.ship.linear_velocity = main.ship.global_basis.x * 150.0
	await _ticks(300)
	for i: int in allies.size():
		var ally: Combatant = allies[i]
		var pilot := ally.driver.brain as AiPilot
		assert_eq(pilot.current.id, &"formation", "%s: the formation behaviour holds it" % ally.display_name)
		assert_eq(str(pilot.describe()["state"]), "holding")
		assert_lt(ally.ship.linear_velocity.length(), 1.0, "%s is stopped" % ally.display_name)
		assert_lt(ally.ship.global_position.distance_to(held_at[i]), 5.0, "%s stayed where it was" % ally.display_name)
	for row: Dictionary in main.wings.hud_roster():
		assert_eq(row["behaviour"], "holding", "%s: the roster says so" % row["callsign"])
		assert_eq(HudStatusLayout.roster_tag(row["behaviour"]), "HOLD")
	assert_gt(main.ship.global_position.distance_to(allies[0].ship.global_position), 500.0, "the player left them behind")
	assert_eq(shots[0], 0, "nobody fired")
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	await _ticks(180)
	for ally: Combatant in allies:
		assert_gt(ally.ship.linear_velocity.length(), 20.0, "%s is on its way back to its slot" % ally.display_name)


# How far `ally` is from its formation slot on the player, m.
func _slot_error(ally: Combatant) -> float:
	var basis: Basis = main.ship.global_basis
	return ally.ship.global_position.distance_to(Formation.slot_point(main.ship.global_position, -basis.z, basis.y,
			wing.slot_offset(wing.slot_of(ally))))


func test_the_roster_lists_callsigns_hull_and_behaviour() -> void:
	allies[1].damageable.hull.apply(allies[1].damageable.hull.max_hp * 0.5)
	await _ticks(5)
	assert_eq(_read("wing.name"), "ALPHA")
	assert_eq(_read("wing.order"), "cover")
	var members: PackedStringArray = _read("wing.members")
	assert_eq(members.size(), 3)
	assert_string_starts_with(members[0], "ALPHA 2 100% formation (")
	assert_string_starts_with(members[1], "ALPHA 3 50% formation (")
	assert_string_starts_with(members[2], "ALPHA 4 100% formation (")
	var rows: Array[Dictionary] = main.wings.roster()
	assert_eq(rows[1]["callsign"], "ALPHA 3")
	assert_almost_eq(float(rows[1]["hull"]), 0.5, 1e-6)
	assert_eq(rows[1]["slot"], 2)
	# The HUD gets the same rows, through Main (M3-T11).
	var input: HudInput = main._build_hud_input()
	assert_eq(input.roster.size(), 3)
	assert_eq(input.roster[1]["callsign"], "ALPHA 3")
	assert_almost_eq(float(input.roster[1]["hull"]), 0.5, 1e-6)
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	assert_eq(main._build_hud_input().ack_line, "ALPHA 2: COPY, FORMING UP", "the acknowledgement reaches the HUD")


func test_while_the_player_is_dead_the_wing_engages_at_will_and_resumes_on_respawn() -> void:
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	main.combatant.damageable.kill()
	await _ticks(2)
	_assert_orders(AiContext.Order.ENGAGE_AT_WILL, "the leader is dead")
	assert_eq(wing.order, AiContext.Order.FORM_ON_ME, "the wing keeps its order")
	for ally: Combatant in allies:
		assert_null((ally.driver.brain as AiPilot).context.leader_link_position, "no leader to fly to")
	main.respawn()
	await _ticks(2)
	_assert_orders(AiContext.Order.FORM_ON_ME, "back after the respawn")
	assert_not_null((allies[0].driver.brain as AiPilot).context.leader_link_position)


func test_a_downed_member_leaves_its_slot_and_the_next_one_answers() -> void:
	allies[0].damageable.kill()
	await _ticks(2)
	# The wing closes up (M8-T13): ALPHA 4, the last of the right arm, takes the empty left arm's slot.
	assert_eq(wing.empty_slots(), PackedInt32Array([3]), "the place at the back is free for a replacement (M3-T08)")
	assert_eq(wing.member_at(1), allies[2], "ALPHA 4 moved up into ALPHA 2's slot")
	assert_eq(wing.member_at(2), allies[1], "ALPHA 3 keeps its own")
	assert_eq(allies[2].display_name, "ALPHA 4", "and keeps its callsign")
	assert_eq((allies[2].driver.brain as AiPilot).context.slot_offset, wing.slot_offset(1), "briefed with its new slot")
	assert_eq(wing.members().size(), 2)
	assert_eq((_read("wing.members") as PackedStringArray).size(), 2)
	var result: Dictionary = main.wings.give_order(AiContext.Order.FORM_ON_ME)
	assert_eq(result["line"], "ALPHA 4: COPY, FORMING UP", "the lowest slot answers")
	assert_eq(main.wings.add_member(wing, allies[0]), -1, "a ship out of play cannot join")
	assert_eq(wing.empty_slots(), PackedInt32Array([3]))
	# The HUD roster goes by slot: the wingmen as they now fly, then the hole at the back, DOWN under the downed wingman's
	# callsign until a replacement takes it (M3-T11).
	var rows: Array[Dictionary] = main.wings.hud_roster()
	assert_eq(rows.size(), 3)
	assert_eq(rows[0]["callsign"], "ALPHA 4")
	assert_false(bool(rows[0]["down"]))
	assert_eq(rows[0]["behaviour"], "formation")
	assert_eq(rows[1]["callsign"], "ALPHA 3")
	assert_false(bool(rows[1]["down"]))
	assert_eq(rows[2]["callsign"], "ALPHA 2")
	assert_true(bool(rows[2]["down"]))
	assert_eq(main.wings.callsign_for(wing, 3), "ALPHA 2", "the replacement takes the downed wingman's callsign")


func test_only_a_loss_closes_the_wing_up() -> void:
	# A member that leaves without being shot down (released by a mission, taken out by the console) leaves its slot open.
	main.wings.remove_member(wing, allies[0])
	await _ticks(2)
	assert_eq(wing.empty_slots(), PackedInt32Array([1]), "ALPHA 2's slot stays open")
	assert_eq(wing.slot_of(allies[2]), 3, "nobody moved up")
	assert_false(wing.is_lost(1), "and it is not lost")
	assert_eq(main.wings.hud_roster().size(), 2, "the roster leaves an open slot out")
	# So does a change of shape, whatever the new arms are.
	main.wings.set_formation(Formation.Shape.WEDGE)
	await _ticks(2)
	assert_eq(wing.slot_of(allies[1]), 2)
	assert_eq(wing.slot_of(allies[2]), 3)
	main.wings.set_formation(Formation.Shape.FINGER_FOUR)
	# An AI-led group whose leader goes down hands the lead to its lowest slot, and that slot stays open too.
	var group: Wing = main.wings.create_wing("GROUP", _ai_ship("GROUP LEAD", Vector3(0.0, 300.0, 0.0), 9))
	var followers: Array[Combatant] = []
	for n: int in 3:
		followers.append(_ai_ship("GROUP %d" % (n + 2), Vector3(60.0 * (n + 1), 300.0, 60.0), 20 + n))
		assert_eq(main.wings.add_member(group, followers[n]), n + 1)
	group.leader.damageable.kill()
	await _ticks(2)
	assert_eq(group.leader, followers[0], "the lowest slot leads on")
	assert_eq(group.empty_slots(), PackedInt32Array([1]), "its old slot stays open")
	assert_eq(group.slot_of(followers[2]), 3)
	# A wingman shot down closes the wing up, the open slot with it.
	allies[1].damageable.kill()
	await _ticks(2)
	assert_eq(wing.members(), [allies[2]] as Array[Combatant])
	assert_eq(wing.slot_of(allies[2]), 2, "ALPHA 4 moved up its arm behind ALPHA 3")
	assert_true(wing.is_lost(3), "the hole at the back is ALPHA 3's")
	assert_eq(wing.lost_callsign(3), "ALPHA 3")


func test_a_member_parked_in_the_low_attention_tier_keeps_its_slot() -> void:
	# M4-T21 fix round 1: a wingman beyond the tier radius is a core row, not lost; the wing keeps its slot for it.
	allies[0].ship.park_for_tier()
	await _ticks(3)
	assert_eq(wing.members().size(), 3, "the tiered wingman is still a member")
	assert_eq(wing.slot_of(allies[0]), 1, "in its own slot")
	assert_false(wing.is_lost(1), "and is not counted lost")
	assert_eq(wing.empty_slots(), PackedInt32Array(), "so no replacement is owed")
	allies[0].ship.unpark_from_tier(allies[0].ship.global_transform, Vector3.ZERO, Vector3.ZERO, 0.0)
	await _ticks(2)
	assert_eq(wing.slot_of(allies[0]), 1, "promoted, it flies on in its slot")
	# A raider group's leader in the tier still leads: the group is not handed to its first member.
	var leader: Combatant = _ai_ship("GROUP LEAD", Vector3(0.0, 300.0, 0.0), 9)
	var group: Wing = main.wings.create_wing("GROUP", leader)
	var wingman: Combatant = _ai_ship("GROUP 2", Vector3(0.0, 400.0, 0.0), 10)
	assert_eq(main.wings.add_member(group, wingman), 1)
	await _ticks(1)
	leader.ship.park_for_tier()
	assert_true(main.wings.leader_alive(group), "a tiered leader is alive")
	await _ticks(2)
	assert_eq(group.leader, leader, "and keeps the lead")
	leader.damageable.kill()
	assert_false(main.wings.leader_alive(group), "a destroyed one is not, tiered or not")


func test_the_hud_line_lasts_three_seconds_of_sim_time() -> void:
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	var posted_s: float = SimClock.now()
	# 0.1 s ticks. The scale applies from the next frame, so the wait is in sim time (the director's line ages by the same
	# physics deltas as the clock), not in ticks.
	Engine.time_scale = 6.0
	while SimClock.now() - posted_s < WingDirector.ACK_HOLD_S - 0.5:
		await get_tree().physics_frame
	assert_eq(main.wings.ack_text(), "ALPHA 2: COPY, FORMING UP", "still up at %.1f s" % (SimClock.now() - posted_s))
	while SimClock.now() - posted_s < WingDirector.ACK_HOLD_S + 0.3:
		await get_tree().physics_frame
	Engine.time_scale = 1.0
	assert_eq(main.wings.ack_text(), "", "gone after 3 s")
	assert_eq(_read("wing.last_ack"), "ALPHA 2: COPY, FORMING UP", "the provider keeps the last line")


# An AI Starfury of the alliance near the player, outside every wing.
func _ai_ship(display_name: String, offset: Vector3, seed_value: int) -> Combatant:
	var c: Combatant = ShipAssembly.build(load(STARFURY_SPEC) as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: display_name,
		ShipAssembly.OPT_AI: true,
	})
	main.world.spawn(c.ship, main.world.to_universe(main.ship.global_position + offset))
	c.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, UniversePos.new(),
			seed_value)["brain"] as AiPilot
	return c


func _assert_orders(order: AiContext.Order, why: String) -> void:
	for ally: Combatant in allies:
		assert_eq((ally.driver.brain as AiPilot).context.order, order, "%s: %s" % [ally.display_name, why])


func _press(action: StringName) -> void:
	source.hold(action, 1.0, true)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _read(path: String) -> Variant:
	var read: Dictionary = DebugConsole.registry.read(path)
	assert_true(read["ok"], "%s: %s" % [path, read["error"]])
	return read["value"]


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
