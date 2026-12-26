extends DockCase
## One rule for every hull with docking collars, found from the data: a ship that has to turn, fly or jump sends its docked craft off.
## Unhurried it keeps still until they are clear; in a fight it goes at once, and they get clear of it by themselves, whichever way it
## turns. Craft on their way in are waved off the same way, and a player at the helm is held no more than its brain is.

## A turn's way in the hull's own frame: its bow up, down, to port and to starboard.
const WAYS: Array[Vector3] = [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT]

var _mates: Array[Vector3] = []  # where the craft lay on the collars, the ship's frame


func _all_ways() -> Array:
	var out: Array = []
	for type: StringName in collar_hulls():
		for way: Vector3 in WAYS:
			out.append([type, way])
	return out


# A shuttle mated on every collar of `cap`.
func _fill(cap: CapitalShip) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for port: int in cap.dock.ports.collar_count():
		var c: Combatant = put(cap, port)
		if c != null:
			out.append(c)
	assert_eq(cap.dock.docked_count(), cap.dock.ports.collar_count(), "a craft on every collar")
	await wait_physics_frames(3)
	_mates.assign(out.map(func(c: Combatant) -> Vector3: return cap.global_transform.affine_inverse() * c.ship.global_position))
	return out


# How far `c` is out of its mated place on collar `port`, m.
func _out_m(cap: CapitalShip, c: Combatant, port: int) -> float:
	return (cap.global_transform.affine_inverse() * c.ship.global_position - _mates[port]).dot(cap.dock.ports.outs[port])


func _assert_whole(cap: CapitalShip, crafts: Array[Combatant]) -> void:
	for c: Combatant in crafts:
		assert_eq(c.damageable.hull.fraction(), 1.0, "%s: without a scratch" % c.display_name)
	assert_gt(cap.damageable.hull.fraction(), 0.999)


func test_the_hulls_with_collars() -> void:
	for type: StringName in [&"isa_whitestar", &"ea_hyperion", &"ea_asimov", &"ea_mining_transport"] as Array[StringName]:
		assert_has(collar_hulls(), type)
	gut.p("collars %s, bays %s" % [collar_hulls(), bay_hulls()])


func test_unhurried_it_keeps_still_until_they_are_clear(type: StringName = use_parameters(collar_hulls())) -> void:
	var cap: CapitalShip = await spawn_ship(type)
	var crafts: Array[Combatant] = await _fill(cap)
	var before: Basis = cap.global_basis
	var most: Array[float] = [0.0]
	var t0: float = SimClock.now()
	cap.set_course(before.y, main.world.rest_velocity() + before.y * 50.0)
	await fly(60.0, func() -> bool:
		most[0] = maxf(most[0], turned_deg(cap, before))
		return cap.dock.undockings == crafts.size())
	assert_eq([cap.dock.undockings, cap.dock.collars.cast_offs], [crafts.size(), crafts.size()], "all sent off")
	assert_lt(most[0], 3.0, "still until the last is clear")
	gut.p("%s: held for %.1f s" % [type, SimClock.now() - t0])
	for i: int in crafts.size():
		assert_gt(_out_m(cap, crafts[i], i), float(cap.dock.options["release_m"]) - 1.0)
	await fly(15.0)
	assert_gt(turned_deg(cap, before), 30.0, "then it turns")
	_assert_whole(cap, crafts)


func test_in_a_fight_it_turns_at_once_and_touches_none_of_them(turn: Array = use_parameters(_all_ways())) -> void:
	var cap: CapitalShip = await spawn_ship(turn[0])
	var crafts: Array[Combatant] = await _fill(cap)
	hit(cap)
	var before: Basis = cap.global_basis
	var after_1_s: Array[float] = [0.0]
	var held: Array[int] = [0]
	var touched: Dictionary[String, float] = {}
	var t0: float = SimClock.now()
	cap.set_course(before * (turn[1] as Vector3), main.world.rest_velocity() + before * (turn[1] as Vector3) * 100.0)
	var watch: Callable = func() -> bool:
		held[0] += 1 if cap.stands_open() else 0
		if SimClock.now() - t0 <= 1.0:
			after_1_s[0] = turned_deg(cap, before)
		for i: int in crafts.size():
			if (cap.dock.visit_of(crafts[i].ship) == null or _out_m(cap, crafts[i], i) > 3.0) and touches(cap, crafts[i].ship):
				touched.get_or_add(crafts[i].display_name, SimClock.now() - t0)
		return false
	await fly(25.0, watch)
	await fly(20.0, func() -> bool:
		watch.call()
		return cap.dock.visits().is_empty())  # a long hull's reach takes longer to leave
	gut.p("%s %s: %.1f deg after 1 s, %.0f deg in all" % [turn[0], turn[1], after_1_s[0], turned_deg(cap, before)])
	assert_eq(held[0], 0, "nothing holds it")
	assert_gt(after_1_s[0], 1.0, "it turns at once")
	assert_eq(touched, {} as Dictionary[String, float], "none of them is run down")
	assert_eq([cap.dock.undockings, cap.dock.visits().size()], [crafts.size(), 0], "all on their own again: %s" % [cap.dock.describe_visits()])
	_assert_whole(cap, crafts)


func test_craft_on_their_way_in_are_waved_off(type: StringName = use_parameters(collar_hulls())) -> void:
	var cap: CapitalShip = await spawn_ship(type)
	var near: Combatant = put(cap, 0, 40.0)
	await wait_physics_frames(2)
	hit(cap)
	var before: Basis = cap.global_basis
	var touched: Array[bool] = [false]
	cap.set_course(before.y, main.world.rest_velocity())
	await fly(45.0, func() -> bool:
		touched[0] = touched[0] or touches(cap, near.ship)
		return cap.dock.visits().is_empty())
	assert_eq([cap.dock.dockings, cap.dock.given_up, cap.dock.visits().size()], [0, 1, 0], "%s" % [cap.dock.describe_visits()])
	assert_gt(turned_deg(cap, before), 30.0)
	assert_false(touched[0], "it was clear of the turn")
	_assert_whole(cap, [near] as Array[Combatant])


func test_a_jump_waits_for_them_only_when_unhurried(type: StringName = use_parameters(collar_hulls())) -> void:
	var cap: CapitalShip = await spawn_ship(type)
	var crafts: Array[Combatant] = await _fill(cap)
	assert_false(DockCollars.clear_to_jump(cap), "not with craft on its collars")
	assert_eq(cap.dock.collars.cast_offs, crafts.size(), "they are sent off")
	assert_true(cap.stands_open())
	hit(cap)
	assert_true(DockCollars.clear_to_jump(cap), "in a fight it does not wait")
	assert_false(cap.stands_open())
	await fly(40.0, func() -> bool: return cap.dock.visits().is_empty())
	assert_eq(cap.dock.undockings, crafts.size())
	_assert_whole(cap, crafts)


func test_a_player_at_the_helm_is_held_no_more_than_its_brain(type: StringName = use_parameters(collar_hulls())) -> void:
	assert_eq(main.ship_swap.swap_to(type), "", "%s swaps in" % type)
	await wait_physics_frames(5)
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	var crafts: Array[Combatant] = await _fill(cap)
	var before: Basis = cap.global_basis
	main.debug_rot = Vector3(1.0, 0.0, 0.0)
	await fly(1.5)
	assert_eq(cap.dock.collars.cast_offs, crafts.size(), "unhurried, they are sent off first")
	assert_true(cap.stands_open(), "and the ship keeps still for them")
	assert_lt(turned_deg(cap, before), 3.0)
	hit(cap)
	await fly(1.5)
	assert_false(cap.stands_open(), "in a fight it does not")
	assert_gt(turned_deg(cap, before), 4.0, "the pilot turns it")
	var touched: Array[bool] = [false]
	await fly(4.0, func() -> bool:
		touched[0] = touched[0] or crafts.any(func(c: Combatant) -> bool: return touches(cap, c.ship))
		return false)
	main.debug_rot = Vector3.ZERO
	assert_false(touched[0], "a hard turn into them, and still none is touched")
	_assert_whole(cap, crafts)


func test_the_players_jump_call_outlasts_the_craft_at_its_collars() -> void:
	assert_eq(main.ship_swap.swap_to(&"ea_hyperion"), "")
	await wait_physics_frames(5)
	DebugConsole.flags.invulnerable = true
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0))
	await wait_physics_frames(5)
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	var jump: OwnJumpPoint = main.own_ship.jump
	var crafts: Array[Combatant] = await _fill(cap)
	var said: Array[String] = [jump.open()]
	jump.said.connect(func(line: String) -> void: said.append(line))
	assert_eq(jump.stage, OwnJumpPoint.Stage.CALLED, "the call is kept: %s" % [said])
	await fly(60.0, func() -> bool: return jump.stage > OwnJumpPoint.Stage.CALLED or jump.stage == OwnJumpPoint.Stage.SHUT)
	assert_eq(jump.stage, OwnJumpPoint.Stage.GOING, "it opens once they are clear: %s" % [said])
	assert_true(said.any(func(line: String) -> bool: return line.contains("casts off")), "the pilot is told why: %s" % [said])
	assert_eq(cap.dock.collars.cast_offs, crafts.size())
	jump.cancel()
	DebugConsole.flags.invulnerable = false
