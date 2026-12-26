extends TestSteps
## A carrier leaves a fight with its fighters, in the real main scene: a Nova through the gate (it has no drive), an Omega and a
## Hyperion through their own points, all at once. Slowly hurt they wait for every fighter; about to be lost they go at once; with
## nothing hostile about their fighters dock first; none dies in a funnel. Also the steps a flown carrier's pilot calls.

const SPEED_UP: float = 8.0
const Order = CarrierWing.Order
## Where each stands, in the gate's frame.
const PLACES: Dictionary = {&"ea_nova": Vector3(300.0, 200.0, -2800.0), &"ea_omega": Vector3(-6000.0, 5000.0, -9000.0),
		&"ea_hyperion": Vector3(6000.0, 5000.0, -9000.0)}
## Where the friend's mouth stands from a Nova beside it: off to its side, m, and ahead, s at the speed the Nova goes at.
const FRIEND_ASIDE_M: float = -450.0
const FRIEND_MOUTH_S: float = 20.0

var main: Main
var brains: CapitalBrains
var caps: Dictionary = {}  # type -> CapitalShip
var places: Dictionary = {}
var fate: Dictionary = {}  # Combatant -> [type, "out", "docked", "lost" or the cause of a funnel's kill]
var causes: Array[StringName] = []  # what killed each one lost


func before_each() -> void:
	get_tree().paused = false
	caps = {}
	places = PLACES.duplicate()
	fate = {}
	causes = []
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 6
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	brains = CapitalBrains.attach(main.world)


# Flies at `SPEED_UP` for `seconds` of the sim's time, or until `done`.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


# A carrier of each of `types` at its place with its first wing out, a hostile that cannot be killed near it when `in_combat`.
func _carriers(types: Array[StringName], in_combat: bool) -> void:
	var gate: Jumpgate = main.gates.gate()
	var rest: Vector3 = main.world.rest_velocity()
	for type: StringName in types:
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type).to_upper(), rest)
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
		cap.tier_exempt = true
		main.world.spawn(cap, main.world.to_universe(gate.global_transform * (places[type] as Vector3)),
				Basis.looking_at(gate.global_basis.z, gate.global_basis.y))
		cap.set_course(Vector3.ZERO, rest)
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
		cap.hangar.auto = false
		cap.hangar.prepare_pool()
		caps[type] = cap
	await _ticks(3)
	for type: StringName in types:
		var hangar: CapitalHangar = (caps[type] as CapitalShip).hangar
		hangar.launch_wing(0)
		hangar.docked.connect(func(ship: Ship) -> void:
			for c: Combatant in fate:
				if c.ship == ship:
					fate[c][1] = "docked")
	await _fly(120.0, func() -> bool:
		return caps.values().all(func(cap: CapitalShip) -> bool: return not cap.hangar.is_launching()))
	for type: StringName in types:
		for entry: Dictionary in (caps[type] as CapitalShip).hangar.craft_out():
			var c := entry["combatant"] as Combatant
			fate[c] = [type, "out"]
			c.damageable.destroyed.connect(func(info: HitInfo) -> void:
				fate[c][1] = "lost"
				causes.append(info.cause)
				gut.p("%s lost: %s" % [c.display_name, info.cause]))
		if in_combat:
			_bandit(caps[type])
	await _fly(6.0)


func _bandit(cap: CapitalShip) -> void:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	pool.prepare(&"raider_fighter", 3)
	var at: UniversePos = main.world.to_universe(cap.global_transform * Vector3(3000.0, 1000.0, 0.0))
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle"}, at, 3)
	var c: Combatant = pool.acquire("Bandit", at, Basis.IDENTITY, main.world.rest_velocity(), made["brain"] as PilotBrain, &"raider_fighter")
	c.damageable.invulnerable = true


func _hull_to(cap: CapitalShip, share: float) -> void:
	cap.damageable.hull.hp = share * cap.damageable.hull.max_hp
	cap.damage.hull_hp = share * cap.damage.hull_max
	CarrierJumpsConsole.hurt(cap, 1.0)


# Hurts every carrier so badly that it withdraws, and goes on taking `a_second` of its hull until it is gone. Returns the
# verdict each went on.
func _leave_hurt(a_second: float, seconds: float) -> Dictionary:
	var why: Dictionary = {}
	for cap: CapitalShip in caps.values():
		cap.release_helm()
		_hull_to(cap, 0.29)
	var last: Array[float] = [SimClock.now()]
	await _fly(seconds, func() -> bool:
		var now: float = SimClock.now()
		if now - last[0] < 0.5:
			return false
		for type: StringName in caps:
			var cap: CapitalShip = caps[type]
			_watch(cap)
			if cap.is_visible_in_tree():
				_hull_to(cap, cap.damageable.hull.fraction() - a_second * (now - last[0]))
				var leave: CarrierLeave = brains.leave_of(cap)
				if leave != null and leave.reason != CarrierLeave.WAITS:
					why[type] = leave.reason
		last[0] = now
		return caps.values().all(func(cap: CapitalShip) -> bool: return not cap.is_visible_in_tree()))
	await _fly(GateJump.FOLLOW_WINDOW_S + 10.0, func() -> bool:
		return fate.keys().all(func(c: Combatant) -> bool: return not c.ship.is_visible_in_tree()))
	return why


# Notes which of `cap`'s fighters go through after it, once it is leaving.
func _watch(cap: CapitalShip) -> void:
	var leave: CarrierLeave = brains.leave_of(cap)
	if leave == null or leave.crossed.is_connected(_on_crossed):
		return
	leave.crossed.connect(_on_crossed)


func _on_crossed(craft: Ship, went: bool) -> void:
	for c: Combatant in fate:
		if c.ship == craft and went:
			fate[c][1] = "through"


# How `type`'s fighters ended: `{docked, through, left, lost}`.
func _count(type: StringName) -> Dictionary:
	var n: Dictionary = {"docked": 0, "through": 0, "left": 0, "lost": 0}
	for c: Combatant in fate:
		if fate[c][0] == type:
			var end: String = fate[c][1]
			n[end if end != "out" else "left"] += 1
	gut.p("%s: %s" % [type, n])
	return n


func test_slowly_hurt_they_wait_for_every_fighter_and_all_go_through() -> void:
	await _carriers([&"ea_nova", &"ea_omega", &"ea_hyperion"], true)
	var why: Dictionary = await _leave_hurt(0.0004, 240.0)
	for type: StringName in caps:
		assert_eq(why.get(type), CarrierLeave.FORMED, "%s goes with everyone" % type)
		assert_eq(brains.withdrawing_via(caps[type]), CapitalWithdraw.VIA_GATE if type == &"ea_nova" else CapitalWithdraw.VIA_OWN_POINT)
		var n: Dictionary = _count(type)
		assert_eq(n["docked"], 0, "%s: nobody docks in a fight" % type)
		assert_eq(n["lost"] + n["left"], 0, "%s: none dies in a funnel, none stays" % type)
		assert_gt(n["through"], 0)


func test_about_to_be_lost_they_go_at_once() -> void:
	await _carriers([&"ea_omega", &"ea_hyperion"], true)
	for c: Combatant in fate:  # far off in the fight
		c.ship.reset_to(Transform3D(c.ship.global_basis, c.ship.global_position + Vector3(0.0, 9000.0, 0.0)))
		c.ship.linear_velocity = main.world.rest_velocity()
	var t0: float = SimClock.now()
	var why: Dictionary = await _leave_hurt(0.003, 110.0)
	var through: int = 0
	for type: StringName in caps:
		assert_eq(why.get(type), CarrierLeave.SINKING)
		assert_false((caps[type] as CapitalShip).is_hulk(), "%s got away in %.0f s" % [type, SimClock.now() - t0])
		assert_false((caps[type] as CapitalShip).is_visible_in_tree())
		var n: Dictionary = _count(type)
		assert_eq(n["docked"] + n["lost"], 0, "%s: those too far off stay behind, unhurt" % type)
		through += n["through"]
	assert_gt(through, 0, "its point stays long enough for some")


# A Nova under way, its fighters formed up on it, beside a Sharlin that opens its own point just ahead of both: near enough to be
# through before the Sharlin's drive gives out, which holds a point for seconds only.
func _nova_beside_a_friend() -> CapitalShip:
	places[&"ea_nova"] = Vector3(4500.0, 0.0, -3000.0)  # the wide point beside it forms clear of the gate
	await _carriers([&"ea_nova"], true)
	var nova: CapitalShip = caps[&"ea_nova"]
	var leave: CarrierLeave = brains.call_up(nova)
	await _fly(90.0, func() -> bool: return leave.count().x == fate.size())
	assert_eq(leave.count().x, fate.size(), "all formed up")
	var ahead: Vector3 = -nova.global_basis.z * CapitalWithdraw.approach_mps()
	nova.linear_velocity += ahead
	for c: Combatant in leave.crew():
		c.ship.linear_velocity += ahead
	nova.set_course(Vector3.ZERO, main.world.rest_velocity() + ahead)
	var friend: CapitalShip = CapitalShip.create(&"minbari_sharlin", Factions.EARTH_ALLIANCE, "FRIEND", main.world.rest_velocity())
	friend.tier_exempt = true
	var mouth: Vector3 = Vector3(FRIEND_ASIDE_M, 0.0, -FRIEND_MOUTH_S * CapitalWithdraw.approach_mps())
	main.world.spawn(friend, main.world.to_universe(nova.global_transform * (mouth - (friend.jump_anchor["position"] as Vector3))), nova.global_basis)
	friend.set_course(Vector3.ZERO, main.world.rest_velocity())
	await _ticks(3)
	return friend


func test_with_no_drive_they_go_through_a_friendly_ships_point() -> void:
	var friend: CapitalShip = await _nova_beside_a_friend()
	var nova: CapitalShip = caps[&"ea_nova"]
	var point: JumpVortex = friend.open_own_point(brains._jump_pool())
	assert_not_null(point)
	point.held = true
	var off: Array[float] = [INF]
	var watch: Callable = func() -> void:  # how far off the axis it is as it comes to the mouth
		var at: Vector3 = point.true_frame().affine_inverse() * nova.global_position
		if at.z < 0.0 and nova.is_visible_in_tree() and point.is_active():
			off[0] = Vector2(at.x, at.y).length()
	get_tree().physics_frame.connect(watch)
	await _leave_hurt(0.0004, 240.0)
	get_tree().physics_frame.disconnect(watch)
	assert_lt(off[0] + nova.cross_radius_m(), point.fit.mouth_radius_m, "its hull goes in clear of the rim")
	assert_eq(brains.withdrawing_via(nova), CapitalWithdraw.VIA_FRIENDLY_POINT)
	var n: Dictionary = _count(&"ea_nova")
	assert_eq([n["docked"], n["lost"]], [0, 0])
	assert_gte(n["through"], n["left"], "at least half are in before the friend's drive gives out, the others stay behind unhurt")


func test_a_friends_point_that_closes_before_it_is_there_is_no_way_out() -> void:
	await _carriers([&"ea_nova", &"ea_hyperion"], true)
	var friend: CapitalShip = caps[&"ea_hyperion"]
	friend.release_helm()
	_hull_to(friend, 0.29)
	await _fly(100.0, func() -> bool: return brains.withdrawing_via(friend) == CapitalWithdraw.VIA_OWN_POINT)
	assert_eq(brains.withdrawing_via(friend), CapitalWithdraw.VIA_OWN_POINT)
	var way: Dictionary = CapitalWithdraw.way_out(caps[&"ea_nova"], main.world, brains._jump_pool())
	assert_eq(way["via"], CapitalWithdraw.VIA_GATE, "its friend is gone long before it could follow")


func test_with_nothing_hostile_about_they_dock_first() -> void:
	await _carriers([&"ea_hyperion"], false)
	var cap: CapitalShip = caps[&"ea_hyperion"]
	cap.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
	await _fly(200.0, func() -> bool: return not cap.is_visible_in_tree())
	assert_false(cap.is_visible_in_tree(), "it left")
	assert_eq(_count(&"ea_hyperion"), {"docked": fate.size(), "through": 0, "left": 0, "lost": 0})


func test_through_a_gate_those_late_to_dock_come_along_and_nobody_is_in_its_mouth() -> void:
	await _carriers([&"ea_nova"], false)
	var cap: CapitalShip = caps[&"ea_nova"]
	var vortex: JumpVortex = main.gates.gate().vortex
	var kills: int = vortex.form_kills
	var usual_s: float = cap.hangar.options["wait_s"]
	cap.hangar.options["wait_s"] = 25.0  # too short for all of them
	cap.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
	var landing_as_it_went: Array[int] = [-1]
	await _fly(330.0, func() -> bool:
		_watch(cap)
		var leave: CarrierLeave = brains.leave_of(cap)
		if leave != null and leave.stage == CarrierLeave.Stage.FORMING:
			leave.wait_s = usual_s  # those cleared in already have the time they always have
		if landing_as_it_went[0] < 0 and leave != null and leave.reason != CarrierLeave.WAITS:
			landing_as_it_went[0] = leave.crew().filter(leave._in_bay).size()
		return not cap.is_visible_in_tree())
	assert_false(cap.is_visible_in_tree(), "it left, at its first try")
	assert_eq(landing_as_it_went[0], 0, "none was still coming in ahead of it")
	await _fly(GateJump.FOLLOW_WINDOW_S + 5.0)
	var n: Dictionary = _count(&"ea_nova")
	assert_eq([n["left"], n["lost"], vortex.form_kills - kills], [0, 0, 0])
	assert_gt(n["docked"], 0)
	assert_gt(n["through"], 0, "those late flew in after it")


# A Nova on its way to the point of a friendly Sharlin, which is shot dead, or goes `through` it long before the Nova is there:
# `opened` whether its point had opened by then.
func _friend_lost(opened: bool, through: bool = false) -> CapitalShip:
	var friend: CapitalShip = await _nova_beside_a_friend()
	var nova: CapitalShip = caps[&"ea_nova"]
	var point: JumpVortex = friend.open_own_point(brains._jump_pool())
	point.held = true
	if not opened:
		point.timing.delay(60.0)
	nova.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(nova.get_instance_id(), 0, 0, false, true)
	await _fly(60.0, func() -> bool:
		return brains.withdrawing_via(nova) == CapitalWithdraw.VIA_FRIENDLY_POINT and (not opened or point.is_open_for(JumpVortex.Direction.DEPARTURE)))
	assert_eq(brains.withdrawing_via(nova), CapitalWithdraw.VIA_FRIENDLY_POINT)
	assert_eq(point.is_open_for(JumpVortex.Direction.DEPARTURE), opened)
	if through:
		point.opener_through_at_s = SimClock.now()
	else:
		_hull_to(friend, 0.05)  # dead in space: near enough to use its point, a friend that blows up takes the fighters with it
	await _fly(30.0 if through else 6.0)
	assert_false(point.is_active(), "its point went with it")
	return nova


# With its friend lost the Nova goes through the gate, its fighters after it. Turning back to the gate its bow may ram up to
# `rams` of those flying by it.
func _leaves_through_the_gate(nova: CapitalShip, rams: int = 0) -> void:
	assert_eq(brains.exits_lost, 1)
	assert_eq(brains.withdrawing_via(nova), CapitalWithdraw.VIA_GATE)
	await _fly(500.0, func() -> bool:
		_watch(nova)
		return not nova.is_visible_in_tree())
	assert_false(nova.is_visible_in_tree(), "it is away")
	await _fly(GateJump.FOLLOW_WINDOW_S + 5.0)
	var n: Dictionary = _count(&"ea_nova")
	assert_eq(n["left"], 0)
	assert_lte(n["lost"], rams)
	assert_eq(causes.filter(func(cause: StringName) -> bool: return cause != &"ram"), [] as Array[StringName], "nothing else kills one")
	assert_gt(n["through"], 0)


func test_its_friend_lost_on_its_way_it_leaves_through_the_gate() -> void:
	await _leaves_through_the_gate(await _friend_lost(true), 1)


func test_its_friend_through_long_before_it_makes_for_the_gate() -> void:
	var nova: CapitalShip = await _friend_lost(true, true)
	assert_eq(brains.exits_lost, 1)
	assert_eq(brains.withdrawing_via(nova), CapitalWithdraw.VIA_GATE)
	assert_lte(_count(&"ea_nova")["lost"], 1, "its bow may ram one as it turns back to the gate (`_leaves_through_the_gate`)")
	assert_eq(causes.filter(func(cause: StringName) -> bool: return cause != &"ram"), [] as Array[StringName], "nothing else kills one")
	assert_not_null(brains.leave_of(nova), "its fighters are still with it")


func test_its_friend_lost_before_the_point_opens_it_leaves_through_the_gate() -> void:
	await _leaves_through_the_gate(await _friend_lost(false), 1)


func test_its_friend_lost_and_no_gate_it_fights_on() -> void:
	for node: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		node.remove_from_group(Jumpgate.GROUP)
	var nova: CapitalShip = await _friend_lost(true)
	assert_eq(brains.withdrawing_via(nova), &"")
	assert_null(brains.leave_of(nova), "its fighters have their orders back")
	assert_eq(int(brains.brain_state(nova)["exit"]), 2, "the brain knows there is no way out")
	assert_false(nova.hangar.jumping)


# The friend is lost as the first fighter, off to the side, sets off on its turn into the point, the Nova still outside it.
func test_its_friend_lost_at_the_last_moment_and_no_gate_its_hangar_works() -> void:
	for node: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		node.remove_from_group(Jumpgate.GROUP)
	var friend: CapitalShip = await _nova_beside_a_friend()
	var nova: CapitalShip = caps[&"ea_nova"]
	var point: JumpVortex = friend.open_own_point(brains._jump_pool())
	point.held = true
	nova.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(nova.get_instance_id(), 0, 0, false, true)
	await _fly(60.0, func() -> bool: return brains.withdrawing_via(nova) == CapitalWithdraw.VIA_FRIENDLY_POINT)
	var leave: CarrierLeave = brains.leave_of(nova)
	var transits: VortexTransits = VortexTransits.of(main.world)
	var aside: Ship = leave.crew()[0].ship
	await _fly(60.0, func() -> bool:
		aside.reset_to(Transform3D(nova.global_basis, nova.global_transform * Vector3(900.0, 0.0, -300.0)))
		return leave.stage == CarrierLeave.Stage.FOLLOWING or transits.is_passing(nova))
	assert_eq([leave.stage, transits.is_passing(nova), nova.visible], [CarrierLeave.Stage.FOLLOWING, false, true])
	_hull_to(friend, 0.05)
	await _fly(8.0)
	assert_true(nova.visible, "it stayed")
	assert_null(brains.leave_of(nova))
	assert_false(nova.hangar.jumping, "its hangar works again")
	for entry: Dictionary in nova.hangar.craft_out():
		var pilot: AiPilot = WingBriefing.pilot_of(entry["combatant"] as Combatant)
		assert_null(pilot.context.route, "nobody flies into a point that is gone")
	assert_false(nova.hangar.wings.lent)


func test_a_pilot_calls_them_up_sees_them_come_and_may_think_again() -> void:
	await _carriers([&"ea_hyperion"], true)
	var cap: CapitalShip = caps[&"ea_hyperion"]
	var wings: CarrierWings = cap.hangar.wings
	wings.give(0, Order.DEFEND)
	var leave: CarrierLeave = brains.call_up(cap)
	assert_eq(leave.stage, CarrierLeave.Stage.FORMING, "hostiles near: nobody docks")
	assert_eq(leave.count().y, fate.size())
	await _fly(60.0, func() -> bool: return leave.count().x == fate.size())
	assert_eq(leave.count(), Vector2i(fate.size(), fate.size()), "all close enough")
	assert_eq(brains.call_up(cap), leave, "the same leave until it is over")
	brains.call_off(cap)
	assert_null(brains.leave_of(cap))
	assert_eq(wings.list[0].order, Order.DEFEND, "the order they had")
	assert_false(cap.hangar.jumping)
	assert_true(wings.give(0, Order.RECALL)["ok"], "and they take orders")
	leave = brains.call_up(cap)
	leave.go()
	cap.set_course(Vector3.ZERO, main.world.rest_velocity() - cap.global_basis.z * 40.0)
	await _fly(60.0, func() -> bool: return leave.count(100.0).x == fate.size())
	assert_eq(leave.count(100.0).x, fate.size(), "told to go, they close up behind it")
	for c: Combatant in leave.crew():
		var local: Vector3 = cap.global_transform.affine_inverse() * c.ship.global_position
		assert_gt(local.z, cap.half_extents().z, "%s is astern" % c.display_name)
	brains.call_off(cap)
	assert_false(wings.lent)


func test_one_too_late_is_let_go_unharmed() -> void:
	await _carriers([&"ea_hyperion"], true)
	var cap: CapitalShip = caps[&"ea_hyperion"]
	var point: JumpVortex = CapitalBrains.of(main.world)._jump_pool().open_with(Transform3D(cap.global_basis.rotated(cap.global_basis.y, PI),
			cap.global_position - cap.global_basis.z * 1500.0), VortexFit.for_ship(100.0), JumpVortex.Direction.DEPARTURE)
	await _fly(4.0)
	var late := fate.keys()[0] as Combatant
	var told: Array[bool] = [false]
	var frame: Transform3D = point.true_frame()
	late.ship.reset_to(Transform3D(frame.basis.rotated(frame.basis.y, PI), frame * Vector3(0.0, 0.0, -300.0)))
	late.ship.linear_velocity = main.world.rest_velocity() + frame.basis.z * 200.0
	CarrierJumps.attach(main.world).send_through_point(late.ship, point, func(_b: Node3D) -> void: pass,
			{"until_s": SimClock.now() + 0.5, "on_stay": func(_b: Node3D) -> void: told[0] = true})
	await _fly(1.0)
	assert_true(told[0], "its time is up a moment before the mouth")
	assert_false(point.spared_ids().has(late.ship.get_instance_id()), "it is to keep clear again")
	point.close()
	await _fly(6.0)
	assert_eq(fate[late][1], "out", "the closing funnel leaves it whole")
