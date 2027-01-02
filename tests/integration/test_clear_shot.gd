extends GutTest
## An AI capital moves for a clear shot (`capital_brain/clear_shot.rs`, §22.23): an Omega with Babylon 5 between it and its foe
## goes round and fires; two that stand in each other's lines settle without a dance or a ram; all of it tick for tick the same
## with 1 and 6 threads and between the threaded step and the delayed one.

const SPEED_UP: float = 8.0
## The longest an Omega at Babylon 5's face takes to a clear line, s.
const ROUND_STATION_S: float = 360.0
## Its line is clear when fewer of its guns than this hold: what its brain calls clear (`CLEAR` in `clear_shot.rs`).
const CLEAR_SHARE: float = 0.1
const TICKS: int = 2400

var _backup: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	CapitalHangar.stocked_on_spawn = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	for key: StringName in [&"perf_threads", &"sim_step", &"friendly_fire"]:
		_backup[key] = Settings.get_value(key)
	Settings.set_value(&"friendly_fire", true)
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


func _space(rams: Array[int]) -> SubViewport:
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().process_frame
	await get_tree().physics_frame
	SimClock.reset()
	var made: SubViewport = SeededBattle.space(self)
	var hits := HitResolver.new()
	hits.name = "HitResolver"
	made.add_child(hits)
	var resolver := RamResolver.new()
	resolver.name = "RamResolver"
	resolver.world = made.get_node("World") as WorldFrame
	made.add_child(resolver)
	resolver.ram_resolved.connect(func(_info: HitInfo) -> void: rams[0] += 1)
	return made


func _capital(world: WorldFrame, type: StringName, faction: StringName, at: Vector3, basis: Basis) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [faction, type], Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(at), basis)
	cap.damageable.invulnerable = true
	return cap


# The share of its guns' questions answered with "hold" since `was`, a `friend_waits` answer.
func _held(cap: CapitalShip, was: PackedInt64Array) -> float:
	var now: PackedInt64Array = CapitalGuns.of(cap.get_parent()).friend_waits(cap)
	return float(now[0] - was[0]) / maxf(float(now[1] - was[1]), 1.0)


func test_an_omega_goes_round_babylon_5_for_a_clear_shot() -> void:
	var rams: Array[int] = [0]
	var made: SubViewport = await _space(rams)
	var world := made.get_node("World") as WorldFrame
	var station := Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		made.queue_free()
		pending("the babylon5_station_ref asset is not generated")
		return
	world.spawn(station, world.to_universe(Vector3.ZERO))
	var side: Vector3 = station.global_basis.x.normalized()
	var cap: CapitalShip = _capital(world, &"ea_omega", Factions.EARTH_ALLIANCE, side * 2600.0, Basis.looking_at(-side))
	var foe: CapitalShip = _capital(world, &"ea_nova", Factions.RAIDERS, -side * 2200.0, Basis.looking_at(side))
	foe.set_course(side, Vector3.ZERO)
	CapitalGuns.of(world).hold(foe, true)
	CapitalBeams.of(world).hold(foe, true)
	SimCore.attach(world)
	var clear_s: float = INF
	var first: float = 1.0
	while SimClock.now() < ROUND_STATION_S and clear_s == INF:
		var was: PackedInt64Array = CapitalGuns.of(world).friend_waits(cap).duplicate()
		for t: int in 300:
			await get_tree().physics_frame
		var share: float = _held(cap, was)
		first = share if SimClock.now() < 12.0 else first
		if share < CLEAR_SHARE and int(CapitalGuns.of(world).friend_waits(cap)[1]) > was[1]:
			clear_s = SimClock.now()
	gut.p("held %.0f %% at first, clear after %.0f s, %.0f m from its foe, %d rams, %s" % [100.0 * first, clear_s,
			cap.global_position.distance_to(foe.global_position), rams[0], CapitalBrains.of(world).brain_state(cap)])
	assert_gt(first, 0.3, "the station stands in its line")
	assert_lt(clear_s, ROUND_STATION_S, "it finds a clear line")
	assert_eq(rams[0], 0, "and touches nothing on the way")
	made.queue_free()
	await get_tree().physics_frame


# An Omega and a Hyperion of a side abreast, each ordered onto a foe beyond the other: every tick's capital digest and how it
# went: the ticks on a move, all and in the last 10 s, the share its guns held for in those, the rams.
func _two_through_each_other(threads: int, step: StringName, ticks: int) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var rams: Array[int] = [0]
	var made: SubViewport = await _space(rams)
	var world := made.get_node("World") as WorldFrame
	var caps: Array[CapitalShip] = []
	var foes: Array[CapitalShip] = []
	for p: Array in [[&"ea_hyperion", 0.0, 3700.0], [&"ea_omega", 1600.0, -2400.0]]:
		caps.append(_capital(world, p[0], Factions.EARTH_ALLIANCE, Vector3(float(p[1]), 0.0, 0.0), Basis.looking_at(Vector3(float(p[2]), 0.0, 0.0))))
		var foe: CapitalShip = _capital(world, &"ea_hyperion", Factions.RAIDERS, Vector3(float(p[2]), 0.0, 0.0), Basis.IDENTITY)
		foe.set_course(Vector3.FORWARD, Vector3.ZERO)
		CapitalGuns.of(world).hold(foe, true)
		CapitalBeams.of(world).hold(foe, true)
		foes.append(foe)
	var sim: SimCore = SimCore.attach(world)
	for k: int in 2:
		sim.core.capital_set_orders(caps[k].get_instance_id(), foes[k].get_instance_id(), 0, true, false)
	var digests := PackedInt64Array()
	var out: Dictionary = {"moved": 0, "late": 0}
	var was: Array[PackedInt64Array] = []
	for t: int in ticks:
		if t == ticks - 600:
			for cap: CapitalShip in caps:
				was.append(CapitalGuns.of(world).friend_waits(cap).duplicate())
		await get_tree().physics_frame
		digests.append(int(sim.core.capital_digest()))
		for cap: CapitalShip in caps:
			var moves: int = 1 if float(CapitalBrains.of(world).brain_state(cap).get("clear_shot_m", 0.0)) > 0.0 else 0
			out["moved"] += moves
			out["late"] += moves if t >= ticks - 600 else 0
	out["digests"] = digests
	out["rams"] = rams[0]
	out["held"] = [_held(caps[0], was[0]), _held(caps[1], was[1])]
	made.queue_free()
	await get_tree().physics_frame
	return out


func test_two_that_fire_through_each_other_settle_without_a_dance_or_a_ram() -> void:
	var went: Dictionary = await _two_through_each_other(6, &"threaded", 9000)
	gut.p("two through each other: %d ticks on a move, held at the end %s, %d of them in the last 10 s, %d rams" % [went["moved"], went["held"], went["late"], went["rams"]])
	assert_gt(int(went["moved"]), 0, "one moves")
	for share: float in went["held"]:
		assert_lt(share, 0.1, "both fire")
	assert_eq(went["rams"], 0)
	assert_eq(went["late"], 0, "and they have settled")


func test_a_move_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _two_through_each_other(1, &"threaded", TICKS)
	assert_gt(int(one["moved"]), 0, "a move was made")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _two_through_each_other(other[0], other[1], TICKS)
		var first: int = -1
		for t: int in TICKS:
			if one["digests"][t] != again["digests"][t]:
				first = t
				break
		assert_eq(first, -1, "every capital alike each tick (first at %d)" % first)
