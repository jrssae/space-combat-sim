extends TestSteps
## The Omega and the Nova brake on the two ovals of their bows, in the real main scene: three tenths of full ahead each, with the bow
## held and without a turn. Each oval burns while the ship brakes and is dark otherwise; one lost takes its half of the braking, both take
## all of it, and the helm turns about then (on a ship whose ovals lie where she outlives the loss). The Explorer brakes the same way on the
## two round tubes of her bow, both to starboard, and her nose stays steady. A main engine lost takes none. Every other hull brakes as it did. How it looks is (H).

const HULLS: Array[StringName] = [&"ea_omega", &"ea_nova"]
const EXPLORER: StringName = &"ea_explorer"
## Both ovals' push, of the main engines' at full.
const BRAKE_SHARE: float = 0.6
const SPEED_UP: float = 4.0
const FROM_MPS: float = 120.0
const STOPPED_MPS: float = 1.0
## A braking ship's bow stays this near its course, deg, and turns no faster than this, deg/s.
const HELD_DEG: float = 0.2
const STILL_DPS: float = 0.1

var main: Main = null
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_speed(1.0)
	DebugConsole.flags.invulnerable = false


func _speed(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(_rate_backup * times)
	Engine.time_scale = _scale_backup * times
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(times))


func _main(player: StringName = ShipCatalog.PLAYER_TYPE) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.player_ship = player
	add_child_autofree(main)
	await _ticks(2)


# One of `type` above the player, flying ahead at `mps`.
func _spawn(type: StringName, mps: float = FROM_MPS, ahead_m: float = 0.0) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Test", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(0.0, 5000.0, -ahead_m)), Basis.IDENTITY)
	cap.linear_velocity = main.world.rest_velocity() + Vector3.FORWARD * mps
	cap.set_course(Vector3.FORWARD, cap.linear_velocity)
	await _ticks(2)
	return cap


# Made but not flown: how its drive is fitted, whatever is shot off it.
func _made(type: StringName) -> CapitalShip:
	return autofree(CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)) as CapitalShip


# What it can push back and ahead, m/s2.
static func _able(cap: CapitalShip) -> Vector2:
	var able: ShipCapability = ShipCapability.from_spec(cap.flight_spec, cap.layout)
	return Vector2(able.a_retro, able.a_main)


func test_both_brake_at_three_fifths_of_their_mains_from_the_ovals(type: StringName = use_parameters(HULLS)) -> void:
	var cap: CapitalShip = _made(type)
	var retros: Array = RetroEngines.of(cap.hardpoints())
	assert_eq(retros.size(), 2, "%s: two ovals (scripts/gen_assets.sh)" % type)
	var able: Vector2 = _able(cap)
	assert_almost_eq(able.x / able.y, BRAKE_SHARE, 1e-3)
	assert_almost_eq(able.x, 4.2, 0.02, "m/s2")
	var at := PackedVector3Array()
	for retro: Dictionary in retros:
		at.append(JsonFile.vec3(retro["position"]))
		assert_eq(JsonFile.vec3(retro["exhaust"]), Vector3.FORWARD, "%s blows ahead" % retro["name"])
		assert_almost_eq(RetroEngines.against_a_main(retro, cap.hardpoints(), cap.spec), 1.2, 2e-3, "%s: against one main engine" % retro["name"])
	for group: int in [ThrusterLayout.Group.R_RETRO, ThrusterLayout.Group.L_RETRO]:
		for i: int in cap.layout.nozzles_in_group(group):
			var nozzle: Vector3 = cap.layout.nozzle_positions[i]
			assert_true(at.has(nozzle), "it pushes from an oval")
			assert_eq(nozzle.x > 0.0, group == ThrusterLayout.Group.R_RETRO, "the one on its side")


func test_every_other_hull_keeps_its_stand_ins() -> void:
	var seen: int = 0
	for type: StringName in ShipCatalog.data().ids():
		if not ShipCatalog.is_capital(type) or HULLS.has(type) or type == EXPLORER:
			continue
		var cap: CapitalShip = _made(type)
		if cap == null:
			continue
		seen += 1
		assert_true(RetroEngines.of(cap.hardpoints()).is_empty(), "%s names no retros" % type)
		assert_null(CapitalRetros.retros_of(cap), "%s draws none" % type)
		var half: int = cap.layout.pod_count()
		for pod: int in half:
			assert_eq(cap.layout.nozzle_positions[pod + half], cap.layout.nozzle_positions[pod], "%s: at the main's place" % type)
	assert_gt(seen, 20)


func test_the_explorer_brakes_on_her_two_tubes_and_her_nose_stays_steady() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(EXPLORER, FROM_MPS, -4000.0)
	var able: Vector2 = _able(cap)
	assert_almost_eq(able.x / able.y, BRAKE_SHARE, 1e-3)
	assert_almost_eq(able.x, 1.8, 0.01, "m/s2")
	var at := Vector3.ZERO
	for retro: Dictionary in RetroEngines.of(cap.hardpoints()):
		at += 0.5 * JsonFile.vec3(retro["position"])
	assert_gt(at.x, 80.0, "both to starboard (scripts/gen_assets.sh)")
	for group: int in [ThrusterLayout.Group.R_RETRO, ThrusterLayout.Group.L_RETRO]:
		for i: int in cap.layout.nozzles_in_group(group):
			assert_almost_eq(cap.layout.nozzle_positions[i], at, Vector3.ONE * 0.01, "the whole push acts between them, where it really does")
	var retros: CapitalRetros = CapitalRetros.retros_of(cap)
	await _fly(1.0)
	assert_eq(retros.multimesh.visible_instance_count, 0, "dark as she coasts")
	var stop: Dictionary = await _stop(cap)
	gut.p("%s: %s" % [EXPLORER, stop])
	assert_lt(stop["off_deg"], HELD_DEG, "no turn")
	assert_lt(stop["turning_dps"], STILL_DPS)
	assert_almost_eq(stop["way_m"], FROM_MPS * FROM_MPS / 3.6, 0.05 * FROM_MPS * FROM_MPS / 3.6)
	assert_eq(stop["lit"], [1.0, 1.0] as Array[float], "both burn")
	assert_eq(stop["mains_lit"], 0.0)
	await _fly(3.0)
	assert_eq(retros.multimesh.visible_instance_count, 0, "dark at rest")


func test_the_explorer_outlives_her_bow_and_turns_about_to_brake_without_it() -> void:
	var cap: CapitalShip = _made(EXPLORER)
	var whole: Vector2 = _able(cap)
	cap.damage.hit_part("engine:engine_main_r", 1e9)
	assert_almost_eq(_able(cap).x, whole.x, 1e-3, "a main engine lost costs no braking")
	cap.damage.hit_part("bow", 1e9)
	assert_false(cap.damage.is_destroyed or cap.is_hulk())
	assert_eq(cap.flight_spec.pod_retro_thrust, 0.0, "both tubes are gone with the bow")
	assert_false(CapitalPropulsion.has_retros(cap.flight_spec))


func test_what_is_shot_off_takes_its_own_share_of_the_braking(type: StringName = use_parameters(HULLS)) -> void:
	var cap: CapitalShip = _made(type)
	var whole: Vector2 = _able(cap)
	cap.damage.hit_part("engine:engine_low_r", 1e9)
	assert_almost_eq(_able(cap).x, whole.x, 1e-3, "a main engine lost: it brakes as before")
	assert_almost_eq(_able(cap).y, 0.75 * whole.y, 1e-3, "and pushes ahead with three")
	for engine: String in cap.damage.engines:
		cap.damage.hit_part("engine:" + engine, 1e9)
	assert_almost_eq(_able(cap).x, whole.x, 1e-3, "every main lost: the ovals still brake")
	assert_eq(cap.flight_spec.pod_main_thrust, 0.0)
	cap = _made(type)
	cap.damage.hit_part(str(RetroEngines.of(cap.hardpoints())[0]["section"]), 1e9)
	assert_eq(cap.flight_spec.pod_retro_thrust, 0.0, "the section with both ovals lost")
	assert_false(CapitalPropulsion.has_retros(cap.flight_spec) or CapitalPropulsion.has_weak_retros(cap.flight_spec), "it turns about to brake")
	assert_almost_eq(_able(cap).y, whole.y, 1e-3, "its mains are whole")
	cap.damageable.restore()
	assert_almost_eq(_able(cap).x, whole.x, 1e-3, "made whole, it has its ovals again")


# Both ovals lie in the fuel section, whose loss blows the ship: here they are in the bow section, which a ship outlives.
func test_with_one_oval_left_it_brakes_at_half_with_its_bow_held(type: StringName = use_parameters(HULLS)) -> void:
	await _main()
	var cap: CapitalShip = await _spawn(type)
	var whole: Vector2 = _able(cap)
	_lose_in_bow(cap, 1)
	assert_almost_eq(_able(cap).x, 0.5 * whole.x, 1e-3)
	assert_true(CapitalPropulsion.has_retros(cap.flight_spec))
	var stop: Dictionary = await _stop(cap)
	assert_lt(stop["off_deg"], HELD_DEG, "the thrusters hold against the one oval")
	assert_almost_eq(stop["way_m"], FROM_MPS * FROM_MPS / whole.x, 0.08 * FROM_MPS * FROM_MPS / whole.x)
	assert_eq(stop["lit"], [0.0, 1.0] as Array[float], "only the other one burns")


func test_it_stops_on_its_ovals_without_turning(type: StringName = use_parameters(HULLS)) -> void:
	await _main()
	var cap: CapitalShip = await _spawn(type)
	var retros: CapitalRetros = CapitalRetros.retros_of(cap)
	await _fly(1.0)
	assert_eq([retros.glow_level(0), retros.glow_level(1), retros.multimesh.visible_instance_count], [0.0, 0.0, 0], "dark as it coasts")
	var stop: Dictionary = await _stop(cap)
	gut.p("%s: from %.0f m/s in %.1f s over %.0f m, the bow %.3f deg off at most" % [type, FROM_MPS, stop["took_s"], stop["way_m"], stop["off_deg"]])
	assert_lt(stop["off_deg"], HELD_DEG, "no turn")
	assert_lt(stop["turning_dps"], STILL_DPS)
	assert_almost_eq(stop["way_m"], FROM_MPS * FROM_MPS / 2.0 / 4.2, 0.08 * FROM_MPS * FROM_MPS / 2.0 / 4.2)
	assert_eq(stop["lit"], [1.0, 1.0] as Array[float], "both burn")
	assert_eq(stop["mains_lit"], 0.0, "and no main engine")
	await _fly(3.0)
	assert_eq([retros.glow_level(0), retros.glow_level(1), retros.multimesh.visible_instance_count], [0.0, 0.0, 0], "dark at rest")


func test_without_its_ovals_it_turns_about_and_burns() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(&"ea_nova")
	_lose_in_bow(cap, 2)
	assert_false(cap.is_hulk() or cap.damage.is_destroyed)
	cap.set_course(Vector3.FORWARD, main.world.rest_velocity())
	_speed(SPEED_UP)
	var flipped: bool = false
	for _i: int in 3000:
		await get_tree().physics_frame
		flipped = flipped or (-cap.global_basis.z).z > 0.95
		if flipped and (cap.linear_velocity - main.world.rest_velocity()).length() < 4.0:
			break
	assert_true(flipped, "turned end for end")
	assert_lt((cap.linear_velocity - main.world.rest_velocity()).length(), 4.0, "and stopped")


func test_each_plume_fills_its_mouth_and_blows_ahead(type: StringName = use_parameters([&"ea_omega", &"ea_nova", EXPLORER])) -> void:
	var cap: CapitalShip = _made(type)
	add_child(cap)
	var retros: CapitalRetros = CapitalRetros.retros_of(cap)
	var mains: CapitalPlumes = CapitalPlumes.of(cap)
	assert_eq(retros.glow_color, mains.glow_color, "in the ship's own engine color")
	for i: int in 2:
		var retro: Dictionary = RetroEngines.of(cap.hardpoints())[i]
		var seat: Transform3D = retros.instance_transform(i)
		assert_almost_eq(seat.origin, JsonFile.vec3(retro["position"]), Vector3.ONE * 0.01, "at its mouth")
		assert_almost_eq(seat.basis.y.normalized(), Vector3.FORWARD, Vector3.ONE * 1e-5)
		var half: Array = retro["throat"]["half_m"]
		assert_almost_eq(Vector2(seat.basis.x.length(), seat.basis.z.length()), Vector2(half[0], half[1]), Vector2.ONE * 0.01, "as wide and high as the oval")
		assert_almost_eq(absf(seat.basis.z.normalized().y), 1.0, 1e-5, "its height upright")
		assert_lt(seat.basis.y.length(), mains.instance_transform(0).basis.y.length(), "shorter than a main engine's")
		if type == EXPLORER:
			assert_between(retros.instance_color(i).r, 0.0, 1.0, "a round mouth")
		else:
			assert_between(retros.instance_color(i).r, 4.0, 5.0, "a mouth with straight sides and round ends")
	remove_child(cap)


func test_the_players_ship_plans_with_the_ovals_it_has() -> void:
	await _main(&"ea_omega")
	var seat := main.ship as FlownCapital
	var able: ShipCapability = seat.capability()
	assert_almost_eq(able.a_retro, 4.2, 0.02)
	watch_signals(able)
	_lose_in_bow(seat.capital, 2)
	assert_lt(able.a_retro, 0.02, "the autopilot knows in the same tick")
	assert_signal_emitted(able, "changed")


# Puts `count` of `cap`'s ovals in its bow section and destroys that.
func _lose_in_bow(cap: CapitalShip, count: int) -> void:
	for i: int in count:
		(cap.hardpoints()[RetroEngines.KEY][i] as Dictionary)["section"] = "bow"
	cap.damage.hit_part("bow", 1e9)
	cap.damage.drive_changed.emit()


# Lets `cap` stop where its course has it: how long it takes, over what way, how far its bow leaves the course, and the most the ovals
# and the mains show.
func _stop(cap: CapitalShip) -> Dictionary:
	var rest: Vector3 = main.world.rest_velocity()
	cap.linear_velocity = rest + Vector3.FORWARD * FROM_MPS
	cap.set_course(Vector3.FORWARD, rest)
	var out: Dictionary = {"took_s": INF, "way_m": 0.0, "off_deg": 0.0, "turning_dps": 0.0, "lit": [0.0, 0.0] as Array[float], "mains_lit": 0.0}
	_speed(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 120.0:
		await get_tree().physics_frame
		var moving: Vector3 = cap.linear_velocity - rest
		out["way_m"] += moving.length() * get_physics_process_delta_time()
		out["off_deg"] = maxf(out["off_deg"], rad_to_deg((-cap.global_basis.z).angle_to(Vector3.FORWARD)))
		out["turning_dps"] = maxf(out["turning_dps"], rad_to_deg(cap.angular_velocity.length()))
		for i: int in 2:
			out["lit"][i] = maxf(out["lit"][i], CapitalRetros.retros_of(cap).glow_level(i))
		out["mains_lit"] = maxf(out["mains_lit"], CapitalPlumes.of(cap).glow_level(0))
		if moving.length() < STOPPED_MPS:
			out["took_s"] = SimClock.now() - t0
			break
	_speed(1.0)
	assert_lt(out["took_s"], 120.0, "it stops")
	return out


func _fly(seconds: float) -> void:
	_speed(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().process_frame
	_speed(1.0)
