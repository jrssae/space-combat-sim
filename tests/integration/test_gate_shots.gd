extends GutTest
## The gate jump's camera takes against the real gate (M8-T29): every take in the pools keeps its camera clear of the gate's arms
## and in sight of the ship, along the predicted run-in at several ways the line-up can hand the ship over (roll, offset from the
## axis, speed) and along the way back out; a camera inside an arm, or a planet over the gate, rules a take out; a whole jump is
## cut into takes under 3 s, never the same take twice in a row, the entry held by a take made for it, and the ring's flash ends
## the run-in's last take with a hard cut to the arrival side; no cut of a jump lands on nearly the angle before it (maintainer,
## 2026-12-03).

var main: Main
var gate: Jumpgate


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	if main != null and is_instance_valid(main):
		main.gates.jump_gate = null
	ContactScan.invalidate()


func _start() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	for i: int in 3:
		await get_tree().physics_frame
	gate = main.gates.gate()
	main.gates.jump_gate = gate


# The ship where the line-up hands it to the run-in: the departure point, `side_m` off the axis, rolled `roll_deg`, at `speed`.
func _hand_over(roll_deg: float, side_m: float, speed: float) -> Dictionary:
	var at: Vector3 = gate.global_transform * (gate.departure_point + Vector3(side_m, 0.0, 0.0))
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var nose := Basis.looking_at(axis, gate.global_basis.y).rotated(axis, deg_to_rad(roll_deg))
	main.ship.reset_to(Transform3D(nose, at))
	main.ship.linear_velocity = main.world.anchored_velocity() + axis * speed
	await get_tree().physics_frame
	main.ship.linear_velocity = main.world.anchored_velocity() + axis * speed
	return main.gates._shot_context(main.gates._predicted_arrival_s())


func test_every_take_keeps_clear_at_several_hand_overs() -> void:
	await _start()
	var pool: GateShotPool = main.gates.shots.pool
	for case: Array in [[0.0, 0.0, 250.0], [90.0, 0.0, 250.0], [180.0, 120.0, 80.0], [-45.0, -150.0, 300.0], [30.0, 60.0, 150.0]]:
		var ctx: Dictionary = await _hand_over(case[0], case[1], case[2])
		for slot: StringName in [GateShotPool.APPROACH, GateShotPool.MOUTH]:
			for id: String in pool.ids(slot):
				assert_true(main.gates.shots.is_clear(slot, id, ctx), "%s %s clear: roll %.0f, %.0f m off, %.0f m/s (arrival %.1f s)" % [
						slot, id, case[0], case[1], case[2], float(ctx["arrival_s"])])
	var back: Dictionary = main.gates._arrival_context()
	for slot: StringName in [GateShotPool.ARRIVAL_OPEN, GateShotPool.ARRIVAL_OUT]:
		for id: String in pool.ids(slot):
			assert_true(main.gates.shots.arrival_clear(slot, id, back), "%s %s clear" % [slot, id])


func test_a_camera_in_an_arm_or_a_planet_over_the_gate_rules_takes_out() -> void:
	await _start()
	var ctx: Dictionary = await _hand_over(0.0, 0.0, 250.0)
	var space: PhysicsDirectSpaceState3D = ctx["space"]
	var arm: CollisionShape3D = null
	for child: Node in gate.collision_body.get_children():
		if child is CollisionShape3D:
			arm = child
			break
	assert_not_null(arm, "the gate's arms collide")
	assert_true(GateShotClearance.inside(space, arm.global_position, main.ship), "a camera in an arm is inside")
	assert_false(GateShotClearance.inside(space, gate.global_transform * Vector3(0.0, 0.0, -3000.0), main.ship), "in front is clear")
	var planet := ReferenceFrame.Candidate.new()
	planet.position = gate.global_position
	planet.radius_m = 6000.0
	var under: Dictionary = ctx.duplicate()
	under["planet"] = planet
	for id: String in main.gates.shots.pool.ids(GateShotPool.APPROACH):
		assert_false(main.gates.shots.is_clear(GateShotPool.APPROACH, id, under), "%s inside a planet: ruled out" % id)


# A whole jump's cutting, from the predicted run-in to control's return, on the director's clock: every take under 3 s.
func test_a_jump_is_cut_into_short_takes_that_never_repeat_back_to_back() -> void:
	await _start()
	var ctx: Dictionary = await _hand_over(0.0, 0.0, 250.0)
	var back: Dictionary = main.gates._arrival_context()
	var arrival: float = ctx["arrival_s"]
	var director := GateShotDirector.new()
	var features := PackedStringArray()  # shot ids allowed up to 5 s
	for slot: StringName in GateShotPool.SLOTS:
		for id: String in director.pool.ids(slot):
			if director.pool.is_feature(slot, id):
				features.append("gate_%s_%s" % [slot, id])
	var openings: Array[String] = []
	for jump: int in 8:
		var starts: Array[float] = []
		var limits: Array[float] = []
		var play: Callable = func(shot: CinematicShot) -> void:
			starts.append(director.clock_s)
			limits.append(5.0 if String(shot.id) in features else 3.0)
		var dt: float = 1.0 / 60.0
		openings.append(director.begin(ctx, play))
		while director.clock_s < arrival + GateShotDirector.FUNNEL_S:
			director.tick(dt, play)
		var takes_before_ring: int = director.played.size()
		director.on_through(play)
		for i: int in roundi(GateJump.RING_HOLD_S / dt):
			director.tick(dt, play)
		assert_eq(director.played.size(), takes_before_ring, "jump %d: no cut during the ring's flash" % jump)
		_assert_short(starts, limits, director.clock_s, "jump %d run-in" % jump)
		starts.clear()
		limits.clear()
		director.begin_arrival(back, play)
		for i: int in roundi(GateShotDirector.OPEN_S / dt):
			director.tick(dt, play)
		_assert_short(starts, limits, director.clock_s, "jump %d opening" % jump)
		starts.clear()
		limits.clear()
		for i: int in roundi(12.0 / dt):
			director.on_placed(play)  # the host asks every tick once the ship is out; it cuts when the take on screen has had 1 s
			director.tick(dt, play)
		_assert_short(starts, limits, director.clock_s, "jump %d way out" % jump)
		var takes: PackedStringArray = director.sequence()
		for i: int in range(1, takes.size()):
			assert_ne(takes[i], takes[i - 1], "jump %d: %s twice in a row" % [jump, takes[i]])
		var mouth_at: float = -1.0
		var entry_take: String = ""
		for take: Dictionary in director.played:
			if take["slot"] == GateShotPool.MOUTH and mouth_at < 0.0:
				mouth_at = take["at_s"]
			if take["slot"] == GateShotPool.MOUTH and float(take["at_s"]) <= arrival:
				entry_take = take["id"]
		var forming_at: float = GateShotForming.departure_window(ctx)[0]  # the mouth opens on the gate activating (Q156)
		assert_almost_eq(mouth_at, minf(director.pool.cut_s(arrival), forming_at), 0.05,
				"jump %d: the mouth takes start on the predicted arrival's clock" % jump)
		assert_eq(director.pool.when(GateShotPool.MOUTH, entry_take), GateShotPool.ENTRY, "jump %d: the entry held by %s" % [jump, entry_take])
		for before: int in range(maxi(jump - GateShotDirector.OPENER_WINDOW, 0), jump):
			assert_ne(openings[jump], openings[before], "jump %d opens as jump %d did" % [jump, before])
		assert_true(director.pool.opens(GateShotPool.APPROACH, openings[jump]), "jump %d opens on %s" % [jump, openings[jump]])
		var run_in: PackedStringArray = PackedStringArray(Array(takes).filter(func(t: String) -> bool: return t.begins_with("approach/")))
		for i: int in range(1, run_in.size()):
			assert_false(director.pool.apart(GateShotPool.APPROACH, run_in[i].trim_prefix("approach/"),
					run_in[i - 1].trim_prefix("approach/")), "jump %d: %s next to %s" % [jump, run_in[i], run_in[i - 1]])
	# Q137: every legal opener in turn, each round of four using all of them.
	for round_start: int in [0, 4]:
		var kinds: Dictionary = {}
		for i: int in 4:
			kinds[openings[round_start + i]] = true
		assert_eq(kinds.size(), 4, "jumps %d to %d open on every opener: %s" % [round_start + 1, round_start + 4, openings])
	var stopped: Array[bool] = [false]
	director.begin(ctx, func(_s: CinematicShot) -> void: pass)
	director.stop(func() -> void: stopped[0] = true)
	var count: int = director.played.size()
	director.tick(5.0, func(_s: CinematicShot) -> void: pass)
	director.on_placed(func(_s: CinematicShot) -> void: pass)
	assert_true(stopped[0], "one call stops the takes")
	assert_eq(director.played.size(), count, "and nothing more plays")


# The way back out ends when control returns, which the host gives as the ship is placed: whatever is left then, every take of
# the way back has its second, the last one included, and none runs past its limit.
func test_the_way_out_ends_as_control_returns_with_no_take_under_a_second() -> void:
	await _start()
	var ctx: Dictionary = await _hand_over(0.0, 0.0, 250.0)
	var back: Dictionary = main.gates._arrival_context()
	var director := GateShotDirector.new()
	var dt: float = 1.0 / 60.0
	for case: Array in [[1.4, 3.8], [2.5, 3.8], [3.4, 4.6], [4.2, 3.0], [5.6, 4.0]]:
		var out_s: float = case[0]
		var starts: Array[float] = []
		var limits: Array[float] = []
		var now: Array[float] = [0.0]  # the way back's own clock: the director's starts again at each stage
		var play: Callable = func(_shot: CinematicShot) -> void:
			starts.append(now[0])
			limits.append(5.0 if director.pool.is_feature(director.played.back()["slot"], String(director.played.back()["id"])) else 3.0)
		director.begin(ctx, func(_s: CinematicShot) -> void: pass)
		while director.clock_s < float(ctx["arrival_s"]) + GateShotDirector.FUNNEL_S:
			director.tick(dt, func(_s: CinematicShot) -> void: pass)
		director.on_through(play)
		director.begin_arrival(back, play)
		while now[0] < float(case[1]):  # the ship is placed this long after the arrival is asked for
			now[0] += dt
			director.tick(dt, play)
		var control_at: float = now[0] + out_s
		while now[0] < control_at - 1e-4:
			director.on_placed(play, out_s)
			now[0] += dt
			director.tick(dt, play)
		director.stop(func() -> void: pass)  # control returns: the host ends the takes
		var label: String = "placed at %.1f s, %.1f s out" % [case[1], out_s]
		for i: int in starts.size():
			var until: float = starts[i + 1] if i + 1 < starts.size() else control_at
			assert_gte(until - starts[i], GateShotPool.MIN_HOLD_S - dt, "%s: take %d only %.2f s" % [label, i, until - starts[i]])
			assert_lt(until - starts[i], limits[i], "%s: take %d lasts %.2f s" % [label, i, until - starts[i]])
		gut.p("%s: %s, starting %s" % [label, director.sequence(), starts])


# Eight jumps cut with the new-angle rule on, the ship flying its predicted run-in and way out: every cut, across the approach,
# mouth and arrival stages, lands on a clearly new angle (`CutAngle`); the arrival side's first take is a new place, not checked.
func test_no_cut_of_a_jump_lands_on_nearly_the_same_angle() -> void:
	await _start()
	var ctx: Dictionary = await _hand_over(0.0, 0.0, 250.0)
	var back: Dictionary = main.gates._arrival_context()
	var start: Transform3D = main.ship.global_transform
	var axis: Vector3 = ctx["axis"]
	var director := GateShotDirector.new()
	var gate_actor: String = ctx["gate_actor"]
	var way: Array = ["in"]  # the side the ship is on: "in" (the run-in) or "back" (the arrival side)
	var poses: Callable = func(actor: String) -> Variant:
		if actor == gate_actor:
			return gate.global_transform
		if actor == GateShotPool.SLOWED_ACTOR:
			return back["slowed_pose"]
		if way[0] == "in":
			var flown: float = GateAutopilot.run_in_travel_m(PackedFloat32Array([director.clock_s]), ctx["to_plane_m"],
					ctx["open_in_s"], ctx["speed_mps"], ctx["capability"])[0]
			return Transform3D(start.basis, start.origin + axis * flown)
		var placed: Transform3D = back["arrival_pose"]
		if director._stage != GateShotPool.ARRIVAL_OUT:
			return placed  # the vortex opening, the ship not yet out
		return Transform3D(placed.basis, placed.origin + placed.origin.direction_to((back["slowed_pose"] as Transform3D).origin)
				* JumpPassageRules.way_m(director.clock_s, back["clear_m"]))
	var on: Array = [null, 0.0, 0.0]  # the take on screen, when it began, and the time now, on one clock through the jump
	director.actor_pose = poses
	director.camera_now = func() -> Variant:
		return (on[0] as CinematicShot).pose_at(float(on[2]) - float(on[1]), poses, Callable()).transform if on[0] != null else null
	var bad := PackedStringArray()
	var cuts: Array[int] = [0]
	var play: Callable = func(shot: CinematicShot) -> void:
		if on[0] != null:
			var before: Transform3D = director.camera_now.call()
			var after: CinematicShot.Pose = shot.pose_at(0.0, poses, Callable())
			var ship: Vector3 = (poses.call("player") as Transform3D).origin
			var filmed: Vector3 = CutAngle.subject_of(after.transform, after.look_at, after.fov, ship)
			cuts[0] += 1
			if not CutAngle.is_new(before, after.transform, filmed):
				bad.append("%s > %s (%s)" % [(on[0] as CinematicShot).id, shot.id, CutAngle.describe(before, after.transform, filmed)])
		on[0] = shot
		on[1] = on[2]
	var dt: float = 1.0 / 60.0
	var step: Callable = func() -> void:
		on[2] = float(on[2]) + dt
		director.tick(dt, play)
	for jump: int in 8:
		way[0] = "in"
		on[0] = null
		director.begin(ctx, play)
		while director.clock_s < float(ctx["arrival_s"]) + GateShotDirector.FUNNEL_S:
			step.call()
		director.on_through(play)
		way[0] = "back"
		on[0] = null  # the arrival side is another place
		director.begin_arrival(back, play)
		for i: int in roundi(GateShotDirector.OPEN_S / dt):
			step.call()
		for i: int in roundi(12.0 / dt):
			director.on_placed(play)
			step.call()
	gut.p("%d cuts checked" % cuts[0])
	assert_gt(cuts[0], 40, "the jumps cut between takes")
	assert_eq(bad, PackedStringArray(), "every cut lands on a clearly new angle")


# Q137: from the default autopilot view (the chase camera behind the ship, aimed at the gate) and from views the pilot has turned,
# several approach takes open on a clearly new angle, and jumps open on each of them in turn, none twice within two jumps.
func test_several_approach_takes_open_on_a_new_angle_from_the_free_camera() -> void:
	await _start()
	var director: GateShotDirector = main.gates.shots
	for case: Array in [[0.0, 0.0, 250.0], [90.0, 0.0, 250.0], [180.0, 120.0, 80.0], [-45.0, -150.0, 300.0]]:
		var ctx: Dictionary = await _hand_over(case[0], case[1], case[2])
		var ship: Transform3D = main.ship.global_transform
		var eye: Vector3 = ship * Vector3(0.0, 2.5, 9.0)
		var on_gate := Transform3D(Basis.looking_at(gate.global_position - eye, ship.basis.y), eye)
		var views: Dictionary = {"default": on_gate}
		for turn: Array in [[60.0, 0.0], [-90.0, 0.0], [0.0, 40.0], [150.0, -20.0]]:
			var b: Basis = ship.basis * Basis(Vector3.UP, deg_to_rad(-turn[0])) * Basis(Vector3.RIGHT, deg_to_rad(turn[1]))
			views["turned %.0f/%.0f" % turn] = Transform3D(b, eye)
		director.actor_pose = main.gates._actor_pose
		director.origin_to_local = main.gates._origin_to_local
		director._ctx = ctx
		var default_legal: int = 0
		for view: String in views:
			var now: Transform3D = views[view]
			director.camera_now = func() -> Variant: return now
			var fresh: Callable = director._fresh_angle_test()
			var legal := PackedStringArray()
			for id: String in director.pool.openers(GateShotPool.APPROACH):
				if fresh.call(GateShotPool.APPROACH, id) and director.is_clear(GateShotPool.APPROACH, id, ctx):
					legal.append(id)
			gut.p("roll %.0f, %.0f m off, %s: %s" % [case[0], case[1], view, ", ".join(legal)])
			if view == "default":
				default_legal = legal.size()
			assert_gte(legal.size(), 3 if view == "default" else 2, "roll %.0f, %.0f m off, %s view: %s" % [case[0], case[1], view,
					", ".join(legal)])
		# Eight jumps from the default view: the opening varies and is always a new angle on it.
		director.camera_now = func() -> Variant: return on_gate
		var openings := PackedStringArray()
		for jump: int in 8:
			var shots: Array[CinematicShot] = []
			openings.append(director.begin(ctx, func(shot: CinematicShot) -> void: shots.append(shot)))
			var pose: CinematicShot.Pose = shots[0].pose_at(0.0, director.actor_pose, director.origin_to_local)
			var filmed: Vector3 = CutAngle.subject_of(pose.transform, pose.look_at, pose.fov, ship.origin)
			assert_true(CutAngle.is_new(on_gate, pose.transform, filmed), "jump %d opens on %s: %s" % [jump, openings[jump],
					CutAngle.describe(on_gate, pose.transform, filmed)])
			for back: int in range(maxi(jump - GateShotDirector.OPENER_WINDOW, 0), jump):
				assert_ne(openings[jump], openings[back], "jump %d opens as jump %d did" % [jump, back])
		var kinds: Dictionary = {}
		for id: String in openings:
			kinds[id] = true
		gut.p("openings: %s" % ", ".join(openings))
		assert_eq(kinds.size(), default_legal, "every legal opener comes up: %s" % ", ".join(openings))
		director.stop(func() -> void: pass)


func _assert_short(starts: Array[float], limits: Array[float], end_s: float, label: String) -> void:
	assert_gt(starts.size(), 0, "%s: takes played" % label)
	for i: int in starts.size():
		var until: float = starts[i + 1] if i + 1 < starts.size() else end_s
		assert_lt(until - starts[i], limits[i], "%s: take %d lasts %.2f s" % [label, i, until - starts[i]])
		if i + 1 < starts.size():
			assert_gte(until - starts[i], GateShotPool.MIN_HOLD_S - 1e-3, "%s: take %d only %.2f s (no take under 1 s)" % [label, i,
					until - starts[i]])


# Q147: the way back cuts from the arms' glow to a take of the jump point forming as a whole, the whole mouth in frame from its
# flash until the ship comes out, one feature take under 5 s; ways back after each other use different ones, each keeps clear of
# the gate, and a take of it pinned for a look review plays in its place.
func test_the_way_back_shows_the_jump_point_forming_as_a_whole() -> void:
	await _start()
	var ctx: Dictionary = await _hand_over(0.0, 0.0, 250.0)
	var back: Dictionary = main.gates._arrival_context()
	var director := GateShotDirector.new()
	var forming: PackedStringArray = director.pool.forming(GateShotPool.ARRIVAL_OPEN)
	assert_gte(forming.size(), 2, "more than one take of the jump point forming")
	for id: String in forming:
		assert_true(director.pool.is_feature(GateShotPool.ARRIVAL_OPEN, id), "%s may run the whole opening" % id)
		assert_false(director.pool.opens(GateShotPool.ARRIVAL_OPEN, id), "%s follows the arms' glow" % id)
		assert_true(director.arrival_clear(GateShotPool.ARRIVAL_OPEN, id, back), "%s keeps clear of the gate" % id)
		_assert_frames_the_gate(director, id)
	# The director films as in play: the camera now is the take on screen's, so its own angle checks run.
	var on_screen: Array = [null, 0.0]  # the take on screen and its start, s
	var now: Array[float] = [0.0]
	var gate_pose: Callable = func(_actor: String) -> Variant: return gate.global_transform
	director.actor_pose = func(actor: String) -> Variant: return main.gates.camera.actor_pose(actor) if actor == GateShotPool.SLOWED_ACTOR \
			else back["arrival_pose"] if actor == "player" else gate.global_transform
	director.origin_to_local = func(_offset: PackedFloat64Array) -> Vector3: return Vector3.ZERO
	director.camera_now = func() -> Variant:
		var shot: CinematicShot = on_screen[0]
		return shot.pose_at(now[0] - float(on_screen[1]), gate_pose, Callable()).transform if shot != null else null
	var placed_s: float = 5.4  # the way out's takes start about this long after the cut (measured in play)
	var dt: float = 1.0 / 60.0
	var formed := PackedStringArray()
	var glows := PackedStringArray()  # every glow take, pinned in turn after the free ways back: each cut to a forming take is tried
	for id: String in director.pool.openers(GateShotPool.ARRIVAL_OPEN):
		if director.pool.when(GateShotPool.ARRIVAL_OPEN, id) != GateShotPool.AFTER:
			glows.append(id)
	for jump: int in 7 + glows.size() * 3:
		if jump == 6:
			director.pinned_arrival = forming[0]
		elif jump >= 7:
			director.pinned_arrival = glows[(jump - 7) / 3]
		var starts: Array[float] = []
		now[0] = 0.0
		var play: Callable = func(shot: CinematicShot) -> void:
			starts.append(now[0])
			on_screen[0] = shot
			on_screen[1] = now[0]
		director.begin(ctx, func(_s: CinematicShot) -> void: pass)
		while director.clock_s < float(ctx["arrival_s"]) + GateShotDirector.FUNNEL_S:
			director.tick(dt, func(_s: CinematicShot) -> void: pass)
		director.on_through(play)
		director.begin_arrival(back, play)
		while now[0] < placed_s + 3.0:
			if now[0] >= placed_s:
				director.on_placed(play, 3.0)
			now[0] += dt
			director.tick(dt, play)
		var takes: PackedStringArray = director.sequence().slice(-starts.size())
		var label: String = "jump %d (%s at %s)" % [jump, takes, starts]
		assert_gte(starts.size(), 3, "%s: the glow, the jump point forming, the way out" % label)
		if starts.size() < 3:
			continue
		var second: String = takes[1].trim_prefix("%s/" % GateShotPool.ARRIVAL_OPEN)
		assert_false(forming.has(takes[0].get_slice("/", 1)), "%s: the glow opens on another take" % label)
		assert_true(forming.has(second), "%s: then the jump point forming" % label)
		var glow: CinematicShot.Pose = _pose_of(director, takes[0].get_slice("/", 1), GateShotDirector.FORM_LEAD_S)
		var form: CinematicShot.Pose = _pose_of(director, second, 0.0)
		assert_true(CutAngle.is_new(glow.transform, form.transform, form.look_at), "%s: the cut into the jump point forming is on a new angle (%s)"
				% [label, CutAngle.describe(glow.transform, form.transform, form.look_at)])
		assert_almost_eq(starts[1], GateShotDirector.FORM_LEAD_S, 0.05, "%s: after the glow's %.1f s" % [label, GateShotDirector.FORM_LEAD_S])
		assert_almost_eq(starts[2], placed_s, 0.05, "%s: held until the ship comes out" % label)
		assert_lt(starts[2] - starts[1], 5.0, "%s: a feature take's length" % label)
		if jump < 6 and not formed.is_empty():
			assert_ne(second, formed[formed.size() - 1], "%s: not the take of the way back before" % label)
		if jump == 6:
			assert_eq(second, forming[0], "%s: the pinned take plays" % label)
		elif jump >= 7:
			assert_eq(takes[0].get_slice("/", 1), director.pinned_arrival, "%s: the pinned glow take opens" % label)
		formed.append(second)
	gut.p("the jump point formed on %s" % [formed])


# Way-back take `id`'s pose `at_s` into it at the test's gate.
func _pose_of(director: GateShotDirector, id: String, at_s: float) -> CinematicShot.Pose:
	var made: Dictionary = CinematicShot.from_dict(StringName(id), {"keys": director.pool.keys(GateShotPool.ARRIVAL_OPEN, id, "gate")})
	return (made["shot"] as CinematicShot).pose_at(at_s, func(_actor: String) -> Variant: return gate.global_transform, Callable())


# The whole jump point is inside take `id`'s picture at every 0.5 s, between the letterbox's bars and with a margin kept: the
# vortex (its funnel, the mouth's rim and five depths behind it) and the four arms' trusses end to end (their collision boxes).
func _assert_frames_the_gate(director: GateShotDirector, id: String) -> void:
	var made: Dictionary = CinematicShot.from_dict(StringName(id), {"keys": director.pool.keys(GateShotPool.ARRIVAL_OPEN, id, "gate")})
	var shot: CinematicShot = made["shot"]
	var poses: Callable = func(_actor: String) -> Variant: return gate.global_transform
	var axes: Vector2 = gate.fit.semi_axes()
	var t: float = 0.0
	while t <= GateShotDirector.OPEN_S + 1e-3:
		var pose: CinematicShot.Pose = shot.pose_at(t, poses, Callable())
		var half: float = tan(deg_to_rad(pose.fov) * 0.5) * 0.95
		var half_v: float = half * (1.0 - 2.0 * Letterbox.BAR_FRACTION)
		var half_h: float = half * 16.0 / 9.0
		var worst: float = 0.0
		for depth: float in [0.0, 0.1, 0.25, 0.5, 0.75, 1.0]:
			var share: float = VortexTransit.radius_share_at(depth)
			for k: int in 32:
				var a: float = TAU * float(k) / 32.0
				var rim: Vector3 = gate.vortex.true_frame() * Vector3(axes.x * share * cos(a), axes.y * share * sin(a), gate.fit.depth_m * depth)
				var seen: Vector3 = pose.transform.affine_inverse() * rim
				assert_lt(seen.z, 0.0, "%s at %.1f s: the vortex is in front of the camera" % [id, t])
				worst = maxf(worst, maxf(absf(seen.x / -seen.z) / half_h, absf(seen.y / -seen.z) / half_v))
		assert_lt(worst, 1.0, "%s at %.1f s: the whole vortex is in the picture (it reaches %.0f%% of the way to the edge)" % [id, t, worst * 100.0])
		var arms: int = 0
		for shape: Node in gate.collision_body.get_children():
			if not (shape is CollisionShape3D and String(shape.name).contains("truss") and (shape as CollisionShape3D).shape is BoxShape3D):
				continue
			arms += 1
			var half_size: Vector3 = ((shape as CollisionShape3D).shape as BoxShape3D).size * 0.5
			var reach: float = 0.0
			for corner: int in 8:
				var local := Vector3(half_size.x * (1 if corner & 1 else -1), half_size.y * (1 if corner & 2 else -1),
						half_size.z * (1 if corner & 4 else -1))
				var seen: Vector3 = pose.transform.affine_inverse() * ((shape as CollisionShape3D).global_transform * local)
				assert_lt(seen.z, 0.0, "%s at %.1f s: %s is in front of the camera" % [id, t, shape.name])
				reach = maxf(reach, maxf(absf(seen.x / -seen.z) / half_h, absf(seen.y / -seen.z) / half_v))
			assert_lt(reach, 1.0, "%s at %.1f s: %s is whole in the picture (%.0f%% of the way to the edge)" % [id, t, shape.name, reach * 100.0])
		assert_eq(arms, 4, "the gate's four arms")
		t += 0.5
