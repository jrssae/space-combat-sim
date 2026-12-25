extends TestSteps
## The stealth level of a ship in the native core's rows: the hulls the data names have it from the pool on, it survives the
## low-attention tier and back, a ship back from the pool has its hull's own again, a new core learns it, and a fleet without
## stealth leaves no trace in the rows.

const SimCoreTest = preload("res://tests/unit/test_sim_core.gd")
## The lock's kernel: it imports the row tables and the turrets' relations only.
const KERNEL_FILE: String = "res://native/src/stealth.rs"
const KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::rows::", "use crate::turret_kernels::"]
const NIAL: StringName = &"minbari_nial"
const FLYER: StringName = &"minbari_flyer"
const RADIUS_M: float = 30000.0

var world: WorldFrame
var pool: ShipPool
var player: Combatant
var sim: SimCore
var _radius_backup: Variant = null


func before_each() -> void:
	_radius_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", RADIUS_M)
	Factions.reset()
	ContactScan.invalidate()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	var projectiles := Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	pool = ShipPool.new()
	pool.name = "Ships"
	world.add_child(pool)
	pool.world = world
	pool.projectiles = projectiles
	player = ShipAssembly.build(ShipCatalog.spec_for(ShipCatalog.PLAYER_TYPE), world, projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "PLAYER",
		ShipAssembly.OPT_CONSOLE_OWNER: true})
	world.spawn(player.ship, world.to_universe(Vector3.ZERO))
	pool.player = player.ship
	FlightBatch.attach(world)
	sim = SimCore.attach(world)


func after_each() -> void:
	Settings.set_value(&"tier_radius_m", _radius_backup)
	Factions.reset()
	ContactScan.invalidate()


func _take(type: StringName, at: Vector3) -> Combatant:
	var c: Combatant = pool.acquire(String(type).to_upper(), world.to_universe(at), Basis.IDENTITY, Vector3.ZERO, IdleBrain.new(), type)
	c.damageable.invulnerable = true
	return c


# The level the row of `c` carries now, -1 without a row.
func _level(c: Combatant) -> int:
	var row: int = sim.core.row_of_id(c.ship.get_instance_id())
	return int(sim.core.row_stealth(row)) if row >= 0 else -1


func test_the_data_names_the_three_minbari_hulls() -> void:
	assert_eq(Stealth.level_for(&"minbari_sharlin"), Stealth.Level.SHARED)
	assert_eq(Stealth.level_for(NIAL), Stealth.Level.SMALL)
	assert_eq(Stealth.level_for(FLYER), Stealth.Level.SMALL)
	for type: StringName in [&"shadow_battlecrab", &"shadow_scout", &"vorlon_destroyer", &"ea_omega", ShipCatalog.PLAYER_TYPE]:
		assert_eq(Stealth.level_for(type), Stealth.Level.NONE, "%s has none (the Shadows neither)" % type)
	var ranges: Dictionary = CapitalData.table("stealth")["ranges_m"]
	assert_eq(ranges["1"], [6000.0, 3000.0], "the Sharlin's: a warship's, a fighter's")
	assert_eq(ranges["2"], [3000.0, 1200.0], "the Nial's and the Flyer's")
	assert_eq(float(CapitalData.table("stealth")["hold_s"]), 5.0)


func test_a_pooled_ships_level_survives_the_far_tier_and_back() -> void:
	pool.prepare(NIAL, 1)
	pool.prepare(ShipPool.DEFAULT_TYPE, 1)
	TierDirector.attach(world, pool, null)
	var nial: Combatant = _take(NIAL, Vector3(0.0, 0.0, -15000.0))
	var raider: Combatant = _take(ShipPool.DEFAULT_TYPE, Vector3(500.0, 0.0, -15000.0))
	await _ticks(4)
	assert_false(nial.ship.is_tier_parked())
	assert_eq(_level(nial), Stealth.Level.SMALL, "near")
	assert_eq(_level(raider), Stealth.Level.NONE)
	Settings.set_value(&"tier_radius_m", 10000.0)
	await _ticks(4)
	assert_true(nial.ship.is_tier_parked(), "now a far row")
	assert_eq(_level(nial), Stealth.Level.SMALL, "far")
	assert_eq(_level(raider), Stealth.Level.NONE)
	Settings.set_value(&"tier_radius_m", RADIUS_M)
	await _ticks(4)
	assert_false(nial.ship.is_tier_parked(), "a body again")
	assert_eq(_level(nial), Stealth.Level.SMALL, "near again")


func test_a_ship_back_from_the_pool_has_its_hulls_own_level() -> void:
	pool.prepare(NIAL, 1)
	pool.prepare(ShipPool.DEFAULT_TYPE, 1)
	var nial: Combatant = _take(NIAL, Vector3(0.0, 0.0, -900.0))
	var raider: Combatant = _take(ShipPool.DEFAULT_TYPE, Vector3(500.0, 0.0, -900.0))
	nial.targetable.set_stealth(Stealth.Level.NONE)
	raider.targetable.set_stealth(Stealth.Level.SHARED)
	await _ticks(2)
	assert_eq(_level(nial), Stealth.Level.NONE, "as the console gave it")
	assert_eq(_level(raider), Stealth.Level.SHARED)
	for c: Combatant in [nial, raider]:
		pool.release(c)
	await _ticks(2)
	assert_eq(_take(NIAL, Vector3(0.0, 0.0, -900.0)), nial)
	assert_eq(_take(ShipPool.DEFAULT_TYPE, Vector3(500.0, 0.0, -900.0)), raider)
	await _ticks(2)
	assert_eq(_level(nial), Stealth.Level.SMALL)
	assert_eq(_level(raider), Stealth.Level.NONE)


func test_a_level_given_between_two_syncs_reaches_the_row_at_the_next_one() -> void:
	pool.prepare(ShipPool.DEFAULT_TYPE, 1)
	var raider: Combatant = _take(ShipPool.DEFAULT_TYPE, Vector3(500.0, 0.0, -900.0))
	await _ticks(2)
	raider.targetable.set_stealth(Stealth.Level.SMALL)
	assert_eq(_level(raider), Stealth.Level.NONE)
	sim.core.resync_touched_now()
	assert_eq(_level(raider), Stealth.Level.SMALL, "the tick's later sync point takes it too")


func test_a_new_core_learns_the_ships_that_are_still_there() -> void:
	pool.prepare(FLYER, 2)
	var core: Object = ClassDB.instantiate(SimCore.NATIVE_CLASS)
	var gone := Node3D.new()
	Stealth.set_level(gone.get_instance_id(), Stealth.Level.SHARED)
	var known: int = int(sim.core.stealthy_count())
	gone.free()
	Stealth.attach(core)
	assert_between(int(core.stealthy_count()), 2, known - 1, "both Flyers, and not the freed ship")


func test_a_disabled_ship_has_none_left() -> void:
	pool.prepare(NIAL, 1)
	var nial: Combatant = _take(NIAL, Vector3(0.0, 0.0, -900.0))
	await _ticks(2)
	SimCore.set_disabled(nial.ship.get_instance_id(), true)
	await _ticks(2)
	assert_eq(_level(nial), Stealth.Level.NONE)
	SimCore.set_disabled(nial.ship.get_instance_id(), false)
	await _ticks(2)
	assert_eq(_level(nial), Stealth.Level.SMALL)


func test_the_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = SimCoreTest._engine_free_violations(KERNEL_FILE, SimCoreTest.KERNEL_FORBIDDEN, KERNEL_USE_ALLOWED)
	assert_eq(violations, PackedStringArray(), "the stealth kernel is engine-free")
