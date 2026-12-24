extends BenchCase
## The benchmark harness, the arrivals: a battle coming in through jump points, a placed battle, a run of real capitals,
## a carrier's point and a capital caught in its own funnel.


# --- arrivals through jump points ---------------------------------------------------------------------------------


func test_a_battle_comes_in_through_jump_points_in_waves() -> void:
	# Only the capitals open points; each fighter group comes through its side's capital point or the battle's gate.
	main.bench.wave_points = 12  # a small battle in several waves
	var mix: Dictionary = BenchLayout.mix(BenchLayout.BATTLE, 50)
	assert_true(_exec("bench battle 50 1 warmup=0 seed=1 label=arrivals_test").ok)
	await _ticks(2)
	var arrivals: BattleArrivals = main.bench.arrivals
	assert_not_null(arrivals, "a battle arrives through jump points")
	assert_gt(arrivals.waves, 1, "%d units in waves of 12" % arrivals.points.size())
	assert_gt(arrivals.count_via(BattleArrivals.VIA_CAPITAL), 0, "groups through capital points")
	assert_gt(arrivals.count_via(BattleArrivals.VIA_GATE), 0, "and groups through the gate")
	var plan: Array[Dictionary] = BenchLayout.plan(BenchLayout.BATTLE, 50, 1)
	var first_riders: int = 0
	var first_gate: int = 0
	var first_capitals: int = 0
	for point: Dictionary in arrivals.points:
		if int(point["wave"]) != 0:
			continue
		var count: int = (point["members"] as PackedInt32Array).size()
		match StringName(point["via"]):
			BattleArrivals.VIA_OWN:
				first_capitals += count
			BattleArrivals.VIA_CAPITAL:
				first_riders += count
			BattleArrivals.VIA_GATE:
				first_gate += count
	assert_gt(first_gate, 0, "the first wave has gate groups (seed 1)")
	assert_eq(_capitals().size(), first_capitals, "the first wave's capitals are in")
	assert_eq(main.ships.alive().size(), first_riders, "with the fighters riding their points; the gate's wait for its vortex")
	assert_lt(first_riders + first_gate + first_capitals, plan.size(), "the rest are still to come")
	assert_eq(main.bench.jumps.open_count(), first_capitals, "one point per capital, none for a fighter group")
	var unheld: int = 0
	for point: JumpVortex in main.bench.jumps.points():
		if point.is_active():
			if point.opener == null:
				unheld += 1
				continue
			assert_true(point.held and point.opener is CapitalShip, "a capital's point is held by the capital that opened it")
	var gate_hulls: int = _capitals().filter(func(c: CapitalShip) -> bool: return not c.can_open_jump_point()).size()
	assert_eq(unheld, gate_hulls, "only a hull that cannot open one comes out of the bench's own point")
	var gate: Jumpgate = main.bench.gate
	assert_not_null(gate, "the battle has its own jumpgate")
	assert_gt(gate.global_position.distance_to(main.ship.global_position),
			TierDirector.radius_m() * (1.0 + TierDirector.HYSTERESIS) + 2000.0,
			"beyond the tier's reach from the player, so its ships come in as far ones (after T23)")
	assert_eq(gate.arrivals_per_tick, BenchRunner.GATE_ARRIVALS_PER_TICK, "a few through it a tick")
	assert_eq(gate.pending_arrivals(), first_gate, "the gate's groups wait for its blue vortex")
	assert_eq(gate.vortex.direction_name(), &"arrival")
	var transits: VortexTransits = VortexTransits.of(main.world)
	assert_eq(transits.count() + transits.arrivals_unseen, first_riders + first_capitals,
			"each flies out of its point's funnel, or is too small on screen to and comes out in place (M6-T22)")
	assert_gt(transits.count(), 0, "the near ones fly the funnel")
	for c: Combatant in main.ships.alive():
		assert_true(_inside_a_point(c.ship.global_position), "%s came out of a capital's open point" % c.display_name)
		if transits.is_passing(c.ship):
			assert_lt(transits.scale_of(c.ship), 1.0, "%s comes out of the ring shrunk" % c.display_name)
	var pool: JumpPointPool = main.bench.jumps
	await wait_for_signal(main.bench.finished, 120.0, "the bench finishes")
	assert_null(main.bench.gate, "the battle's gate goes with the run")
	var s: Dictionary = _summary_of("arrivals_test")
	var came: Dictionary = s.get("arrivals", {})
	# Over the whole run only the capitals opened points, and every fighter came by a capital's point or the gate.
	assert_eq(int(came.get("capital_points", -1)), int(mix["capitals"]), "one point per capital")
	assert_eq(pool.opened, int(mix["capitals"]), "the pool opened no point for a fighter")
	assert_eq(pool.refused, 0, "and refused none")
	assert_eq(int(came.get("fighters_via_capital", 0)) + int(came.get("fighters_via_gate", 0)), int(mix["fighters"]),
			"every fighter rode a capital's point or came through the gate")
	assert_eq(String(came.get("mode", "")), "jump")
	assert_eq(int(came.get("points", 0)), arrivals.points.size())
	assert_eq(int(came.get("opened", 0)), arrivals.points.size(), "every unit came in before the window")
	assert_lte(int(came.get("max_open", 99)), 12)
	assert_eq(int(came.get("gate_arrived", 0)), arrivals.ships_via(BattleArrivals.VIA_GATE), "every gate fighter came through it")
	assert_eq(int(came.get("collapses", -1)), 0, "no point collapsed: every capital stayed by its point")
	assert_gte(float(came.get("warmup_s", 0.0)), arrivals.last_at_s() + BenchRunner.ARRIVAL_SETTLE_S,
			"the warm-up stretched until the last wave was in")
	var entities: Dictionary = s.get("entities", {})
	assert_eq(int(entities.get("fighters_near", 0)) + int(entities.get("fighters_far", 0)), int(mix["fighters"]),
			"every fighter in by the measured window")
	assert_eq(int(entities.get("capitals", 0)), int(mix["capitals"]), "every capital too")


func test_a_placed_battle_has_every_ship_from_the_start() -> void:
	assert_true(_exec("bench battle 50 1 warmup=0 seed=1 arrive=placed label=placed_test").ok)
	await _ticks(2)
	var mix: Dictionary = BenchLayout.mix(BenchLayout.BATTLE, 50)
	assert_null(main.bench.arrivals)
	assert_eq(main.ships.alive().size(), int(mix["fighters"]), "every fighter in place at once")
	assert_eq(_capitals().size(), int(mix["capitals"]))
	assert_true(main.bench.jumps == null or main.bench.jumps.open_count() == 0, "no jump point")
	await wait_for_signal(main.bench.finished, 60.0, "the bench finishes")
	assert_eq(String((_summary_of("placed_test").get("arrivals", {}) as Dictionary).get("mode", "")), "placed")
	assert_false(BenchRunner.parse_options(PackedStringArray(["arrive=teleport"]))["ok"], "jump or placed only")


# `hull=<type>` makes every capital a real capital ship of that type, placed; with `capitals=1` the run is all that class.
func test_a_hull_run_places_real_capitals_of_that_type() -> void:
	var read: Dictionary = BenchRunner.parse_options(PackedStringArray(["capitals=1", "hull=ea_omega"]))
	assert_true(read["ok"])
	assert_eq(String(read["hull"]), "ea_omega")
	assert_eq(read["arrive"], BenchRunner.ARRIVE_PLACED, "a hull run places its ships")
	assert_false(BenchRunner.parse_options(PackedStringArray(["hull=starfury_ally"]))["ok"], "capital types only")
	assert_true(_exec("bench battle 4 1 warmup=0 seed=1 capitals=1 hull=ea_omega label=hull_test").ok)
	await _ticks(2)
	var mix: Dictionary = BenchLayout.mix(BenchLayout.BATTLE, 4)
	assert_eq(_capitals().size(), int(mix["capitals"]), "every capital in play")
	assert_eq(_capitals(&"ea_omega").size(), int(mix["capitals"]), "all of the asked type")
	await wait_for_signal(main.bench.finished, 60.0, "the bench finishes")
	assert_false(_summary_of("hull_test").is_empty(), "the report is written")


# Whether `at` (World) lies inside the mouth of one of the bench's open points, near its plane.
func _inside_a_point(at: Vector3) -> bool:
	for point: JumpVortex in main.bench.jumps.points():
		if not point.is_active():
			continue
		var axis: Vector3 = -point.global_basis.z.normalized()
		var off: Vector3 = at - point.global_position
		var along: float = off.dot(axis)
		# A rider comes out round the axis just in front of the mouth, or is still a little way down the funnel.
		if (off - axis * along).length() < point.fit.mouth_radius_m and along > -point.fit.depth_m - 1.0 \
				and along < point.fit.mouth_radius_m:
			return true
	return false


# The console recipes the play-test checklist gives.
func test_a_carriers_point_collapses_when_its_opener_is_destroyed() -> void:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 4)
	await _ticks(30)
	var result: ConsoleResult = _exec("transit carrier point fighter follow")
	assert_true(result.ok, "the recipe's carrier: %s" % result.text())
	await _ticks(10)
	assert_eq(int(_read("vortex.open")), 1, "its point is open")
	assert_true(_exec("vortex collapse").ok)
	await _ticks(2)
	assert_eq(int(_read("vortex.collapses")), 1)
	assert_eq(String(_read("vortex.last_collapse")), "opener_destroyed")


# Free flight with encounters off builds no raiders, so the tool grows the pool and registers them for death.
func test_transit_carrier_grows_the_raider_pool_in_free_flight() -> void:
	assert_true(_exec("encounters off").ok)
	assert_eq(main.ships.pool_size(ShipPool.DEFAULT_TYPE), 0, "no raiders built")
	await _ticks(120)
	var result: ConsoleResult = _exec("transit carrier point fighter follow")
	assert_true(result.ok, "the recipe's carrier: %s" % result.text())
	assert_gte(main.ships.pool_size(ShipPool.DEFAULT_TYPE), 2, "the pool grew")
	# The raiders' carrier is the strike carrier: it holds its arrival point for about a second,
	# then stands off instead of jumping straight back, so its point is collapsed while held and nobody is in its funnel.
	await _ticks(30)
	var alive: Array[Combatant] = main.ships.alive()
	assert_gt(alive.size(), 1, "the raiders it brought are alive")
	var before: int = alive.size()
	var victim: Combatant = alive[alive.size() - 1]
	assert_true(victim.damageable.kill(), "a pooled raider the tool built can be killed")
	await _ticks(10)
	assert_lt(main.ships.alive().size(), before, "killing one removes it")
	# The collapse destroys the carrier, whose reactor's blast takes the fighters standing by it: checked after them. A hull
	# its size is seen coming out from here, so it flies its passage and is still in its own funnel: the collapse's one kill.
	var caught: Array[RigidBody3D] = []
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		if node is JumpVortex and (node as JumpVortex).is_active():
			caught.append_array(VortexTransits.of(main.world).bodies_in(node as JumpVortex))
	for body: RigidBody3D in caught:
		assert_false(body is Ship, "its fighters are already out of the funnel (%s)" % body.name)
	assert_true(_exec("vortex collapse").ok)
	await _ticks(30)
	assert_eq(int(_read("vortex.collapses")), 1)
	assert_eq(int(_read("vortex.collapse_kills")), caught.size(), "only what was in the funnel died by the collapse")
	assert_lte(caught.size(), 1, "the carrier alone, at most")
	assert_eq(String(_read("vortex.last_collapse")), "opener_destroyed")


func test_a_capital_caught_in_its_own_funnel_dies_by_the_collapse() -> void:
	await _ticks(30)
	var result: ConsoleResult = _exec("transit arrive point capital")
	assert_true(result.ok, "the recipe's capital: %s" % result.text())
	await _ticks(5)
	assert_true(_exec("vortex collapse").ok)
	await _ticks(2)
	assert_eq(int(_read("vortex.collapse_kills")), 1, "the ship in the funnel counts as a collapse kill")
	assert_eq(String(_read("vortex.last_collapse")), "opener_destroyed")
