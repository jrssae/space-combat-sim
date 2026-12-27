extends TestSteps
## Mines and minefields in the real main scene (M10-T15, Q20, D12.9, AC9's mine clause): a hostile inside a mine's trigger sets
## it off and a friend does not; its blast falls off with the gap to each hull's nearest hit volume (T09's curve); a chain goes
## off through the blasts, a ship's death blast sets off the mines it reaches; a capital touches a mine with its hull and not its
## sphere; the battle's layers send energy mines at a hostile capital (interceptors shoot them down, one that arrives goes off
## on it) and drop guided mines astern; the radar shows an enemy's mine only inside 1 km; scenario and mission data lay fields;
## the console lists, lays and clears them. The 1-vs-6-thread identity is `test_mine_field_threads`.

const CRUISER: StringName = &"capital_test_cruiser"
const OMEGA: StringName = &"ea_omega"
const EA: StringName = Factions.EARTH_ALLIANCE
## The layers' side in the capital tests: the G'Quan's, at war with the Earth Alliance.
const LAYER_SIDE: StringName = &"drakh"

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # its capitals are alone here: their hangars stay empty (M10-T17)


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true  # the player sits near the test mines
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	main.ally_pool_size = 8
	add_child_autofree(main)
	await _ticks(2)
	BlastResolver.reset_stats()


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	Factions.reset()


func _spawn(kind: String, distance_m: float) -> Combatant:
	var type: StringName = ShipPool.DEFAULT_TYPE if kind == "raider" else ShipPool.ALLY_TYPE
	var before: Array[Combatant] = main.ships.alive(type).duplicate()
	assert_true(DebugConsole.registry.execute("spawn %s idle %s" % [kind, distance_m])[0].ok)
	for c: Combatant in main.ships.alive(type):
		if not before.has(c):
			return c
	return null


func _place(c: Combatant, at: Vector3) -> void:
	c.ship.global_transform = Transform3D(main.ship.global_basis, at)
	c.ship.linear_velocity = main.world.rest_velocity()
	c.ship.angular_velocity = Vector3.ZERO


# A point `ahead_m` along the player's nose.
func _ahead(ahead_m: float) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * ahead_m


func _field(rows: Array[Dictionary], at: Vector3 = Vector3.ZERO) -> MineField:
	var field: MineField = MineField.spawn_in(main.world, main.world.to_universe(at), true)
	assert_gt(field.build(rows), 0, "the mines are laid")
	return field


static func _row(at: Vector3, faction: StringName = EA, kind: StringName = &"mine_prox") -> Dictionary:
	return {"offset": at, "faction": faction, "kind": kind}


static func _gap(c: Combatant, at: Vector3) -> float:
	var local: Vector3 = c.ship.global_transform.affine_inverse() * at
	var best: float = INF
	for shape: HitShape in c.damageable.shapes:
		best = minf(best, shape.nearest_point(local).distance_to(local))
	return best


static func _blast_hits(damageable: Damageable) -> Array[HitInfo]:
	return BlastHits.of(damageable)  # the native batch's summaries (M10-T76)


func _sync() -> void:
	SimCore.for_tree(get_tree()).sync_now()


func test_a_hostile_inside_the_trigger_sets_a_mine_off_a_friend_does_not_and_the_blast_falls_off() -> void:
	var raider: Combatant = _spawn("raider", 900.0)
	var friend: Combatant = _spawn("ally", 950.0)
	var centre: Vector3 = _ahead(600.0)
	var side: Vector3 = main.ship.global_basis.x
	var field: MineField = _field([_row(centre)])
	raider.damageable.hull.max_hp = 1.0e6  # tough enough to live through the blast, so its death blast is not in the count
	raider.damageable.hull.hp = 1.0e6
	friend.damageable.hull.max_hp = 1.0e6
	friend.damageable.hull.hp = 1.0e6
	_place(friend, centre + side * 35.0)
	_place(raider, centre + side * 400.0)
	await _ticks(2 * MineKinds.CHECK_TICKS)
	assert_eq(field.alive_count(), 1, "a friend inside the trigger sets nothing off")
	_place(friend, centre + side * 35.0)
	_place(raider, centre - side * 45.0)
	_sync()
	var raider_hits: Array[HitInfo] = _blast_hits(raider.damageable)
	var friend_hits: Array[HitInfo] = _blast_hits(friend.damageable)
	var raider_gap: float = _gap(raider, centre)
	var friend_gap: float = _gap(friend, centre)
	await _ticks(MineKinds.CHECK_TICKS + 1)
	assert_eq(field.alive_count(), 0, "a hostile within 60 m of its surface set it off")
	assert_eq(field.by_trigger, 1, "by its trigger")
	var spec: BlastSpec = MineKinds.blast(MineKinds.PROX)
	assert_eq(raider_hits.size(), 1)
	assert_eq(friend_hits.size(), 1, "the blast hurts friend and foe alike")
	assert_almost_eq(raider_hits[0].damage, spec.damage_at(raider_gap), 0.5, "by the falloff to its nearest hit volume")
	assert_almost_eq(friend_hits[0].damage, spec.damage_at(friend_gap), 0.5)
	assert_gt(friend_hits[0].damage, raider_hits[0].damage, "the nearer takes more")
	assert_eq(BlastResolver.last_source, &"mine_prox", "the table's row")


func test_a_chain_goes_off_through_the_blasts_and_a_ships_death_sets_off_the_mine_it_reaches() -> void:
	var centre: Vector3 = _ahead(600.0)
	var x := Vector3.RIGHT
	var field: MineField = _field([_row(centre), _row(centre + x * 100.0), _row(centre + x * 200.0), _row(centre + x * 450.0)])
	assert_true(field.strike(0), "a shot hits the first")
	await _ticks(2)
	assert_eq([field.is_alive(0), field.is_alive(1), field.is_alive(2), field.is_alive(3)], [false, false, false, true],
			"100 m apart is inside the 120 m blast: the first three, not the one 250 m on")
	assert_eq([field.by_shot, field.by_blast], [1, 2])
	var raider: Combatant = _spawn("raider", 900.0)
	var lone: Vector3 = _ahead(1500.0)
	var second: MineField = _field([_row(lone, Factions.RAIDERS)])  # its own side's: only the blast sets it off
	_place(raider, lone + Vector3.UP * 50.0)
	await _ticks(1)
	_place(raider, lone + Vector3.UP * 50.0)
	_sync()
	assert_true(raider.damageable.kill())
	await _ticks(2)
	assert_eq(second.alive_count(), 0, "the raider's death blast (80 m) reached the mine's body")
	assert_eq(second.by_blast, 1)


func test_a_capital_touches_a_mine_with_its_hull_not_its_sphere() -> void:
	var cap: CapitalShip = CapitalShip.create(CRUISER, EA, "TEST CRUISER", main.world.rest_velocity())
	assert_not_null(cap, "the test cruiser is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	var at: Vector3 = _ahead(3000.0)
	main.world.spawn(cap, main.world.to_universe(at), main.ship.global_basis)
	cap.set_course(-main.ship.global_basis.z, main.world.rest_velocity())
	await _ticks(2)
	_sync()
	var core: ScsSimCore = SimCore.for_tree(get_tree()).core
	# The hull's nearest point to a spot far off its flank, and mines 2 m and 100 m out from it along the same line.
	var probe: Vector3 = at + main.ship.global_basis.x * 90.0
	var found: Array = core.blast_reach(probe, 400.0)
	var ids: PackedInt64Array = found[0]
	assert_gt(ids.size(), 0, "the cruiser is in the core's rows")
	var nearest: Vector3 = (found[3] as PackedVector3Array)[0]
	var out: Vector3 = (probe - nearest).normalized()
	var field: MineField = _field([_row(nearest + out * 2.0), _row(nearest + out * 150.0)])
	await _ticks(MineKinds.CHECK_TICKS + 1)
	assert_false(field.is_alive(0), "2 m off its flank: the hull touches the body")
	assert_eq(field.by_touch, 1)
	assert_true(field.is_alive(1), "150 m off: inside its sphere, clear of its hull and of the first blast")


func _cruiser_and_omega(apart_m: float, interceptors_held: bool) -> Array[CapitalShip]:
	var rest: Vector3 = main.world.rest_velocity()
	Factions.table().set_relation(LAYER_SIDE, EA, Factions.Relation.HOSTILE)  # a side at war with the Omega's, not a renegade (Q55)
	var cruiser: CapitalShip = CapitalShip.create(CRUISER, LAYER_SIDE, "LAYER", rest)
	var omega: CapitalShip = CapitalShip.create(OMEGA, EA, "TARGET", rest)
	assert_not_null(cruiser, "the test cruiser is generated")
	assert_not_null(omega, "the Omega is generated")
	# The Omega near the player, the cruiser `apart_m` off its right flank (its batteries cover the hemispheres to its sides), its
	# bow, where the launcher is, turned toward the Omega.
	var basis: Basis = main.ship.global_basis
	var turned: Basis = basis.rotated(basis.y, 0.5 * PI)
	var at: Vector3 = _ahead(300.0) + basis.x * 600.0
	main.world.spawn(omega, main.world.to_universe(at), basis)
	main.world.spawn(cruiser, main.world.to_universe(at + basis.x * apart_m), turned)
	omega.set_course(-basis.z, rest)
	cruiser.set_course(-turned.z, rest)
	for cap: CapitalShip in [cruiser, omega]:
		CapitalBeams.of(main.world).hold(cap, true)
		CapitalGuns.of(main.world).hold(cap, true)
		cap.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold_interceptors(cruiser, true)
	CapitalGuns.of(main.world).hold_interceptors(omega, interceptors_held)
	var out: Array[CapitalShip] = [cruiser, omega]
	return out


# A mine dropper in the cruiser's stern, as the G'Quan's (the layers' own numbers).
func _dropper(cruiser: CapitalShip) -> MineField:
	var field: MineField = MineField.battle(main.world)
	assert_gte(field.add_layer(cruiser.get_instance_id(), Vector3(0.0, 0.0, 120.0), Vector3(0.0, 0.0, 1.0), MineKinds.ENERGY,
			MineKinds.laying(MineKinds.ENERGY)), 0, "the layer is taken")
	return field


## A warship that chases the layer: the mine stays behind, slowly, in its way, arms and goes off on it, and nothing was launched.
func test_an_energy_mine_dropped_before_a_chasing_capital_lies_in_its_way_and_goes_off_on_it() -> void:
	var ships: Array[CapitalShip] = _cruiser_and_omega(3000.0, false)
	var cruiser: CapitalShip = ships[0]
	var omega: CapitalShip = ships[1]
	var astern: Vector3 = cruiser.global_basis.z
	omega.global_transform = Transform3D(Basis.looking_at(-astern), cruiser.global_position + astern * 3000.0)
	var rest: Vector3 = main.world.rest_velocity()
	for cap: CapitalShip in ships:
		var speed: float = 60.0 if cap == cruiser else 100.0
		cap.linear_velocity = rest - astern * speed
		cap.set_course(-astern, rest - astern * speed)
	var omega_hits: Array[HitInfo] = _blast_hits(omega.damageable)
	var field: MineField = _dropper(cruiser)
	await _fly(3.0, func() -> bool: return field.mines_laid > 0)
	assert_eq(field.mines_laid, 1, "dropped at once")
	var info: Array = field.rows.info(0)
	assert_eq(info[2], 0, "not armed yet, and not under way")
	var away: Vector3 = (info[5] as Vector3) - (cruiser.linear_velocity - rest)
	assert_almost_eq(away.dot(astern), 20.0, 2.0, "it falls behind at 20 m/s: %s" % away)
	var flew: Array[bool] = [false]
	await _fly(60.0, func() -> bool:
		omega.linear_velocity = rest - astern * 100.0  # straight on: left alone it passes its quarry at a distance
		var now: Array = field.rows.info(0)
		flew[0] = flew[0] or (not now.is_empty() and int(now[2]) == 2)
		return field.total_set_off() > 0)
	assert_false(flew[0], "it never flew")
	assert_eq([field.by_trigger, field.shot_down_count], [1, 0], "it went off on the Omega")
	assert_gt(omega_hits.size(), 0, "its blast reached it")


func test_a_guided_layer_drops_mines_astern_while_a_hostile_is_on_its_tail_and_stops_at_its_cap() -> void:
	var rest: Vector3 = main.world.rest_velocity()
	Factions.table().set_relation(LAYER_SIDE, Factions.RAIDERS, Factions.Relation.HOSTILE)
	var cruiser: CapitalShip = CapitalShip.create(CRUISER, LAYER_SIDE, "DROPPER", rest)
	var basis: Basis = main.ship.global_basis
	main.world.spawn(cruiser, main.world.to_universe(_ahead(300.0)), basis)
	cruiser.set_course(-basis.z, rest)
	CapitalBeams.of(main.world).hold(cruiser, true)
	CapitalGuns.of(main.world).hold(cruiser, true)
	cruiser.damageable.invulnerable = true
	var raider: Combatant = _spawn("raider", 900.0)
	await _ticks(1)
	var field: MineField = MineField.battle(main.world)
	var numbers: PackedFloat64Array = MineKinds.laying(MineKinds.GUIDED)
	assert_gte(field.add_layer(cruiser.get_instance_id(), Vector3(0.0, 0.0, 120.0), Vector3(0.0, 0.0, 1.0), MineKinds.GUIDED, numbers), 0)
	_place(raider, cruiser.global_position + basis.z * 1500.0)  # on its tail
	_sync()
	await _ticks(60)
	assert_eq(field.mines_laid, 4, "four in the first drop")
	for slot: int in field.capacity:
		if field.is_alive(slot):
			var info: Array = field.rows.info(slot)
			assert_eq(info[3], cruiser.get_instance_id(), "each is the cruiser's")
			assert_eq(info[2], 0, "dormant")
	var before: int = field.mines_laid
	await _ticks(60)
	assert_eq(field.mines_laid, before, "no second drop inside its 30 s cycle")


## An AI ship's mines too are live only once its hull has been one and a half blasts away, their time being over long before.
func test_an_ai_ships_mines_go_live_only_clear_of_its_hull() -> void:
	var rest: Vector3 = main.world.rest_velocity()
	Factions.table().set_relation(LAYER_SIDE, Factions.RAIDERS, Factions.Relation.HOSTILE)
	var cruiser: CapitalShip = CapitalShip.create(CRUISER, LAYER_SIDE, "DROPPER", rest)
	main.world.spawn(cruiser, main.world.to_universe(_ahead(5000.0)), main.ship.global_basis)  # the player far from its mines
	cruiser.set_course(-main.ship.global_basis.z, rest)
	CapitalBeams.of(main.world).hold(cruiser, true)
	CapitalGuns.of(main.world).hold(cruiser, true)
	cruiser.damageable.invulnerable = true
	_place(_spawn("raider", 900.0), cruiser.global_position + main.ship.global_basis.z * 2500.0)
	var field: MineField = MineField.battle(main.world)
	var numbers: PackedFloat64Array = MineKinds.numbers(MineKinds.GUIDED)
	numbers[3] = 0.1  # their dormancy
	field.rows.set_spec(MineKinds.GUIDED, numbers)
	field.add_layer(cruiser.get_instance_id(), Vector3(0.0, 0.0, 120.0), Vector3(0.0, 0.0, 1.0), MineKinds.GUIDED, MineKinds.laying(MineKinds.GUIDED))
	var live_at: Dictionary[int, float] = {}
	for _i: int in 600:
		await _ticks(1)
		for slot: int in 4:
			var info: Array = field.rows.info(slot)
			if info.is_empty() or live_at.has(slot):
				continue
			if bool(info[7]):
				live_at[slot] = _hull_gap(cruiser, field.to_global(info[4]))
		if live_at.size() == 4:
			break
	assert_eq(live_at.size(), 4, "each in its turn")
	for slot: int in live_at:
		assert_between(live_at[slot], 89.0, 92.0, "mine %d went live this far from the hull" % slot)


static func _hull_gap(ship: CapitalShip, at: Vector3) -> float:
	var local: Vector3 = ship.global_transform.affine_inverse() * at
	var best: float = INF
	for shape: HitShape in ship.damageable.shapes:
		best = minf(best, shape.nearest_point(local).distance_to(local))
	return best


func test_the_radar_shows_an_enemys_mine_only_inside_a_kilometre_and_its_own_always() -> void:
	var raiders: StringName = Factions.RAIDERS
	var near: Vector3 = _ahead(800.0)
	var far: Vector3 = _ahead(1500.0)
	var own: Vector3 = _ahead(3500.0)
	var field: MineField = _field([_row(near, raiders), _row(far, raiders), _row(own, EA)])
	var contacts: RadarContacts = RadarContacts.gather(get_tree(), main.ship, 5000.0)
	var mine_dots: Array[int] = []
	for k: int in contacts.size():
		if contacts.ids[k] < MineField.RADAR_ID_BASE + MineField.ID_STRIDE:
			mine_dots.append(k)
	assert_eq(mine_dots.size(), 2, "the enemy's near mine and our own far one; not the enemy's at 1.5 km")
	var places: Array[Vector3] = []
	for k: int in mine_dots:
		places.append(contacts.positions[k])
	assert_true(places.any(func(p: Vector3) -> bool: return p.distance_to(near) < 0.5), "the near enemy mine")
	assert_true(places.any(func(p: Vector3) -> bool: return p.distance_to(own) < 0.5), "our own, far")
	assert_eq(field.alive_count(), 3)


func test_scenario_data_and_a_mission_lay_minefields() -> void:
	var data: Dictionary = {"scenario_id": "t", "system_id": "local", "player": {"position": [0, 0, 0], "forward": [0, 0, -1]},
			"props": [], "minefields": [{"id": "gate", "faction": "raiders", "pattern": "sphere", "radius_m": 300, "count": 25,
			"seed": 3, "centre": [0, 0, -5000]}]}
	var parsed: Dictionary = ScenarioLoader.from_data(data, "case")
	assert_true(parsed["ok"], parsed["error"])
	var list: Array = parsed["minefields"]
	assert_eq(list.size(), 1)
	assert_eq(MineFieldPlan.place(list[0]["entry"]).rows.size(), 25)
	data["minefields"][0]["pattern"] = "cone"
	assert_string_contains(ScenarioLoader.from_data(data, "case")["error"], "minefields[0]")
	data["minefields"][0] = {"id": "x", "faction": "no_such_side", "pattern": "sphere", "radius_m": 3, "count": 1, "centre": [0, 0, 0]}
	assert_string_contains(ScenarioLoader.from_data(data, "case")["error"], "faction")
	var before: int = MineField.fields.size()
	var stage := MissionStage.new()
	stage.setup(main.services, null)
	assert_eq(stage.lay_minefield({"faction": "raiders", "pattern": "box", "size": [200, 200, 200], "count": 10, "seed": 1,
			"anchor": "player", "at": [0, 0, -2000]}), "")
	assert_eq(MineField.fields.size(), before + 1, "a mission's field is in play")
	assert_ne(stage.lay_minefield({"faction": "raiders", "pattern": "cone"}), "", "a field with a problem is refused")
	assert_string_contains(stage.lay_minefield({"faction": "raiders", "count": 1, "size": [1, 1, 1], "zzz": 1}),
			"unknown key 'zzz' (allowed: ", "a stray key is refused")
	stage.teardown()


func test_the_console_lists_lays_and_clears_the_fields() -> void:
	assert_true(_exec("mines list").ok)
	var result: ConsoleResult = _exec("mines spawn 1200 mine_prox 30")
	assert_true(result.ok, result.text())
	assert_eq(MineField.total_in_play(), 30)
	assert_string_contains(_exec("mines list").text(), "placed")
	assert_eq(int(DebugConsole.registry.read("mines.in_play").get("value")), 30)
	assert_true(_exec("mines clear").ok)
	assert_eq(MineField.total_in_play(), 0)
	assert_false(_exec("mines spawn 100 mine_spiky 3").ok, "an unknown kind")


# Flies `seconds` of sim time sped up (`done` ends it early).
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var rate: int = Engine.physics_ticks_per_second
	var scale: float = Engine.time_scale
	var steps: int = Engine.max_physics_steps_per_frame
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = maxi(steps, 4)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = rate
	Engine.time_scale = scale
	Engine.max_physics_steps_per_frame = steps



func test_a_full_battle_field_gives_up_its_oldest_mine_nobody_is_near_without_a_blast() -> void:
	var rest: Vector3 = main.world.rest_velocity()
	Factions.table().set_relation(LAYER_SIDE, Factions.RAIDERS, Factions.Relation.HOSTILE)
	var cruiser: CapitalShip = CapitalShip.create(CRUISER, LAYER_SIDE, "DROPPER", rest)
	var basis: Basis = main.ship.global_basis
	main.world.spawn(cruiser, main.world.to_universe(_ahead(300.0)), basis)
	cruiser.set_course(-basis.z, rest)
	CapitalBeams.of(main.world).hold(cruiser, true)
	CapitalGuns.of(main.world).hold(cruiser, true)
	cruiser.damageable.invulnerable = true
	var raider: Combatant = _spawn("raider", 900.0)
	await _ticks(1)
	var field: MineField = MineField.spawn_in(main.world, main.world.to_universe(Vector3.ZERO), false)
	field.build_battle(6)
	for k: int in 6:
		assert_gte(field.lay(&"mine_guided", LAYER_SIDE, _ahead(30000.0 + 500.0 * float(k)), rest), 0)
	assert_eq(field.alive_count(), 6, "full")
	field.add_layer(cruiser.get_instance_id(), Vector3(0.0, 0.0, 120.0), Vector3(0.0, 0.0, 1.0), MineKinds.GUIDED, MineKinds.laying(MineKinds.GUIDED))
	_place(raider, cruiser.global_position + basis.z * 1500.0)  # on its tail
	_sync()
	await _ticks(60)
	var its: int = range(6).filter(func(i: int) -> bool:
		return field.is_alive(i) and int((field.rows.info(i) as Array)[3]) == cruiser.get_instance_id()).size()
	assert_eq(its, 4, "a full drop, though the field was full")
	assert_eq([field.alive_count(), field.went_out_count, field.total_set_off()], [6, 4, 0], "four went out, none with a blast")
