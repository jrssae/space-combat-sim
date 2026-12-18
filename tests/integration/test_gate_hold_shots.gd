extends GutTest
## The gate jump's hold (M8-T17, Q147, Q154) against the real gate: while the departure vortex is held open for the player's
## wingmen, the director's takes never watch a wingman gone into the funnel, pass over some wingman takes for the gate's own, never
## ping-pong, take turns on the gate once every wingman is in, and every cut lands on a new angle, the cut from the mouth's last
## take into the gate's `exterior` and a pinned order's included.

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


# The hold's guard against an empty throat: a take never starts on a wingman already past the mouth (the gate's own take instead
# when every wingman is), and a take watching one gives way, after its second, once that wingman is deep in the funnel.
func test_a_hold_take_never_watches_a_wingman_gone_into_the_funnel() -> void:
	await _start()
	var frame: Transform3D = gate.vortex.true_frame()
	var outside := Transform3D(frame.basis, frame * Vector3(0.0, 0.0, -300.0))
	var in_funnel := Transform3D(frame.basis, frame * Vector3(0.0, 0.0, GateShotDirector.HOLD_GONE_M + 80.0))
	var poses: Dictionary = {GateShotPool.WINGMAN_ACTOR: outside, GateShotPool.LAST_WINGMAN_ACTOR: in_funnel}
	var ctx: Dictionary = {
		"gate": gate, "ship": main.ship, "gate_actor": "gate", "lead_pose": outside, "planet": null,
		"space": main.world.get_world_3d().direct_space_state,
		"lead_pose_now": func() -> Transform3D: return poses[GateShotPool.WINGMAN_ACTOR],
		"last_pose_now": func() -> Transform3D: return poses[GateShotPool.LAST_WINGMAN_ACTOR],
		"hold_order": func() -> PackedStringArray: return PackedStringArray(["beside_pair", "long_lens"]),
	}
	var director := GateShotDirector.new()
	director.actor_pose = func(actor: String) -> Variant: return poses.get(actor, frame)
	var play: Callable = func(_shot: CinematicShot) -> void: pass
	director.begin_hold(ctx, play)
	assert_eq(director.last_id(), "long_lens", "beside_pair would watch the last wingman, already in the funnel: passed over")
	var dt: float = 1.0 / 60.0
	for i: int in roundi(0.5 / dt):
		director.tick(dt, play)
	poses[GateShotPool.WINGMAN_ACTOR] = in_funnel  # the one it watches goes in
	for i: int in roundi(0.4 / dt):
		director.tick(dt, play)
	assert_eq(director.last_id(), "long_lens", "held for its second")
	for i: int in roundi(0.2 / dt):
		director.tick(dt, play)
	assert_eq(director.last_id(), GateShotDirector.HOLD_GATE_TAKE, "then the gate, not the empty throat")
	assert_eq(director.played_in(GateShotPool.HOLD), 2)
	poses[GateShotPool.LAST_WINGMAN_ACTOR] = in_funnel
	var all_in: int = director.played.size() - 1  # the take on screen as every wingman is in
	for i: int in roundi(6.0 / dt):  # a wingman takes seconds from the mouth to the ring: the gate's takes take turns till then
		director.tick(dt, play)
	var after := PackedStringArray()
	for k: int in range(all_in, director.played.size()):
		var take: Dictionary = director.played[k]
		after.append(String(take["id"]))
		var until: float = float(director.played[k + 1]["at_s"]) if k + 1 < director.played.size() else director.clock_s
		assert_lt(until - float(take["at_s"]), 3.0, "every wingman in: no hold take of 3 s or more (%s)" % [after])
		assert_false(director.watches_wingman(String(take["id"])), "every wingman in: no take of an empty throat (%s)" % [after])
	assert_gt(after.size(), 2, "the gate's takes take turns: %s" % [after])
	var again := GateShotDirector.new()
	again.actor_pose = director.actor_pose
	again.begin_hold(ctx, play)
	assert_eq(again.last_id(), GateShotDirector.HOLD_GATE_TAKE, "every wingman past the mouth: the gate's own take")
	assert_eq(again.pin("gate_side", "side_rim", "rim_entry"), "", "the mouth's entry take can be pinned for a look review")
	assert_ne(again.pin("gate_side", "side_rim", "side_rim"), "", "but not as the take it follows")
	assert_ne(again.pin_hold(PackedStringArray(["nope"])), "", "an unknown hold take is refused")
	assert_eq(again.pin_hold(PackedStringArray(["long_lens", "exterior"])), "")
	assert_eq(again.pinned_hold, PackedStringArray(["long_lens", "exterior"]))


# Q147: some of the time the hold passes over a wingman take right after another for the gate's own take, never three in a row;
# the choice is a hash of the jump and the wingman going in, so the same jump cuts alike whatever else drew random numbers. Back on
# the gate, the hold stays there its longest and then goes on to a wingman take it has not played, while one is left: no ping-pong.
# The director films as in play (its camera now the take on screen's), and every cut of the hold lands on a new angle.
func test_the_hold_passes_over_some_wingman_takes() -> void:
	await _start()
	var skipped: int = 0
	for key: int in 200:
		if GateShotDirector.hold_skip(7, "Alpha %d" % key, 2):
			skipped += 1
		assert_eq(GateShotDirector.hold_skip(7, "Alpha %d" % key, 2), GateShotDirector.hold_skip(7, "Alpha %d" % key, 2), "pure")
	assert_between(skipped, 60, 140, "about half the wingman takes after a wingman take are passed over")
	var frame: Transform3D = gate.vortex.true_frame()
	var sequences: Dictionary = {}
	var director_runs: Dictionary = {}  # seed -> the hold's played takes, with their starts
	var passed_over: int = 0
	var kept: int = 0
	var inbound: Basis = frame.basis * Basis(Vector3.UP, PI)  # the wingmen fly into the mouth, noses along +z
	var judge := GateShotDirector.new()  # which hold takes watch a wingman
	var wingman_takes := PackedStringArray(["long_lens", "wing_trail", "beside_pair"])
	var stale_cuts := PackedStringArray()  # every hold cut that lands on nearly the angle before it
	for seed_extra: int in 16:
		var runs: Array[PackedStringArray] = []
		for noise: int in 2:
			var director := GateShotDirector.new()
			var lead: Array = [0]  # which wingman leads: a new one every 1.2 s
			var ctx: Dictionary = {
				"gate": gate, "ship": main.ship, "gate_actor": "gate", "planet": null, "seed_extra": seed_extra,
				"space": main.world.get_world_3d().direct_space_state,
				"lead_pose": Transform3D(inbound, frame * Vector3(0.0, 0.0, -200.0)),
				"lead_pose_now": func() -> Transform3D: return Transform3D(inbound, frame * Vector3(0.0, 0.0, -200.0)),
				"last_pose_now": func() -> Transform3D: return Transform3D(inbound, frame * Vector3(0.0, 0.0, -600.0)),
				"lead_key_now": func() -> String: return "Alpha %d" % (2 + int(lead[0])),
				"hold_order": func() -> PackedStringArray:
					return PackedStringArray(["exterior", "beside_pair"]) if director.played_in(GateShotPool.HOLD) == 0 \
							else wingman_takes,
			}
			director.actor_pose = func(actor: String) -> Variant:
				return (ctx["lead_pose_now"] as Callable).call() if actor != "gate" else gate.global_transform
			# The camera now is the take on screen's, so the director's angle checks run as in play.
			var on_screen: Array = [null, 0.0]
			director.camera_now = func() -> Variant:
				var shot: CinematicShot = on_screen[0]
				return shot.pose_at(director.clock_s - float(on_screen[1]), director.actor_pose, Callable()).transform \
						if shot != null else null
			director._jump_seed = hash([0, seed_extra])
			for i: int in noise * 5:
				director._rng.randi()  # another draw from the jump's random numbers changes nothing
			var play: Callable = func(shot: CinematicShot) -> void:
				var before: Variant = director.camera_now.call()
				var after: CinematicShot.Pose = shot.pose_at(0.0, director.actor_pose, Callable())
				var wingman: Vector3 = ((ctx["lead_pose_now"] as Callable).call() as Transform3D).origin
				var subject: Vector3 = CutAngle.subject_of(after.transform, after.look_at, after.fov, wingman)
				if before is Transform3D and not CutAngle.is_new(before as Transform3D, after.transform, subject):
					stale_cuts.append("seed %d: %s > %s (%s)" % [seed_extra, String(director.played[director.played.size() - 2]["id"]), shot.id,
							CutAngle.describe(before as Transform3D, after.transform, subject)])
				on_screen[0] = shot
				on_screen[1] = director.clock_s
			director.begin_hold(ctx, play)
			var dt: float = 1.0 / 60.0
			for i: int in roundi(9.0 / dt):
				lead[0] = int(float(i) * dt / 1.2)
				director.tick(dt, play)
			var ids := PackedStringArray()
			for take: Dictionary in director.played:
				ids.append(String(take["id"]))
			runs.append(ids)
			director_runs[seed_extra] = director.played
		assert_eq(runs[1], runs[0], "seed %d: the same jump cuts its hold alike" % seed_extra)
		var ids: PackedStringArray = runs[0]
		sequences[seed_extra] = ids
		var in_a_row: int = 0
		var watched := PackedStringArray()  # the wingman takes this hold has played so far
		for i: int in ids.size():
			var on_gate: bool = not judge.watches_wingman(ids[i])
			in_a_row = 0 if on_gate else in_a_row + 1
			if i > 1 and not judge.watches_wingman(ids[i - 1]):
				var held_s: float = float(director_runs[seed_extra][i]["at_s"]) - float(director_runs[seed_extra][i - 1]["at_s"])
				assert_gte(held_s, GateShotPool.TAKE_MAX_S - 1e-3, "seed %d: back on the gate, held, not cut straight back: %s" % [seed_extra, ids])
				if Array(wingman_takes).any(func(id: String) -> bool: return not watched.has(id)):
					assert_false(watched.has(ids[i]), "seed %d: no going back to a wingman take played this hold: %s" % [seed_extra, ids])
			if not on_gate and not watched.has(ids[i]):
				watched.append(ids[i])
			assert_lt(in_a_row, 3, "seed %d: never three wingman takes in a row: %s" % [seed_extra, ids])
			if i >= 2 and judge.watches_wingman(ids[i - 1]) and not judge.watches_wingman(ids[i - 2]):
				if on_gate:
					passed_over += 1
				else:
					kept += 1
	assert_eq(stale_cuts, PackedStringArray(), "every hold cut lands on a new angle")
	assert_gt(passed_over, 0, "some wingman takes after a wingman take are passed over")
	assert_gt(kept, 0, "and some are not")
	gut.p("passed over %d, kept %d: %s" % [passed_over, kept, sequences])


# Q154: the hold opens on the gate's `exterior`, about 25 degrees off the axis as the show films it, only when the cut from the
# mouth's last take turns onto a new angle; after a take near the axis it opens on `beside_pair` instead. A pinned order obeys
# the same rule. The mouth's takes are placed as the player flies into the mouth.
func test_the_hold_opens_on_the_gate_only_on_a_new_angle_from_the_mouth() -> void:
	await _start()
	var frame: Transform3D = gate.vortex.true_frame()
	var inbound: Basis = frame.basis * Basis(Vector3.UP, PI)  # noses along +z, into the mouth
	var player := Transform3D(inbound, frame * Vector3(0.0, 0.0, -60.0))
	var poses: Dictionary = {
		"player": player, "gate": gate.global_transform,
		GateShotPool.WINGMAN_ACTOR: Transform3D(inbound, frame * Vector3(0.0, 0.0, -300.0)),
		GateShotPool.LAST_WINGMAN_ACTOR: Transform3D(inbound, frame * Vector3(0.0, 0.0, -600.0)),
	}
	var actor_pose: Callable = func(actor: String) -> Variant: return poses.get(actor, gate.global_transform)
	var ctx: Dictionary = {
		"gate": gate, "ship": main.ship, "gate_actor": "gate", "planet": null,
		"space": main.world.get_world_3d().direct_space_state, "lead_pose": poses[GateShotPool.WINGMAN_ACTOR],
		"lead_pose_now": func() -> Transform3D: return poses[GateShotPool.WINGMAN_ACTOR],
		"last_pose_now": func() -> Transform3D: return poses[GateShotPool.LAST_WINGMAN_ACTOR],
		"hold_order": func() -> PackedStringArray: return PackedStringArray(["exterior", "beside_pair"]),
	}
	var pool := GateShotPool.load_file()
	var opened: Dictionary = {}  # "mouth take (pinned)" -> the hold's first take
	for id: String in pool.ids(GateShotPool.MOUTH):
		var mouth: Dictionary = CinematicShot.from_dict(StringName(id), {"keys": pool.keys(GateShotPool.MOUTH, id, "gate")})
		var shot: CinematicShot = mouth["shot"]
		var before: Transform3D = shot.pose_at(minf(shot.duration_s, GateShotPool.TAKE_MAX_S), actor_pose, Callable()).transform
		for pinned: bool in [false, true]:
			var director := GateShotDirector.new()
			director.actor_pose = actor_pose
			director.camera_now = func() -> Variant: return before
			if pinned:
				assert_eq(director.pin_hold(PackedStringArray(["exterior", "beside_pair"])), "")
			var first: Array = [null]
			director.begin_hold(ctx, func(take: CinematicShot) -> void: first[0] = first[0] if first[0] != null else take)
			var label: String = "%s%s > %s" % [id, " (pinned)" if pinned else "", director.last_id()]
			opened[label.get_slice(" > ", 0)] = director.last_id()
			assert_not_null(first[0], "%s: the hold opened" % label)
			if first[0] == null:
				continue
			var after: CinematicShot.Pose = (first[0] as CinematicShot).pose_at(0.0, actor_pose, Callable())
			var subject: Vector3 = CutAngle.subject_of(after.transform, after.look_at, after.fov,
					(poses[GateShotPool.WINGMAN_ACTOR] as Transform3D).origin)
			assert_true(CutAngle.is_new(before, after.transform, subject), "%s: a new angle (%s)" % [label,
					CutAngle.describe(before, after.transform, subject)])
	var on_gate: Array = opened.values().filter(func(first: String) -> bool: return first == GateShotDirector.HOLD_GATE_TAKE)
	assert_gt(on_gate.size(), 0, "after some mouth takes the hold opens on the gate: %s" % [opened])
	assert_lt(on_gate.size(), opened.size(), "after a take near the axis it does not: %s" % [opened])
	gut.p("the hold opened: %s" % [opened])


# Every wingman in, the hold ends when the host predicts (`hold_left_s`, counting down): whatever its length, the last take on
# screen gets its second and no take runs 3 s, the takes sized against the end (a short hold plays its take on to the end).
func test_the_holds_last_take_keeps_its_second() -> void:
	await _start()
	var frame: Transform3D = gate.vortex.true_frame()
	var in_funnel := Transform3D(frame.basis, frame * Vector3(0.0, 0.0, GateShotDirector.HOLD_GONE_M + 80.0))
	var dt: float = 1.0 / 60.0
	var short := PackedStringArray()
	var cases: int = 0
	for tenth: int in range(12, 100, 3):
		var hold_s: float = tenth / 10.0
		var left: Array = [hold_s]
		var ctx: Dictionary = {
			"gate": gate, "ship": main.ship, "gate_actor": "gate", "lead_pose": in_funnel, "planet": null,
			"space": main.world.get_world_3d().direct_space_state,
			"lead_pose_now": func() -> Transform3D: return in_funnel,
			"last_pose_now": func() -> Transform3D: return in_funnel,
			"hold_order": func() -> PackedStringArray: return PackedStringArray(["beside_pair", "long_lens"]),
			"hold_left_s": func() -> float: return maxf(float(left[0]), 0.0),
		}
		var director := GateShotDirector.new()
		director.actor_pose = func(actor: String) -> Variant: return in_funnel if actor != "gate" else gate.global_transform
		var play: Callable = func(_shot: CinematicShot) -> void: pass
		director.begin_hold(ctx, play)
		while float(left[0]) > 0.0:
			director.tick(dt, play)
			left[0] = float(left[0]) - dt
		director.freeze()  # the last wingman is through: the host freezes the take on screen ...
		while director.take_young():  # ... and waits for its second before the black
			director.tick(dt, play)
		cases += 1
		var takes: Array[Dictionary] = director.played
		for k: int in takes.size():
			var until: float = float(takes[k + 1]["at_s"]) if k + 1 < takes.size() else director.clock_s
			var held: float = until - float(takes[k]["at_s"])
			if held < GateShotPool.MIN_HOLD_S - 1e-3 or held >= 3.0:
				short.append("%.1f s hold: %s %.2f s" % [hold_s, takes[k]["id"], held])
		var last_at: float = float(takes[takes.size() - 1]["at_s"])
		if hold_s - last_at < GateShotPool.MIN_HOLD_S - 1e-3:
			short.append("%.1f s hold: the last take %s started %.2f s before its end" % [hold_s, takes[takes.size() - 1]["id"],
					hold_s - last_at])
	assert_gt(cases, 20)
	assert_eq(short, PackedStringArray(), "every take of the hold between 1 s and 3 s, the last started a second before its end")
