extends EncountersCase
## How strong a raid is by the player's hull, and the rest of it that comes once when he changes to a big ship while it is on: from its carrier's
## racks, out of the jumpgate, or by a jump point, always within the one event.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"
const DOCKED: Dictionary = {"then": "depart", "arrival": "docked", "raid_s": 300.0}
## A capital, and the two strongest a player flies.
const BIG: StringName = &"ea_hyperion"
const STRONGEST: Array[StringName] = [&"ea_omega", &"ea_warlock"]
const SHIPPED: String = "res://data/encounters/free_flight.json"
## Free flight's own Starfuries and those the station keeps, which patrols may draw on too.
const ALL_FURIES: int = 24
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
	_director().raids.sizes = EncounterPools.parse(SHIPPED)["raid_size"]
	_director().carrier_options = DOCKED
	main.services.ensure_pool(ShipPool.DEFAULT_TYPE, 22)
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


func test_the_size_of_a_raid_by_hull() -> void:
	assert_eq(EncounterPools.parse(SHIPPED)["raid_size"], {RaidWaves.CAPITAL: Vector2i(8, 12), &"ea_omega": Vector2i(16, 20), &"ea_warlock": Vector2i(16, 20)},
			"the shipped numbers")
	await _start()
	var raids: RaidWaves = _director().raids
	for ship: StringName in [SMALL_SHIP, &"saturn_3_freighter", &"ea_shuttle", BIG, &"centauri_primus", STRONGEST[0], STRONGEST[1]]:
		await _swap(ship)
		var seen: Dictionary = {}
		for i: int in 60:
			var e: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + i, &"raid")
			var drawn: int = e.count()
			raids.fit(e, null)
			seen[e.count()] = true
			if not ShipCatalog.is_capital(ship):
				assert_eq(e.count(), drawn, "%s keeps what was drawn" % ship)
				continue
			assert_between(e.count(), 16 if ship in STRONGEST else 8, 20 if ship in STRONGEST else 12, String(ship))
			assert_eq(e.positions.size(), e.count(), "each has its place")
		if ShipCatalog.is_capital(ship):
			assert_eq(seen.size(), 5, "every size from the least to the most comes: %s" % ship)


func test_a_size_row_names_a_capital_or_is_left_out() -> void:
	assert_eq(RaidWaves.parse({"capital": [8, 12], "ea_nova": [9, 9]}, "a.json"), {RaidWaves.CAPITAL: Vector2i(8, 12), &"ea_nova": Vector2i(9, 9)})
	assert_eq(RaidWaves.parse({"starfury_aurora": [2, 3], "ea_omga": [2, 3], "ea_omega": [20, 16]}, "a.json"), {})
	assert_push_warning_count(3)


func test_free_flight_has_raiders_and_room_for_the_largest_raid() -> void:
	var shipped: Dictionary = EncounterPools.parse(SHIPPED)
	for row: Vector2i in shipped["raid_size"].values():
		assert_lte(row.y, shipped["pools"][ShipPool.DEFAULT_TYPE] as int, "raiders of its own, whatever the station's raids hold")
		assert_lte(row.y + ALL_FURIES, int(SettingsSchema.ENTRIES[&"encounter_max_ships"]["default"]), "with every patrol about it is not cut short")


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
	for row: Array in [[BIG, 8, 12], [STRONGEST[0], 16, 20]]:
		await _start()
		var e: EncounterEvent = await _raid_on(true)
		await _fly(60.0, func() -> bool: return e.carrier_run.state == CarrierRun.State.STANDOFF)
		assert_eq(e.carrier_run.brought, 2)
		var used: int = CarrierJumps.attach(main.world).carriers_used
		await _swap(row[0])
		await _fly(20.0, _is_said)
		assert_between(e.carrier_run.brought, row[1] as int, row[2] as int, "all of its raid, off the one carrier")
		assert_eq(CarrierJumps.attach(main.world).carriers_used, used, "and no other")
		assert_eq(_more().size(), 1)
		assert_string_contains("".join(_more()), "The raider carrier is launching the rest of her fighters.")
		var sent: int = e.carrier_run.brought
		var pads: CarrierDock = e.carrier_run.carrier.pads
		await _fly(120.0, func() -> bool: return pads.launches >= sent)
		assert_eq(pads.launches, sent, "all away")
		await _swap(SMALL_SHIP)
		await _fly(3.0)
		await _swap(row[0])
		await _fly(12.0)
		assert_eq(e.carrier_run.brought, sent, "only once")
		assert_eq(_more().size(), 1)
		assert_eq(_director().events.begun, 1, "one event")
		main.free()


func test_a_captain_who_changes_to_a_stronger_ship_meets_the_rest_of_its_raid() -> void:
	await _start()
	await _swap(BIG)
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	assert_between(e.count(), 8, 12)
	await _fly(5.0)
	await _swap(&"centauri_primus")
	await _fly(5.0)
	assert_eq(_more().size(), 0, "a ship of the same size of raid")
	var first: int = e.count()
	await _swap(STRONGEST[1])
	await _fly(20.0, _is_said)
	assert_eq(_more().size(), 1)
	assert_between(_director().ships_of(e.index).size(), 16, 20, "%d came first" % first)
	await _swap(BIG)
	await _swap(STRONGEST[0])
	await _fly(5.0)
	assert_eq(_more().size(), 1, "once")
	assert_eq(_director().events.begun, 1, "one event")


func test_twenty_come_with_a_carrier_that_has_eighteen_racks() -> void:
	await _start()
	_director().raids.sizes = {STRONGEST[0]: Vector2i(20, 20)}
	await _swap(STRONGEST[0])
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	assert_eq([e.count(), e.carrier_run.brought, e.carrier_run.carrier.pads.docked_count()], [20, 20, 18], "two fly out beside her")
	await _fly(120.0, func() -> bool: return e.carrier_run.carrier.pads.launches >= 18)
	assert_eq(e.carrier_run.carrier.pads.launches, 18, "all away")
	assert_eq(_director().ships_of(e.index).size(), 20, "none lost on the way out")
	assert_eq(CarrierJumps.attach(main.world).carriers_used, 1)


func test_twenty_come_out_of_the_gate_beside_and_above_each_other() -> void:
	await _start()
	_director().raids.sizes = {STRONGEST[0]: Vector2i(20, 20)}
	_director().gate_shares = {EncounterPlan.GATE_ARRIVE: {&"raid": 1.0}}
	_director().plan.gate_shares = _director().gate_shares
	await _swap(STRONGEST[0])
	var gate: Jumpgate = main.services.gates.gate()
	var mouth: Vector2 = gate.fit.semi_axes() * 0.95
	for count: int in [1, 6, 12, 13, 20]:
		for i: int in count:
			var at: Vector3 = EncounterPlacer.gate_place(i, count)
			assert_lt((Vector2(at.x, at.y) / mouth).length(), 1.0, "%d of %d comes out inside the mouth" % [i, count])
			for j: int in i:
				assert_gt(at.distance_to(EncounterPlacer.gate_place(j, count)), 140.0, "%d and %d of %d" % [j, i, count])
	main.ship.reset_to(Transform3D(Basis.IDENTITY, gate.global_position + Vector3(0.0, 6000.0, 6000.0)))
	await wait_physics_frames(2)
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	assert_true(e.by_gate)
	await _fly(90.0, func() -> bool: return _director().ships.in_transit == 0)
	await _fly(8.0)
	var here: Array = _director().ships_of(e.index)
	assert_eq(here.size(), 20, "all here, none lost on the way out")
	var names: Dictionary = {}
	for c: Combatant in here:
		names[c.display_name] = true
	assert_eq(names.size(), 20, "each under a number of its own: %s" % [names.keys()])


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
