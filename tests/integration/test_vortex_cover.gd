extends TestSteps
## A ship that waits inside its jump point is not there yet (`VortexCover`): until it comes out of the ring it fires nothing, raises no beam,
## and nobody can select it, aim at it or hit it. Big and small, a pilot's and the player's, on screen or too far off to see, in the
## low-attention tier too, and through a gate.

const HOWS: Array[String] = ["on screen", "too far to see", "in the tier"]
const BEHIND: String = "in a fleet, behind the others"
const AT := Vector3(0.0, 0.0, -14000.0)

var tw: TierWorld
var _saved: Dictionary = {}
var _hurt: Dictionary[int, int] = {}  # hits by any weapon, by instance id


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	_hurt.clear()


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _build(how: String) -> void:
	TierWorld.set_tier(3000.0 if how == "in the tier" else 0.0)
	tw = TierWorld.new()
	tw.build(self, 4, 4)
	if how in [HOWS[1], HOWS[2]]:  # with no camera every arrival is flown
		var eye := Camera3D.new()
		tw.space.add_child(eye)
		eye.global_position = Vector3(0.0, 0.0, 900000.0)
		eye.make_current()


func _open(at: Vector3, radius_m: float, opener: RigidBody3D) -> JumpVortex:
	var points := JumpPointPool.new()
	points.world = tw.world
	tw.world.add_child(points)
	points.prepare(1)
	return points.open_for(tw.world.to_universe(at), Vector3.FORWARD, radius_m, JumpVortex.Direction.ARRIVAL, false, opener)


# Whether `point`'s ring lets nobody out yet, or not yet one that comes out `after_s` behind the others.
func _closed(point: JumpVortex, after_s: float = 0.0) -> bool:
	return point.age_s < VortexTransit.emerge_age_s(point.timing.lead_s) + after_s - 0.05


# How many of `cap`'s mounts aim at body `id`, any for 0.
func _aiming(cap: CapitalShip, id: int) -> int:
	var n: int = 0
	var guns: CapitalGuns = CapitalGuns.of(tw.world)
	for k: int in guns.mounts_of(cap):
		var target: int = int(guns.state(k).get("target", 0))
		n += 1 if target != 0 and (id == 0 or target == id) else 0
	var beams: CapitalBeams = CapitalBeams.of(tw.world)
	if beams != null:
		for k: int in beams.beams_of(cap):
			var s: Dictionary = beams.state(k)
			n += 1 if int(s["target"]) != 0 and (id == 0 or int(s["target"]) == id) else 0
	return n


func _watch(body: Node) -> void:
	var id: int = body.get_instance_id()
	Damageable.of(body).hit_taken.connect(func(_info: HitInfo) -> void: _hurt[id] = _hits_on(id) + 1)
	Damageable.of(body).hits_landed.connect(func(summary: HitSummary) -> void: _hurt[id] = _hits_on(id) + summary.hits)


func _hits_on(id: int) -> int:
	return int(_hurt.get(id, 0))


# The funnel's walls would kill what comes out of a bay in there, before the ring and after it.
func test_a_carrier_in_a_funnel_launches_nobody(type: StringName = use_parameters([&"ea_omega", &"drakh_carrier"])) -> void:
	_build(HOWS[0])
	var ship: CapitalShip = tw.cruiser(Factions.EARTH_ALLIANCE, "Carrier", AT, Vector3.ZERO, type)
	await _ticks(3)
	var racks: WarshipRacks = WarshipRacks.of(ship)
	assert_true(ship.hangar != null or racks != null)
	if racks != null:
		racks.auto = false
		racks.restock()
	else:
		ship.hangar.stock[&"starfury_ally"] = 4
	var launch: Callable = func() -> int: return racks.launch(1) if racks != null else ship.hangar.launch(&"starfury_ally", 1)
	var transits: VortexTransits = VortexTransits.attach(tw.world)
	var point: JumpVortex = _open(AT, ship.widest_m(), ship)
	assert_true(transits.begin_arrival(ship, point, AT, tw.world.rest_velocity() + Vector3.FORWARD * 60.0))
	var asked := PackedInt32Array([0, 0])
	for k: int in 3600:
		if not transits.is_passing(ship):
			break
		if k % 20 == 0:
			asked[1 if transits.has_emerged(ship) else 0] += int(launch.call())
		await _ticks(1)
	assert_false(transits.is_passing(ship), "it is out")
	assert_eq(asked, PackedInt32Array([0, 0]), "asked before the ring and after it")
	assert_eq(int(launch.call()), 1, "once out it launches")


func test_a_capital_that_waits_neither_fires_nor_is_fired_at(p: Array = use_parameters([[&"vorlon_heavy_cruiser", HOWS[0]], [&"vorlon_heavy_cruiser", HOWS[1]],
		[&"vorlon_heavy_cruiser", HOWS[2]], [&"ea_omega", HOWS[0]], [&"ea_omega", HOWS[2]], [&"minbari_sharlin", HOWS[1]]])) -> void:
	_build(p[1])
	var foe: CapitalShip = tw.cruiser(&"shadows", "Foe", AT + Vector3(0.0, 1500.0, -5000.0), Vector3.ZERO, &"ea_omega")
	await _ticks(3)
	var ship: CapitalShip = tw.cruiser(&"vorlons" if p[0] == &"vorlon_heavy_cruiser" else Factions.EARTH_ALLIANCE, "Late", AT, Vector3.ZERO, p[0])
	var ids: Array[int] = [foe.get_instance_id(), ship.get_instance_id()]
	_watch(foe)
	_watch(ship)
	var transits: VortexTransits = VortexTransits.attach(tw.world)
	var point: JumpVortex = _open(AT, ship.widest_m(), ship)
	assert_true(transits.begin_arrival(ship, point, AT, tw.world.rest_velocity() + Vector3.FORWARD * 60.0))
	assert_eq(transits.is_passing(ship), p[1] == HOWS[0], "flown only where it is seen")
	await _ticks(2)
	var waited: int = 0
	var seen := PackedInt32Array([0, 0, 0, 0])
	while _closed(point) and waited < 1200:
		waited += 1
		seen[0] += _aiming(ship, 0)
		seen[1] += _aiming(foe, ship.get_instance_id())
		seen[2] += 1 if ship.targetable.is_active() else 0
		seen[3] += 1 if ship.gather != null and ship.gather.on else 0
		await _ticks(1)
	assert_gt(waited, 60, "it waits a while")
	assert_eq(seen, PackedInt32Array([0, 0, 0, 0]), "%s %s: its mounts with a target, mounts laid on it, a target to select, its green beams" % p)
	assert_eq([_hits_on(ids[0]), _hits_on(ids[1])], [0, 0], "%s %s: nobody is hit" % p)
	for _k: int in 60:
		await _ticks(30)
		if _hits_on(ids[0]) > 0:
			break
	assert_true(ship.targetable == null or ship.targetable.is_active() or ship.is_tier_parked(), "out, it is there for everybody")
	assert_gt(_hits_on(ids[0]), 0, "%s %s: and it fights" % p)
	if p[1] == HOWS[2]:
		assert_true(ship.is_tier_parked(), "it went into the tier once it was out")


func test_a_fighter_that_waits_is_no_target_and_fires_nothing(how: String = use_parameters(HOWS + [BEHIND])) -> void:
	var after_s: float = 1.5 if how == BEHIND else 0.0
	_build(how)
	var friend: Combatant = tw.fighter(ShipPool.ALLY_TYPE, "ALPHA 2", AT + Vector3(0.0, 0.0, -900.0), 3, Basis(Vector3.UP, PI))
	await _ticks(3)
	var late: Combatant = tw.fighter(ShipPool.DEFAULT_TYPE, "RAIDER 1", AT, 5)
	var ids: Array[int] = [late.ship.get_instance_id(), friend.ship.get_instance_id()]
	_watch(late.ship)
	_watch(friend.ship)
	var shots: Array[int] = [0]
	late.cannon.shot_fired.connect(func(_m: int, _at: Vector3) -> void: shots[0] += 1)
	var point: JumpVortex = _open(AT, late.ship.bounding_radius(), null)
	assert_true(VortexTransits.attach(tw.world).begin_arrival(late.ship, point, AT, tw.world.rest_velocity() + Vector3.FORWARD * 60.0, false, false, after_s))
	await _ticks(2)
	var seen := PackedInt32Array([0, 0])
	var waited: int = 0
	while _closed(point, after_s) and waited < 1200:
		waited += 1
		seen[0] += 1 if late.targetable.is_active() else 0
		seen[1] += 1 if friend.ship.targeting != null and friend.ship.targeting.selected_id() == late.targetable.get_instance_id() else 0
		await _ticks(1)
	assert_gt(waited, 60)
	assert_eq(seen, PackedInt32Array([0, 0]), "%s: a target, and one selected" % how)
	assert_eq([shots[0], _hits_on(ids[0]), _hits_on(ids[1])], [0, 0, 0], how)
	await _ticks(30)
	assert_true(late.targetable.is_active() or late.ship.has_meta(TierDirector.TIER_META), "out, it is one")
	for _k: int in 80:
		await _ticks(30)
		if _hits_on(ids[0]) + _hits_on(ids[1]) > 0:
			break
	assert_gt(_hits_on(ids[0]) + _hits_on(ids[1]), 0, "%s: and they fight" % how)


## The player holds the trigger from before the point opens.
func test_the_players_own_ship_fires_only_once_it_is_out() -> void:
	_build(HOWS[0])
	await _ticks(3)
	var shots: Array[int] = [0]
	tw.player.cannon.shot_fired.connect(func(_m: int, _at: Vector3) -> void: shots[0] += 1)
	var transits: VortexTransits = VortexTransits.attach(tw.world)
	var point: JumpVortex = _open(Vector3.ZERO, tw.player.ship.bounding_radius(), null)
	assert_true(transits.begin_arrival(tw.player.ship, point, Vector3.ZERO, tw.world.rest_velocity() + Vector3.FORWARD * 60.0, true))
	var trigger := CombatCommand.new()
	trigger.fire = true
	for _k: int in 1200:
		if transits.has_emerged(tw.player.ship):
			break
		tw.player.apply_commands(FlightCommand.new(), trigger)
		await _ticks(1)
	assert_true(transits.has_emerged(tw.player.ship))
	assert_eq(shots[0], 0, "nothing from inside")
	for _k: int in 60:
		tw.player.apply_commands(FlightCommand.new(), trigger)
		await _ticks(1)
	assert_gt(shots[0], 0, "and at once outside")


## Asked for before the gate's vortex is open, a ship waits in its ring as in a point's.
func test_a_ship_that_waits_in_a_gate_is_not_there_yet() -> void:
	_build(HOWS[0])
	var gate: Jumpgate = Jumpgate.create("JUMPGATE")
	tw.world.spawn(gate, tw.world.to_universe(Vector3(0.0, 0.0, -9000.0)))
	await _ticks(2)
	assert_true(gate.open_vortex(JumpVortex.Direction.ARRIVAL))
	var late: Combatant = tw.fighter(ShipPool.DEFAULT_TYPE, "RAIDER 1", AT, 5)
	late.ship.reset_to(gate.arrival_transform(Vector3.ZERO))
	late.ship.linear_velocity = gate.arrival_velocity()
	gate.bring_through(late.ship)
	var transits: VortexTransits = VortexTransits.attach(tw.world)
	var active: int = 0
	var waited: int = 0
	while not transits.has_emerged(late.ship) and transits.is_passing(late.ship) and waited < 1800:
		active += 1 if late.targetable.is_active() else 0
		waited += 1
		await _ticks(1)
	assert_gt(waited, 30)
	assert_eq(active, 0)
	assert_true(late.targetable.is_active(), "out of the ring")


## Taken back by its pool while it waits, a ship is a plain ship in its next life.
func test_a_wait_that_is_called_off_leaves_nothing_behind(how: String = use_parameters([HOWS[0], HOWS[1]])) -> void:
	_build(how)
	var late: Combatant = tw.fighter(ShipPool.DEFAULT_TYPE, "RAIDER 1", AT, 5)
	var point: JumpVortex = _open(AT, late.ship.bounding_radius(), null)
	var transits: VortexTransits = VortexTransits.attach(tw.world)
	assert_true(transits.begin_arrival(late.ship, point, AT, tw.world.rest_velocity() + Vector3.FORWARD * 60.0))
	await _ticks(5)
	assert_false(late.targetable.is_active())
	transits.cancel(late.ship)
	assert_eq([late.targetable.is_active(), late.driver.in_passage, late.ship.tier_exempt], [true, false, false])
	assert_true(transits.begin_arrival(late.ship, _open(AT, late.ship.bounding_radius(), null), AT, tw.world.rest_velocity()))
	await _ticks(5)
	tw.pool.release(late)
	await _ticks(5)
	assert_false(VortexCover.hides(late.ship))
