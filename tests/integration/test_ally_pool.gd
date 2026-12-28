extends TestSteps
## Allied ships from the pool (M3-T08, AC7, architecture §15.6, §16 D35): a `starfury_ally` is built once with its catalog faction,
## draws the Starfury's textured hull, flies the Starfury `ShipSpec` numbers (the M1 AC5 formula for a straight burn) and is named
## per acquire. The `raiders` and `allies` providers and `spawn ally` work on the console. The inner class runs the real main scene: allies in the
## sandbox do not count as raiders, are not cleared by the waves, and make no kills.

const ALLY: StringName = ShipPool.ALLY_TYPE
const RAIDER: StringName = ShipPool.DEFAULT_TYPE
const ALLY_COUNT: int = 3
const STARFURY_SPEC_PATH: String = "res://assets/ships/starfury_aurora.tres"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)"
const DT: float = 1.0 / 60.0

var world: WorldFrame
var projectiles: Node3D
var pool: ShipPool
var player: Combatant
var starfury: ShipSpec


func before_each() -> void:
	starfury = load(STARFURY_SPEC_PATH) as ShipSpec
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	pool = ShipPool.new()
	pool.name = "Ships"
	world.add_child(pool)
	pool.world = world
	pool.projectiles = projectiles
	player = ShipAssembly.build(starfury, world, projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "PLAYER",
		ShipAssembly.OPT_CONSOLE_OWNER: true,
	})
	world.spawn(player.ship, world.to_universe(Vector3.ZERO))
	pool.player = player.ship
	assert_eq(pool.prepare(ALLY, ALLY_COUNT), ALLY_COUNT)
	assert_eq(pool.prepare(RAIDER, 1), 1)


func _ally_at(z: float, ally_name: String = "ALPHA 2") -> Combatant:
	return pool.acquire(ally_name, UniversePos.new(0.0, 0.0, z), Basis.IDENTITY, Vector3.ZERO, null, ALLY)


# --- the pool ----------------------------------------------------------------------------------------------------


func test_allies_are_built_parked_with_the_catalog_faction() -> void:
	assert_eq(pool.pool_size(ALLY), ALLY_COUNT)
	assert_eq(pool.pool_size(RAIDER), 1)
	assert_eq(pool.pool_size(), ALLY_COUNT + 1, "no type is every ship")
	assert_eq(pool.free_count(ALLY), ALLY_COUNT)
	for combatant: Combatant in pool.all_ships():
		var type: StringName = pool.type_of(combatant)
		assert_eq(combatant.faction, ShipCatalog.faction_for(type), "%s flies its catalog faction" % type)
		assert_eq(combatant.targetable.faction, combatant.faction)
		assert_eq(combatant.damageable.faction, combatant.faction)
		assert_false(combatant.ship.visible)
		assert_eq(combatant.ship.process_mode, Node.PROCESS_MODE_DISABLED)
		assert_false(combatant.targetable.is_active(), "parked: not targetable")
		assert_false(combatant.damageable.is_active(), "parked: not hittable")
		assert_not_null(combatant.driver, "a pooled ship has a driver")
		assert_true(combatant.ship.force_assist, "AI ships fly with assist always on")
	assert_eq(pool.type_of(pool.all_ships()[0]), ALLY)
	assert_eq(pool.all_ships()[0].faction, Factions.EARTH_ALLIANCE)
	assert_eq(pool.all_ships()[ALLY_COUNT].faction, Factions.RAIDERS)


func test_an_ally_draws_the_starfurys_textured_hull_without_a_cockpit_interior() -> void:
	var ally: Ship = pool.all_ships()[0].ship
	assert_not_null(ally.hull_mesh(), "the textured hull loaded (%s)" % GEN_ASSETS_HINT)
	assert_same(ally.hull_mesh(), player.ship.hull_mesh(), "one shared mesh, so every Starfury instances")
	assert_same(ally.hull.mesh, ally.hull_mesh())
	assert_null(ally.cockpit_interior, "no first-person interior for an ally (built lean, M4-T11)")
	assert_not_null(player.ship.cockpit_interior.mesh)


func test_an_ally_has_the_starfurys_body_hardpoints_and_guns() -> void:
	var ally: Ship = pool.all_ships()[0].ship
	assert_eq(ally.mass, starfury.mass)
	assert_eq(ally.inertia, starfury.inertia)
	assert_eq(ally.get_layout().pod_names, player.ship.get_layout().pod_names)
	assert_eq(ally.get_layout().nozzle_count(), player.ship.get_layout().nozzle_count())
	assert_eq(ally.get_muzzle_transforms().size(), player.ship.get_muzzles().size())  # the lean ally has no marker nodes (M4-T35)
	assert_eq(pool.all_ships()[0].cannon.weapon, player.cannon.weapon, "the Starfury's pulse cannon")
	assert_eq(pool.all_ships()[0].damageable.hull.max_hp, starfury.hull_max)
	assert_false(pool.all_ships()[0].damageable.respects_god_mode, "god mode protects the player only")


func test_acquire_takes_a_ship_of_the_asked_type_and_names_it_per_acquire() -> void:
	var ally: Combatant = _ally_at(-200.0, "ALPHA 2")
	assert_not_null(ally)
	assert_eq(pool.type_of(ally), ALLY)
	assert_eq(ally.display_name, "ALPHA 2")
	assert_eq(ally.targetable.display_name, "ALPHA 2")
	assert_eq(ally.faction, Factions.EARTH_ALLIANCE)
	assert_true(ally.targetable.is_active())
	assert_eq(pool.free_count(ALLY), ALLY_COUNT - 1)
	assert_eq(pool.free_count(RAIDER), 1, "the raider pool is untouched")
	var raider: Combatant = pool.acquire("RAIDER 1", UniversePos.new(50.0, 0.0, -200.0))
	assert_eq(pool.type_of(raider), RAIDER, "the default type is still the raider")
	assert_eq(raider.faction, Factions.RAIDERS)
	pool.release(ally)
	assert_eq(ally.targetable.display_name, "", "a parked ship loses its callsign")
	var again: Combatant = pool.acquire("ALPHA 3", UniversePos.new(0.0, 0.0, -250.0), Basis.IDENTITY, Vector3.ZERO, null, ALLY)
	assert_eq(again.display_name, "ALPHA 3", "named afresh each time")


func test_acquire_gives_each_type_its_own_transponder_back() -> void:
	var saturn: StringName = &"saturn_4_transport"
	assert_eq(pool.prepare(saturn, 1), 1)
	var civilian: Combatant = pool.acquire("SATURN", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, saturn)
	assert_eq(civilian.targetable.broadcast_range_m, ShipPool.CIVILIAN_BROADCAST_RANGE_M)
	civilian.targetable.broadcast_range_m = 0.0  # what a station traffic cycle does as it lets a ship go
	pool.release(civilian)
	var again: Combatant = pool.acquire("SATURN", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, saturn)
	assert_eq(again, civilian, "the one hull comes back")
	assert_eq(again.targetable.broadcast_range_m, ShipPool.CIVILIAN_BROADCAST_RANGE_M, "a silenced civilian is heard again")
	var ally: Combatant = _ally_at(300.0)
	ally.targetable.broadcast_range_m = 0.0
	pool.release(ally)
	assert_eq(_ally_at(300.0).targetable.broadcast_range_m, ShipPool.ALLY_BROADCAST_RANGE_M)
	var raider: Combatant = pool.acquire("RAIDER 1", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, RAIDER)
	assert_eq(raider.targetable.broadcast_range_m, 0.0, "raiders stay silent")


func test_a_renegade_starfury_has_its_marks_and_a_loyal_ones_engines() -> void:
	assert_eq(pool.prepare(ShipPool.RENEGADE_TYPE, 1), 1)
	var renegade: Combatant = pool.acquire("RENEGADE 1", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, ShipPool.RENEGADE_TYPE)
	var ally: Combatant = _ally_at(600.0)
	assert_eq(renegade.faction, &"renegades")
	assert_eq(renegade.thrusters.glow_color, ally.thrusters.glow_color, "hard to tell from a loyal one: no red engines")
	assert_eq(renegade.ship.livery.marker, "renegades")
	assert_eq(ally.thrusters.glow_color, ally.ship.spec.engine_glow_color)
	assert_eq(ally.ship.livery.marker, "")


func test_a_renegade_passes_for_earth_alliance_until_it_hits_the_player() -> void:
	assert_eq(pool.prepare(ShipPool.RENEGADE_TYPE, 1), 1)
	var renegade: Combatant = pool.acquire("RENEGADE 1", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, ShipPool.RENEGADE_TYPE)
	var ally: Combatant = _ally_at(600.0)
	assert_true(renegade.targetable.is_disguised())
	assert_eq(renegade.targetable.to_target_info().faction, Factions.EARTH_ALLIANCE, "the player's list shows the transponder")
	assert_eq(renegade.targetable.faction_seen_by(&"renegades"), &"renegades", "its own side sees it as it is")
	assert_false(ally.targetable.is_disguised())
	Transponder.note_hit(ally.ship.get_instance_id(), renegade.damageable)  # an ally firing on a renegade is no act of the renegade's
	assert_true(renegade.targetable.is_disguised())
	Transponder.note_hit(renegade.ship.get_instance_id(), ally.damageable)  # a renegade's bolt hits an Earth Alliance ship
	assert_false(renegade.targetable.is_disguised(), "revealed")
	assert_eq(renegade.targetable.to_target_info().faction, &"renegades")
	assert_false(SimCore.is_disguised(renegade.ship.get_instance_id()))
	pool.release(renegade)
	var again: Combatant = pool.acquire("RENEGADE 2", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, ShipPool.RENEGADE_TYPE)
	assert_true(again.targetable.is_disguised(), "a ship from the pool is disguised again")


func test_the_ai_scan_takes_a_disguised_renegade_for_a_friend_until_it_is_revealed() -> void:
	assert_eq(pool.prepare(ShipPool.RENEGADE_TYPE, 1), 1)
	var renegade: Combatant = pool.acquire("RENEGADE 1", UniversePos.new(0.0, 0.0, 300.0), Basis.IDENTITY, Vector3.ZERO, null, ShipPool.RENEGADE_TYPE)
	var ally: Combatant = _ally_at(600.0)
	var sim: SimCore = SimCore.for_tree(get_tree())
	assert_not_null(sim, "the world's core")
	await wait_physics_frames(2)
	var relations: Dictionary = {}
	for step: Array in [["hidden", renegade.faction], ["revealed", renegade.faction]]:
		if step[0] == "revealed":
			renegade.targetable.reveal()
			await wait_physics_frames(2)
		var scan: ContactScan = ContactScan.shared(get_tree())
		for c: Contact in scan.contacts_for(ally.ship.get_instance_id(), ally.ship.global_position, ally.faction):
			if c.id == renegade.targetable.get_instance_id():
				relations[step[0]] = c.relation
		for c: Contact in scan.contacts_for(renegade.ship.get_instance_id(), renegade.ship.global_position, renegade.faction):
			if c.id == ally.targetable.get_instance_id():
				relations["renegade sees ally " + step[0]] = c.relation
	assert_eq(relations.get("hidden"), Factions.Relation.FRIENDLY, "the Earth Alliance ship takes it for one of its own")
	assert_eq(relations.get("revealed"), Factions.Relation.HOSTILE)
	assert_eq(relations.get("renegade sees ally hidden"), Factions.Relation.HOSTILE, "the renegade is never fooled")
	assert_eq(relations.get("renegade sees ally revealed"), Factions.Relation.HOSTILE)


func test_alive_is_per_type() -> void:
	var a: Combatant = _ally_at(-200.0)
	var b: Combatant = _ally_at(-300.0, "ALPHA 3")
	var r: Combatant = pool.acquire("RAIDER 1", UniversePos.new(100.0, 0.0, -200.0))
	assert_eq(pool.alive().size(), 3)
	assert_eq(pool.alive(ALLY), [a, b])
	assert_eq(pool.alive(RAIDER), [r])
	assert_eq(pool.alive(&"battleship"), [])
	pool.release(a)
	assert_eq(pool.alive(ALLY), [b])


func test_next_name_takes_the_callsign_prefix_from_the_caller() -> void:
	assert_eq(pool.next_name(), "RAIDER 1", "raiders by default")
	assert_eq(pool.next_name("ALPHA", ShipPool.ALLY_FIRST_NUMBER), "ALPHA 2", "ALPHA 1 is the player")
	var a: Combatant = _ally_at(-200.0, pool.next_name("ALPHA", 2))
	var b: Combatant = _ally_at(-300.0, pool.next_name("ALPHA", 2))
	assert_eq([a.display_name, b.display_name], ["ALPHA 2", "ALPHA 3"])
	pool.release(a)
	assert_eq(pool.next_name("ALPHA", 2), "ALPHA 2", "the lowest free number again")
	assert_eq(pool.next_name(), "RAIDER 1", "the raiders' numbers are their own")


func test_an_empty_ally_pool_returns_null_with_one_warning_and_leaves_the_raiders_alone() -> void:
	for i: int in ALLY_COUNT:
		assert_not_null(_ally_at(-200.0 - 60.0 * float(i), "ALPHA %d" % (i + 2)))
	assert_null(_ally_at(-500.0, "ALPHA 9"))
	assert_push_warning_count(1)
	assert_eq(pool.free_count(RAIDER), 1)


func test_an_ally_is_a_friend_to_the_players_targeting() -> void:
	var ally: Combatant = _ally_at(-300.0)
	player.ship.targeting.refresh()
	assert_true(player.ship.targeting.select_by_name("ALPHA 2"), "selectable by name")
	assert_false(Factions.is_hostile(player.faction, ally.faction))
	player.ship.targeting.clear_selection()
	assert_false(player.ship.targeting.select_nearest_hostile(), "the nearest hostile does not pick a wingman")


func test_a_missing_asset_warns_and_draws_no_hull() -> void:
	var ghost_spec: ShipSpec = ShipCatalog.spec_for(ALLY).duplicate() as ShipSpec
	ghost_spec.asset_id = "no_such_ship"
	var ghost: Ship = Ship.create(ghost_spec, world)
	world.spawn(ghost, world.to_universe(Vector3(0.0, 300.0, 0.0)))
	assert_null(ghost.hull.mesh)
	# The hardpoints and the textured mesh are each missing: two problems, two messages.
	assert_push_warning_count(2)


# --- flying: the M1 AC5 straight-line formula ----------------------------------------------------------------------


func test_both_mains_accelerate_an_ally_straight_at_the_starfury_formula_rate() -> void:
	var ally: Combatant = _ally_at(-1000.0)
	var layout: ThrusterLayout = ally.ship.get_layout()
	assert_true(layout.valid, "valid thruster layout (%s)" % GEN_ASSETS_HINT)
	var mains: int = layout.nozzles_in_group(ThrusterLayout.Group.R_MAIN).size() + layout.nozzles_in_group(ThrusterLayout.Group.L_MAIN).size()
	assert_eq(mains, 4, "four pod main nozzles, as the Starfury's")
	var burn: int = roundi(2.0 * float(Engine.physics_ticks_per_second))
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	# The expected rate comes from the Starfury's spec, not the ally's: the ally must fly those numbers.
	var expected: float = 0.5 * float(mains) * starfury.pod_main_thrust / starfury.mass * float(burn) * dt
	await get_tree().physics_frame
	var cmd := FlightCommand.new()
	cmd.main_left = 0.5
	cmd.main_right = 0.5
	ally.ship.set_flight_command(cmd)
	var max_w: float = 0.0
	for i: int in burn:
		await get_tree().physics_frame
		ally.ship.set_flight_command(cmd)  # no brain: hold the command
		max_w = maxf(max_w, ally.ship.angular_velocity.length())
	var speed: float = ally.ship.linear_velocity.length()
	gut.p("ally: speed after 2 s %.4f m/s, expected %.4f (%.3f %%), max |w| %s rad/s" % [speed, expected, 100.0 * (speed - expected) / expected, str(max_w)])
	assert_almost_eq(speed, expected, 0.01 * expected, "speed = 0.5 * 4 * T / m * 2 s within 1 %")
	assert_lt(max_w, 1e-3, "|w| < 1e-3 rad/s while burning")
	assert_almost_eq(ally.ship.forward().dot(ally.ship.linear_velocity.normalized()), 1.0, 1e-6, "straight ahead")


# --- console -----------------------------------------------------------------------------------------------------


func test_the_allies_provider_and_spawn_ally() -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	assert_eq(registry.format_path("allies.pool_size"), "allies.pool_size = 3")
	assert_eq(registry.format_path("allies.free"), "allies.free = 3")
	assert_eq(registry.format_path("raiders.pool_size"), "raiders.pool_size = 1", "the raiders provider counts raiders only")
	assert_true(_console("spawn ally idle 60").ok)
	assert_eq(registry.format_path("allies.alive"), "allies.alive = 1")
	assert_eq(registry.format_path("raiders.alive"), "raiders.alive = 0")
	var ally: Combatant = pool.alive(ALLY)[0]
	assert_eq(ally.display_name, "ALPHA 2", "the player is ALPHA 1")
	assert_almost_eq(ally.ship.global_position, Vector3(0.0, 0.0, -60.0), Vector3.ONE * 1e-3, "ahead of the player")
	assert_almost_eq(-ally.ship.global_basis.z, Vector3(0.0, 0.0, 1.0), Vector3.ONE * 1e-4, "nose toward the player")
	assert_true(ally.driver.brain is IdleBrain)
	assert_string_contains(registry.format_path("allies.list"), "ALPHA 2")
	assert_true(_console("spawn ally 80 30 10").ok, "the behaviour word is optional")
	assert_eq(pool.alive(ALLY)[1].display_name, "ALPHA 3")


func test_spawn_ally_ai_flies_the_ally_profile() -> void:
	assert_true(_console("spawn ally ai 900").ok)
	var ally: Combatant = pool.alive(ALLY)[0]
	assert_true(ally.driver.brain is AiPilot)
	assert_eq((ally.driver.brain as AiPilot).base_profile.resource_path, AiProfile.PATHS[&"ally_starfury"])
	pool.release(ally)
	assert_true(_console("spawn raider ai 900").ok)
	assert_eq((pool.alive(RAIDER)[0].driver.brain as AiPilot).base_profile.resource_path, AiProfile.PATHS[&"raider"], "raiders keep theirs")


func test_spawn_ally_rejects_nonsense_and_other_behaviours() -> void:
	assert_false(_console("spawn ally banana").ok)
	for word: String in ["attack", "patrol", "aggro"]:
		var refused: ConsoleResult = _console("spawn ally %s 500" % word)
		assert_false(refused.ok, word)
		assert_string_contains(refused.error, "an ally takes idle or ai, not %s" % word)
	assert_false(_console("spawn ally idle 100 0 0 7").ok)
	assert_false(_console("spawn ally idle soon").ok)
	assert_eq(pool.alive().size(), 0)


func test_spawn_ally_with_an_empty_pool_fails_politely() -> void:
	for i: int in ALLY_COUNT:
		assert_true(_console("spawn ally idle %d" % (60 + 40 * i)).ok)
	assert_false(_console("spawn ally idle 300").ok)
	assert_push_warning_count(1)


func test_despawn_returns_allies_too() -> void:
	_console("spawn ally idle 60")
	_console("spawn raider idle 120")
	player.ship.targeting.refresh()
	assert_true(player.ship.targeting.select_by_name("ALPHA 2"))
	assert_true(_console("despawn target").ok, "any pooled ship")
	assert_eq(pool.alive(ALLY).size(), 0)
	assert_eq(pool.alive(RAIDER).size(), 1)
	_console("spawn ally idle 60")
	assert_eq(pool.alive().size(), 2)
	assert_true(_console("despawn all").ok)
	assert_eq(pool.alive().size(), 0)
	assert_eq(pool.free_count(), pool.pool_size())


func test_the_selected_brain_is_per_provider() -> void:
	_console("spawn ally ai 900")
	_console("spawn raider ai 900")
	for i: int in 3:  # their first think
		await get_tree().physics_frame
	var registry: ConsoleRegistry = DebugConsole.registry
	player.ship.targeting.refresh()
	assert_true(_console("set targeting.selected \"ALPHA 2\"").ok)
	assert_string_contains(registry.format_path("allies.selected_brain"), "behaviour: ")
	assert_eq(registry.format_path("raiders.selected_brain"), "raiders.selected_brain = none", "the selected ship is not a raider")
	assert_true(_console("set targeting.selected \"RAIDER 1\"").ok)
	assert_string_contains(registry.format_path("raiders.selected_brain"), "behaviour: attack")
	assert_eq(registry.format_path("allies.selected_brain"), "allies.selected_brain = none")


# --- allies in the sandbox ---------------------------------------------------------------------------------------


class TestAlliesInTheSandbox:
	extends TestSteps

	var main: Main
	var source: FakeInputSource

	func before_each() -> void:
		get_tree().paused = false
		DebugConsole.flags.invulnerable = true
		source = FakeInputSource.new()
		main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
		main.input_source = source
		main.waves_auto_start = false
		add_child_autofree(main)
		await _ticks(2)

	func after_each() -> void:
		DebugConsole.flags.invulnerable = false
		Engine.time_scale = 1.0
		get_tree().paused = false

	func test_the_sandbox_builds_an_ally_pool_beside_the_raiders() -> void:
		assert_gt(main.ships.pool_size(ShipPool.ALLY_TYPE), 0, "the sandbox scenario pools allies")
		assert_eq(main.ships.pool_size(ShipPool.DEFAULT_TYPE), 9)
		assert_eq(main.ships.pool_size(), main.ships.pool_size(ShipPool.ALLY_TYPE) + main.ships.pool_size(ShipPool.RENEGADE_TYPE) + 9)

	# The ally this test spawned (the newest one in play).
	func _spawned_ally() -> Combatant:
		var allies: Array[Combatant] = main.ships.alive(ShipPool.ALLY_TYPE)
		return allies[allies.size() - 1]

	func test_an_ally_is_not_a_raider_to_the_waves() -> void:
		var allies_before: int = main.ships.alive(ShipPool.ALLY_TYPE).size()
		assert_true(_exec("spawn ally idle 80").ok)
		var ally: Combatant = _spawned_ally()
		assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), allies_before + 1)
		assert_eq(DebugConsole.registry.format_path("waves.alive"), "waves.alive = 0", "waves.alive counts raiders")
		assert_eq(main.waves.plan.state, WavePlan.State.IDLE)
		_exec("wave start 1")
		Engine.time_scale = 4.0
		var t0: float = SimClock.now()
		while main.waves.plan.state != WavePlan.State.ACTIVE and SimClock.now() - t0 < 60.0:
			await _ticks(1)
		await _ticks(3)
		# The sandbox's wingmen are in play from the start (M3-T10), so the wave start has no slot to fill: the console ally stays in
		# play and out of the wing.
		assert_eq(main.wings.player_wing().members().size(), 3, "the wing's three wingmen")
		assert_false(main.wings.player_wing().members().has(ally))
		assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), allies_before + 1, "starting a wave leaves the ally in play")
		assert_true(main.ships.alive(ShipPool.ALLY_TYPE).has(ally), "the console ally is still there")
		assert_eq(main.ships.alive(ShipPool.DEFAULT_TYPE).size(), 4, "TARGET PRACTICE: four raiders")
		assert_string_contains(main.status_line, "RAIDERS 4")
		_exec("wave stop")
		assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), allies_before + 1, "stopping the waves leaves the allies in play")
		assert_eq(main.ships.alive(ShipPool.DEFAULT_TYPE).size(), 0)

	func test_a_destroyed_ally_is_no_kill() -> void:
		var kills_before: int = main.waves.kills
		var raider_deaths: Array[int] = [0]
		var ship_deaths: Array[Combatant] = []
		main.director.raider_destroyed.connect(func(_c: Combatant, _i: HitInfo) -> void: raider_deaths[0] += 1)
		main.director.ship_destroyed.connect(func(c: Combatant, _i: HitInfo) -> void: ship_deaths.append(c))
		assert_true(_exec("spawn ally idle 80").ok)
		var ally: Combatant = _spawned_ally()
		main.ship.targeting.refresh()
		assert_true(_exec("set targeting.selected \"%s\"" % ally.display_name).ok)
		assert_true(_exec("kill target").ok)
		assert_eq(main.waves.kills, kills_before, "an ally's death is not a kill")
		assert_eq(raider_deaths[0], 0)
		assert_eq(ship_deaths, [ally])
		assert_true(_exec("spawn raider idle 80").ok)
		main.ship.targeting.refresh()
		assert_true(_exec("set targeting.selected \"RAIDER 1\"").ok)
		assert_true(_exec("kill target").ok)
		assert_eq(main.waves.kills, kills_before + 1)
		assert_eq(raider_deaths[0], 1)
		assert_eq(ship_deaths.size(), 2)
