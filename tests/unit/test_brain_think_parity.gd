extends BrainThinkCase
## The native brains against the recorded thinks of the GDScript pilots they were ported from, bit for bit (architecture
## §17.13): on hand-built rows (ships of four sides, props, rocks and mines, bolts) walking a seeded path, native brain slots
## think every tick for several scenarios (a plain crowd, a wing under each order, an objective, a guard post, a patrol route
## with its demos, a passive and a reckless pilot, a hit) and must give the recorded flight and combat command, wanted
## target, dodge, behaviour in control and scores.


func test_a_plain_crowd_thinks_as_recorded_tick_by_tick() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	assert_not_null(brains)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1707
	var rows := Rows.new(rng, 30, 12, 20, 2500.0)
	var fliers: Array[Flier] = []
	for i: int in 6:
		var t: Flier = _flier(rows, i, [&"ally_starfury", &"raider"][i % 2], 100 + i, rng)
		t.friendly_fire = i % 3 == 0
		_make_slot(brains, t, rows)
		t.pilot.reset()
		brains.reset(t.slot)
		fliers.append(t)
	_run(brains, rows, fliers, rng, TICKS, {40: 0, 41: 0, 90: 2, 150: 4})
	await _check_recorded("crowd")


func test_a_burst_of_hits_faster_than_the_reaction_thinks_as_recorded() -> void:
	# Q80: the reaction counts from the first unanswered hit in both brains, under a burst every 7 ticks and a lone hit after.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1711
	var rows := Rows.new(rng, 24, 8, 12, 2500.0)
	var fliers: Array[Flier] = []
	for i: int in 4:
		var t: Flier = _flier(rows, i, [&"raider", &"ally_starfury"][i % 2], 400 + i, rng, [0.2, 0.5, 0.95, 0.7][i], 0.5)
		_make_slot(brains, t, rows)
		t.pilot.reset()
		brains.reset(t.slot)
		fliers.append(t)
	var hits: Dictionary = {}
	for k: int in 12:
		hits[30 + 7 * k] = 0
		hits[33 + 7 * k] = 1
	hits[200] = 0
	_run(brains, rows, fliers, rng, TICKS, hits)
	await _check_recorded("burst")


func test_wings_under_each_order_and_a_leaderless_wing_think_as_recorded() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1708
	var rows := Rows.new(rng, 24, 6, 10, 1800.0)
	var fliers: Array[Flier] = []
	var formation := Formation.new()
	for i: int in 8:
		var t: Flier = _flier(rows, i, &"ally_starfury", 200 + i, rng)
		_make_slot(brains, t, rows)
		var ctx: AiContext = t.pilot.context
		var leader_row: int = (i + 4) % rows.ids.size()
		ctx.order = [AiContext.Order.COVER_ME, AiContext.Order.FORM_ON_ME, AiContext.Order.ATTACK_MY_TARGET,
				AiContext.Order.ENGAGE_AT_WILL][i % 4] as AiContext.Order
		ctx.leader_id = rows.ids[leader_row] if i < 6 else 0
		ctx.leader_target_id = rows.target_ids[leader_row] if i % 2 == 0 else rows.ids[(i + 9) % rows.ids.size()]
		ctx.has_slot = i < 7
		ctx.slot_offset = formation.offset(1 + i % 3)
		ctx.wing_ids = PackedInt64Array([rows.ids[leader_row], rows.ids[(i + 5) % rows.ids.size()], rows.ids[(i + 6) % rows.ids.size()]])
		if i % 3 == 1:
			ctx.leader_link_position = t.origin.plus_local(rows.positions[leader_row] + Vector3(9000.0, 0.0, 0.0))
			ctx.leader_link_velocity = Vector3(30.0, 0.0, -20.0)
		t.pilot.add_behaviour(AiBehaviour.new(&"formation"))
		t.pilot.add_behaviour(AiBehaviour.new(&"rally"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"formation"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"rally"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		fliers.append(t)
	_run(brains, rows, fliers, rng, TICKS, {60: 1, 120: 3})
	await _check_recorded("wings")


func test_the_hold_fire_orders_shots_from_the_slot_and_the_flights_rules_think_as_recorded() -> void:
	# M8-T19 (D85): the two hold-fire orders, a ship in its slot shooting at a hostile in reach, a flight's cover and its
	# cohesion distance, each held against the recording.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1719
	var rows := Rows.new(rng, 40, 6, 10, 1800.0)
	var formation := Formation.new()
	var form: AiContext.Order = AiContext.Order.FORM_ON_ME
	var at_will: AiContext.Order = AiContext.Order.ENGAGE_AT_WILL
	# Per pilot: its order, whether it sits on its slot with a hostile dead ahead, cover, the cohesion and rejoin distances.
	var plan: Array[Array] = [
		[form, true, false, 0.0, 0.0],
		[AiContext.Order.FORM_HOLD_FIRE, true, false, 0.0, 0.0],
		[AiContext.Order.HOLD_POSITION, true, false, 0.0, 0.0],
		[at_will, true, true, 2500.0, 1000.0],
		[at_will, false, true, 400.0, 150.0],
		[at_will, false, true, 0.0, 0.0],
		[form, false, false, 0.0, 0.0],
		[AiContext.Order.FORM_HOLD_FIRE, false, false, 0.0, 0.0],
		[AiContext.Order.HOLD_POSITION, false, false, 0.0, 0.0],
		[AiContext.Order.COVER_ME, true, true, 0.0, 0.0],
		[AiContext.Order.ATTACK_MY_TARGET, false, true, 3000.0, 1000.0],
		[form, true, false, 0.0, 0.0],
	]
	var fliers: Array[Flier] = []
	for i: int in plan.size():
		var leader_row: int = 12 + i
		var hostile_row: int = 24 + i
		var on_slot: bool = plan[i][1]
		var offset: Vector3 = formation.offset(1 + i % 3)
		for r: int in [i, leader_row, hostile_row]:  # ships, whatever the crowd's rolls made of these rows
			rows.kinds[r] = BodyKind.SHIP
			rows.is_ship[r] = 1
			rows.radii[r] = 8.0
		rows.factions[leader_row] = rows.factions[i]
		rows.factions[hostile_row] = (rows.factions[i] + 1) % 4
		if on_slot:
			var nose: Vector3 = -rows.bases[leader_row].z
			rows.positions[i] = Formation.slot_point(rows.positions[leader_row], nose, rows.bases[leader_row].y, offset)
			rows.velocities[i] = rows.velocities[leader_row]
			rows.bases[i] = rows.bases[leader_row]
			rows._spin[i] = Vector3.ZERO
			rows._spin[leader_row] = Vector3.ZERO
			rows.positions[hostile_row] = rows.positions[i] + nose * 600.0
			rows.velocities[hostile_row] = rows.velocities[leader_row]
		# The last pilot never starts a fight: on its slot it does not shoot either.
		var t: Flier = _flier(rows, i, &"ally_starfury", 300 + i, rng, 0.5 if i == plan.size() - 1 else -1.0, 0.0)
		_make_slot(brains, t, rows)
		var ctx: AiContext = t.pilot.context
		ctx.order = plan[i][0]
		ctx.leader_id = rows.ids[leader_row] if i != 8 else 0
		ctx.leader_target_id = rows.ids[hostile_row]
		ctx.has_slot = i != 8
		ctx.slot_offset = offset
		ctx.wing_ids = PackedInt64Array([rows.ids[leader_row], rows.ids[(i + 1) % plan.size()]])
		ctx.cover = plan[i][2]
		ctx.cohesion_m = plan[i][3]
		ctx.rejoined_m = plan[i][4]
		if i == 7:
			ctx.leader_id = 999  # out of sight: flown on the link
			ctx.leader_link_position = t.origin.plus_local(rows.positions[leader_row] + Vector3(9000.0, 0.0, 0.0))
			ctx.leader_link_velocity = Vector3(30.0, 0.0, -20.0)
		t.pilot.add_behaviour(AiBehaviour.new(&"formation"))
		t.pilot.add_behaviour(AiBehaviour.new(&"rally"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"formation"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"rally"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		fliers.append(t)
	# Half way an order changes under each hold: any other order lifts it.
	var lift := func() -> void:
		for i: int in [1, 2, 8]:
			fliers[i].pilot.context.order = at_will
			_push_context(brains, fliers[i])
	var seen: Dictionary = {}
	_run(brains, rows, fliers, rng, TICKS, {50: 3, 100: 0}, {120: lift}, seen)
	assert_true(seen.has("fired 0"), "the ship on its slot under FORM ON ME fired (%s)" % str(seen.keys()))
	assert_false(seen.has("aimed 1"), "form up, hold fire: no shot from the slot")
	assert_true(seen.has("held 2") and seen.has("held 8"), "hold position held, with a leader and without")
	assert_true(seen.has("attacked 2") or seen.has("attacked 8") or seen.has("attacked 1"), "an order lifted a hold")
	assert_false(seen.has("attacked 4"), "the wingman far from its lead did not attack")
	assert_false(seen.has("aimed 11"), "a pilot that never starts a fight does not shoot from its slot")
	await _check_recorded("flights")


func test_an_evasion_on_a_leash_thinks_as_recorded() -> void:
	# M8-T06 (maintainer, 2026-11-18): wingmen hit 3 km from their leads with a hostile on the tail, with a leash and
	# without, the lead in sight and on the wing's link, each held against the recording.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1806
	var rows := Rows.new(rng, 40, 6, 10, 1800.0)
	var formation := Formation.new()
	var form: AiContext.Order = AiContext.Order.FORM_ON_ME
	# Per pilot: its order, its leash, whether its lead is out of sight (flown on the link).
	var plan: Array[Array] = [
		[form, 2500.0, false],
		[form, 0.0, false],
		[AiContext.Order.ENGAGE_AT_WILL, 2500.0, false],
		[form, 2500.0, true],
		[AiContext.Order.FORM_HOLD_FIRE, 600.0, false],
		[AiContext.Order.ENGAGE_AT_WILL, 0.0, false],
	]
	var fliers: Array[Flier] = []
	for i: int in plan.size():
		var leader_row: int = 12 + i
		var hostile_row: int = 24 + i
		for r: int in [i, leader_row, hostile_row]:
			rows.kinds[r] = BodyKind.SHIP
			rows.is_ship[r] = 1
			rows.radii[r] = 8.0
		rows.factions[leader_row] = rows.factions[i]
		rows.factions[hostile_row] = (rows.factions[i] + 1) % 4
		# 3 km out from its lead, flying with it, the hostile 400 m astern with its nose on it.
		rows.positions[i] = rows.positions[leader_row] + rows.bases[leader_row].x * 3000.0
		rows.velocities[i] = rows.velocities[leader_row]
		rows.bases[i] = rows.bases[leader_row]
		rows.positions[hostile_row] = rows.positions[i] + rows.bases[i].z * 400.0
		rows.velocities[hostile_row] = rows.velocities[i]
		rows.bases[hostile_row] = rows.bases[i]
		for r: int in [i, leader_row, hostile_row]:
			rows._spin[r] = Vector3.ZERO
		var t: Flier = _flier(rows, i, &"ally_starfury", 500 + i, rng)
		_make_slot(brains, t, rows)
		var ctx: AiContext = t.pilot.context
		ctx.order = plan[i][0]
		ctx.leader_id = rows.ids[leader_row]
		ctx.has_slot = true
		ctx.slot_offset = formation.offset(1 + i % 3)
		ctx.wing_ids = PackedInt64Array([rows.ids[leader_row]])
		ctx.leash_m = plan[i][1]
		if bool(plan[i][2]):
			ctx.leader_id = 999  # out of sight: the leash runs to the link
			ctx.leader_link_position = t.origin.plus_local(rows.positions[leader_row] + Vector3(4000.0, 0.0, 0.0))
			ctx.leader_link_velocity = Vector3(30.0, 0.0, -20.0)
		t.pilot.add_behaviour(AiBehaviour.new(&"formation"))
		t.pilot.add_behaviour(AiBehaviour.new(&"rally"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"formation"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"rally"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		fliers.append(t)
	var seen: Dictionary = {}
	_run(brains, rows, fliers, rng, TICKS, {5: 0, 6: 1, 7: 2, 8: 3, 9: 4, 10: 5}, {}, seen)
	for i: int in plan.size():
		assert_true(seen.has("evaded %d" % i), "pilot %d evaded (%s)" % [i, str(seen.keys())])
	await _check_recorded("leash")


func test_objectives_guards_temperaments_and_live_retunes_think_as_recorded() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1709
	var rows := Rows.new(rng, 28, 10, 16, 3000.0)
	var fliers: Array[Flier] = []
	for i: int in 8:
		var skill: float = [0.2, 0.45, 0.7, 0.95][i % 4]
		var aggression: float = [0.0, 0.25, 0.75, 1.0][i % 4]
		var t: Flier = _flier(rows, i, [&"raider", &"civilian", &"ally_starfury", &"instructor"][i % 4], 300 + i, rng, skill, aggression)
		_make_slot(brains, t, rows)
		match i % 4:
			0:
				t.pilot.context.objective_name = rows.names[(i + 7) % 28].to_lower()
			1:
				BehaviourGuard.attach(t.pilot, t.origin.plus_local(rows.positions[i] + Vector3(300.0, 0.0, 0.0)), "", Vector3.ZERO, 1200.0)
				brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"guard"))
			2:
				BehaviourGuard.attach(t.pilot, null, rows.names[(i + 3) % 28], Vector3(40.0, 0.0, 60.0), 900.0)
				brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"guard"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		fliers.append(t)
	# At tick 40 the objective's name moves to another body and the guarded ship is renamed: the pilots must follow
	# the names.
	var swap: Callable = func() -> void:
		var a: int = (0 + 7) % 28
		var b: int = (a + 11) % 28
		var name_a: String = rows.names[a]
		rows.names[a] = rows.names[b]
		rows.names[b] = name_a
		rows.names[(2 + 3) % 28] = "ELSEWHERE"
	_run(brains, rows, fliers, rng, TICKS / 2, {20: 1, 70: 5}, {40: swap})
	# A live retune, as the console does it.
	for i: int in fliers.size():
		var t: Flier = fliers[i]
		var again := AiTemperament.new([0.95, 0.2][i % 2], [1.0, 0.5][i % 2])
		t.pilot.set_temperament(again)
		brains.set_temperament(t.slot, again.skill, again.aggression)
	_run(brains, rows, fliers, rng, TICKS / 2, {30: 0})
	await _check_recorded("objectives")


func test_a_patrol_route_with_demos_flies_as_recorded() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1710
	var rows := Rows.new(rng, 10, 0, 0, 900.0)
	var fliers: Array[Flier] = []
	for i: int in 3:
		var t: Flier = _flier(rows, i, &"instructor", 400 + i, rng)
		_make_slot(brains, t, rows)
		var route := Route.new()
		route.name = "LESSON"
		route.cruise_mps = 60.0
		route.loop = i == 2
		route.yield_to_attack = i == 1
		route.pace = Route.PACE_PLAYER if i == 0 else Route.PACE_NONE
		route.pace_id = rows.ids[5] if i == 0 else 0
		for w: int in 4:
			route.add(t.origin.plus_local(rows.positions[i] + Vector3(200.0 * float(w + 1), 0.0, -100.0 * float(w))),
					Manoeuvres.NAMES[(w + i) % Manoeuvres.NAMES.size()] if w % 2 == 0 else &"", 1.0 if w == 1 else 0.0)
		BehaviourFollowPath.attach(t.pilot, route)
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"follow_path"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		fliers.append(t)
	# The leaders fly their routes: rows 0 to 2 move as their commands would roughly take them, so waypoints are reached.
	rows.load_into(brains)
	for tick: int in TICKS * 2:
		for i: int in fliers.size():
			var t: Flier = fliers[i]
			t.now_s += DT
			# Fly toward the wish: the route's waypoints come within reach, so arrivals, demos and holds happen.
			var wish: Array = _think(brains, t, i, rows)[7][1]
			if wish[0]:
				rows.velocities[t.row] = rows.velocities[t.row].lerp(wish[2], 0.2)
			var to_nose: Vector3 = PilotSteering.face(rows.bases[t.row], rows.velocities[t.row], t.cap.rate_max_rad)
			rows.bases[t.row] = (rows.bases[t.row] * Basis.from_euler(Vector3(to_nose.x, -to_nose.y, 0.0) * 0.05)).orthonormalized()
		rows.walk(rng, DT)
		rows.load_into(brains)
	assert_gt(brains.path_visited(fliers[2].slot).size(), 0, "the looping route reached a waypoint in the run")
	await _check_recorded("routes")


func test_a_duplicate_name_follows_the_first_listed_row() -> void:
	# M4-T18: a row earlier in the row order (out of sensor range: a parked or far body) carries the same name as a live ship
	# in range. The name is matched among the contacts every tick, so the objective and the guarded ship are the
	# live one; the native brains must not stick to the first row with the name.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1711
	var rows := Rows.new(rng, 28, 6, 10, 2000.0)
	var live: int = 15
	var stale: int = 9
	rows.names[stale] = rows.names[live]
	rows.positions[stale] = Vector3(40000.0, 0.0, 0.0)
	rows.velocities[stale] = Vector3.ZERO
	var fliers: Array[Flier] = []
	for i: int in 6:
		var t: Flier = _flier(rows, i, [&"raider", &"ally_starfury", &"civilian"][i % 3], 500 + i, rng)
		_make_slot(brains, t, rows)
		if i % 2 == 0:
			t.pilot.context.objective_name = rows.names[live].to_lower()
		else:
			BehaviourGuard.attach(t.pilot, null, rows.names[live], Vector3(30.0, 0.0, 50.0), 900.0)
			brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"guard"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		fliers.append(t)
	_run(brains, rows, fliers, rng, TICKS / 2, {25: 1})
	await _check_recorded("duplicate_name")
