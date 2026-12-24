extends GutTest
## The EA torpedo in play: it leaves its tube slowly, turns sharply while slow and speeds up, so tubes that point straight up strike
## a ship close abreast and one below. A stand-in: the Hyperion with its two torpedo tubes turned up, in its back.

## Where the tubes are, beside the dome on its deck, body frame.
const TUBE_AT := Vector3(12.0, 68.0, -211.0)
const TICKS_PER_S: int = 60

var main: Main = null


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 7
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = TICKS_PER_S
	DebugConsole.flags.invulnerable = false


## `cap` with its torpedo tubes pointing straight up out of its back, before it is spawned.
static func with_tubes(cap: CapitalShip) -> CapitalShip:
	var hardpoints: Dictionary = cap.hardpoints().duplicate(true)
	for w: Dictionary in hardpoints["weapons"]:
		if str(w["weapon"]) == "ea_torpedo":
			var side: float = signf(float((w["position"] as Array)[0]))
			w.merge({"position": [side * TUBE_AT.x, TUBE_AT.y, TUBE_AT.z], "forward": [0.0, 1.0, 0.0], "up": [0.0, 0.0, -1.0], "arc_deg": 125.0}, true)
	cap._hardpoints = hardpoints
	return cap


# The stand-in and a silent hostile Omega beside it, `abreast_m` off and `below_m` lower, both still and with no wings out.
func _pair(abreast_m: float, below_m: float) -> Array[CapitalShip]:
	var rest: Vector3 = main.world.rest_velocity()
	var out: Array[CapitalShip] = []
	for type: StringName in [&"ea_hyperion", &"ea_omega"]:
		var ours: bool = out.is_empty()
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE if ours else Factions.RAIDERS, "Ship %d" % out.size(), rest)
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
		if cap == null:
			return []
		var nose: Basis = main.ship.global_basis
		var at: Vector3 = main.ship.global_position - nose.z * 4000.0
		main.world.spawn(with_tubes(cap) if ours else cap, main.world.to_universe(at if ours else at + nose.x * abreast_m - nose.y * below_m), nose)
		out.append(cap)
	await wait_physics_frames(1)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	guns.hold(out[1], true)
	guns.hold_interceptors(out[1], true)
	guns.reset_stats()
	CapitalBeams.of(main.world).hold(out[0], true)
	for cap: CapitalShip in out:
		if cap.hangar != null:
			cap.hangar.empty()
	return out


# Where the torpedoes in flight are (World), by the instance each is drawn in.
func _rounds() -> PackedVector3Array:
	var out := PackedVector3Array()
	var look: int = BoltMesh.look_for(WeaponSpec.of_weapon(&"ea_torpedo"))
	var rows: PackedFloat32Array = SimCore.for_tree(get_tree()).core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	for k: int in rows.size() / 12:
		out.append(Vector3(rows[12 * k + 3], rows[12 * k + 7], rows[12 * k + 11]))
	return out


# The first round's speed now, m/s, against `base`, its ship's velocity as it left.
func _speed(base: Vector3) -> float:
	var before: Vector3 = _rounds()[0]
	var from_s: float = SimClock.now()
	await wait_physics_frames(6)
	return ((_rounds()[0] - before) / (SimClock.now() - from_s) - base).length()


func test_a_torpedo_leaves_slowly_and_reaches_its_top_speed_in_six_seconds() -> void:
	var pair: Array[CapitalShip] = await _pair(3000.0, 0.0)
	if pair.is_empty():
		return
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for t: int in 300:
		if guns.missiles_in_flight() > 0:
			break
		await wait_physics_frames(1)
	var base: Vector3 = pair[0].linear_velocity
	await wait_physics_frames(6)
	assert_eq(guns.missiles_launched, 2, "one from each tube")
	var first: float = await _speed(base)
	assert_between(first, 50.0, 62.0, "slow out of its tube")
	await wait_physics_frames(roundi(6.2 * TICKS_PER_S))
	var then: float = await _speed(base)
	assert_almost_eq(then, 250.0, 3.0, "at its top speed")


func test_tubes_that_point_up_strike_a_ship_close_abreast_and_one_below() -> void:
	var ends: Array = []
	for place: Vector2 in [Vector2(600.0, 0.0), Vector2(1100.0, 500.0)]:
		var pair: Array[CapitalShip] = await _pair(place.x, place.y)
		if pair.is_empty():
			return
		var blasts: Array = []
		pair[1].damageable.hits_landed.connect(func(summary: HitSummary) -> void:
			if summary.cause == HitInfo.CAUSE_BLAST and summary.attackers.has(pair[0].get_instance_id()):
				blasts.append(summary.damage))
		Engine.physics_ticks_per_second = TICKS_PER_S * 4
		Engine.time_scale = 4.0
		var t0: float = SimClock.now()
		while SimClock.now() - t0 < 14.0:
			await get_tree().physics_frame
		Engine.time_scale = 1.0
		Engine.physics_ticks_per_second = TICKS_PER_S
		var guns: CapitalGuns = CapitalGuns.of(main.world)
		ends.append([place, blasts.size(), guns.missiles_launched, guns.missiles_in_flight()])
		assert_gt(blasts.size(), 0, "its warheads land: %s" % [ends[-1]])
		assert_eq(guns.missiles_in_flight(), 0, "none flies past: %s" % [ends[-1]])
		for cap: CapitalShip in pair:
			cap.queue_free()
		await wait_physics_frames(3)
	gut.p("tubes: %s" % [ends])
