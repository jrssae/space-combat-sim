extends GutTest
## The departure vortex held open for the player's following wingmen (M8-T17; maintainer, 2026-11-20), on the real main scene:
## under FORM ON ME it stays open while a wingman inside the group's window (`GateJump.FOLLOW_WINDOW_S`) is on its way in, with the camera outside on
## the gate and no black, and closes after the last is through; wingmen in formation trail the player through within seconds; it never waits for a wingman out of range; it closes at once
## when a wingman it waits for dies or the order changes. The hold films the wingmen zoomed out (Q161).

const STARFURY_SPEC: String = "res://assets/ships/starfury_aurora.tres"
## A straggler is put this far in front of the mouth as the player crosses it, so the hold lasts long enough to watch.
const STRAGGLER_M: float = 2400.0

var main: Main
var gate: Jumpgate
var wing: Wing


# A full-run file: runs with GUT_FULL=1 (`scripts/run_tests.sh --full`, CI's nightly and manual runs), skipped in the gate.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return FullTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _start() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	gate = main.gates.gate()
	wing = main.wings.player_wing()


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _until(done: Callable, limit: int) -> bool:
	for i: int in limit:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _ally(name: String, at: Vector3, forward: Vector3, slot: int) -> Combatant:
	var ally: Combatant = ShipAssembly.build(load(STARFURY_SPEC) as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: name,
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	main.world.spawn(ally.ship, main.world.to_universe(at), Basis.looking_at(forward, Vector3.UP))
	ally.ship.linear_velocity = main.world.rest_velocity()
	ally.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, UniversePos.new(),
			hash(name))["brain"] as AiPilot
	ally.ship.tier_exempt = true
	assert_eq(main.wings.add_member(wing, ally), slot)
	return ally


# Two wingmen in their slots beside the player 1.9 km in front of the gate, under FORM ON ME, and the jump started.
func _jump_with_wingmen() -> Array[Combatant]:
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(2)
	var basis: Basis = main.ship.global_basis
	var out: Array[Combatant] = []
	for slot: int in [1, 2]:
		var at: Vector3 = Formation.slot_point(main.ship.global_position, -basis.z, basis.y, wing.slot_offset(slot))
		out.append(_ally(wing.callsign(slot), at, -basis.z, slot))
	assert_true(DebugConsole.registry.execute("wing order form")[0].ok)
	await _ticks(10)
	assert_eq(main.gates.start_jump(gate), "")
	return out


# Q161, measured on screen each tick of the hold: the camera's least distance to any wingman and the largest share of the
# picture's height (inside the letterbox) a wingman's hull spans, kept in `worst` with the take on screen then.
func _watch_wingmen(wingmen: Array[Combatant], worst: Dictionary) -> void:
	var camera: Camera3D = main.camera_rig.cinematic_camera
	var take: String = String(main.camera_rig.playing_shot().id) if main.camera_rig.playing_shot() != null else ""
	for c: Combatant in wingmen:
		if not c.ship.visible:
			continue
		var distance: float = camera.global_position.distance_to(c.ship.global_position)
		if distance < float(worst.get("distance_m", INF)):
			worst["distance_m"] = distance
			worst["distance_take"] = take
		var low: float = INF
		var high: float = -INF
		var box: AABB = _hull_box(c.ship)
		for i: int in 8:
			var corner: Vector3 = camera.global_transform.affine_inverse() * (c.ship.global_transform * box.get_endpoint(i))
			if corner.z >= 0.0:
				low = INF
				break
			low = minf(low, corner.y / -corner.z)
			high = maxf(high, corner.y / -corner.z)
		var share: float = (high - low) / (2.0 * tan(deg_to_rad(camera.fov) * 0.5) * 0.76) if is_finite(low) else 0.0
		if share > float(worst.get("share", 0.0)):
			worst["share"] = share
			worst["share_take"] = take


# A ship's hull in its own frame: the box around its meshes (not its lights or trails).
func _hull_box(ship: Ship) -> AABB:
	var box := AABB()
	for node: Node in ship.find_children("*", "MeshInstance3D", true, false):
		var visual := node as MeshInstance3D
		var part: AABB = ship.global_transform.affine_inverse() * (visual.global_transform * visual.get_aabb())
		box = part if box.size == Vector3.ZERO else box.merge(part)
	return box


func _assert_zoomed_out(worst: Dictionary) -> void:
	gut.p("hold: nearest wingman %.0f m (%s), largest %.1f%% of the picture's height (%s)" % [float(worst.get("distance_m", INF)),
			worst.get("distance_take", ""), float(worst.get("share", 0.0)) * 100.0, worst.get("share_take", "")])
	assert_gte(float(worst.get("distance_m", INF)), GateShotPool.HOLD_WINGMAN_CLEAR_M, "the hold's camera stays clear of the wingmen")
	assert_lte(float(worst.get("share", 0.0)), GateShotPool.HOLD_WINGMAN_SHARE, "and never films one close up")


# Waits for the run-in to start (the followers just handed to the gate), then puts `c` `distance_m` in front of the mouth on the
# axis, at rest: a wingman that has a way to go.
func _straggle(c: Combatant, distance_m: float) -> void:
	assert_true(await _until(func() -> bool: return main.gates.wing_jump._sent_all, 60 * 60), "the run-in started")
	var frame: Transform3D = gate.vortex.true_frame()
	c.ship.reset_to(Transform3D(Basis.looking_at(frame.basis.z, Vector3.UP), frame * Vector3(40.0, 0.0, -distance_m)))
	c.ship.linear_velocity = main.world.rest_velocity()


func test_the_vortex_stays_open_for_following_wingmen_with_the_camera_on_the_gate() -> void:
	await _start()
	var wingmen: Array[Combatant] = await _jump_with_wingmen()
	await _straggle(wingmen[1], STRAGGLER_M)
	var held_s: float = 0.0
	var black_seen: bool = false
	var camera_off: bool = false
	var closed_while_waiting: bool = false
	var takes: PackedStringArray = PackedStringArray()
	var hold_ended_pending: int = -1
	var worst: Dictionary = {}
	while main.gates.jump.is_active():
		await get_tree().physics_frame
		if main.gates.jump.state == GateJump.State.HOLD:
			held_s += 1.0 / 60.0
			_watch_wingmen(wingmen, worst)
			black_seen = black_seen or main.gates.jump.black_level > 0.0
			camera_off = camera_off or not main.camera_rig.is_playing_shot()
			if main.gates.wing_jump.holding() and not gate.vortex.is_open_for(JumpVortex.Direction.DEPARTURE):
				closed_while_waiting = true
		elif held_s > 0.0 and hold_ended_pending < 0:
			hold_ended_pending = main.gates.wing_jump.pending().size()
			takes = main.gates.shots.sequence()
	assert_gt(held_s, 3.0, "the vortex was held for the straggler (%.1f s)" % held_s)
	assert_lt(held_s, GateJump.HOLD_MAX_S, "and let go once it was through")
	assert_false(black_seen, "no black while held")
	assert_false(camera_off, "a take on screen the whole hold")
	assert_false(closed_while_waiting, "open while a wingman was on its way")
	assert_eq(hold_ended_pending, 0, "the last was through before the black")
	var hold_takes: int = 0
	for take: String in takes:
		hold_takes += int(take.begins_with("%s/" % GateShotPool.HOLD))
	assert_gt(hold_takes, 1, "a long hold cuts between angles: %s" % " ".join(takes))
	_assert_zoomed_out(worst)
	assert_eq(main.gates.jump.completed, 1, "out and back (%s)" % main.gates.jump.ended_why)
	assert_eq(main.gates.wing_jump.carried, 2, "both came back out with the player")
	for c: Combatant in wingmen:
		assert_false(c.damageable.hull.destroyed, "%s lived" % c.display_name)


func test_wingmen_in_formation_trail_the_player_through_and_the_hold_is_short() -> void:
	await _start()
	# The mouth's entry take, the one on screen as the hold opens, is one the gate's exterior is a new angle from, so the hold
	# opens outside the gate (the other entry takes: test_gate_hold_shots).
	assert_eq(main.gates.shots.pin("gate_side", "side_rim", "rim_entry"), "")
	var wingmen: Array[Combatant] = await _jump_with_wingmen()
	var held_s: float = 0.0
	var first_hold_take: String = ""
	var worst: Dictionary = {}
	while main.gates.jump.is_active():
		await get_tree().physics_frame
		if main.gates.jump.state == GateJump.State.HOLD:
			held_s += 1.0 / 60.0
			_watch_wingmen(wingmen, worst)
			assert_eq(main.gates.jump.black_level, 0.0)
			if first_hold_take.is_empty():
				var seq: PackedStringArray = main.gates.shots.sequence()
				first_hold_take = seq[seq.size() - 1] if not seq.is_empty() else ""
	assert_between(held_s, 2.0, 8.0, "a short hold, the wingmen close behind the player (%.1f s)" % held_s)
	assert_eq(first_hold_take, "%s/exterior" % GateShotPool.HOLD, "outside the gate first")
	_assert_zoomed_out(worst)
	assert_eq(main.gates.wing_jump.carried, 2, "both came back out with the player")
	for c: Combatant in wingmen:
		assert_false(c.damageable.hull.destroyed, "%s lived" % c.display_name)


func test_a_far_wingman_stays_as_the_run_in_starts() -> void:
	await _start()
	var wingmen: Array[Combatant] = await _jump_with_wingmen()
	var far: Combatant = wingmen[1]
	var frame: Transform3D = gate.vortex.true_frame()
	far.ship.tier_exempt = true
	assert_true(await _until(func() -> bool:
		# Its run to the mouth at the run-in's top speed ends well past the window.
		var out_m: float = (GateJump.FOLLOW_WINDOW_S + 30.0) * Jumpgate.AI_RUN_IN_MPS
		far.ship.reset_to(Transform3D(far.ship.global_basis, frame * Vector3(0.0, 2000.0, -out_m)))
		far.ship.linear_velocity = main.world.rest_velocity()
		return main.gates.wing_jump._sent_all, 60 * 60), "the run-in started")
	assert_false(main.gates.wing_jump.sent.has(far), "the far one is not waited for")
	assert_false(gate.vortex.spares(far.ship), "and keeps clear like every AI pilot")
	assert_true(main.gates.wing_jump.stayed.has(far) and wing.leader_away, "it stays: the wing breaks off while the player is away")
	var held_s: float = 0.0
	while main.gates.jump.is_active():
		await get_tree().physics_frame
		held_s += 1.0 / 60.0 if main.gates.jump.state == GateJump.State.HOLD else 0.0
	assert_lt(held_s, 6.0, "the hold was for the near one only (%.1f s)" % held_s)
	assert_eq(main.gates.wing_jump.carried, 1, "the near one came back out with the player")
	assert_false(far.damageable.hull.destroyed)


func test_the_hold_ends_at_once_when_a_waited_for_wingman_dies() -> void:
	await _start()
	var wingmen: Array[Combatant] = await _jump_with_wingmen()
	await _straggle(wingmen[1], STRAGGLER_M)
	assert_true(await _until(func() -> bool: return main.gates.jump.state == GateJump.State.HOLD, 60 * 10), "held")
	await _ticks(30)
	assert_true(main.gates.wing_jump.holding(), "still waiting for the straggler")
	wingmen[1].damageable.kill(HitInfo.CAUSE_VORTEX)
	assert_true(await _until(func() -> bool: return main.gates.wing_jump.called_off == 1, 5), "the hold was called off at once")
	assert_false(main.gates.wing_jump.holding(), "nobody else is waited for")
	assert_true(await _until(func() -> bool: return main.gates.jump.state != GateJump.State.HOLD, 60 * 4),
			"the vortex folded and the jump went on")
	assert_true(await _until(func() -> bool: return not main.gates.jump.is_active(), 60 * 30))
	assert_eq(main.gates.jump.completed, 1)


func test_the_hold_ends_at_once_when_the_order_changes() -> void:
	await _start()
	var wingmen: Array[Combatant] = await _jump_with_wingmen()
	await _straggle(wingmen[1], STRAGGLER_M)
	assert_true(await _until(func() -> bool: return main.gates.jump.state == GateJump.State.HOLD, 60 * 10), "held")
	await _ticks(30)
	assert_true(main.gates.wing_jump.holding())
	assert_true(DebugConsole.registry.execute("wing order engage")[0].ok)
	assert_true(await _until(func() -> bool: return not main.gates.wing_jump.holding(), 5), "nobody else is waited for")
	assert_true(await _until(func() -> bool: return main.gates.jump.state != GateJump.State.HOLD, 60 * 4))
	assert_true(await _until(func() -> bool: return not main.gates.jump.is_active(), 60 * 30))
	assert_eq(main.gates.jump.completed, 1)
	assert_false(wingmen[1].damageable.hull.destroyed, "the one left outside kept clear and lived")
