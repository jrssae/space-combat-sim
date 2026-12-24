extends GutTest
## Capitals of a side keep apart (`capital_brain/apart.rs`): ships abreast close in on one target and turn onto it without a ram; all
## of it tick for tick the same with 1 and 6 threads and between the threaded step and the delayed one.

const SPEED_UP: float = 8.0
const TICKS: int = 3000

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
	add_child_autofree(JoltPace.new())  # many Jolt steps a frame: let the worker pool keep up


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


# `count` ships of `type` abreast, `spacing` apart, `gap` from a Sharlin that lies still and does not fire: the capital digest of every
# tick, the rams, how often two hulls touched, and the capital thinks' mean time, us.
func _abreast(count: int, spacing: float, gap: float, threads: int, step: StringName, ticks: int, type: StringName = &"ea_omega",
		faction: StringName = Factions.EARTH_ALLIANCE) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var rams: Array[int] = [0]
	var touches: Array[int] = [0]
	var made: SubViewport = await _space(rams)
	var world := made.get_node("World") as WorldFrame
	for k: int in count:
		var cap: CapitalShip = _capital(world, type, faction, Vector3(spacing * (k - 0.5 * (count - 1)), 0.0, 0.0), Basis.IDENTITY)
		cap.contact_monitor = true
		cap.max_contacts_reported = maxi(cap.max_contacts_reported, 4)
		cap.body_entered.connect(func(_other: Node) -> void: touches[0] += 1)
	var foe: CapitalShip = _capital(world, &"minbari_sharlin", Factions.RAIDERS, Vector3(0.0, 0.0, -gap), Basis.IDENTITY)
	foe.set_course(Vector3.FORWARD, Vector3.ZERO)
	CapitalGuns.of(world).hold(foe, true)
	CapitalBeams.of(world).hold(foe, true)
	var sim: SimCore = SimCore.attach(world)
	var digests := PackedInt64Array()
	for t: int in ticks:
		await get_tree().physics_frame
		digests.append(int(sim.core.capital_digest()))
	var read: PackedInt64Array = sim.core.capital_readouts()
	var out: Dictionary = {"digests": digests, "rams": rams[0], "touches": touches[0], "think_us": read[4] / 1000.0 / maxf(read[3], 1.0)}
	made.queue_free()
	await get_tree().physics_frame
	return out


func test_omegas_abreast_close_in_on_one_target_without_a_ram() -> void:
	for scene: Array in [[2, 1200.0], [3, 2600.0]]:
		var went: Dictionary = await _abreast(scene[0], scene[1], 6000.0, 6, &"threaded", 12000)
		gut.p("%d Omegas %.0f m apart: %d rams, %.1f us a think" % [scene[0], scene[1], went["rams"], went["think_us"]])
		assert_eq(went["rams"], 0)


func test_three_battlecrabs_abreast_do_not_touch() -> void:
	for spacing: float in [1300.0, 2000.0]:
		var went: Dictionary = await _abreast(3, spacing, 11000.0, 6, &"threaded", 9000, &"shadow_battlecrab", &"shadows")
		assert_eq([went["rams"], went["touches"]], [0, 0], "%.0f m apart" % spacing)


func test_it_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _abreast(3, 900.0, 6000.0, 1, &"threaded", TICKS)
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _abreast(3, 900.0, 6000.0, other[0], other[1], TICKS)
		var first: int = -1
		for t: int in TICKS:
			if one["digests"][t] != again["digests"][t]:
				first = t
				break
		assert_eq(first, -1, "every capital alike each tick (first at %d)" % first)
