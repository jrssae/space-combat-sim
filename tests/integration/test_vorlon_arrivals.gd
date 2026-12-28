extends TestSteps
## Which end of a Vorlon ship comes out of a jump point first (`ArrivalFacing`): the stern, and then it turns round; the bow where an enemy
## that can fight is near, or when its fleet comes to attack. Every other ship comes out bow first. The passage turns nothing on the way out, and the
## ship leaves the funnel with the speed it was given either way.

const VORLONS: Array[StringName] = [&"vorlon_destroyer", &"vorlon_heavy_cruiser"]
const EXIT_MPS: float = 60.0

var tw: TierWorld
var _saved: Dictionary = {}


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	TierWorld.set_tier(0.0)
	tw = TierWorld.new()
	tw.build(self, 0, 0)


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _capital(type: StringName, faction: StringName, at: Vector3) -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, at.z], Vector3.ZERO)
	tw.world.spawn(ship, tw.world.to_universe(at))
	return ship


# `ship` out of a point of its own, bow along -Z as every arrival is placed: how its nose lies on the way out at the start, as it comes out of
# the ring, and at the end of the passage (1 bow first, -1 stern first), and its speed out then.
func _come_out(ship: CapitalShip, fighting: bool = false) -> PackedFloat64Array:
	var pool := JumpPointPool.new()
	pool.world = tw.world
	tw.world.add_child(pool)
	pool.prepare(1)
	var transits: VortexTransits = VortexTransits.attach(tw.world)
	var point: JumpVortex = pool.open_for(tw.world.to_universe(ship.global_position), Vector3.FORWARD, ship.widest_m(), JumpVortex.Direction.ARRIVAL, false, ship)
	assert_true(transits.begin_arrival(ship, point, ship.global_position, tw.world.rest_velocity() + Vector3.FORWARD * EXIT_MPS, true, false, 0.0, fighting))
	var nose := func() -> float: return (-ship.global_basis.z).dot(Vector3.FORWARD)
	var out := PackedFloat64Array([nose.call()])
	for _i: int in 3000:
		if transits.has_emerged(ship) and out.size() == 1:
			out.append(nose.call())
			ship.set_course(Vector3.FORWARD, ship.linear_velocity)  # a helm that would turn it at once
		if not transits.is_passing(ship):
			break
		await _ticks(1)
	assert_false(transits.is_passing(ship), "it is out")
	out.append(nose.call())
	out.append((ship.linear_velocity - tw.world.rest_velocity()).dot(Vector3.FORWARD))
	return out


func _check(got: PackedFloat64Array, bow_first: bool, said: String) -> void:
	assert_eq(got.size(), 4, said)
	for k: int in 3:
		# Its captain may turn it a few degrees toward an enemy while it waits.
		assert_almost_eq(got[k], 1.0 if bow_first else -1.0, 0.05, "%s, %s" % [said, ["waiting", "at the ring", "out"][k]])
	assert_almost_eq(got[3], EXIT_MPS, 5.0, "%s: its speed" % said)


func test_with_no_fight_it_comes_out_stern_first_and_then_turns_round(type: StringName = use_parameters(VORLONS)) -> void:
	var ship: CapitalShip = _capital(type, &"vorlons", Vector3(0.0, 0.0, -9000.0))
	await _ticks(3)
	_check(await _come_out(ship), false, "%s" % type)
	for _i: int in 3600:
		if (-ship.global_basis.z).dot(Vector3.FORWARD) > 0.99:
			break
		await _ticks(1)
	assert_gt((-ship.global_basis.z).dot(Vector3.FORWARD), 0.99, "its helm turns it round")


func test_in_a_fight_it_comes_out_bow_first(type: StringName = use_parameters(VORLONS)) -> void:
	var enemy: CapitalShip = _capital(&"ea_omega", &"shadows", Vector3(0.0, 4000.0, -16000.0))
	Damageable.of(enemy).invulnerable = true  # it is there to the end
	var ship: CapitalShip = _capital(type, &"vorlons", Vector3(0.0, 0.0, -9000.0))
	await _ticks(3)
	_check(await _come_out(ship), true, "%s" % type)


func test_friends_and_far_enemies_are_no_fight() -> void:
	_capital(&"ea_omega", &"vorlons", Vector3(0.0, 4000.0, -12000.0))
	_capital(&"ea_omega", &"shadows", Vector3(0.0, 0.0, -40000.0))
	var ship: CapitalShip = _capital(&"vorlon_destroyer", &"vorlons", Vector3(0.0, 0.0, -9000.0))
	await _ticks(3)
	_check(await _come_out(ship), false, "no enemy near")


func test_a_fleet_that_attacks_comes_out_bow_first_however_far_the_enemy() -> void:
	var ship: CapitalShip = _capital(&"vorlon_destroyer", &"vorlons", Vector3(0.0, 0.0, -9000.0))
	await _ticks(3)
	_check(await _come_out(ship, true), true, "its fleet attacks")


func test_any_other_ship_comes_out_bow_first() -> void:
	var ship: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3(0.0, 0.0, -9000.0))
	await _ticks(3)
	_check(await _come_out(ship), true, "ea_omega")
