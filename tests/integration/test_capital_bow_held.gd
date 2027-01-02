extends GutTest
## In gun range a computer-flown warship keeps its bow where its fight wants it and brakes on its thrusters (`capital_brain/steady.rs`):
## every built hull closes in on an Omega that lies still, that fights back, that crosses its bow, that comes at it and that stops short
## in a chase. None turns about to brake once its guns reach, but those with weak thrusters for the foe that stops dead, for less than a minute; none runs on
## far past the range it fights from, and all of it is the same with 1 and 6 threads.

const SPEED_UP: float = 8.0
const LANE_M: float = 60000.0  # further than a captain looks
const FOE: StringName = &"ea_omega"
## Each scene: how far off the foe starts, m, its velocity against the ship's bow (along -Z), and for how long it flies, s.
const SCENES: Dictionary[StringName, Array] = {
	&"still": [9000.0, Vector3.ZERO, 240.0],
	&"fights": [9000.0, Vector3.ZERO, 240.0],
	&"crosses": [3500.0, Vector3(120.0, 0.0, 0.0), 240.0],
	&"comes": [7000.0, Vector3(0.0, 0.0, 50.0), 200.0],
	&"stops": [6000.0, Vector3(0.0, 0.0, -100.0), 300.0],
}
const STOPS_AT_S: float = 90.0
const ENGAGE_SHARE: float = 0.7
## The nearest a hull may come, in shares of the range it fights from, by scene: of those that brake hard, and of those with weak thrusters.
## (Where the foe comes at it, or crosses from nearer than that, it is the foe that closes in.)
## A foe that comes on at 50 m/s gains on every hull at its range, for a captain opens out at 40 at most (`leave_mps`) until the hulls
## themselves come too near each other. Long ones do so with their middles 1 to 2 km apart; a Sunhawk or a Shadow scout only nearer than that.
const NEAREST: Dictionary[StringName, float] = {&"still": 0.95, &"fights": 0.8, &"crosses": 0.5, &"comes": 0.4, &"stops": 0.4}
const NEAREST_WEAK: Dictionary[StringName, float] = {&"still": 0.95, &"fights": 0.95, &"crosses": 0.6, &"comes": 0.48, &"stops": 0.6}
## Two exiles in a fight: a move to bring the many light guns to bear swings one about for a moment and takes it a little nearer.
## `[turns, seconds turned about, share of its range]` it may have.
const SWINGS: Dictionary[StringName, Array] = {&"varn_exile": [1, 2.0, 0.9]}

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
	add_child_autofree(JoltPace.new())


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


# One hull's fight as it went, while its foe was in its guns' range.
class Duel:
	var type: StringName = &""
	var ship: CapitalShip = null
	var foe: CapitalShip = null
	var length_m: float = 0.0
	var weak: bool = false  # its thrusters push back far less than its mains
	var turns: int = 0  # times it began to turn about to brake
	var turning_s: float = 0.0  # how long it was turned about
	var off_s: float = 0.0  # how long its bow was over 45 degrees off its foe, though told to be on it
	var least_m: float = INF
	var stand_m: float = 0.0
	var arrived_s: float = -1.0
	var rams: int = 0
	var flipped: bool = false

	func look(t_s: float, dt: float) -> void:
		var brain: Array = ship.surfaces.core.capital_brain_state(ship.get_instance_id())
		if brain.is_empty():
			return
		stand_m = float(brain[-1])
		var way: Vector3 = foe.global_position - ship.global_position
		least_m = minf(least_m, way.length())
		if arrived_s < 0.0 and way.length() < 1.15 * stand_m:
			arrived_s = t_s
		var flips: bool = bool(ship.helm_state().get("flipping", false))
		if way.length() <= stand_m / ENGAGE_SHARE:
			turns += 1 if flips and not flipped else 0
			turning_s += dt if flips else 0.0
			off_s += dt if int(brain[3]) == 0 and t_s > 30.0 and (-ship.global_basis.z).dot(way.normalized()) < 0.7 else 0.0
		flipped = flips

	func told() -> String:
		return "%-22s turns %d for %5.1f s, bow off %5.1f s, nearest %.2f of its range, there at %4.0f s, rams %d" % [
				type, turns, turning_s, off_s, least_m / maxf(stand_m, 1.0), arrived_s, rams]


# Every built hull flies `scene`, each on a lane of its own: how it went, and the capitals' digest of every tick.
func _fly(scene: StringName, threads: int = 6, step: StringName = &"threaded", seconds: float = 0.0) -> Dictionary:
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
	var duels: Array[Duel] = []
	var gap: float = SCENES[scene][0]
	var foe_flies: Vector3 = SCENES[scene][1]
	for type: StringName in ShipCatalog.data().finalized_ids():
		if not ShipCatalog.is_capital(type) or CapitalData.hull_class(type) == "liner":
			continue
		var k: int = duels.size()
		var lane := Vector3(LANE_M * (k % 4 - 1.5), LANE_M * (k / 4 % 2 - 0.5), LANE_M * (k / 8 - 0.5))
		var duel := Duel.new()
		duel.type = type
		duel.ship = _capital(world, type, Factions.EARTH_ALLIANCE, lane, Basis.IDENTITY, Vector3.ZERO)
		duel.foe = _capital(world, type if scene == &"fights" else FOE, Factions.RAIDERS, lane + Vector3.FORWARD * gap, Basis(Vector3.UP, PI), foe_flies)
		if scene != &"fights":
			duel.foe.set_course(foe_flies.normalized() if foe_flies != Vector3.ZERO else Vector3.BACK, foe_flies)
		duel.length_m = duel.ship.length_m()
		duel.weak = CapitalPropulsion.has_weak_retros(duel.ship.spec)
		duel.ship.contact_monitor = true
		duel.ship.max_contacts_reported = maxi(duel.ship.max_contacts_reported, 4)
		duel.ship.body_entered.connect(func(other: Node) -> void: duel.rams += int(other == duel.foe))
		duels.append(duel)
	var sim: SimCore = SimCore.attach(world)
	var digests := PackedInt64Array()
	var ticks: int = roundi((seconds if seconds > 0.0 else float(SCENES[scene][2])) * 60.0)
	for t: int in ticks:
		await get_tree().physics_frame
		digests.append(int(sim.core.capital_digest()))
		if scene == &"stops" and t == roundi(STOPS_AT_S * 60.0):
			for duel: Duel in duels:
				duel.foe.set_course(Vector3.FORWARD, Vector3.ZERO)
		if t % 6 == 0:
			for duel: Duel in duels:
				duel.look(t / 60.0, 0.1)
	made.queue_free()
	await get_tree().physics_frame
	return {"duels": duels, "digests": digests}


func _capital(world: WorldFrame, type: StringName, faction: StringName, at: Vector3, basis: Basis, velocity: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [faction, type], velocity)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(at), basis)
	cap.damageable.invulnerable = true
	CapitalGuns.of(world).hold(cap, true)
	CapitalBeams.of(world).hold(cap, true)
	return cap


func _measure(scene: StringName) -> void:
	var went: Dictionary = await _fly(scene)
	for duel: Duel in went["duels"]:
		gut.p("%-8s %s" % [scene, duel.told()])
		assert_gt(duel.stand_m, 0.0, "%s, %s: it was looked at" % [scene, duel.type])
		var weak: bool = duel.weak
		if weak and scene == &"stops":
			assert_lt(duel.turning_s, 55.0, "%s, %s: it is soon round again" % [scene, duel.type])
		elif scene == &"fights" and SWINGS.has(duel.type):
			assert_lte(duel.turns, int(SWINGS[duel.type][0]), "%s, %s: once at most" % [scene, duel.type])
			assert_lt(duel.turning_s, float(SWINGS[duel.type][1]), "%s, %s: for a moment" % [scene, duel.type])
		else:
			assert_eq(duel.turns, 0, "%s, %s: it does not turn about to brake" % [scene, duel.type])
		# One that fights from farther than the scene begins comes no nearer than it began.
		var share: float = (NEAREST_WEAK if weak else NEAREST)[scene]
		if scene == &"fights" and SWINGS.has(duel.type):
			share = SWINGS[duel.type][2]
		var least: float = minf(share * duel.stand_m, 0.99 * float(SCENES[scene][0]))
		assert_gt(duel.least_m, least, "%s, %s: it does not run on past where it fights from" % [scene, duel.type])
		# A hull that reaches as far as it fights from (the Drakh carrier) is run into by a foe that crosses its bow inside that.
		var long: bool = duel.length_m > duel.stand_m
		if not (long and scene == &"crosses") and (weak or scene != &"stops"):
			assert_eq(duel.rams, 0, "%s, %s: it rams nobody" % [scene, duel.type])


func test_still() -> void:
	await _measure(&"still")


func test_fights() -> void:
	await _measure(&"fights")


func test_crosses() -> void:
	await _measure(&"crosses")


func test_comes() -> void:
	await _measure(&"comes")


func test_stops() -> void:
	await _measure(&"stops")


func test_the_same_with_1_and_6_threads() -> void:
	var one: Dictionary = await _fly(&"crosses", 1, &"delayed", 60.0)
	var six: Dictionary = await _fly(&"crosses", 6, &"threaded", 60.0)
	assert_eq(one["digests"], six["digests"])
	assert_gt((one["digests"] as PackedInt64Array).size(), 3000)
