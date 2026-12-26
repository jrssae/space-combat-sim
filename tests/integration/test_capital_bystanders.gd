extends GutTest
## A warship that fights keeps clear of the freighters round it (`capital_brain/bystanders.rs`): it closes in and turns onto its target without
## a touch, still fires at it as much; a fleet on its way into a fight goes round them in line; and all of it is tick for tick the same with 1 and 6 threads and between the threaded step and the delayed one.

const SPEED_UP: float = 8.0
const TICKS: int = 3600
const FREIGHTERS: Array[StringName] = [&"saturn_3_freighter", &"narn_transport", &"brakiri_bokmai", &"saturn_8_transport"]
const SIDES: Array[StringName] = [&"brakiri", &"earth_alliance", &"narn"]

var _backup: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	CapitalHangar.stocked_on_spawn = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	add_child_autofree(JoltPace.new())  # many Jolt steps a frame: let the worker pool keep up


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


func _capital(world: WorldFrame, type: StringName, faction: StringName, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [faction, type], Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	cap.damageable.invulnerable = true
	return cap


# A freighter that nobody flies: it drifts on as it is.
func _freighter(world: WorldFrame, k: int, at: Vector3, velocity: Vector3) -> Ship:
	var c: Combatant = ShipAssembly.build(ShipCatalog.spec_for(FREIGHTERS[k % FREIGHTERS.size()]), world, world.get_node("Projectiles") as Node3D, {
		ShipAssembly.OPT_FACTION: SIDES[k % SIDES.size()], ShipAssembly.OPT_DISPLAY_NAME: "FREIGHTER %d" % k, ShipAssembly.OPT_LEAN: true,
		ShipAssembly.OPT_CIVILIAN: true})
	c.damageable.invulnerable = true
	c.ship.assist_on = false
	world.spawn(c.ship, world.to_universe(at), Basis(Vector3.UP, 0.7 * k))
	c.ship.linear_velocity = velocity
	return c.ship


# A warship of `type` 6.5 km from a Sharlin that lies still and holds its fire, and freighters at `places` (each place, velocity): the capitals' digest
# of every tick, how many freighters it touched, how often it hit the Sharlin and the capital thinks' mean time, us.
func _fight(type: StringName, places: Array, threads: int = 6, step: StringName = &"threaded", ticks: int = TICKS) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().process_frame
	await get_tree().physics_frame
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var hits := HitResolver.new()
	hits.name = "HitResolver"
	made.add_child(hits)
	var world := made.get_node("World") as WorldFrame
	var cap: CapitalShip = _capital(world, type, Factions.EARTH_ALLIANCE, Vector3.ZERO)
	var foe: CapitalShip = _capital(world, &"minbari_sharlin", Factions.RAIDERS, Vector3(0.0, 0.0, -6500.0))
	foe.set_course(Vector3.FORWARD, Vector3.ZERO)
	CapitalGuns.of(world).hold(foe, true)
	CapitalBeams.of(world).hold(foe, true)
	var landed: Array[int] = [0]
	hits.hit_resolved.connect(func(info: HitInfo) -> void: landed[0] += 1 if info.target_id == foe.get_instance_id() else 0)
	var freighters: Array[Ship] = []
	for k: int in places.size():
		freighters.append(_freighter(world, k, places[k][0], places[k][1]))
	var sim: SimCore = SimCore.attach(world)
	var digests := PackedInt64Array()
	var touched: Dictionary[int, float] = {}
	for t: int in ticks:
		await get_tree().physics_frame
		digests.append(int(sim.core.capital_digest()))
		for k: int in freighters.size():
			var state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(freighters[k].get_rid())
			for n: int in state.get_contact_count():
				var other := state.get_contact_collider_object(n) as Node
				if not touched.has(k) and other != null and (other == cap or cap.is_ancestor_of(other)):
					touched[k] = t / 60.0
	var read: PackedInt64Array = sim.core.capital_readouts()
	var out: Dictionary = {"digests": digests, "touched": touched, "hits": landed[0], "think_us": read[4] / 1000.0 / maxf(read[3], 1.0),
			"range_m": cap.global_position.distance_to(foe.global_position)}
	made.queue_free()
	await get_tree().physics_frame
	return out


# Freighters on its way, beside it and across its way.
func _crowd() -> Array:
	return [[Vector3(60.0, 20.0, -2100.0), Vector3.ZERO], [Vector3(-520.0, 0.0, 260.0), Vector3.ZERO], [Vector3(480.0, 40.0, -380.0), Vector3.ZERO],
			[Vector3(-1500.0, -30.0, -1500.0), Vector3(40.0, 0.0, 0.0)], [Vector3(300.0, 500.0, -2600.0), Vector3(0.0, -15.0, 0.0)]]


func test_a_nova_in_a_fight_touches_no_freighter() -> void:
	await _touches_nobody(&"ea_nova")


func test_an_omega_in_a_fight_touches_no_freighter() -> void:
	await _touches_nobody(&"ea_omega")


func _touches_nobody(type: StringName) -> void:
	var alone: Dictionary = await _fight(type, [])
	var went: Dictionary = await _fight(type, _crowd())
	gut.p("%s: touched %s, %d hits against %d alone, %.0f m off against %.0f, %.1f us a think against %.1f" % [type, went["touched"], went["hits"], alone["hits"],
			went["range_m"], alone["range_m"], went["think_us"], alone["think_us"]])
	assert_eq(went["touched"], {} as Dictionary[int, float])
	assert_gt(int(went["hits"]), int(0.7 * alone["hits"]), "it fights on all the same")


func test_it_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _fight(&"ea_nova", _crowd(), 1, &"threaded", 1800)
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _fight(&"ea_nova", _crowd(), other[0], other[1], 1800)
		assert_eq(SeededBattle.first_difference(one["digests"], again["digests"]), -1, "every capital alike each tick, %s" % [other])


# Three Earth warships under way together toward a Sharlin 16 km off, freighters at `places`: the capitals' digest of every tick, which freighters
# were touched before their captains took the helm, when that was, s, and how far any of the three strayed from its place in the line, m.
func _run_in(places: Array, threads: int = 6, step: StringName = &"threaded", most_s: int = 150) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().process_frame
	await get_tree().physics_frame
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var world := made.get_node("World") as WorldFrame
	var group := FleetGroup.new()
	group.faction = Factions.EARTH_ALLIANCE
	group.state = FleetGroup.State.HERE
	group.closing = FleetClosing.new()
	for k: int in 3:
		group.places.append([Vector3.ZERO, Vector3(800.0, 0.0, 200.0), Vector3(-700.0, 0.0, 100.0)][k])
		group.capitals.append(_capital(world, [&"ea_nova", &"ea_hyperion", &"ea_hyperion"][k], group.faction, group.places[k]))
	var foe: CapitalShip = _capital(world, &"minbari_sharlin", Factions.RAIDERS, Vector3(0.0, 0.0, -16000.0))
	foe.set_course(Vector3.FORWARD, Vector3.ZERO)
	CapitalGuns.of(world).hold(foe, true)
	CapitalBeams.of(world).hold(foe, true)
	var freighters: Array[Ship] = []
	for k: int in places.size():
		freighters.append(_freighter(world, k, places[k][0], places[k][1]))
	var sim: SimCore = SimCore.attach(world)
	await get_tree().physics_frame
	group.closing.take(group.capitals, CapitalBrains.of(world))
	var groups: Array[FleetGroup] = [group]
	group.closing.choose(group, groups, world)
	for ship: CapitalShip in group.capitals:
		ship.linear_velocity = Vector3.FORWARD * group.closing.speed_mps
	var digests := PackedInt64Array()
	var touched: Dictionary[int, String] = {}
	var strayed: float = 0.0
	var t: int = 0
	while t < most_s * 60:
		if t % 30 == 0 and group.closing.step(group, groups, world):
			break
		await get_tree().physics_frame
		t += 1
		digests.append(int(sim.core.capital_digest()))
		for k: int in 3:
			strayed = maxf(strayed, (group.capitals[k].global_position - group.capitals[0].global_position).distance_to(group.places[k]))
		for k: int in freighters.size():
			var state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(freighters[k].get_rid())
			for n: int in state.get_contact_count():
				var other := state.get_contact_collider_object(n) as Node
				if not touched.has(k) and other != null and group.capitals.any(func(cap: CapitalShip) -> bool: return other == cap or cap.is_ancestor_of(other)):
					touched[k] = "%s at %.1f s" % [group.capitals.filter(func(cap: CapitalShip) -> bool: return other == cap or cap.is_ancestor_of(other))[0].name, t / 60.0]
	var out: Dictionary = {"digests": digests, "touched": touched, "seconds": t / 60.0, "strayed_m": strayed, "at": group.capitals[0].global_position}
	made.queue_free()
	await get_tree().physics_frame
	return out


# On the way of every ship of the line, and one that crosses it.
func _way_in() -> Array:
	return [[Vector3(30.0, 10.0, -4200.0), Vector3.ZERO], [Vector3(780.0, -20.0, -5200.0), Vector3.ZERO], [Vector3(-2600.0, 0.0, -6200.0), Vector3(38.0, 0.0, 0.0)]]


func test_a_fleet_on_its_way_in_touches_no_freighter_and_stays_in_line() -> void:
	var alone: Dictionary = await _run_in([])
	var went: Dictionary = await _run_in(_way_in())
	gut.p("the way in: touched %s, %.0f s against %.0f alone, strayed %.0f m against %.0f, at %s against %s" % [went["touched"], went["seconds"], alone["seconds"],
			went["strayed_m"], alone["strayed_m"], went["at"], alone["at"]])
	assert_eq(went["touched"], {} as Dictionary[int, String])
	assert_lt(float(went["strayed_m"]), float(alone["strayed_m"]) + 60.0, "they went round together")
	assert_lt(float(went["seconds"]), float(alone["seconds"]) + 45.0, "and came on")


func test_the_way_in_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _run_in(_way_in(), 1, &"threaded", 60)
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _run_in(_way_in(), other[0], other[1], 60)
		assert_eq(SeededBattle.first_difference(one["digests"], again["digests"]), -1, "every capital alike each tick, %s" % [other])
