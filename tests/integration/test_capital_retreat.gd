extends RetreatCase
## A beaten capital (`CapitalRetreat`): it runs first, its bow off its enemies, and opens its own point only where it can go through it
## and no other capital lies.


func _refusal(cap: CapitalShip, runs_away: bool = true) -> StringName:
	return CapitalRetreat.refusal(cap, CapitalFlight.of(main.world).ships(), main.world.rest_velocity(), runs_away)


func test_it_opens_nothing_toward_its_enemy_nor_on_anyone() -> void:
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	assert_eq(_refusal(cap), CapitalRetreat.CLEAR)
	var friend: CapitalShip = ship(&"ea_hyperion", Factions.EARTH_ALLIANCE, Vector3(0.0, 0.0, -3500.0))
	assert_eq(_refusal(cap), CapitalRetreat.MOUTH_TAKEN, "a friend lies where it would form")
	friend.global_position = cap.global_position + Vector3(200.0, 0.0, -700.0)
	assert_eq(_refusal(cap), CapitalRetreat.WAY_TAKEN, "or on the way there")
	friend.global_position = cap.global_position + Vector3(4000.0, 0.0, -2500.0)
	assert_eq(_refusal(cap), CapitalRetreat.CLEAR, "well beside it")
	var foe: CapitalShip = ship(&"ea_omega", Factions.RAIDERS, Vector3(0.0, 0.0, -9000.0))
	assert_eq(_refusal(cap), CapitalRetreat.NOT_AWAY)
	assert_eq(_refusal(cap, false), CapitalRetreat.CLEAR, "on orders it may face them")
	foe.global_position = cap.global_position + Vector3(0.0, 0.0, 6000.0)
	assert_eq(_refusal(cap), CapitalRetreat.CLEAR, "they lie astern")


func test_it_opens_nothing_on_a_station() -> void:
	var station := get_tree().root.find_children("*", "Station", true, false)[0] as Station
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity(), true)
	var side: Vector3 = station.global_basis.x.normalized()  # nothing else stands off it there
	for case: Array in [[9000.0, -side, CapitalRetreat.CLEAR, "well short of it"], [4000.0, -side, CapitalRetreat.MOUTH_TAKEN, "it stands where the point forms"],
			[4000.0, side, CapitalRetreat.CLEAR, "behind it"]]:
		cap.global_transform = Transform3D(Basis.looking_at(case[1], station.global_basis.z), station.global_position + side * float(case[0]))
		await wait_physics_frames(3)
		cap.angular_velocity = Vector3.ZERO  # its helm turns it back already
		assert_eq(_refusal(cap, false), case[2], case[3])


class Ways:
	extends RefCounted
	var at := Vector3.ZERO

	func capital_way_taken(from: Vector3, to: Vector3, wide: float) -> bool:
		return Geometry3D.get_closest_point_to_segment(at, from, to).distance_to(at) <= wide


func test_the_whole_funnel_is_looked_at_and_nothing_beside_the_ship() -> void:
	var fit: VortexFit = VortexFit.for_ship(1952.0, 1500.0)  # a Sharlin's
	var bow := Vector3(0.6, 0.0, -0.8)
	var side: Vector3 = bow.cross(Vector3.UP)
	var ways := Ways.new()
	for step: int in 21:
		var depth: float = step / 20.0
		for share: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
			for k: int in 12:
				ways.at = bow * depth * fit.depth_m + side.rotated(bow, TAU * k / 12.0) * share * VortexTransit.radius_share_at(depth) * fit.mouth_radius_m
				assert_true(CapitalRetreat._is_funnel_taken(ways, Vector3.ZERO, bow, fit), "%.2f deep, %.2f out" % [depth, share])
	for off: float in [0.0, 1500.0, 4000.0]:
		ways.at = bow * -2293.0 + side * off
		assert_false(CapitalRetreat._is_funnel_taken(ways, Vector3.ZERO, bow, fit), "%.0f m beside a Sharlin" % off)


# Beaten with nobody to run from, it would lie beside the station for good.
func test_with_no_room_ahead_it_turns_to_where_its_point_has_some() -> void:
	var station := get_tree().root.find_children("*", "Station", true, false)[0] as Station
	var cap: CapitalShip = ship(&"ea_hyperion", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	var side: Vector3 = station.global_basis.x.normalized()
	cap.global_transform = Transform3D(Basis.looking_at(-side, station.global_basis.z), station.global_position + side * 4000.0)
	SimCore.touch_moved(cap)
	await wait_physics_frames(3)
	assert_eq(_refusal(cap), CapitalRetreat.MOUTH_TAKEN)
	var way: Vector3 = CapitalRetreat.open_heading(cap, CapitalFlight.of(main.world).ships())
	assert_between(rad_to_deg(way.angle_to(-side)), 29.0, 121.0, "off the station, no farther round than it must")
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	assert_true(await fly(150.0, func() -> bool: return brains.withdrawing_via(cap) == CapitalWithdraw.VIA_OWN_POINT), "it opened: %s" % brains.refused.get(cap))
	assert_gt(rad_to_deg((-cap.global_basis.z).angle_to(-side)), 25.0)


func test_it_opens_nothing_it_could_not_be_through_in_time() -> void:
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	var rest: Vector3 = main.world.rest_velocity()
	cap.linear_velocity = rest + Vector3.BACK * 120.0
	assert_eq(_refusal(cap), CapitalRetreat.TOO_SLOW, "it drifts away from it")
	cap.linear_velocity = rest + Vector3.RIGHT * 150.0
	assert_eq(_refusal(cap), CapitalRetreat.OFF_LINE, "it slides past the mouth")
	cap.linear_velocity = rest
	cap.angular_velocity = Vector3(0.0, 0.03, 0.0)
	assert_eq(_refusal(cap), CapitalRetreat.TURNING)


func test_a_beaten_ship_is_running_when_it_opens_its_point() -> void:
	var cap: CapitalShip = ship(&"centauri_primus", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	var foe: CapitalShip = ship(&"ea_omega", Factions.RAIDERS, Vector3(0.0, 0.0, -6000.0), Vector3.BACK)
	SimCore.for_tree(get_tree()).core.capital_set_retreat(cap.get_instance_id(), true, 150.0)
	assert_true(await fly(10.0, func() -> bool: return brains().brain_state(cap).get("state", &"") == &"withdraw"))
	assert_null(point_of(cap), "not before it has run")
	assert_true(await fly(120.0, func() -> bool: return point_of(cap) != null))
	assert_gt(speed_of(cap), 20.0, "under way")
	assert_gt((-cap.global_basis.z).angle_to(foe.global_position - cap.global_position), PI / 2.0, "its bow off its enemy")
	var gone: Array[bool] = [false]
	brains().withdrew.connect(func(s: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or s == cap)
	assert_true(await fly(40.0, func() -> bool: return gone[0]))
	assert_false(JumpCapability.is_destroyed(foe), "its enemy was not in front of it")


func test_it_turns_back_only_once_what_drove_it_off_is_mended_and_then_starts_afresh() -> void:
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	var _ally: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3(6000.0, 0.0, 0.0))
	var foe: CapitalShip = ship(&"ea_omega", Factions.RAIDERS, Vector3(0.0, 0.0, -8000.0), Vector3.BACK)
	var recovery: CapitalRecovery = CapitalRecovery.of(main.world)
	recovery.join(cap, {"rate": 0.02, "quiet_s": 4.0, "limit_share": 0.3})
	var bridge: CapitalSection = null
	for s: CapitalSection in cap.damage.sections.values():
		bridge = s if s.kind == CapitalSection.BRIDGE else bridge
	assert_true(await fly(10.0, func() -> bool: return int(brains().brain_state(cap)["target"]) == foe.get_instance_id()))
	DebugConsole.flags.invulnerable = false
	var hit_at: Array[float] = [0.0]
	var shoot: Callable = func() -> bool:
		if SimClock.now() - hit_at[0] > 0.5:  # its bridge is shot away, its hull hardly touched
			hit_at[0] = SimClock.now()
			cap.damage.hit_part(bridge.name, 0.03 * bridge.max_hp)
		return brains().retreat.has_broken_off(cap)
	assert_true(await fly(30.0, shoot), "its bridge is nearly gone")
	DebugConsole.flags.invulnerable = true
	assert_gt(cap.damageable.hull.fraction(), CapitalComeback.ABOVE)
	assert_false(CapitalComeback.fit(cap), "its hull alone does not make it fit")
	await fly(2.0)
	assert_true(brains().retreat.has_broken_off(cap), "it does not turn back at once")
	assert_eq(brains().brain_state(cap).get("state", &""), &"withdraw")
	assert_true(await fly(20.0, func() -> bool: return recovery.comeback.turned_back == 1), "its bridge heals")
	assert_gt(bridge.fraction(), CapitalRetreat.rule("hurt_share"))
	assert_false(brains().retreat.has_broken_off(cap), "its breaking off is forgotten")
	assert_false(brains()._asked.has(cap) or brains()._runs_since.has(cap), "and its run")
	await fly(3.0)
	assert_true(StringName(brains().brain_state(cap)["state"]) in [&"approach", &"engage"], "it fights again")
	assert_false(brains().retreat.has_broken_off(cap), "and breaks off only when it is losing anew")
