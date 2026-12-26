extends FleetCase
## What a jump leaves behind, in the real scene: a ship back from a trip through a friend's point has its helm, a fleet leaves whole
## whatever its ships and wings were at, and nobody waits for a ship or a fighter that is lost.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const OMEGA: StringName = &"ea_omega"
const NOVA: StringName = &"ea_nova"

var brains: CapitalBrains


func _begin(gate_too: bool = false) -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	brains = CapitalBrains.of(main.world)
	if not gate_too:
		_drop_gate()


func _drop_gate() -> void:
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)


func _ship(type: StringName, off: Vector3, faction: StringName = Factions.EARTH_ALLIANCE) -> CapitalShip:
	return _add({"faction": String(faction), "capitals": [{"type": String(type), "offset": [0, 0, 0], "fighters": 0}]}, FleetData.PLACED, AT + off).capitals[0]


func _order_out(ship: CapitalShip) -> void:
	SimCore.for_tree(get_tree()).core.capital_set_orders(ship.get_instance_id(), 0, 0, false, true)


func _hurt(ship: CapitalShip, share: float) -> void:
	ship.damage.hull_hp = share * ship.damage.hull_max
	ship.damageable.hull.hp = ship.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(ship.get_instance_id(), ship.damageable.hull.hp, ship.damageable.hull.max_hp)


func test_repaired_after_a_trip_through_a_friends_point_it_has_its_helm() -> void:
	await _begin(true)
	var caller: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var ally: CapitalShip = _ship(OMEGA, Vector3(-1500.0, -150.0, 400.0))
	ally.jump_drive.fire(SimClock.now())  # no point of its own: hurt, it makes for the gate
	ally.set_meta(JumpCalls.META, false)  # and calls nobody
	await _fly(1.0)
	_hurt(ally, 0.2)
	await _fly(10.0, func() -> bool: return brains.withdrawing_via(ally) == CapitalWithdraw.VIA_GATE)
	ally.set_meta(JumpCalls.META, true)
	_order_out(caller)
	await _fly(120.0, func() -> bool: return brains.gone >= 2)
	assert_eq([brains.gone, brains.withdrawing_via(ally)], [2, CapitalWithdraw.VIA_FRIENDLY_POINT], brains.calls.describe())
	ally.jump_drive.charge()
	ally.damageable.restore()
	await _fly(5.0, func() -> bool: return ally.visible)
	assert_true(ally.visible, "repaired it is back")
	await _fly(25.0)
	assert_false(bool(brains.brain_state(ally)["held"]), "its brain has the helm")
	assert_lt((ally.linear_velocity - main.world.rest_velocity()).length(), 100.0, "and it does not fly on as through a funnel")


func test_a_fleet_told_twice_to_leave_leaves_once_with_all_it_has(times: int = use_parameters([1, 2])) -> void:
	await _begin()
	var group: FleetGroup = _add({"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0}, {"type": "ea_nova", "offset": [-1500, -150, 400], "fighters": 0}],
			"wings": [{"type": "starfury_ally", "count": 4, "offset": [500, 300, -1300]}]}, FleetData.PLACED, AT)
	await _fly(2.0)
	assert_eq(spawner.leave(group), "")
	await _fly(4.0)
	if times == 2:
		assert_eq(spawner.leave(group), "")
	await _fly(150.0, func() -> bool: return brains.gone >= 2)
	assert_eq(brains.gone, 2, group.describe())
	await _fly(25.0)
	assert_eq(brains._parties.size(), 0, "nobody leaves any more")
	assert_eq(group.live_craft().size(), 0, "its loose wing went too")


# Far from the player a craft's body stands where it was parked. Asked from there it found no time to go in, turned for the gate behind
# it, and met the warship that ran in.
func test_the_wing_ahead_of_a_far_warship_goes_in_with_it() -> void:
	await _begin(true)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0}],
			"wings": [{"type": "starfury_ally", "count": 4, "offset": [0, 300, -1300]}]}, FleetData.PLACED, AT + Vector3(60000.0, 0.0, 0.0))
	var ahead: Vector3 = -group.capitals[0].global_basis.z
	group.capitals[0].set_course(ahead, main.world.rest_velocity() + ahead * 200.0)
	await _fly(80.0)
	var wing: Array[Combatant] = group.live_craft()
	assert_true(wing.all(func(c: Combatant) -> bool: return c.ship.has_meta(TierDirector.TIER_META)), "far rows")
	assert_eq(spawner.leave(group), "")
	await _fly(150.0, func() -> bool: return brains.gone >= 1)
	assert_eq(brains.gone, 1, group.describe())
	await _fly(10.0)
	assert_eq(wing.filter(func(c: Combatant) -> bool: return c.damageable.hull.destroyed or c.damageable.hull.fraction() < 1.0).size(), 0, "none was rammed")
	assert_eq(group.live_craft().size(), 0, "and all went")
	assert_eq(wing.filter(func(c: Combatant) -> bool: return main.gates.gate().traffic.ticket_of(c.ship) != null).size(), 0, "none by the gate")


func test_a_far_ship_that_is_taken_away_is_out_of_the_fight_at_once() -> void:
	await _begin()
	var ship: CapitalShip = _ship(NOVA, Vector3(60000.0, 0.0, 0.0))
	await _fly(6.0, func() -> bool: return ship.is_tier_parked())
	assert_true(ship.is_tier_parked(), "a far row")
	assert_true(brains.ships().has(ship))
	FleetRelease.free_ship(ship, main.ships)
	await _fly(1.0)
	assert_false(brains.ships().has(ship), "off the brains")
	assert_false(ship.is_tier_parked(), "off the tier")


func test_a_lost_fighter_is_not_waited_for() -> void:
	await _begin()
	var ship: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var rest: Vector3 = main.world.rest_velocity()
	var c: Combatant = main.ships.acquire("Lost", main.world.to_universe(ship.global_position + ship.global_basis * Vector3(0.0, 0.0, 6000.0)),
			ship.global_basis, rest, IdleBrain.new(), ShipPool.DEFAULT_TYPE)
	c.ship.tier_exempt = true
	await _fly(1.0)
	var share := JumpShare.new(ship)
	for k: int in 40:
		if share.craft_s(c, Vector2.ZERO, rest) > share.latest_s():
			break
		c.ship.reset_to(Transform3D(c.ship.global_basis, c.ship.global_position + ship.global_basis.z * 500.0))
	assert_ne(share.take_craft(c, rest), Vector2.INF)
	assert_false(share.is_ready(rest), "it has a long way")
	c.damageable.kill(HitInfo.CAUSE_VORTEX)
	await _fly(0.2)
	assert_true(share.is_ready(rest), "lost, it is not waited for")


# A fleet is told to leave when its warships are lost: its loose wing waits for no point.
func test_the_wing_of_a_lost_fleet_leaves_by_the_gate() -> void:
	await _begin(true)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_nova", "offset": [0, 0, 0], "fighters": 0}],
			"wings": [{"type": "starfury_ally", "count": 4, "offset": [500, 300, -1300]}]}, FleetData.PLACED, AT)
	await _fly(2.0)
	group.capitals[0].damageable.kill(HitInfo.CAUSE_VORTEX)
	await _fly(1.0)
	assert_eq(spawner.leave(group), "")
	await _fly(3.0)
	var gate: Jumpgate = main.gates.gate()
	assert_eq(group.live_craft().filter(func(c: Combatant) -> bool: return gate.traffic.ticket_of(c.ship) != null).size(), 4, "all on their way")


# Its largest ship, alone, makes for the far gate as the fleet is told to leave: the others do not wait for it to get there.
func test_a_fleet_leaves_together_though_one_makes_for_the_gate_already() -> void:
	await _begin(true)
	var group: FleetGroup = _add({"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 0}, {"type": "ea_hyperion", "offset": [1500, 0, 400], "fighters": 0}]},
			FleetData.PLACED, AT)
	brains.calls.by_default = false
	var omega: CapitalShip = group.capitals[0]
	omega.jump_drive.fire(SimClock.now())
	await _fly(2.0)
	_order_out(omega)
	await _fly(10.0, func() -> bool: return brains.withdrawing_via(omega) == CapitalWithdraw.VIA_GATE)
	assert_eq(brains.withdrawing_via(omega), CapitalWithdraw.VIA_GATE)
	omega.jump_drive.charge()
	assert_eq(spawner.leave(group), "")
	await _fly(150.0, func() -> bool: return brains.gone >= 2)
	assert_eq(brains.gone, 2, "%s %s" % [group.describe(), brains.exits])


# A lost enemy is nobody to run from: the ship that faces it does not wait until its bow is off it.
func test_a_lost_enemy_keeps_nobody_from_opening_a_point() -> void:
	await _begin()
	var ship: CapitalShip = _ship(OMEGA, Vector3.ZERO)
	var foe: CapitalShip = _ship(OMEGA, Vector3(0.0, 0.0, -6000.0), &"raiders")
	await _fly(1.0)
	foe.damageable.kill(HitInfo.CAUSE_VORTEX)
	_order_out(ship)
	await _fly(60.0, func() -> bool: return brains.gone >= 1)
	assert_eq(brains.gone, 1, String(brains.refused.get(ship, &"")))
