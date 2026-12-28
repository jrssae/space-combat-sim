extends GutTest
## A warship by itself leaves its enemy's civilians without guns alone, small craft and liners: no gun and no beam picks one. It does fire at one it is
## ordered onto and at a civilian that carries guns, and the raiders go after both; the same with 1 and 6 threads and threaded or delayed.

const SPEED_UP: float = 4.0
const AWAY := Vector3(0.0, 0.0, -2600.0)

var _backup: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	CapitalHangar.stocked_on_spawn = false
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


# `type` of `side` for `seconds` with a `civilian` of `of` ahead of it, ordered onto it or not: the shots of its guns, whether a beam of its
# burned, and the capitals' digest of every tick.
func _meet(type: StringName, side: StringName, civilian: StringName, of: StringName, ordered: bool = false, threads: int = 6,
		step: StringName = &"threaded", seconds: float = 12.0) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().process_frame
	await get_tree().physics_frame
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var world := made.get_node("World") as WorldFrame
	var cap: CapitalShip = CapitalShip.create(type, side, "%s %s" % [side, type], Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, Vector3.ZERO)
	var other: Node3D = _civilian(world, civilian, of)
	var sim: SimCore = SimCore.attach(world)
	if ordered:
		CapitalGuns.of(world).set_order(cap, other)
		CapitalBeams.of(world).set_order(cap, other)
	var digests := PackedInt64Array()
	for t: int in int(seconds * 60.0):
		await get_tree().physics_frame
		digests.append(int(sim.core.capital_digest()))
	var out: Dictionary = {"shots": CapitalGuns.of(world).shots, "beam_hits": CapitalBeams.of(world).landing.hits, "digests": digests}
	gut.p("%s of %s, a %s of %s, ordered %s: %d shots, %d beam hits" % [type, side, civilian, of, ordered, out["shots"], out["beam_hits"]])
	made.queue_free()
	await get_tree().physics_frame
	return out


func test_an_omega_leaves_a_raiders_shuttle_alone_until_it_is_ordered_onto_it() -> void:
	var alone: Dictionary = await _meet(&"ea_omega", Factions.EARTH_ALLIANCE, &"ea_shuttle", Factions.RAIDERS)
	assert_eq([alone["shots"], alone["beam_hits"]], [0, 0], "neither its guns nor its beams pick it")
	var ordered: Dictionary = await _meet(&"ea_omega", Factions.EARTH_ALLIANCE, &"ea_shuttle", Factions.RAIDERS, true)
	assert_gt(int(ordered["shots"]), 0, "an order still counts")


func _civilian(world: WorldFrame, type: StringName, of: StringName) -> Node3D:
	if ShipCatalog.is_capital(type):
		var liner: CapitalShip = CapitalShip.create(type, of, "CIVILIAN", Vector3.ZERO)
		assert_not_null(liner, "%s is generated (scripts/gen_assets.sh)" % type)
		world.spawn(liner, world.to_universe(AWAY), Basis.IDENTITY)
		liner.set_course(Vector3.FORWARD, Vector3.ZERO)
		liner.damageable.invulnerable = true
		return liner
	var c: Combatant = ShipAssembly.build(ShipCatalog.spec_for(type), world, world.get_node("Projectiles") as Node3D, {
		ShipAssembly.OPT_FACTION: of, ShipAssembly.OPT_DISPLAY_NAME: "CIVILIAN", ShipAssembly.OPT_LEAN: true, ShipAssembly.OPT_CIVILIAN: true})
	c.damageable.invulnerable = true
	world.spawn(c.ship, world.to_universe(AWAY), Basis.IDENTITY)
	return c.ship


func test_it_leaves_a_raiders_liner_alone_too() -> void:
	var went: Dictionary = await _meet(&"ea_omega", Factions.EARTH_ALLIANCE, &"ea_asimov", Factions.RAIDERS)
	assert_eq([went["shots"], went["beam_hits"]], [0, 0])


func test_it_fires_at_civilians_with_turrets_or_a_gun() -> void:
	for armed: StringName in [&"narn_transport", &"minbari_flyer"]:
		var went: Dictionary = await _meet(&"ea_omega", Factions.EARTH_ALLIANCE, armed, Factions.RAIDERS)
		assert_gt(int(went["shots"]), 0, armed)


func test_raiders_with_a_warship_go_after_them() -> void:
	for civilian: StringName in [&"ea_shuttle", &"ea_asimov"]:
		var went: Dictionary = await _meet(&"ea_omega", Factions.RAIDERS, civilian, Factions.EARTH_ALLIANCE)
		assert_gt(int(went["shots"]), 0, civilian)


func test_it_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	for civilian: StringName in [&"ea_shuttle", &"narn_transport"]:
		var one: Dictionary = await _meet(&"ea_omega", Factions.EARTH_ALLIANCE, civilian, Factions.RAIDERS, false, 1, &"threaded", 6.0)
		for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
			var again: Dictionary = await _meet(&"ea_omega", Factions.EARTH_ALLIANCE, civilian, Factions.RAIDERS, false, other[0], other[1], 6.0)
			assert_eq(one["shots"], again["shots"])
			assert_eq(SeededBattle.first_difference(one["digests"], again["digests"]), -1, "every tick alike, %s" % [other])
