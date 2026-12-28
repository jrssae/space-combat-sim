extends GutTest
## An armed freighter's turret holds its shot while anybody it has no quarrel with is in the line (`turret_rows/friends.rs`), as a warship's
## guns do: a civilian of no side or of its own between it and the raider that attacks it. It fires once the line is clear, at once with
## friendly fire off or with its pilot on the trigger; the same with 1 and 6 threads and threaded or delayed.

const SPEED_UP: float = 4.0
const TICKS: int = 240
const RAIDER_AT := Vector3(0.0, 400.0, 0.0)
const BETWEEN := Vector3(0.0, 180.0, 0.0)

var _friendly_fire: Variant = null
var _engine: Array = []


func before_each() -> void:
	_friendly_fire = Settings.get_value(&"friendly_fire")
	Settings.set_value(&"friendly_fire", true)
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)


func after_each() -> void:
	Settings.set_value(&"friendly_fire", _friendly_fire)
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


# A civilian with one turret on its back (no freighter: those bring turrets of their own, whose lines are clear), a raider above it that has attacked it and a shuttle of `of` between the two (none for ""): the shots
# with it there and after it is gone, the ticks held, and the turrets' digest of every tick.
func _stand(of: StringName, on_trigger: bool = false, threads: int = 1, step: StringName = &"threaded") -> Dictionary:
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, step, threads)
	var armed: Combatant = scene.ship(&"ea_shuttle", Factions.EARTH_ALLIANCE, "ARMED", Vector3.ZERO, {}, 1, true)
	var mount: TurretMount = scene.mount(armed, Vector3(0.0, 10.0, 0.0))
	var raider: Combatant = scene.ship(&"raider_fighter", Factions.RAIDERS, "RAIDER", RAIDER_AT)
	raider.damageable.invulnerable = true
	var shuttle: Combatant = null
	if of != &"":
		shuttle = scene.ship(&"ea_shuttle", of, "SHUTTLE", BETWEEN, {}, 1, true)
	scene.attach()
	await get_tree().physics_frame
	var body: int = armed.ship.get_instance_id()
	if on_trigger:
		scene.sim.core.set_turret_focus(body, raider.ship.get_instance_id())
	var trail: Array = []
	var out: Dictionary = {}
	for part: String in ["shots", "after"]:
		var before: int = scene.shots_total()
		for t: int in TICKS:
			scene.sim.note_hit(body, raider.ship.get_instance_id())
			await get_tree().physics_frame
			trail.append([scene.shots_total(), scene.state(mount)["azimuth"], scene.state(mount)["elevation"]])
		out[part] = scene.shots_total() - before
		if shuttle != null and is_instance_valid(shuttle.ship):
			out["hit"] = scene.hits_on(shuttle)
			shuttle.ship.queue_free()
			shuttle = null
	out["waits"] = int(scene.sim.core.turret_friend_waits())
	out["trail"] = trail
	gut.p("a shuttle of '%s', on the trigger %s: %d shots, then %d, %d ticks held" % [of, on_trigger, out["shots"], out["after"], out["waits"]])
	await scene.free_scene(get_tree())
	return out


func test_no_shot_goes_through_a_civilian_until_it_is_gone() -> void:
	for of: StringName in [&"neutral", &"narn", Factions.EARTH_ALLIANCE]:
		var went: Dictionary = await _stand(of)
		assert_eq([went["shots"], went["hit"]], [0, 0], "a %s shuttle is in the way" % of)
		assert_gt(int(went["waits"]), 0)
		assert_gt(int(went["after"]), 0, "it fires once the line is clear")


func test_with_nobody_or_an_enemy_in_the_way_it_fires() -> void:
	for of: StringName in [&"", Factions.RAIDERS]:
		var went: Dictionary = await _stand(of)
		assert_gt(int(went["shots"]), 0)
		assert_eq(int(went["waits"]), 0)


func test_with_friendly_fire_off_or_its_pilot_on_the_trigger_nothing_is_held() -> void:
	assert_gt(int((await _stand(&"neutral", true))["shots"]), 0, "the pilot's own shot")
	Settings.set_value(&"friendly_fire", false)
	assert_gt(int((await _stand(&"neutral"))["shots"]), 0)


func test_it_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _stand(&"neutral")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _stand(&"neutral", false, other[0], other[1])
		assert_eq(one["trail"], again["trail"], "every tick alike, %s" % [other])
