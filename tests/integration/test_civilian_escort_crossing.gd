extends CivilianEscortCase
## Civilian escort, the whole crossing (slow): the civilian crosses the belt without a rock, a fought run wave by wave (a
## balance test: GUT_BALANCE=1, `scripts/run_tests.sh --balance`), and the wing flying it with an AI leader in the player's place.


# --- the whole crossing (slow) -------------------------------------------------------------------------------------------


func test_a_saturn_8_crosses_the_belt_without_hitting_a_rock() -> void:
	if OS.get_environment("GUT_SLOW") != "1":
		pending("GUT_SLOW=1 runs the whole crossing")
		return
	DebugConsole.flags.invulnerable = true
	var seed_value: int = _seed_for(&"saturn_8_transport")
	await _fly(seed_value)
	var civilian: Combatant = _civilian()
	assert_eq(main.ships.type_of(civilian), &"saturn_8_transport")
	civilian.damageable.invulnerable = true
	var hull: float = civilian.damageable.hull.hp
	assert_true(run("mission goto depart").ok)
	# No raiders: the waves are skipped as they come, so only the rocks stand in the way.
	await _run_on(1800.0, func() -> bool:
		if api().step_name() in [&"wave_one", &"wave_two", &"wave_three"] and not main.ships.alive(ShipPool.DEFAULT_TYPE).is_empty():
			run("kill all")
		return _at(civilian).distance_to(_buoy_at("NAV BETA")) < MissionScriptClass.ARRIVAL_M, LONG_FLIGHT_SPEED)
	assert_lt(_at(civilian).distance_to(_buoy_at("NAV BETA")), MissionScriptClass.ARRIVAL_M, "it crosses all four fields to NAV BETA")
	assert_eq(civilian.damageable.hull.hp, hull, "no rock hit on the way")


# A fair escort's run (waves of six, eight and ten): each wave is fought down to the three its
# carrier calls home, `FIGHT_S_PER_RAIDER` a raider after it first closes on the civilian; those three fly home and
# dock, which ends the wave. The rest is the mission's own flight and triggers. It prints the timeline.
const FIGHT_S_PER_RAIDER: float = 10.0
const CONTACT_M: float = 2000.0
## Ticks per real tick: the physics rate and the time scale rise together, so each step is still 1/60 s of sim time.
const SPEED_UP: float = 4.0
const GO_HOME_AT: int = 3


func test_a_fought_run_ends_each_wave_at_three_left_before_the_next_comes() -> void:
	if OS.get_environment("GUT_SLOW") != "1":
		pending("GUT_SLOW=1 flies a whole fought run")
		return
	if BalanceTests.skip(self):  # a whole fought run's pacing (GUT_BALANCE=1, scripts/run_tests.sh --balance)
		return
	DebugConsole.flags.invulnerable = true
	await _fly(3)
	_civilian().damageable.invulnerable = true
	_take_the_player_out_of_the_way()
	var scale_backup: float = Engine.time_scale
	var rate_backup: int = Engine.physics_ticks_per_second
	Engine.time_scale = SPEED_UP
	Engine.physics_ticks_per_second = roundi(rate_backup * SPEED_UP)
	var waves: Array = [WAVE_ONE, WAVE_TWO, WAVE_THREE]
	var spawned: Array[float] = [-1.0, -1.0, -1.0]
	var contact: Array[float] = [-1.0, -1.0, -1.0]
	var fought: Array[float] = [-1.0, -1.0, -1.0]
	var cleared: Array[float] = [-1.0, -1.0, -1.0]
	var arrived_s: float = -1.0  # when the civilian first comes within 3 km of NAV BETA
	var held_s: float = 0.0  # how long it sat still short of NAV BETA, waiting for the last wave
	var ticks: int = 0
	while not api().has_ended() and api().time_s() < 2400.0:
		await _ticks(1)
		ticks += 1
		_ride_over(_civilian())
		var now: float = api().time_s()
		if arrived_s < 0.0 and _at(_civilian()).distance_to(_buoy_at("NAV BETA")) < 2.0 * MissionScriptClass.ARRIVAL_M:
			arrived_s = now
		if arrived_s < 0.0 and spawned[2] < 0.0 and _behaviour(_civilian()) == "idle":
			held_s += 1.0 / 60.0
		if ticks % (60 * 15) == 0:
			var civ: Combatant = _civilian()
			gut.p("  t %4.0f s  %-10s  civilian at %5.1f km, %3.0f m/s, %s" % [now, api().step_name(),
					_at(civ).distance_to(_buoy_at("NAV ALPHA")) / 1000.0,
					civ.ship.linear_velocity.length(), _behaviour(civ)])
		for w: int in 3:
			var names: Array[String] = waves[w]
			if spawned[w] < 0.0 and journal_has("spawn %s raider_fighter" % names[0]):
				spawned[w] = now
			if spawned[w] < 0.0 or cleared[w] >= 0.0:
				continue
			if contact[w] < 0.0 and _closest_raider_m(names) < CONTACT_M:
				contact[w] = now
			var kills: int = names.size() - GO_HOME_AT
			if fought[w] < 0.0 and contact[w] >= 0.0 and now - contact[w] >= FIGHT_S_PER_RAIDER * kills:
				for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
					if names.find(c.display_name) >= 0 and names.find(c.display_name) < kills:
						c.damageable.kill()
				fought[w] = now
			if _alive(names) == 0:  # the wing may be done before the pace is
				cleared[w] = now
				fought[w] = fought[w] if fought[w] >= 0.0 else now
	Engine.time_scale = scale_backup
	Engine.physics_ticks_per_second = rate_backup
	var end_s: float = api().time_s()
	gut.p("fought run (seed 3, %s): waves at %s, contact %s, down to three at %s, home or dead at %s, the civilian at NAV BETA at %.0f s (held %.0f s on the way), end %.0f s, its hull %.0f %%" % [
			_civilian_name(), spawned, contact, fought, cleared, arrived_s, held_s, end_s, 100.0 * _civilian().damageable.hull.fraction()])
	assert_true(api().has_ended() and bool(api().result.get("success", false)), str(api().result))
	for w: int in [1, 2]:
		assert_gt(spawned[w] - cleared[w - 1], [MissionScriptClass.WAVE_TWO_BREATHER_S, MissionScriptClass.BREATHER_S][w - 1] - 0.1,
				"wave %d comes a breather after wave %d is down" % [w + 1, w])
	# The timeline the mission wants: the civilian is not at NAV BETA until the third wave has come and
	# been fought, and gets there about when that wave is beaten.
	for w: int in 3:
		assert_gt(arrived_s, spawned[w], "it reaches NAV BETA after wave %d has jumped in" % (w + 1))
		assert_gt(arrived_s, contact[w], "and after wave %d has closed on it" % (w + 1))
	assert_between(arrived_s - cleared[2], -60.0, 240.0, "about when the third wave is beaten (%.0f s after)" % (arrived_s - cleared[2]))
	assert_lt(held_s, 120.0, "without a long wait on the way in a run fought at this pace (%.0f s)" % held_s)
	assert_between(end_s, 700.0, 1300.0, "about 12 to 22 minutes on the 60 km route with waves of six, eight and ten")


# --- the wing flies it with an AI in the player's place: a balance judgement -----------------------------------------------

## Sim seconds a tick at this speed (the physics rate rises with the time scale), and when a run is given up.
const AI_SPEED_UP: float = 4.0
const AI_LIMIT_S: float = 1200.0
## The pilotless player's ship is held this far over the civilian, so the wing fights where a player would.
const AI_STAY_M: float = 500.0


func test_the_wing_and_an_ai_leader_see_the_civilian_through_on_cover_seed_1() -> void:
	await _ai_fought_run(1, AiContext.Order.COVER_ME)


func test_the_wing_and_an_ai_leader_see_the_civilian_through_on_cover_seed_2() -> void:
	await _ai_fought_run(2, AiContext.Order.COVER_ME)


func test_the_wing_and_an_ai_leader_see_the_civilian_through_on_cover_seed_3() -> void:
	await _ai_fought_run(3, AiContext.Order.COVER_ME)


func test_the_wing_and_an_ai_leader_see_the_civilian_through_engaging_seed_1() -> void:
	await _ai_fought_run(1, AiContext.Order.ENGAGE_AT_WILL)


func test_the_wing_and_an_ai_leader_see_the_civilian_through_engaging_seed_2() -> void:
	await _ai_fought_run(2, AiContext.Order.ENGAGE_AT_WILL)


func test_the_wing_and_an_ai_leader_see_the_civilian_through_engaging_seed_3() -> void:
	await _ai_fought_run(3, AiContext.Order.ENGAGE_AT_WILL)


# The whole escort with waves of six, eight and ten, fought by ALPHA 2, ALPHA 3 and a third AI Starfury for the player's
# guns, on `order`; the civilian and every wingman can be lost. The player's own ship flies no guns: it is held over the
# civilian, where the wing covers it. It prints the raiders destroyed and gone home, the losses and the run's time.
func _ai_fought_run(seed_value: int, order: AiContext.Order) -> void:
	if BalanceTests.skip(self):
		return
	await _fly(seed_value)
	DebugConsole.flags.invulnerable = true  # the player's own ship flies no guns here: it is only where the wing stays
	main.ensure_free(ShipPool.ALLY_TYPE, 1)
	var stand_in: Combatant = api().spawn({"type": "starfury_ally",
			"name": "ALPHA %d" % (main.ships.alive(ShipPool.ALLY_TYPE).size() + 2), "anchor": "player", "offset": [0, 0, 80],
			"velocity": [0, 0, -60], "behaviour": {"type": "ai", "profile": "ally_starfury"}, "wing": "ALPHA"})
	assert_not_null(stand_in, "the AI in the player's place")
	main.wings.give_order(order)
	_take_the_player_out_of_the_way()
	var tally: Dictionary = {"destroyed": 0, "with_carrier": 0, "carriers": 0, "fleeing": 0}
	for c: Combatant in main.ships.all_ships():
		c.damageable.destroyed.connect(func(info: HitInfo) -> void:
			var fleeing: bool = false
			for carrier_run: CarrierRun in _carriers().runs():
				fleeing = fleeing or (carrier_run.carrier.pads != null and carrier_run.carrier.pads.is_handling(c.ship))
			gut.p("  t %4.0f s  %s destroyed by %s (%s)%s" % [api().time_s(), c.display_name, _name_of(info.shooter_id), info.cause,
					" on its way home" if fleeing else ""])
			if c.display_name.begins_with("RAIDER"):
				tally["with_carrier" if info.cause == HitInfo.CAUSE_CARRIER_LOST else "destroyed"] += 1
				tally["fleeing"] += 1 if fleeing else 0)
	var wingmen: Array[Combatant] = []
	for c: Combatant in main.ships.alive(ShipPool.ALLY_TYPE):
		wingmen.append(c)
	var civilian: Combatant = _civilian()
	var scale_backup: float = Engine.time_scale
	var rate_backup: int = Engine.physics_ticks_per_second
	Engine.time_scale = AI_SPEED_UP
	Engine.physics_ticks_per_second = roundi(rate_backup * AI_SPEED_UP)
	var ticks: int = 0
	var seen_carriers: Dictionary = {}
	while not api().has_ended() and api().time_s() < AI_LIMIT_S:
		await _ticks(1)
		ticks += 1
		for carrier_run: CarrierRun in _carriers().runs():
			if not seen_carriers.has(carrier_run):
				seen_carriers[carrier_run] = true
				carrier_run.carrier.damageable.destroyed.connect(func(_info: HitInfo) -> void: tally["carriers"] += 1, CONNECT_ONE_SHOT)
		_ride_over(civilian)
		if ticks % roundi(60.0 * 60.0) == 0:
			gut.p("  t %4.0f s  %-10s  civilian hull %3.0f %%, %4.1f km to go, %s; raiders destroyed %d, in play %d" % [api().time_s(),
					api().step_name(), 100.0 * civilian.damageable.hull.fraction(),
					_at(civilian).distance_to(_buoy_at("NAV BETA")) / 1000.0, _behaviour(civilian), tally["destroyed"],
					main.ships.alive(ShipPool.DEFAULT_TYPE).size()])
	Engine.time_scale = scale_backup
	Engine.physics_ticks_per_second = rate_backup
	var lost: PackedStringArray = PackedStringArray()
	for c: Combatant in wingmen:
		if c.damageable.hull.destroyed:
			lost.append(c.display_name)
	var came: int = 0
	var out: int = 0
	var raiders: int = 0
	for wave: Dictionary in MissionScriptClass.WAVES:
		raiders += int(wave["size"])
	for i: int in raiders:
		var ship_name: String = "RAIDER %d" % (i + 1)
		came += 1 if journal_has("spawn %s raider_fighter" % ship_name) else 0
		out += 1 if api().alive(ship_name) else 0
	var home: int = came - int(tally["destroyed"]) - int(tally["with_carrier"]) - out
	gut.p("AI fought run, seed %d, %s (%s, %.0f hull): %s after %.0f s; raiders come %d, destroyed %d, gone home %d, lost with a carrier %d, still out %d; carriers destroyed %d; wingmen lost %s; civilian hull %.0f %%" % [
			seed_value, AiContext.ORDER_WORDS[order], _civilian_name(), civilian.damageable.hull.max_hp,
			GameFlow.describe_result(api().result) if api().has_ended() else "not over", api().time_s(), came, tally["destroyed"],
			home, tally["with_carrier"], out, tally["carriers"], ", ".join(lost) if not lost.is_empty() else "none",
			100.0 * civilian.damageable.hull.fraction()])
	gut.p("  of the raiders destroyed, %d were on their way home" % tally["fleeing"])
	if not api().has_ended():
		gut.p("  not over: step %s, waiting on %s; NAV BETA %s" % [api().step_name(), str(api().watched()),
				"in play" if api().alive("NAV BETA") else "gone"])
	assert_gte(came, WAVE_ONE.size(), "the run got as far as its first wave (a measurement, not a gate: read the lines above)")


# Nothing rams the pilotless player's ship: in these runs it only marks where the leader is.
func _take_the_player_out_of_the_way() -> void:
	main.ship.collision_layer = 0
	main.ship.collision_mask = 0


# Holds the pilotless player's ship over `civilian`, so the raiders it draws and the wing that covers it stay where a
# player would fight (left alone it coasts away for good and takes the fight with it).
func _ride_over(civilian: Combatant) -> void:
	if api().controls_locked or civilian.damageable.hull.destroyed:
		return
	var to_place: Vector3 = civilian.ship.global_position + Vector3(0.0, AI_STAY_M, 0.0) - main.ship.global_position
	main.ship.linear_velocity = civilian.ship.linear_velocity + (0.5 * to_place).limit_length(400.0)


# Who an instance id is: a ship's name, else the node's.
func _name_of(id: int) -> String:
	var node := instance_from_id(id) as Node if id != 0 else null
	if node == null:
		return "nobody"
	if node == main.ship or main.ship.is_ancestor_of(node):
		return "the player"
	for c: Combatant in main.ships.all_ships():
		if c.ship == node or c.ship.is_ancestor_of(node):
			return c.display_name
	return String(node.name)


func _closest_raider_m(names: Array[String]) -> float:
	var best: float = INF
	var at: Vector3 = _civilian().ship.global_position
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if names.has(c.display_name):
			best = minf(best, c.ship.global_position.distance_to(at))
	return best


func _seed_for(type: StringName) -> int:
	for seed_value: int in 500:
		var result: Dictionary = ScenarioLoader.load(MISSION_PATH)
		ScenarioLoader.resolve_random_civilian(result, seed_value)
		if result["spawns"][0]["type"] == type:
			return seed_value
	return 0
