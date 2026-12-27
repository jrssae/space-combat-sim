extends GutTest
## A wing by itself leaves its enemy's ships without a gun alone, near the player and far out: it goes for an armed one beside it, and flies
## its patrol once nothing else is left. A pilot sent at one attacks it, and raiders hunt it. The same with 1 and 6 threads, threaded or delayed.

const SHUTTLE: StringName = &"centauri_shuttle"
const FREIGHTER: StringName = &"centauri_brezebel"
const FAR_M: float = 45000.0
const SPEED_UP: float = 8.0

var tw: TierWorld = null
var _saved: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	_saved = TierWorld.save_settings()
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(2.0 * SPEED_UP)


func after_each() -> void:
	_close()
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _close() -> void:
	if tw != null:
		tw.free_world()
	tw = null


# `seconds` of three pilots of `type`, told `more`, beside a Centauri shuttle without a gun and, when `armed`, a freighter with turrets beyond
# it; their people are at war with the Centauri. What they hit and had for a target, how far they flew along their patrol, and where all stand.
func _meet(type: StringName, far: bool, armed: bool, more: Dictionary = {}, seconds: float = 20.0, threads: int = 6,
		step: StringName = &"threaded") -> Dictionary:
	_close()
	Settings.set_value(&"sim_step", step)
	Settings.set_value(&"perf_threads", threads)
	await get_tree().physics_frame  # every world starts on the same side of a tick
	SimClock.reset()
	Factions.reset()
	Factions.table().set_relation(ShipCatalog.faction_for(type), ShipCatalog.faction_for(SHUTTLE), Factions.Relation.HOSTILE)
	ContactScan.invalidate()
	TierWorld.set_tier(15000.0 if far else 0.0)
	tw = TierWorld.new()
	tw.build(self, 3, 3)
	var at := Vector3(0.0, 0.0, -FAR_M if far else -8000.0)
	var others: Dictionary[StringName, Combatant] = {SHUTTLE: _civilian(SHUTTLE, at)}
	if armed:
		others[FREIGHTER] = _civilian(FREIGHTER, at + Vector3(300.0, 0.0, -1200.0))
	var wing: Array[Combatant] = []
	for k: int in 3:
		var place: Vector3 = at + Vector3(-250.0 + 250.0 * k, 0.0, 1500.0)
		var spec: Dictionary = {"type": "ai", "profile": "raider" if type == ShipPool.DEFAULT_TYPE else "ally_starfury",
				"patrol": {"cruise_mps": 80.0, "waypoints": [[0, 0, 0], [0, 2000, 0], [0, 9000, 0]]}}
		spec.merge(more, true)
		var brain := BrainFactory.from_behaviour(spec, tw.world.to_universe(place), 70 + k)["brain"] as PilotBrain
		wing.append(tw.pool.acquire("WING %d" % (k + 1), tw.world.to_universe(place), Basis.IDENTITY, Vector3.ZERO, brain, type))
	var aimed: Dictionary[StringName, int] = {SHUTTLE: 0, FREIGHTER: 0}
	for t: int in int(seconds * 60.0):
		await get_tree().physics_frame
		for c: Combatant in wing:
			for each: StringName in others:
				aimed[each] += 1 if (c.driver.brain as AiPilot).wanted_target_id == others[each].targetable.get_instance_id() else 0
	var stands := PackedStringArray()
	for c: Combatant in wing + others.values():
		stands.append(str(TierDirector.flying_position(c.ship)))
	var out: Dictionary = {"stands": " ".join(stands), "far": others[SHUTTLE].ship.has_meta(TierDirector.TIER_META),
			"up_m": TierDirector.flying_position(wing[0].ship).y}
	for each: StringName in [SHUTTLE, FREIGHTER]:
		out[each] = [aimed[each], tw.hits_by_target.get(others[each].ship.get_instance_id(), 0) if others.has(each) else 0]
	gut.p("%s %s, %s: shuttle %s, freighter %s (ticks aimed at, hits), %.0f m up its patrol" % [type, "far" if far else "near", more, out[SHUTTLE],
			out[FREIGHTER], out["up_m"]])
	return out


# A Centauri civilian of `type` at `at` that lies still and that nothing hurts.
func _civilian(type: StringName, at: Vector3) -> Combatant:
	tw.pool.prepare(type, 1)
	var c: Combatant = tw.pool.acquire(String(type), tw.world.to_universe(at), Basis.IDENTITY, Vector3.ZERO, null, type)
	c.damageable.invulnerable = true
	c.damageable.hit_taken.connect(tw._on_hull_hit.bind(c.ship.get_instance_id()))
	return c


func test_a_wing_goes_past_a_shuttle_for_an_armed_freighter() -> void:
	for far: bool in [false, true]:
		var went: Dictionary = await _meet(ShipPool.ALLY_TYPE, far, true)
		assert_eq(went["far"], far, "it flew where it should")
		assert_eq(went[SHUTTLE][0], 0, "nobody aims at the shuttle")
		assert_gt(int(went[FREIGHTER][0]), 0, "the freighter with turrets is an enemy like any other")


func test_with_only_a_shuttle_left_it_flies_its_patrol() -> void:
	for far: bool in [false, true]:
		var went: Dictionary = await _meet(ShipPool.ALLY_TYPE, far, false, {}, 40.0)
		assert_eq(went[SHUTTLE], [0, 0])
		assert_gt(float(went["up_m"]), 1000.0, "past its first waypoint and on")


func test_one_sent_at_the_shuttle_attacks_it() -> void:
	for far: bool in [false, true]:
		var went: Dictionary = await _meet(ShipPool.ALLY_TYPE, far, false, {"objective": String(SHUTTLE)})
		assert_gt(int(went[SHUTTLE][1]), 0, "an order still counts")


func test_raiders_hunt_the_shuttle() -> void:
	for far: bool in [false, true]:
		var went: Dictionary = await _meet(ShipPool.DEFAULT_TYPE, far, false)
		assert_gt(int(went[SHUTTLE][0]), 0)


func test_it_is_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	for far: bool in [false, true]:
		var one: Dictionary = await _meet(ShipPool.ALLY_TYPE, far, true, {}, 12.0, 1)
		for other: Array in [[6, &"threaded"], [1, &"delayed"], [6, &"delayed"]]:
			var again: Dictionary = await _meet(ShipPool.ALLY_TYPE, far, true, {}, 12.0, other[0], other[1])
			assert_eq(again, one, "%s, %s" % ["far" if far else "near", other])
