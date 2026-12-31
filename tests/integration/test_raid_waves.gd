extends EncountersCase
## How strong a raid is by the player's hull, and the rest of it that comes once when he changes to a big ship while it is on: from its carrier's
## racks, out of the jumpgate, or by a jump point, always within the one event.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"
const DOCKED: Dictionary = {"then": "depart", "arrival": "docked", "raid_s": 300.0}
const BIG: StringName = &"ea_omega"
const SMALL_SHIP: StringName = &"starfury_aurora"

var said: Array[DialogBook.Line] = []
var _ship_backup: Variant = null


func before_each() -> void:
	super()
	_ship_backup = Settings.get_value(FreeFlightShips.SETTING)


func after_each() -> void:
	super()
	Settings.set_value(FreeFlightShips.SETTING, _ship_backup)


func _start() -> void:
	said.clear()
	main = await _make_main(true, POOLS)
	_director().raids.sizes = {RaidWaves.CAPITAL: Vector2i(8, 12)}
	_director().carrier_options = DOCKED
	main.services.ensure_pool(ShipPool.DEFAULT_TYPE, 14)
	DebugConsole.flags.invulnerable = true
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: said.append(line))


func _swap(ship: StringName) -> void:
	assert_eq(main.ship_swap.swap_to(ship), "", "changes to %s" % ship)
	await wait_physics_frames(2)


# What Control said of more raiders.
func _more() -> PackedStringArray:
	return PackedStringArray(said.filter(func(line: DialogBook.Line) -> bool: return line.id == FreeFlightCalls.RAID_MORE).map(
			func(line: DialogBook.Line) -> String: return line.text))


func _is_said() -> bool:
	return not _more().is_empty()


# A small raid on the player, out of its jump point.
func _raid_on(carrier: bool) -> EncounterEvent:
	var e: EncounterEvent = _raid(false)
	e.trim(2)
	assert_true(_director().start(e))
	assert_eq(e.count(), 2, "a small ship meets a small raid")
	assert_not_null(e.carrier_run, "behind a carrier")
	if not carrier:
		e.carrier_run = null
	await _fly(2.0)
	return e


func test_a_capital_meets_eight_to_twelve_and_other_hulls_what_was_drawn() -> void:
	assert_eq(EncounterPools.parse("res://data/encounters/free_flight.json")["raid_size"], {RaidWaves.CAPITAL: Vector2i(8, 12)}, "the shipped number")
	await _start()
	var raids: RaidWaves = _director().raids
	for ship: StringName in [SMALL_SHIP, &"saturn_3_freighter", &"ea_shuttle", BIG]:
		await _swap(ship)
		for i: int in 30:
			var e: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + i, &"raid")
			var drawn: int = e.count()
			raids.fit(e, null)
			if ship == BIG:
				assert_between(e.count(), 8, 12)
				assert_eq(e.positions.size(), e.count(), "each has its place")
			else:
				assert_eq(e.count(), drawn, "%s keeps what was drawn" % ship)


func test_no_more_raiders_than_the_pool_has_free() -> void:
	await _start()
	await _swap(BIG)
	var free: int = main.ships.free_count(ShipPool.DEFAULT_TYPE)
	var taken: Array[Combatant] = []
	for i: int in free - 9:
		taken.append(main.ships.acquire(main.ships.next_name(), main.world.to_universe(Vector3(0.0, 30000.0 + 100.0 * i, 0.0)), Basis.IDENTITY, Vector3.ZERO, IdleBrain.new()))
	_director().raids.sizes = {RaidWaves.CAPITAL: Vector2i(12, 12)}
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e), "it comes with those there are")
	assert_eq(e.count(), 9)


func test_the_carrier_launches_the_rest_once() -> void:
	await _start()
	var e: EncounterEvent = await _raid_on(true)
	await _fly(60.0, func() -> bool: return e.carrier_run.state == CarrierRun.State.STANDOFF)
	assert_eq(e.carrier_run.brought, 2)
	var used: int = CarrierJumps.attach(main.world).carriers_used
	await _swap(BIG)
	await _fly(20.0, _is_said)
	assert_between(e.carrier_run.brought, 8, 12, "all of a big ship's raid, off the one carrier")
	assert_eq(CarrierJumps.attach(main.world).carriers_used, used, "and no other")
	assert_eq(_more().size(), 1)
	assert_string_contains("".join(_more()), "The raider carrier is launching the rest of her fighters.")
	var sent: int = e.carrier_run.brought
	var pads: CarrierDock = e.carrier_run.carrier.pads
	await _fly(60.0, func() -> bool: return pads.launches >= sent)
	assert_eq(pads.launches, sent, "all away")
	await _swap(SMALL_SHIP)
	await _fly(3.0)
	await _swap(BIG)
	await _fly(12.0)
	assert_eq(e.carrier_run.brought, sent, "only once")
	assert_eq(_more().size(), 1)
	assert_eq(_director().events.begun, 1, "one event")


func test_with_no_carrier_the_rest_comes_out_of_the_gate_and_the_raid_ends_as_one() -> void:
	await _start()
	_director().gate_shares = {EncounterPlan.GATE_ARRIVE: {&"raid": 0.0}}
	var gate: Jumpgate = main.services.gates.gate()
	main.ship.global_position = gate.global_position + Vector3(0.0, 6000.0, 6000.0)
	await wait_physics_frames(2)
	var e: EncounterEvent = await _raid_on(false)
	await _swap(BIG)
	await _fly(20.0, _is_said)
	assert_string_contains("".join(_more()), "A second wave of raiders is coming out of the jumpgate.")
	assert_gt(_director().ships.in_transit, 0, "they wait for its vortex")
	for c: Combatant in _director().ships_of(e.index):
		c.damageable.kill()
	await _fly(15.0, func() -> bool: return _director().ships.in_transit == 0)
	assert_false(_director().events.is_free(), "not over while more are on their way")
	await _fly(90.0, func() -> bool: return _director().ships.in_transit == 0)
	await _fly(3.0)
	assert_between(_director().ships_of(e.index).size(), 6, 10, "with the two that came first 8 to 12")
	for c: Combatant in _director().ships_of(e.index):
		c.damageable.kill()
	await _fly(20.0, func() -> bool: return _director().events.is_free())
	assert_eq(_director().events.begun, 1)
	assert_eq(_director().events.past.size(), 1, "one event, over once")
	assert_eq(_director().events.past[-1].how, FreeFlightEvent.WON)


func test_with_no_gate_near_the_rest_jumps_in() -> void:
	await _start()
	await _raid_on(false)
	await _swap(BIG)
	await _fly(20.0, _is_said)
	assert_string_contains("".join(_more()), "A second wave of raiders is jumping in.")
	var jumps: CarrierJumps = CarrierJumps.attach(main.world)
	assert_between(jumps.fighters_brought, 8, 12, "behind the first carrier and another")
	assert_eq(jumps.runs().size(), 2)
	await _fly(20.0)
	assert_eq(jumps.runs().size(), 2, "which are clear of each other")
	assert_eq(_director().events.begun, 1)
