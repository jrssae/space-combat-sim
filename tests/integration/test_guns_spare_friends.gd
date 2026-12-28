extends GutTest
## A capital's guns and beams hold a shot while a friend is in the line (`friend_lane.rs`), through the real rows: fighters, or a
## capital, parked between an Omega and its target, with friendly fire on and off; and two carriers fighting among
## their wings, tick for tick the same with 1 and 6 threads and between the threaded step and the delayed one.

const TICKS: int = 900
const WALL_M: float = 30.0

var _backup: Dictionary = {}


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step", &"friendly_fire"]:
		_backup[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func _capital(world: WorldFrame, type: StringName, faction: StringName, at: Vector3, basis: Basis) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [faction, type], Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(at), basis)
	cap.damageable.invulnerable = true
	cap.hangar.auto = false
	return cap


# Shots a warship (an Omega) fires in 10 s at a hostile one ahead of it, craft (friendly fighters) standing in a wall across every line between
# the two; and its waits.
func _behind_a_wall(friendly_fire: bool, craft: StringName = &"starfury_ally", of: StringName = Factions.EARTH_ALLIANCE, type: StringName = &"ea_omega",
		side: StringName = Factions.EARTH_ALLIANCE) -> Dictionary:
	Settings.set_value(&"friendly_fire", friendly_fire)
	Factions.reset()
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var world := made.get_node("World") as WorldFrame
	var resolver := HitResolver.new()
	resolver.name = "HitResolver"
	made.add_child(resolver)
	var cap: CapitalShip = _capital(world, type, side, Vector3.ZERO, Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, Vector3.ZERO)
	var foe: CapitalShip = _capital(world, &"ea_hyperion", Factions.RAIDERS, Vector3(0.0, 0.0, -3200.0), Basis.IDENTITY)
	foe.set_course(Vector3.FORWARD, Vector3.ZERO)
	CapitalGuns.of(world).hold(foe, true)
	CapitalBeams.of(world).hold(foe, true)
	var wall: Array[Ship] = []
	var spared: Dictionary = {}
	for x: int in range(-4, 5):
		for y: int in range(-4, 5):
			var c: Combatant = ShipAssembly.build(ShipCatalog.spec_for(craft), world, world.get_node("Projectiles") as Node3D, {
				ShipAssembly.OPT_FACTION: of, ShipAssembly.OPT_CIVILIAN: ShipCatalog.is_civilian(craft), ShipAssembly.OPT_DISPLAY_NAME: "W%d%d" % [x, y], ShipAssembly.OPT_LEAN: true})
			world.spawn(c.ship, world.to_universe(Vector3(WALL_M * x, WALL_M * y, -1700.0)))
			wall.append(c.ship)
			spared[c.ship.get_instance_id()] = true
	SimCore.attach(world)
	var hits: Array[int] = [0]
	resolver.hit_resolved.connect(func(info: HitInfo) -> void:
		hits[0] += 1 if info.shooter_id == cap.get_instance_id() and spared.has(info.target_id) else 0)
	for t: int in 600:
		await get_tree().physics_frame
	var out: Dictionary = {"shots": CapitalGuns.of(world).shots, "friends": hits[0], "waits": CapitalGuns.of(world).friend_waits(cap),
			"beams": CapitalBeams.of(world).friend_waits(cap), "beam_hits": CapitalBeams.of(world).landing.hits}
	for ship: Ship in wall:
		ship.queue_free()
	for t: int in 300:
		await get_tree().physics_frame
	out["after"] = CapitalGuns.of(world).shots - int(out["shots"])
	made.queue_free()
	await get_tree().physics_frame
	return out


func test_no_shot_goes_through_a_wall_of_friends_until_it_is_gone() -> void:
	var on: Dictionary = await _behind_a_wall(true)
	gut.p("friendly fire on: %s" % on)
	assert_eq(on["friends"], 0, "nobody of its own is hit")
	assert_gt((on["waits"] as PackedInt64Array)[0], 0, "its guns held")
	assert_gt((on["beams"] as PackedInt64Array)[0], 0, "and its beams")
	assert_gt(int(on["after"]), 10, "they fire once the line is clear")


func test_guns_beams_and_launchers_spare_civilians_of_no_side_as_they_do_friends() -> void:
	for of: StringName in [&"neutral", &"narn", Factions.EARTH_ALLIANCE]:
		var went: Dictionary = await _behind_a_wall(true, &"ea_shuttle", of)
		gut.p("a wall of shuttles, %s: %s" % [of, went])
		assert_eq(went["friends"], 0, "no %s shuttle is hit" % of)
		assert_gt((went["waits"] as PackedInt64Array)[0], 0, "its guns held")
		assert_gt((went["beams"] as PackedInt64Array)[0], 0, "and its beams")
		assert_gt(int(went["after"]), 10, "they fire once the line is clear")


func test_a_people_that_hunts_holds_no_fire_for_a_civilian_but_for_its_own_side() -> void:
	var through: Dictionary = await _behind_a_wall(true, &"ea_shuttle", &"neutral", &"shadow_battlecrab", &"shadows")
	gut.p("a battlecrab behind neutral shuttles: %s" % through)
	assert_eq((through["beams"] as PackedInt64Array)[0], 0, "no beam waits")
	assert_gt(int(through["beam_hits"]), 0)
	var own: Dictionary = await _behind_a_wall(true, &"ea_shuttle", &"drakh", &"shadow_battlecrab", &"shadows")
	gut.p("behind Drakh ones: %s" % own)
	assert_eq(own["friends"], 0)
	assert_gt((own["beams"] as PackedInt64Array)[0], 0)


# An Omega's shots and hits on friends in 10 s with a friendly Omega across the way to its foe, `aside_m` up from the line's middle.
func _behind_a_capital(aside_m: float) -> Dictionary:
	Settings.set_value(&"friendly_fire", true)
	Factions.reset()
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var world := made.get_node("World") as WorldFrame
	var resolver := HitResolver.new()
	resolver.name = "HitResolver"
	made.add_child(resolver)
	var cap: CapitalShip = _capital(world, &"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO, Basis.IDENTITY)
	var ally: CapitalShip = _capital(world, &"ea_omega", Factions.EARTH_ALLIANCE, Vector3(0.0, aside_m, -1900.0), Basis(Vector3.UP, 0.5 * PI))
	# As low as the bow beams' lines meet its hull: they burn at nothing else, and its ship holds its course here.
	var foe: CapitalShip = _capital(world, &"ea_hyperion", Factions.RAIDERS, Vector3(0.0, -18.0, -3300.0), Basis(Vector3.UP, 0.5 * PI))
	for ship: CapitalShip in [cap, ally, foe]:
		ship.set_course(-ship.global_basis.z, Vector3.ZERO)
		if ship != cap:
			CapitalGuns.of(world).hold(ship, true)
			CapitalBeams.of(world).hold(ship, true)
	SimCore.attach(world)
	CapitalBeams.of(world).set_hit_log(true)
	var spared: Dictionary = {}
	for node: Node in ([ally] as Array[Node]) + (ally.rotors as Array):
		spared[node.get_instance_id()] = true
		spared[Damageable.of(node).get_instance_id()] = true
	var hits: Array[int] = [0]
	resolver.hit_resolved.connect(func(info: HitInfo) -> void:
		hits[0] += 1 if info.shooter_id == cap.get_instance_id() and spared.has(info.target_id) else 0)
	for t: int in 600:
		await get_tree().physics_frame
	for hit: Array in CapitalBeams.of(world).hit_log():
		hits[0] += 1 if spared.has(int(hit[0])) or spared.has(int(hit[1])) else 0
	var out: Dictionary = {"shots": CapitalGuns.of(world).shots, "friends": hits[0], "waits": CapitalGuns.of(world).friend_waits(cap),
			"beams": CapitalBeams.of(world).friend_waits(cap)}
	made.queue_free()
	await get_tree().physics_frame
	return out


func test_a_friendly_capital_across_the_line_is_spared_and_one_beside_it_silences_nobody() -> void:
	var across: Dictionary = await _behind_a_capital(0.0)
	gut.p("across: %s" % across)
	assert_eq(across["friends"], 0, "neither its hull nor its rotating section is hit")
	assert_gt((across["waits"] as PackedInt64Array)[0], 0, "its guns held")
	assert_gt((across["beams"] as PackedInt64Array)[0], 0, "and its beams")
	# Well inside its bounding sphere, but clear of every line.
	var beside: Dictionary = await _behind_a_capital(420.0)
	gut.p("beside: %s" % beside)
	assert_eq(beside["friends"], 0)
	assert_gt(int(beside["shots"]), 50, "the guns fire past it")
	assert_eq((beside["beams"] as PackedInt64Array)[0], 0, "and the beams")


func test_with_friendly_fire_off_nothing_waits() -> void:
	var off: Dictionary = await _behind_a_wall(false)
	gut.p("friendly fire off: %s" % off)
	assert_gt(int(off["shots"]), 50, "they fire through the wall, and their bolts pass through a friend")
	assert_eq(int(off["friends"]), 0)
	assert_eq((off["waits"] as PackedInt64Array)[0] + (off["beams"] as PackedInt64Array)[0], 0)


func test_the_same_shots_are_held_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _battle(1, &"threaded")
	assert_gt(int(one["held"]), 0, "some were held")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _battle(other[0], other[1])
		assert_eq(one["held"], again["held"])
		var first: int = -1
		for t: int in TICKS:
			if one["guns"][t] != again["guns"][t]:
				first = t
				break
		assert_eq(first, -1, "every mount alike each tick (first at %d)" % first)


# Two carriers bow to bow across the seeded battle, each with a wing beside it, and a friend of one between them.
func _battle(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	Settings.set_value(&"friendly_fire", true)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var pool := ShipPool.new()
	pool.name = "ShipPool"
	pool.world = world
	pool.projectiles = world.get_node("Projectiles") as Node3D
	world.add_child(pool)
	var centre: Vector3 = (fight["ships"][0] as Combatant).ship.global_position
	var caps: Array[CapitalShip] = []
	for p: Array in [[&"ea_nova", Factions.EARTH_ALLIANCE, 1.0], [&"ea_omega", Factions.RAIDERS, -1.0]]:
		var cap: CapitalShip = _capital(world, p[0], p[1], centre + Vector3(0.0, 0.0, 1500.0 * float(p[2])), Basis.IDENTITY if float(p[2]) > 0.0 else Basis(Vector3.UP, PI))
		cap.hangar.stock_from_loadout()
		cap.hangar.prepare_pool()
		caps.append(cap)
	# A cruiser of the first one's side lies across its line, so its guns have to wait whatever the fighters do.
	var across: CapitalShip = _capital(world, &"ea_hyperion", Factions.EARTH_ALLIANCE, centre + Vector3(0.0, 0.0, 400.0), Basis(Vector3.UP, 0.5 * PI))
	across.set_course(-across.global_basis.z, Vector3.ZERO)
	var guns: CapitalGuns = CapitalGuns.of(world)
	var digests := PackedInt64Array()
	for t: int in TICKS:
		if t == 30:
			for cap: CapitalShip in caps:
				cap.hangar.wings.give(0, CarrierWing.Order.DEFEND)
		await get_tree().physics_frame
		digests.append(guns.digest())
	var held: int = 0
	for cap: CapitalShip in caps:
		held += guns.friend_waits(cap)[0] + CapitalBeams.of(world).friend_waits(cap)[0]
	await SeededBattle.finish(fight)
	return {"guns": digests, "held": held}
