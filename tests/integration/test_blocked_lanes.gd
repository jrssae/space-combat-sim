extends StrikeCarrierCase
## A dock launches nothing into a big ship that lies across its lane (`DockLookout`): the launch waits and goes once the lane is clear, a
## craft past the mouth is its pilot's at once, and one coming in breaks off and asks again. A hull that is merely near stops nobody.

var rams: PackedStringArray = []


# An Omega for the Earth Alliance ahead of the player, at rest, its bow bay on open space, with its fighters aboard.
func _omega() -> CapitalShip:
	var cap: CapitalShip = _still(&"ea_omega", "HOST", main.ship.global_position - main.ship.global_basis.z * 6000.0, main.ship.global_basis)
	if cap != null:
		cap.hangar.auto = false
		cap.hangar.prepare_pool()
		RamResolver.current().ram_resolved.connect(_on_ram)
	return cap


# Notes what a craft rams.
func _on_ram(info: HitInfo) -> void:
	for pair: Array in [[info.target_id, info.shooter_id], [info.shooter_id, info.target_id]]:
		var ship := instance_from_id(pair[0]) as Ship
		if ship != null:
			rams.append("%s into %s, %.0f m/s" % [HitResolver.name_of(pair[0]), HitResolver.name_of(pair[1]), info.relative_speed_mps])


func _still(type: StringName, called: String, at: Vector3, basis: Basis, side: StringName = Factions.EARTH_ALLIANCE) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, side, called, rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	cap.tier_exempt = true
	main.world.spawn(cap, main.world.to_universe(at), basis)
	cap.set_course(Vector3.ZERO, rest)
	return cap


# A Hyperion standing on end, a wall over every way a launch turns off: its middle `ahead_m` before the host's and `above_m` over it.
func _across(host: CapitalShip, ahead_m: float, above_m: float = 0.0) -> CapitalShip:
	var b: Basis = host.global_basis
	var cap: CapitalShip = _still(&"ea_hyperion", "BLOCKER", host.global_position - b.z * ahead_m + b.y * above_m, Basis(b.x, b.z, -b.y))
	cap.hangar.empty()
	await wait_physics_frames(3)
	return cap


# Its turning sections go with it: a hull that jumped out of its own drum would ram it.
func _move(cap: CapitalShip, by: Vector3) -> void:
	cap.global_position += by
	for rotor: CapitalRotor in cap.rotors:
		rotor.snap()
	cap.reset_physics_interpolation()


# Has `cap` fly at `velocity` against the others from now on.
func _drift(cap: CapitalShip, velocity: Vector3) -> void:
	cap.linear_velocity = main.world.rest_velocity() + velocity
	cap.set_course(Vector3.ZERO, cap.linear_velocity)


func test_launches_wait_for_a_ship_across_the_lane_and_go_when_it_is_gone() -> void:
	var host: CapitalShip = _omega()
	if host == null:
		return
	var h: CapitalHangar = host.hangar
	var blocker: CapitalShip = await _across(host, 860.0)
	assert_true(main.ship.targeting.select_by_name("HOST"))
	await wait_physics_frames(2)
	assert_true(_run("capcmd launch delta").ok)
	assert_eq(main.capital_orders.last_line, "Delta Wing, hold. Our launch lane is blocked.", "its captain answers")
	assert_true(h.lanes_blocked())
	await _fly(15.0)
	assert_eq([h.sent, h.queued_count()], [0, 8], "nobody went, everybody waits")
	assert_true(h.lookout.is_waiting())
	assert_true(bool(h.wings.state(0)["blocked"]), "its orders page and its panel say so")
	_move(blocker, host.global_basis.y * 3000.0)
	await _fly(30.0, func() -> bool: return h.sent == 8 and not h.is_launching())
	assert_false(blocker.damageable.hull.destroyed)
	assert_eq([h.sent, h.queued_count(), h.lookout.waited], [8, 0, 1], "the lane is clear: all are out")
	assert_false(bool(h.wings.state(0)["blocked"]))
	assert_eq(rams, PackedStringArray())


func test_a_ship_beside_the_lane_stops_no_launch() -> void:
	var host: CapitalShip = _omega()
	if host == null:
		return
	var h: CapitalHangar = host.hangar
	await _across(host, 860.0, 700.0)
	assert_eq(h.launch_wing(), 8)
	assert_false(h.lanes_blocked())
	await _fly(30.0, func() -> bool: return h.sent == 8 and not h.is_launching())
	assert_eq([h.sent, h.lookout.waited], [8, 0])
	assert_eq(rams, PackedStringArray())


func test_a_craft_past_the_mouth_is_its_pilots_when_something_comes_before_it() -> void:
	var host: CapitalShip = _omega()
	if host == null:
		return
	var h: CapitalHangar = host.hangar
	var blocker: CapitalShip = await _across(host, 860.0, 6000.0)
	var out: Array[Ship] = []
	h.launched.connect(func(craft: Ship) -> void: out.append(craft))
	h.launch(&"starfury_ally", 1)
	await _fly(20.0, func() -> bool: return not out.is_empty())
	assert_eq(out.size(), 1)
	assert_true(h.is_handling(out[0]), "it runs out of the lane first")
	_move(blocker, -host.global_basis.y * 6000.0)
	await _fly(0.3)
	assert_false(h.is_handling(out[0]), "its pilot has it, with the way ahead barred")
	await _fly(15.0)
	assert_eq(rams, PackedStringArray(), "and flies it clear")


func test_a_craft_coming_in_breaks_off_when_something_moves_into_its_lane_and_asks_again() -> void:
	var host: CapitalShip = _omega()
	if host == null:
		return
	var h: CapitalHangar = host.hangar
	var blocker: CapitalShip = await _across(host, 900.0, 750.0)
	h.launch(&"starfury_ally", 1)
	await _fly(20.0, func() -> bool: return h.out_count() == 1 and h.held_entries().is_empty())
	var craft: Ship = h.craft_out()[0]["ship"]
	craft.global_position = host.global_position - host.global_basis.z * 2500.0
	craft.linear_velocity = host.linear_velocity
	assert_eq(h.recall_all(), 1)
	var key: int = craft.get_instance_id()
	await _fly(90.0, func() -> bool: return bool(h.held_entry(key).get("cleared", false)))
	assert_true(bool(h.held_entry(key).get("cleared", false)), "cleared in")
	_drift(blocker, -60.0 * host.global_basis.y)
	await _fly(2.0)
	assert_eq([bool(h.held_entry(key)["cleared"]), h.rules.broke_off], [false, 1], "a ship comes down across its lane: it breaks off")
	_drift(blocker, -60.0 * host.global_basis.y - 20.0 * host.global_basis.z)  # on ahead too: scraping the bow would cost the bay
	await _fly(120.0, func() -> bool: return h.recoveries == 1)
	assert_eq(h.recoveries, 1, "it asks again, and comes in behind that")
	assert_eq(blocker.damageable.hull.fraction(), 1.0, "the two big ships never touched")
	assert_eq(rams, PackedStringArray())


func test_a_craft_flies_home_round_a_ship_that_lies_between() -> void:
	var host: CapitalShip = _omega()
	if host == null:
		return
	var h: CapitalHangar = host.hangar
	h.launch(&"starfury_ally", 1)
	await _fly(20.0, func() -> bool: return h.out_count() == 1 and h.held_entries().is_empty())
	var blocker: CapitalShip = await _across(host, 3000.0)
	var craft: Ship = h.craft_out()[0]["ship"]
	craft.global_position = host.global_position - host.global_basis.z * 5000.0
	craft.linear_velocity = host.linear_velocity + host.global_basis.z * 150.0
	assert_eq(h.recall_all(), 1)
	await _fly(180.0, func() -> bool: return h.recoveries == 1)
	assert_eq(h.recoveries, 1, "home")
	assert_eq(rams, PackedStringArray(), "and it touched neither ship")
	assert_true(is_instance_valid(blocker))


func test_a_launch_from_the_pads_waits_too_and_a_scramble_leaves_it_aboard() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	run.options["recall_left"] = 0  # only the test launches and recalls
	var cap := run.carrier as CapitalShip
	await _fly(60.0, func() -> bool: return not VortexTransits.carries(main.world, cap) and not VortexCover.hides(cap))
	assert_false(VortexTransits.carries(main.world, cap), "out of its jump point, where it may launch")
	await _settle(cap)
	var pads: CarrierDock = cap.pads
	for fighter: Node3D in run.fighters:
		if not pads.is_docked(fighter as Ship):
			pads.dock_now(fighter as Ship)
	assert_eq(pads.docked_count(), 6)
	RamResolver.current().ram_resolved.connect(_on_ram)
	# A hull's bow points at the first one's pad.
	var index: int = pads.cradles.first_in(CarrierCradles.State.DOCKED)
	var out: Vector3 = (cap.global_basis * pads.cradles.bases[index].y).normalized()
	var pad: Vector3 = cap.to_global(pads.cradles.positions[index])
	var blocker: CapitalShip = _still(&"ea_hyperion", "BLOCKER", pad + out * 900.0, Basis(cap.global_basis.z.cross(out), cap.global_basis.z, out), Factions.RAIDERS)
	blocker.hangar.empty()
	_drift(blocker, cap.linear_velocity - main.world.rest_velocity())
	await wait_physics_frames(3)
	for i: int in 3:
		_move(blocker, -out * (float(SimCore.current().core.call(&"surface_distance", blocker.get_instance_id(), pad)) - 60.0))
		await wait_physics_frames(2)
		pad = cap.to_global(pads.cradles.positions[index])
	var met: int = 0
	for i: int in pads.cradles.count():
		met += 1 if pads.cradles.states[i] == CarrierCradles.State.DOCKED and not pads.lookout.is_clear(i) else 0
	assert_between(met, 1, 5, "it is in the way of some")
	assert_eq(pads.scramble(), 6 - met, "under attack all leave, but into a hull")
	await _fly(1.0)
	assert_eq([pads.docked_count(), pads.lookout.is_waiting()], [met, true], "those wait on their pads")
	_move(blocker, out * 4000.0)
	await _fly(60.0, func() -> bool: return pads.docked_count() == 0 and pads.busy_count() == 0)
	assert_eq(pads.docked_count(), 0, "all away once it is gone")
	assert_eq(rams, PackedStringArray())
