extends EncountersCase
## The capital encounters that tell a story: who comes, what is said and when, and how each ends, by itself or by what the player does.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"

var _said: PackedStringArray = []


func _capital() -> CapitalEncounters:
	return _director().capital


# Free flight with the encounters on and one of them begun, the player at `from_gate` (the gate's arrival frame) when it needs the gate.
func _begin(id: String, from_gate: Vector3 = Vector3.INF) -> void:
	main = await _make_main(true, POOLS)
	DebugConsole.flags.invulnerable = true
	_said.clear()
	if from_gate != Vector3.INF:
		var out: Transform3D = main.services.gates.gate().arrival_transform()
		main.ship.global_transform = Transform3D(Basis.looking_at(out.basis.z, out.basis.y), out * from_gate)  # looking away from its lanes
		await wait_physics_frames(2)
	var said: ConsoleResult = _run("encounters force capital %s" % id)
	assert_true(said.ok, "%s: %s" % [id, said.text()])


# Flies on and notes every new line on the comms.
func _hear(seconds: float, done: Callable = Callable()) -> void:
	await _fly(seconds, func() -> bool:
		var line: String = _capital().last_line
		if not line.is_empty() and (_said.is_empty() or _said[-1] != line):
			_said.append(line)
		return done.is_valid() and bool(done.call()))


func _heard(words: String) -> bool:
	for line: String in _said:
		if line.contains(words):
			return true
	return false


func _group(k: int) -> FleetGroup:
	return _capital().groups[k]


func _here(k: int) -> Callable:
	return func() -> bool: return _group(k).state == FleetGroup.State.HERE


# The console's kill: every warship of the `k`th side is gone.
func _destroy(k: int) -> void:
	for ship: CapitalShip in _group(k).live_capitals():
		ship.damage.scuttle()


func _put_player(at: Vector3) -> void:
	main.ship.global_position = at
	main.ship.linear_velocity = main.world.rest_velocity()


func test_a_damaged_cruiser_asks_for_help_and_thanks_an_escort() -> void:
	await _begin("limping_in")
	await _hear(80.0, _here(0))
	var ship: CapitalShip = _group(0).capitals[0]
	await _hear(6.0)
	assert_true(_heard("Request escort"), "\n".join(_said))
	assert_almost_eq(ship.damage.hull_fraction(), 0.45, 0.06, "it came with its damage")
	assert_lt(ship.damage.engine_share(), 1.0)
	assert_false(ship.jump_drive.is_ready(SimClock.now()), "it cannot jump yet")
	await _hear(110.0, _here(1))
	var station: Vector3 = main.services.far_props.station.global_position
	assert_gt((ship.linear_velocity - main.world.rest_velocity()).dot((station - ship.global_position).normalized()), 5.0, "it makes for the station")
	_put_player(ship.global_position + ship.global_basis.y * 2500.0)
	await _hear(4.0)
	assert_true(_capital().story.near)
	_destroy(1)
	await _hear(12.0)
	assert_eq(_capital().story.outcome, CapitalEventStory.WON)
	assert_true(_heard("Thank you"), "\n".join(_said))


func test_a_damaged_cruiser_left_alone_is_lost() -> void:
	await _begin("limping_in")
	await _hear(80.0, _here(0))
	await _hear(110.0, _here(1))
	_destroy(0)
	await _hear(10.0)
	assert_eq(_capital().story.outcome, CapitalEventStory.LOST)
	assert_true(_heard("is lost"), "\n".join(_said))
	assert_false(_heard("Thank you"))


func test_a_narn_and_a_centauri_warship_are_at_war_for_as_long_as_it_lasts() -> void:
	var was: Factions.Relation = Factions.relation(&"narn", &"centauri")
	await _begin("narn_centauri")
	assert_true(Factions.is_hostile(&"narn", &"centauri"))
	assert_gt(_group(0).local_of(main.world, Vector3.ZERO).distance_to(main.services.far_props.station.global_position), CapitalEventPlaces.HOSTILE_CLEAR_M)
	await _hear(90.0, func() -> bool: return _group(0).state == FleetGroup.State.HERE and _group(1).state == FleetGroup.State.HERE)
	await _hear(24.0)
	assert_true(_heard("neutral space"), "\n".join(_said))
	await _hear(200.0, func() -> bool:
		return _group(0).capitals[0].damage.hull_fraction() < 1.0 and _group(1).capitals[0].damage.hull_fraction() < 1.0)
	assert_lt(_group(0).capitals[0].damage.hull_fraction(), 1.0, "they fight")
	assert_lt(_group(1).capitals[0].damage.hull_fraction(), 1.0)
	_run("encounters clear")
	assert_eq(Factions.relation(&"narn", &"centauri"), was, "and are what they were to each other afterward")


func test_a_drazi_patrol_stops_a_freighter_and_lets_it_go() -> void:
	await _begin("drazi_check")
	await _hear(90.0, func() -> bool: return _heard("Stop your engines"))
	assert_true(_heard("Stop your engines"), "\n".join(_said))
	var freighter: Ship = _group(1).live_craft()[0].ship
	var speed := func() -> float: return (TierDirector.flying_velocity(freighter) - main.world.rest_velocity()).length()
	await _hear(110.0, func() -> bool: return speed.call() < 5.0)  # it brakes with all its cargo aboard
	assert_lt(speed.call() as float, 5.0, "it has stopped")
	await _hear(240.0, func() -> bool: return _heard("You may proceed"))
	assert_true(_heard("You may proceed"), "\n".join(_said))
	assert_lt(TierDirector.flying_position(freighter).distance_to(_group(0).capitals[0].global_position), 6000.0, "looked at from close by")
	await _hear(25.0)
	assert_gt(speed.call() as float, 20.0, "it flies on")
	var patrol: CapitalShip = _group(0).capitals[0]
	await _hear(60.0, func() -> bool: return _capital().phase == CapitalEncounters.Phase.LEAVING)
	assert_eq(_capital().phase, CapitalEncounters.Phase.LEAVING, "and the patrol goes")
	var ahead: Vector3 = TierDirector.flying_position(freighter) - patrol.global_position
	assert_gt((-patrol.global_basis.z).angle_to(ahead) if patrol.is_inside_tree() else PI, deg_to_rad(15.0), "past the freighter, not through it")


func test_a_liner_leaves_through_the_gate_with_its_escort() -> void:
	await _begin("liner_escort", Vector3(9000.0, 6000.0, 6000.0))
	var liner: CapitalShip = _group(0).capitals[0]
	await _hear(20.0)
	assert_true(_heard("Proceeding to the gate"), "\n".join(_said))
	assert_eq(_group(0).live_craft().size(), 4, "its fighters")
	var gone: Array[bool] = [false]
	await _hear(400.0, func() -> bool:
		gone[0] = not is_instance_valid(liner) or not FleetGroup.is_in_play(liner)
		return gone[0])
	await _hear(12.0)
	assert_true(gone[0])
	assert_eq(_capital().story.outcome if _capital().story != null else &"away", CapitalEventStory.AWAY)
	assert_true(_heard("is through the gate"), "\n".join(_said))


func test_a_vorlon_answers_nobody_and_everybody_keeps_clear() -> void:
	await _begin("vorlon_passage")
	await _hear(90.0, _here(0))
	await _hear(45.0)
	assert_true(_heard("State your destination"), "\n".join(_said))
	assert_true(_heard("no answer"), "\n".join(_said))
	var ship: CapitalShip = _group(0).capitals[0]
	_put_player(ship.global_position + ship.global_basis.y * 2000.0)
	await _hear(5.0)
	assert_true(_heard("too close"), "\n".join(_said))
	var pool: ShipPool = main.services.ships
	for c: Combatant in pool.alive():
		if ShipCatalog.is_civilian(pool.type_of(c)):
			assert_gt(TierDirector.flying_position(c.ship).distance_to(ship.global_position), 2500.0, c.display_name)


func test_a_false_distress_call_springs_when_the_player_comes() -> void:
	await _begin("false_distress")
	await _hear(12.0)
	assert_true(_heard("Mayday"), "\n".join(_said))
	var decoy: Combatant = _group(0).live_craft()[0]
	assert_eq(decoy.targetable.faction_seen_by(Factions.EARTH_ALLIANCE), Factions.EARTH_ALLIANCE, "it says it is one of ours")
	assert_true(_group(1).is_parked(), "nobody else is there")
	_put_player(decoy.ship.global_position + Vector3(0.0, 2500.0, 0.0))
	await _hear(4.0)
	assert_eq(decoy.targetable.faction_seen_by(Factions.EARTH_ALLIANCE), Factions.RAIDERS, "found out")
	assert_true(_heard("decoy"), "\n".join(_said))
	await _hear(60.0, _here(1))
	assert_eq(_group(1).state, FleetGroup.State.HERE, "the carrier jumps in")
	assert_gt(_group(1).capitals[0].global_position.distance_to(main.ship.global_position), 5000.0, "not on top of the player")
	_destroy(1)
	await _hear(12.0)
	assert_eq(_capital().story.outcome, CapitalEventStory.WON)


func test_a_false_distress_call_nobody_answers_stops() -> void:
	await _begin("false_distress")
	var built: int = main.services.ships.all_ships().size()
	_capital()._phase_s = float(_capital().event["stay_s"]) - 3.0
	await _hear(12.0)
	assert_eq(_capital().story.outcome, CapitalEventStory.IGNORED)
	assert_true(_heard("on our register"), "\n".join(_said))
	assert_true(_group(1).is_parked(), "the raiders never came")
	_run("encounters clear")
	assert_eq(_capital().phase, CapitalEncounters.Phase.WAITING)
	assert_lte(main.services.ships.all_ships().size(), built + 30, "their fighters are free for the next")
