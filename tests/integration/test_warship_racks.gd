extends DockCase
## The Drakh carrier and the raiders on its belly, in the real main scene: forty hang in their recesses and are seen there; on an order or
## when its captain sees a hostile a wing of them drops clear, no more than its data say at once, and fights as the warships they are; lost
## ones are off its stock, and the next wing goes out once the last is gone; called, they come home, and when the ship leaves they go with it; those of a lost belly are lost with it, and
## one on its way home is turned away; the allied captain's and the pilot's orders reach them.

const CARRIER: StringName = &"drakh_carrier"
const RAIDER: StringName = &"drakh_raider"
const DRAKH: StringName = &"drakh"
const FULL: int = 40


func before_each() -> void:
	await super()
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	super()


# A Drakh carrier for `side`, still, its bow along the player's, `ahead_m` before them; it sends nobody by itself unless `auto`.
func _carrier(side: StringName = Factions.EARTH_ALLIANCE, auto: bool = false, ahead_m: float = 9000.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(CARRIER, side, "Host", rest)
	assert_not_null(cap, "generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	WarshipRacks.of(cap).auto = auto
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), nose)
	cap.set_course(Vector3.ZERO, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	await wait_physics_frames(3)
	return cap


# A silent Hyperion that cannot die, `off_m` to the side of `cap`: the hostile its brain counts.
func _hostile(cap: CapitalShip, off_m: float = 9000.0) -> CapitalShip:
	var enemy: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "Target", main.world.rest_velocity())
	enemy.hangar.empty()
	main.world.spawn(enemy, main.world.to_universe(cap.global_position + cap.global_basis.x * off_m), cap.global_basis)
	enemy.set_course(Vector3.ZERO, main.world.rest_velocity())
	enemy.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(enemy, true)
	CapitalBeams.of(main.world).hold(enemy, true)
	return enemy


func _raiders_in_play() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		if (node as CapitalShip).type_id == RAIDER and (node as CapitalShip).visible:
			out.append(node as CapitalShip)
	return out


# Everyone asked for is out and flies by itself.
func _all_out(racks: WarshipRacks) -> bool:
	return racks.waiting_count() == 0 and racks.busy_count() == 0


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func test_forty_hang_in_their_recesses_and_are_seen() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_eq([racks.aboard(), racks.out_count(), racks.look.shown_count()], [FULL, 0, FULL])
	assert_eq(_raiders_in_play().size(), 0, "those that hang are drawn only: no ship of their own")
	var box: AABB = RackHulls.box_of(RAIDER)
	for index: int in racks.cradles.count():
		var hung: Transform3D = racks.look.place_of(index)
		assert_almost_eq(hung * box.get_center(), racks.cradles.positions[index], Vector3.ONE * 0.01, "its middle at the cradle")
		assert_gt(hung.basis.y.y, 0.98, "upright")
		assert_almost_eq(rad_to_deg(asin(-(-hung.basis.z).y)), 8.0, 0.01, "nose down")
		assert_lt(-hung.basis.z.z, -0.98, "toward the bow")
	assert_eq(cap.pads, null, "no pads: those take small craft")


func test_on_an_order_they_drop_clear_and_fly_no_more_than_may_be_out() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_eq(racks.out_most, 5, "the data's number: one wing, a row of the belly")
	assert_eq(racks.launch(), racks.out_most)
	assert_eq(racks.launch(), 0, "that is all there may be")
	var rammed: Array[StringName] = []
	cap.damageable.hit_taken.connect(func(info: HitInfo) -> void: rammed.append(info.cause))
	var strayed: Array[float] = [0.0]
	await fly(60.0, func() -> bool:
		for hull: CapitalShip in racks.craft_out():
			if racks.is_leaving(hull):
				var off: Vector3 = cap.global_transform.affine_inverse() * hull.global_position - racks.look.place_of(racks.rack_of(hull)).origin
				strayed[0] = maxf(strayed[0], Vector2(off.x, off.z).length())
				if off.y > 0.5:
					strayed[0] = INF
		return _all_out(racks))
	assert_lt(strayed[0], 1.0, "straight down out of the recess")
	assert_eq([racks.out_count(), racks.aboard(), racks.look.shown_count(), racks.sent],
			[racks.out_most, FULL - racks.out_most, FULL - racks.out_most, racks.out_most])
	assert_eq(_raiders_in_play().size(), racks.out_most)
	for hull: CapitalShip in racks.craft_out():
		assert_eq([hull.type_id, hull.faction, hull.damageable.hull.max_hp], [RAIDER, cap.faction, hull.spec.hull_max], "a warship as any")
		assert_eq(hull.damage.sections.size(), 9)
		assert_true(CapitalBrains.of(main.world).ships().has(hull), "with a captain of its own")
	await fly(15.0)
	assert_eq(rammed, [] as Array[StringName], "and none touched its ship")


func test_its_captain_sends_them_at_a_hostile_and_calls_them_home_when_it_is_calm() -> void:
	var cap: CapitalShip = await _carrier(Factions.EARTH_ALLIANCE, true)
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	await fly(5.0)
	assert_eq(racks.sent, 0, "nobody without a hostile")
	var enemy: CapitalShip = _hostile(cap)
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	assert_eq(racks.out_count(), racks.out_most)
	var before: float = enemy.damageable.hull.hp
	var hits: Array[int] = [0]
	enemy.damageable.hits_landed.connect(func(_s: HitSummary) -> void: hits[0] += 1)
	await fly(120.0, func() -> bool: return hits[0] > 0)
	assert_gt(hits[0], 0, "they fight it (hull %.0f)" % before)
	assert_eq(racks.sent, racks.out_most, "and no more go while they last")
	enemy.stow()
	racks.calm_s = 5.0
	await fly(240.0, func() -> bool: return racks.out_count() == 0)
	assert_eq([racks.out_count(), racks.aboard(), racks.recoveries, racks.look.shown_count()], [0, FULL, racks.out_most, FULL], "all home")
	assert_eq(_raiders_in_play().size(), 0)


func test_the_lost_are_off_the_stock_and_the_next_wing_goes_once_theirs_is_gone() -> void:
	var cap: CapitalShip = await _carrier(Factions.EARTH_ALLIANCE, true)
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.relief_s = 4.0
	_hostile(cap)
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	racks.craft_out()[0].damageable.kill()
	racks.craft_out()[0].scuttle()
	assert_eq([racks.lost, racks.out_count(), racks.left()], [2, racks.out_most - 2, FULL - 2], "destroyed or disabled, it is lost")
	await fly(15.0)
	assert_eq([racks.sent, racks.out_count()], [racks.out_most, racks.out_most - 2], "a wing goes whole or not at all: none yet")
	for hull: CapitalShip in racks.craft_out():
		hull.damageable.kill()
	var t0: float = SimClock.now()
	await fly(90.0, func() -> bool: return racks.sent == 2 * racks.out_most and _all_out(racks))
	gut.p("the next wing was out %.0f s later" % (SimClock.now() - t0))
	assert_eq([racks.out_count(), racks.aboard(), racks.left()], [racks.out_most, FULL - 2 * racks.out_most, FULL - racks.out_most])
	for hull: CapitalShip in racks.craft_out():
		assert_eq(racks.wing_of(hull), 1, "the second row")
	racks.auto = false
	racks.recall()
	await fly(240.0, func() -> bool: return racks.out_count() == 0)
	assert_eq([racks.aboard(), racks.look.shown_count()], [FULL - racks.out_most, FULL - racks.out_most], "the lost ones' recesses stay empty")


func test_a_leaving_carrier_waits_for_them() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.launch(2)
	await fly(60.0, func() -> bool: return _all_out(racks))
	await fly(10.0)
	var gone: Array[int] = []
	CapitalBrains.of(main.world).withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void:
		if ship == cap:
			gone.append(racks.aboard()))
	cap.jump_drive.charge()
	cap.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
	await fly(300.0, func() -> bool: return not gone.is_empty())
	assert_eq(gone, [FULL] as Array[int], "it went with every raider aboard")
	assert_eq(racks.launch(), 0, "and sends nobody from where it is")


func test_they_leave_a_fight_with_it_in_formation_and_it_goes_without_the_late(wait_s: float = use_parameters([90.0, 20.0])) -> void:
	var cap: CapitalShip = await _carrier(Factions.EARTH_ALLIANCE, true)
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	_hostile(cap)
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	var out: Array[CapitalShip] = racks.craft_out()
	await fly(10.0)
	var gone: Array[int] = []
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void:
		if ship == cap:
			gone.append(racks.aboard()))
	cap.jump_drive.charge()
	cap.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
	await fly(3.0, func() -> bool: return brains.leave_of(cap) != null and racks.order == CarrierWing.Order.FORM_UP)
	assert_eq(racks.homeward_count(), 0, "nobody is called home")
	assert_eq(brains.leave_of(cap).count().y, racks.out_most, "and it waits until they stand in their places")
	brains.leave_of(cap).wait_s = wait_s
	await fly(200.0, func() -> bool: return not gone.is_empty())
	assert_eq(gone.size(), 1, "it left")
	var home: int = 0
	for hull: CapitalShip in out:
		home += 0 if FleetGroup.is_in_play(hull) else 1
	gut.p("%d of %d went with it" % [home, out.size()])
	if wait_s >= racks.wait_s:
		assert_eq(home, out.size(), "in the time it gives them everyone makes it through the point with it")
	assert_eq([racks.out_count(), racks.aboard(), racks.lost], [0, FULL - out.size() + home, 0], "the late are ships of their own now")


func test_a_badly_hurt_one_flies_home() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.launch(2)
	await fly(60.0, func() -> bool: return _all_out(racks))
	var hurt: CapitalShip = racks.craft_out()[0]
	hurt.damage.hull_hp = 0.2 * hurt.damage.hull_max
	hurt.damageable.hull.hp = hurt.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(hurt.get_instance_id(), hurt.damageable.hull.hp, hurt.damageable.hull.max_hp)
	await fly(5.0, func() -> bool: return racks.homeward_count() == 1)
	assert_eq([racks.homeward_count(), racks.craft_out().size()], [1, 2], "that one only")
	await fly(200.0, func() -> bool: return racks.out_count() == 1)
	assert_eq([racks.recoveries, racks.aboard()], [1, FULL - 1])
	assert_false(hurt.visible, "it hangs there again")


func test_the_console_reads_and_orders_them() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_true(_run("hangar launch 1").ok)
	assert_eq(racks.waiting_count(), 1)
	assert_true(_run("hangar info").ok)
	assert_true(_run("hangar order all defend").ok)
	assert_eq(racks.order, CarrierWing.Order.DEFEND)
	assert_false(_run("hangar door x open").ok, "it has no doors")


func test_those_that_do_not_make_it_are_on_their_own() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.launch(2)
	await fly(60.0, func() -> bool: return _all_out(racks))
	var out: Array[CapitalShip] = racks.craft_out()
	racks.recall()
	await fly(1.0)
	cap.damageable.kill()
	await wait_physics_frames(3)
	assert_eq([racks.out_count(), racks.aboard(), racks.look.shown_count()], [0, 0, 0], "those aboard died with it")
	for hull: CapitalShip in out:
		assert_true(FleetGroup.is_in_play(hull), "one out flies on")
		assert_true(hull.course_heading() == Vector3.ZERO, "its captain has the helm")


func test_a_lost_belly_takes_those_on_it_and_turns_the_others_away() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	var turned: Array[String] = []
	racks.turned_away.connect(func(_ship: CapitalShip, reason: String) -> void: turned.append(reason))
	racks.launch(3)
	await fly(60.0, func() -> bool: return _all_out(racks))
	racks.recall()
	await fly(3.0)
	assert_eq(racks.homeward_count(), 3)
	racks.out_most = 4
	racks.launch(1)
	await fly(10.0, func() -> bool: return racks.leaving_count() == 1)
	assert_eq(racks.leaving_count(), 1)
	blow(cap, "belly")
	assert_eq([racks.aboard(), racks.leaving_count(), racks.look.shown_count()], [0, 0, 0], "those on it, and the one dropping, are lost")
	assert_eq([racks.out_count(), racks.lost, racks.left()], [3, FULL - 3, 3])
	assert_eq(turned, ["Host has lost its racks", "Host has lost its racks", "Host has lost its racks"] as Array[String])
	assert_eq([racks.launch(), racks.recall(), racks.homeward_count()], [0, 0, 0], "nobody goes, nobody is called")
	assert_true(racks.ready_to_jump(), "and nobody is waited for")
	cap.damageable.restore()
	assert_eq(racks.recall(), 3, "whole again, it takes them home")


func test_the_allied_captain_launches_and_recalls_them() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_true(main.ship.targeting.select_by_name("Host"))
	await wait_physics_frames(2)
	var labels: Array = main.capital_orders.current_page().map(func(e: Dictionary) -> String: return e["label"])
	assert_true(labels.has("LAUNCH WING") and labels.has("RECALL"), str(labels))
	assert_false(bool(main.capital_orders.run(&"recall")["ok"]), "nobody is out")
	assert_true(bool(main.capital_orders.run(&"launch", "all")["ok"]))
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	assert_false(bool(main.capital_orders.run(&"launch", "0")["ok"]), "all that may be out are")
	assert_true(bool(main.capital_orders.run(&"recall")["ok"]))
	assert_eq(racks.homeward_count(), racks.out_most)
	blow(cap, "belly")
	var said: PackedStringArray = main.capital_orders.run(&"recall")["lines"]
	assert_eq(said[0], main.capital_orders._text("no_bay"))


func test_a_fleet_and_a_scenario_say_how_many_may_be_out() -> void:
	var line: Dictionary = {"type": String(CARRIER), "offset": [0, 0, 0], "out_at_once": 2}
	var raw: Dictionary = {"id": "x", "name": "x", "text": "x", "faction": "drakh", "capitals": [line]}
	var fleet: Variant = FleetData.from_data(raw)
	assert_true(fleet is Dictionary, str(fleet))
	if fleet is Dictionary:
		assert_eq(int(fleet["capitals"][0]["out_at_once"]), 2)
	line["out_at_once"] = 41
	assert_true(FleetData.from_data(raw) is String, "more than it has")
	line["type"] = "ea_omega"
	line["out_at_once"] = 2
	assert_true(FleetData.from_data(raw) is String, "a hull with no racks")
	var placed: Variant = ScenarioWings.capitals([{"type": String(CARRIER), "out_at_once": 3}], "s")
	assert_true(placed is Array, str(placed))
	if placed is Array:
		assert_eq(int(placed[0]["out_at_once"]), 3)
	assert_true(ScenarioWings.capitals([{"type": "ea_omega", "out_at_once": 3}], "s") is String)


func test_no_raider_is_built_in_a_fight_while_a_lost_one_will_serve_again() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	_hostile(cap)
	var renewed: Array[Targetable] = []
	main.ships.renewed.connect(func(marker: Targetable) -> void:
		if marker.get_parent() is CapitalShip:
			renewed.append(marker))
	racks.launch()
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	var built: int = racks._hulls.built
	assert_eq(built, racks.out_most)
	assert_eq(renewed.size(), 0, "each flies for the first time")
	var gone: Array[Targetable] = []
	for hull: CapitalShip in racks.craft_out().slice(0, 2):
		gone.append(hull.targetable)
		hull.damageable.kill()
	assert_eq(racks.launch(), 2)
	await fly(10.0)
	assert_ne(racks.threat, Vector2i.ZERO)
	assert_eq([racks.waiting_count(), racks._hulls.built], [2, built], "they wait for a hull")
	await fly(60.0, func() -> bool: return racks.waiting_count() == 0)
	assert_eq([racks.sent, racks._hulls.built], [racks.out_most + 2, built], "the two that blew up serve again")
	assert_eq(renewed, gone, "each as a new ship")


func test_with_no_hull_to_wait_for_and_no_calm_it_builds_one() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	_hostile(cap)
	racks.launch()
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	var built: int = racks._hulls.built
	racks.craft_out()[0].scuttle()
	await fly(15.0)
	assert_eq(racks._hulls.built, built, "none is built in a fight before it is asked for")
	assert_eq(racks.launch(), 1)
	await fly(10.0, func() -> bool: return racks.waiting_count() == 0)
	assert_eq([racks.waiting_count(), racks._hulls.built], [0, built + 1])


func test_hulls_are_made_up_again_one_at_a_time_when_it_is_calm() -> void:
	var cap: CapitalShip = await _carrier()
	if cap == null:
		return
	var racks: WarshipRacks = WarshipRacks.of(cap)
	racks.launch()
	await fly(60.0, func() -> bool: return racks.sent == racks.out_most and _all_out(racks))
	await fly(90.0, func() -> bool: return racks.formed(racks.craft_out()) == racks.out_most)  # apart: one that blows up hurts no other
	var built: int = racks._hulls.built
	for hull: CapitalShip in racks.craft_out().slice(0, 2):
		hull.scuttle()
	var steps: Array[int] = [built]
	await fly(40.0, func() -> bool:
		if racks._hulls.built != steps[-1]:
			steps.append(racks._hulls.built)
		return racks._hulls.built == built + 2)
	assert_eq(steps, [built, built + 1, built + 2] as Array[int])
	await fly(20.0)
	assert_eq(racks._hulls.built, built + 2, "and no more than may be out")
	assert_eq(racks.launch(), 2)
	await fly(10.0, func() -> bool: return racks.waiting_count() == 0)
	assert_eq([racks.waiting_count(), racks._hulls.built], [0, built + 2], "they are ready at once")
