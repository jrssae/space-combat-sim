extends GutTest
## The run-in's take of the jump point forming (Q156) against the real gate: every departure's mouth opens on a gate-wide take
## of the gate activating, or on one riding with the ship (Q159) that keeps the ship large in the frame, from the arms' first
## glow until the vortex is open; the cuts into it and out of it, to a close take made for the entry, land on a new angle; and
## in play it lines up with the gate's real activation.

const DT: float = 1.0 / 60.0
## The least share of the picture's height (inside the letterbox) the ship's hull spans in the ship-led take: 8% is some 65 px
## of a 1080p letterboxed picture, the fighter the clear subject in front of the gate and several times its size in the
## gate-wide takes; the take is made for about 11%, as close as the camera rides while the gate's arms still frame the ship
## as the gate activates.
const SHIP_LED_SHARE: float = 0.08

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


# The ship where the line-up hands it to the run-in: `back_m` behind the departure point, `side_m` off the axis, at `speed`.
func _hand_over(back_m: float, side_m: float, speed: float) -> Dictionary:
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var at: Vector3 = gate.global_transform * (gate.departure_point + Vector3(side_m, 0.0, 0.0)) - axis * back_m
	main.ship.reset_to(Transform3D(Basis.looking_at(axis, gate.global_basis.y), at))
	main.ship.linear_velocity = main.world.anchored_velocity() + axis * speed
	await get_tree().physics_frame
	main.ship.linear_velocity = main.world.anchored_velocity() + axis * speed
	return main.gates._shot_context(main.gates._predicted_arrival_s())


# Runs at several hand-overs, eight jumps each, the ship flying its predicted run-in, the camera on screen the take's own: each
# run-in plays one forming take over its whole window, cut in from and out to a new angle, the next take one made for the entry.
func test_every_run_in_shows_the_gate_activating_as_a_whole() -> void:
	await _start()
	var seen: Dictionary = {}
	var cuts := PackedStringArray()  # every cut into or out of a forming take that is not on a new angle
	var checked: Array[int] = [0]
	for hand_over: Array in [[0.0, 0.0, 250.0], [600.0, 40.0, 200.0], [1500.0, -60.0, 300.0], [0.0, 30.0, 150.0]]:
		var ctx: Dictionary = await _hand_over(hand_over[0], hand_over[1], hand_over[2])
		var label: String = "hand-over %s" % [hand_over]
		var window: PackedFloat32Array = GateShotForming.departure_window(ctx)
		var arrival: float = ctx["arrival_s"]
		assert_eq(window.size(), 2, "%s: a window for the forming take" % label)
		if window.size() != 2:
			continue
		assert_almost_eq(window[1], arrival - GateFacing.OPEN_SLACK_S, 1e-3, "%s: it ends as the vortex is open" % label)
		assert_almost_eq(window[0], maxf(window[1] - GateShotForming.departure_opening_s(), GateShotPool.MIN_HOLD_S), 1e-3,
				"%s: it starts with the arms' first glow" % label)
		var start: Transform3D = main.ship.global_transform
		var axis: Vector3 = ctx["axis"]
		var director := GateShotDirector.new()
		var poses: Callable = func(actor: String) -> Variant:
			if actor == String(ctx["gate_actor"]):
				return gate.global_transform
			var flown: float = GateAutopilot.run_in_travel_m(PackedFloat32Array([director.clock_s]), ctx["to_plane_m"],
					ctx["open_in_s"], ctx["speed_mps"], ctx["capability"])[0]
			return Transform3D(start.basis, start.origin + axis * flown)
		var on: Array = [null, 0.0]  # the take on screen and when it began
		director.actor_pose = poses
		director.camera_now = func() -> Variant:
			return (on[0] as CinematicShot).pose_at(director.clock_s - float(on[1]), poses, Callable()).transform \
					if on[0] != null else null
		var play: Callable = func(shot: CinematicShot) -> void:
			var forming: bool = String(shot.id).begins_with("gate_mouth_depart_") \
					or on[0] != null and String((on[0] as CinematicShot).id).begins_with("gate_mouth_depart_")
			if forming and on[0] != null:
				checked[0] += 1
				var before: Transform3D = director.camera_now.call()
				var after: CinematicShot.Pose = shot.pose_at(0.0, poses, Callable())
				var filmed: Vector3 = CutAngle.subject_of(after.transform, after.look_at, after.fov,
						(poses.call("player") as Transform3D).origin)
				if not CutAngle.is_new(before, after.transform, filmed):
					cuts.append("%s > %s (%s)" % [(on[0] as CinematicShot).id, shot.id,
							CutAngle.describe(before, after.transform, filmed)])
			on[0] = shot
			on[1] = director.clock_s
		for jump: int in 8:
			on[0] = null
			director.begin(ctx, play)
			while director.clock_s < arrival + GateShotDirector.FUNNEL_S:
				director.tick(DT, play)
			director.on_through(play)
			var at: int = -1
			for i: int in director.played.size():
				if director.played[i]["slot"] == GateShotPool.MOUTH and director.pool.forms(GateShotPool.MOUTH,
						String(director.played[i]["id"])):
					assert_eq(at, -1, "%s jump %d: one forming take" % [label, jump])
					at = i
			assert_gt(at, 0, "%s jump %d: the run-in shows the jump point forming, after an approach take: %s" % [label, jump,
					director.sequence()])
			if at <= 0:
				continue
			var take: Dictionary = director.played[at]
			seen[take["id"]] = true
			assert_almost_eq(float(take["at_s"]), window[0], DT * 1.5, "%s jump %d: from the arms' first glow" % [label, jump])
			assert_lt(at + 1, director.played.size(), "%s jump %d: a take after it" % [label, jump])
			if at + 1 < director.played.size():
				var next: Dictionary = director.played[at + 1]
				assert_almost_eq(float(next["at_s"]), window[1], DT * 1.5, "%s jump %d: until the vortex is open" % [label, jump])
				assert_lte(float(next["at_s"]) - float(take["at_s"]), GateShotPool.FEATURE_MAX_S + 1e-3, "a feature's length")
				assert_eq(next["slot"], GateShotPool.MOUTH)
				assert_eq(director.pool.when(GateShotPool.MOUTH, String(next["id"])), GateShotPool.ENTRY,
						"%s jump %d: then a close take made for the entry (%s)" % [label, jump, next["id"]])
	gut.p("%d cuts into or out of a forming take checked; forming takes %s" % [checked[0], seen.keys()])
	assert_eq(checked[0], 2 * 4 * 8, "each jump cuts into and out of one")
	assert_eq(cuts, PackedStringArray(), "every cut into and out of the forming take lands on a new angle")
	assert_gte(seen.size(), 2, "the forming take is picked per jump: %s" % [seen.keys()])


# The player's hull in its own frame: the box around its meshes (not its lights or trails).
func _hull_box() -> AABB:
	var box := AABB()
	for node: Node in main.ship.find_children("*", "MeshInstance3D", true, false):
		var visual := node as MeshInstance3D
		var part: AABB = main.ship.global_transform.affine_inverse() * (visual.global_transform * visual.get_aabb())
		box = part if box.size == Vector3.ZERO else box.merge(part)
	return box


# The share of the picture's height (inside the letterbox) the hull `hull` spans, its ship at `ship`, seen from `pose`.
func _height_share(pose: CinematicShot.Pose, ship: Transform3D, hull: AABB) -> float:
	var low: float = INF
	var high: float = -INF
	for i: int in 8:
		var corner: Vector3 = pose.transform.affine_inverse() * (ship * hull.get_endpoint(i))
		if corner.z >= 0.0:
			return 0.0
		low = minf(low, corner.y / -corner.z)
		high = maxf(high, corner.y / -corner.z)
	return (high - low) / (2.0 * tan(deg_to_rad(pose.fov) * 0.5) * 0.76)


# The ship-led take (Q159) at every hand-over: it keeps clear, the hull spans at least `SHIP_LED_SHARE` of the picture's height
# the whole take, and the gate's mouth, where the vortex forms, stays in the picture beyond the ship.
func test_the_ship_led_take_keeps_the_ship_large_before_the_forming_vortex() -> void:
	await _start()
	var pool: GateShotPool = GateShotPool.load_file()
	var hull: AABB = _hull_box()
	var shares: Dictionary = {}  # take -> its least share of the picture's height over every hand-over
	for hand_over: Array in [[0.0, 0.0, 250.0], [600.0, 40.0, 200.0], [1500.0, -60.0, 300.0], [0.0, 30.0, 150.0]]:
		var ctx: Dictionary = await _hand_over(hand_over[0], hand_over[1], hand_over[2])
		var window: PackedFloat32Array = GateShotForming.departure_window(ctx)
		assert_eq(window.size(), 2, "hand-over %s: a window for the forming take" % [hand_over])
		if window.size() != 2:
			continue
		assert_true(GateShotForming.departure_clear(pool, "depart_low", ctx), "hand-over %s: the ship-led take keeps clear"
				% [hand_over])
		for id: String in pool.forming(GateShotPool.MOUTH):
			var t: float = 0.0
			while t <= window[1] - window[0] + 1e-3:
				var player: Transform3D = GateShotForming.player_at(ctx, window[0] + t)
				var pose: CinematicShot.Pose = GateShotForming.pose_of(pool, GateShotPool.MOUTH, id, t, ctx, player)
				var share: float = _height_share(pose, player, hull)
				shares[id] = minf(float(shares.get(id, INF)), share)
				if id == "depart_low":
					var mouth: Vector3 = pose.transform.affine_inverse() * gate.global_position
					var half: float = tan(deg_to_rad(pose.fov) * 0.5)
					assert_true(mouth.z < 0.0 and absf(mouth.x / mouth.z) <= half * 16.0 / 9.0
							and absf(mouth.y / mouth.z) <= half * 0.76, "hand-over %s, %.2f s in: the mouth in the picture"
							% [hand_over, t])
				t += 0.1
	gut.p("hull %s; least share of the picture's height per take %s" % [hull.size, shares])
	assert_gte(float(shares.get("depart_low", 0.0)), SHIP_LED_SHARE, "the ship-led take keeps the ship large in the frame")
	for id: String in ["depart_quarter", "depart_front"]:
		assert_lt(float(shares.get(id, 1.0)), SHIP_LED_SHARE / 2.0, "%s stays gate-wide, the ship small" % id)


# In play, from the free flight's approach: the forming take starts as the gate's arms start to glow and gives way as the
# vortex is open, as the director predicted.
func test_in_play_the_take_lines_up_with_the_gates_activation() -> void:
	await _start()
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	for i: int in 3:
		await get_tree().physics_frame
	assert_eq(main.gates.start_jump(gate), "")
	var shots: GateShotDirector = main.gates.shots
	var phases: Dictionary = {}  # vortex phase -> the shots' clock when it began
	var last: String = gate.vortex.phase_name()
	var ticks: int = 0
	while main.gates.jump.state != GateJump.State.HOLD and main.gates.jump.is_active() and ticks < 60 * 40 \
			and (shots.stage() == &"" or shots.stage() == GateShotPool.APPROACH or shots.stage() == GateShotPool.MOUTH):
		await get_tree().physics_frame
		ticks += 1
		var phase: String = gate.vortex.phase_name()
		if phase != last and shots.stage() != &"" and not phases.has(phase):
			phases[phase] = shots.clock_s
		last = phase
	var forming: Dictionary = {}
	var after: Dictionary = {}
	for i: int in shots.played.size():
		if shots.played[i]["slot"] == GateShotPool.MOUTH and shots.pool.forms(GateShotPool.MOUTH, String(shots.played[i]["id"])):
			forming = shots.played[i]
			after = shots.played[i + 1] if i + 1 < shots.played.size() else {}
	gut.p("phases %s, takes %s" % [phases, shots.sequence()])
	assert_false(forming.is_empty(), "the run-in shows the jump point forming: %s" % [shots.sequence()])
	assert_true(phases.has("activate") and phases.has("open"), "the gate activated and opened during the takes: %s" % [phases])
	if forming.is_empty() or after.is_empty() or not phases.has("activate") or not phases.has("open"):
		return
	assert_almost_eq(float(forming["at_s"]), float(phases["activate"]), 0.4, "the take starts with the arms' first glow")
	assert_almost_eq(float(after["at_s"]), float(phases["open"]), 0.4, "and gives way as the vortex is open")


# A run-in where no forming take keeps clear (far out and fast: the ship still behind the gate-wide takes' cameras as the gate
# activates; a rock where the ship-led take's camera rides): the mouth keeps its usual timing, no forming take plays, and every
# approach take keeps clear.
func test_with_no_clear_forming_take_the_mouth_keeps_its_usual_timing() -> void:
	await _start()
	var ctx: Dictionary = {}
	var judge := GateShotDirector.new()
	for back_m: float in [3000.0, 6000.0, 10000.0]:
		for speed: float in [600.0, 1000.0, 1600.0]:
			var tried: Dictionary = await _hand_over(back_m, 0.0, speed)
			if GateShotForming.departure_window(tried).is_empty():
				continue
			if not Array(judge.pool.forming(GateShotPool.MOUTH)).any(func(id: String) -> bool:
					return id != "depart_low" and judge.is_clear(GateShotPool.MOUTH, id, tried)):
				ctx = tried
				gut.p("no gate-wide forming take clear %.0f m back at %.0f m/s" % [back_m, speed])
				break
		if not ctx.is_empty():
			break
	assert_false(ctx.is_empty(), "a hand-over with a forming window but no clear gate-wide forming take")
	if ctx.is_empty():
		return
	var window: PackedFloat32Array = GateShotForming.departure_window(ctx)
	var middle: float = (window[1] - window[0]) * 0.5
	var rock := StaticBody3D.new()
	rock.collision_layer = CollisionLayers.ROCK
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	(shape.shape as SphereShape3D).radius = 8.0
	rock.add_child(shape)
	main.world.add_child(rock)
	rock.global_position = GateShotForming.pose_of(judge.pool, GateShotPool.MOUTH, "depart_low", middle, ctx,
			GateShotForming.player_at(ctx, window[0] + middle)).transform.origin
	await get_tree().physics_frame
	assert_false(Array(judge.pool.forming(GateShotPool.MOUTH)).any(func(id: String) -> bool:
			return judge.is_clear(GateShotPool.MOUTH, id, ctx)), "with the rock, no forming take keeps clear")
	var arrival: float = ctx["arrival_s"]
	var director := GateShotDirector.new()
	var play: Callable = func(_shot: CinematicShot) -> void: pass
	director.begin(ctx, play)
	while director.clock_s < arrival + GateShotDirector.FUNNEL_S:
		director.tick(DT, play)
	var mouth_at: float = -1.0
	for take: Dictionary in director.played:
		var id: String = take["id"]
		assert_false(take["slot"] == GateShotPool.MOUTH and director.pool.forms(GateShotPool.MOUTH, id), "no forming take: %s" % id)
		if take["slot"] == GateShotPool.MOUTH and mouth_at < 0.0:
			mouth_at = take["at_s"]
		if take["slot"] == GateShotPool.APPROACH:
			assert_true(director.is_clear(GateShotPool.APPROACH, id, ctx), "approach take %s keeps clear" % id)
	assert_almost_eq(mouth_at, director.pool.cut_s(arrival), 0.05, "the mouth at its usual time: %s" % [director.sequence()])


# A three-take pin (`gate shots <approach>,<mouth>,<entry>`) opens every run-in on its approach take (picked, the openers would
# take turns), and the mouth's two pins play after its forming take.
func test_a_three_take_pin_plays_around_the_forming_take() -> void:
	await _start()
	var ctx: Dictionary = await _hand_over(0.0, 0.0, 250.0)
	var director := GateShotDirector.new()
	assert_eq(director.pin("gate_side", "side_rim", "rim_entry"), "")
	var play: Callable = func(_shot: CinematicShot) -> void: pass
	for jump: int in 4:
		director.begin(ctx, play)
		while director.clock_s < float(ctx["arrival_s"]) + GateShotDirector.FUNNEL_S:
			director.tick(DT, play)
		var takes: PackedStringArray = director.sequence()
		assert_eq(takes[0], "approach/gate_side", "jump %d: the pinned approach opens the run-in: %s" % [jump, takes])
		var mouth: Array = Array(takes).filter(func(take: String) -> bool: return take.begins_with("mouth/"))
		assert_eq(mouth.size(), 3, "jump %d: the forming take and the two pins: %s" % [jump, takes])
		if mouth.size() == 3:
			assert_true(String(mouth[0]).begins_with("mouth/depart_"), "jump %d: the forming take first: %s" % [jump, takes])
			assert_eq(mouth.slice(1), ["mouth/side_rim", "mouth/rim_entry"], "jump %d: then the pins" % jump)
