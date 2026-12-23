extends GutTest
## GateShotPool (M8-T29, maintainer 2026-11-19): the gate jump's camera takes come from pools in data, every take under 3 s; a
## stage is sliced into takes no longer than `TAKE_MAX_S`, and the next take is picked at random (seeded) from the clear ones,
## never the one just before, never the last jump's opening, not one the sequence already used while others are left, and the
## entry's slice gets a take made for the entry.

var pool: GateShotPool


func before_each() -> void:
	pool = GateShotPool.load_file()


func _all(_slot: StringName, _id: String) -> bool:
	return true


func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func test_the_pools_hold_the_reviewed_takes_each_under_three_seconds() -> void:
	assert_eq(pool.error, "")
	var expected: Dictionary = {
		GateShotPool.APPROACH: ["beside_behind", "trail_wide", "gate_side", "high_over", "quarter_low", "fly_past"],
		GateShotPool.MOUTH: ["close_behind", "trail_mid", "pull_out", "over_shoulder", "depart_low", "depart_quarter", "depart_front"],
		GateShotPool.ARRIVAL_OPEN: ["pylons_wide", "centre_close", "wide_burst", "reverse_exit"],
		GateShotPool.ARRIVAL_OUT: ["centre_close", "arm_side", "head_on"],
		GateShotPool.HOLD: ["exterior", "exterior_low", "wing_trail", "beside_pair", "long_lens"],
	}
	assert_eq(Array(pool.ids(GateShotPool.HOLD)), expected[GateShotPool.HOLD], "no close-up of a wingman left in the hold (Q161)")
	for slot: StringName in expected:
		for id: String in expected[slot]:
			assert_true(pool.ids(slot).has(id), "%s take %s" % [slot, id])
	for slot: StringName in GateShotPool.SLOTS:
		for id: String in pool.ids(slot):
			var keys: Array = pool.keys(slot, id, "gate:G")
			var length: float = float(keys[keys.size() - 1]["t"]) - float(keys[0]["t"])
			assert_lt(length, 5.0 if pool.is_feature(slot, id) else 3.0, "%s %s lasts %.1f s" % [slot, id, length])
			assert_gt(length, pool.max_s(slot, id), "%s %s outlasts its longest cut, so it never ends early" % [slot, id])
			assert_true(bool(CinematicShot.from_dict(&"t", {"keys": keys})["ok"]), "%s %s is a valid shot" % [slot, id])
	assert_eq(pool.keys(GateShotPool.ARRIVAL_OPEN, "pylons_wide", "gate:G")[0]["position"]["actor"], "gate:G")
	for id: String in ["pull_out", "trail_mid"]:
		assert_eq(pool.when(GateShotPool.MOUTH, id), GateShotPool.ENTRY, "%s is made for the entry" % id)
	for id: String in ["close_behind", "over_shoulder"]:
		assert_eq(pool.when(GateShotPool.MOUTH, id), GateShotPool.BEFORE, "%s stays before the core fills" % id)


func test_a_take_is_held_no_longer_than_it_may_be_and_leaves_the_next_a_second() -> void:
	assert_eq(GateShotPool.take_length(0.0, 2.0, GateShotPool.TAKE_MAX_S), 2.0, "all that is left when it fits")
	assert_almost_eq(GateShotPool.take_length(0.0, 10.0, GateShotPool.TAKE_MAX_S), 2.5, 1e-6, "10 s: four even takes")
	assert_eq(GateShotPool.take_length(0.0, 3.0, GateShotPool.TAKE_MAX_S), 1.5, "an even share: the next take keeps its second")
	assert_eq(GateShotPool.take_length(0.0, INF, GateShotPool.FEATURE_MAX_S), GateShotPool.FEATURE_MAX_S)
	for case: Array in [[0.0, 3.3], [0.0, 3.59], [1.0, 6.2], [0.0, 5.0], [2.0, 9.9]]:
		for longest: float in [GateShotPool.TAKE_MAX_S, GateShotPool.FEATURE_MAX_S]:
			var held: float = GateShotPool.take_length(case[0], case[1], longest)
			assert_gte(held, GateShotPool.MIN_HOLD_S, "no take under 1 s")
			var left: float = case[1] - case[0] - held
			assert_true(left <= 0.0 or left >= GateShotPool.MIN_HOLD_S - 1e-4, "%.1f to %.1f: the next take keeps its second" % case)
	assert_lt(GateShotPool.TAKE_MAX_S + GateJump.RING_HOLD_S, 3.0, "an ordinary take with the ring's flash on its end")
	assert_lt(GateShotPool.FEATURE_MAX_S + GateJump.RING_HOLD_S, 5.0, "a feature take with it")
	var features := PackedStringArray()
	for slot: StringName in GateShotPool.SLOTS:
		for id: String in pool.ids(slot):
			if pool.is_feature(slot, id):
				features.append("%s/%s" % [slot, id])
	assert_eq(Array(features), ["mouth/depart_low", "mouth/depart_quarter", "mouth/depart_front", "arrival_open/form_low",
			"arrival_open/form_quarter", "arrival_open/form_front", "arrival_open/wide_burst"],
			"the takes that earn the longer hold: the jump point forming, both ways (Q147, Q156), and the burst")
	assert_eq(Array(pool.forming(GateShotPool.MOUTH)), ["depart_low", "depart_quarter", "depart_front"])
	for seed_value: int in 100:  # the run-in's forming take plays only where the director puts it, never as a pick
		for slice: String in ["", GateShotPool.BEFORE, GateShotPool.ENTRY, GateShotPool.AFTER]:
			var picked: String = pool.next(_rng(seed_value), GateShotPool.MOUTH, PackedStringArray(), "", "", _all, slice)
			assert_false(pool.forms(GateShotPool.MOUTH, picked), "seed %d, %s slice: %s" % [seed_value, slice, picked])
	assert_eq(Array(pool.forming(GateShotPool.ARRIVAL_OPEN)), ["form_low", "form_quarter", "form_front"])
	for id: String in pool.forming(GateShotPool.ARRIVAL_OPEN):
		assert_eq(pool.when(GateShotPool.ARRIVAL_OPEN, id), GateShotPool.BEFORE, "%s opens the way back, never later" % id)
		# The arms' glow before it cuts in on a new angle: at least two glow takes keep the rule, so the pick has a choice.
		var fresh := PackedStringArray()
		for glow: String in pool.openers(GateShotPool.ARRIVAL_OPEN):
			if pool.when(GateShotPool.ARRIVAL_OPEN, glow) != GateShotPool.AFTER \
					and GateShotForming.gate_cut_is_new(pool, GateShotPool.ARRIVAL_OPEN, glow, GateShotDirector.FORM_LEAD_S, id):
				fresh.append(glow)
		assert_gte(fresh.size(), 2, "%s: glow takes that cut to it on a new angle: %s" % [id, fresh])
	assert_almost_eq(pool.max_s(GateShotPool.HOLD, "exterior"), 1.4, 1e-6, "the hold's opener is an insert (the reviewer, round 4)")
	assert_eq(pool.when(GateShotPool.ARRIVAL_OPEN, "wide_burst"), GateShotPool.AFTER, "it waits for the blue vortex to open")


func test_the_next_take_never_repeats_the_one_before_or_the_last_jumps_opening() -> void:
	for seed_value: int in 200:
		var rng: RandomNumberGenerator = _rng(seed_value)
		var used := PackedStringArray()
		var previous: String = ""
		for take: int in 9:
			var id: String = pool.next(rng, GateShotPool.APPROACH, used, previous, "trail_wide", _all)
			assert_ne(id, previous, "seed %d take %d repeats" % [seed_value, take])
			if take == 0:
				assert_ne(id, "trail_wide", "never the last jump's opening")
			var unused: Array = Array(pool.ids(GateShotPool.APPROACH)).filter(func(i: String) -> bool:
				return not used.has(i) and i != "trail_wide" and not pool.apart(GateShotPool.APPROACH, i, previous))
			if not unused.is_empty():
				assert_false(used.has(id), "seed %d: %s used twice while others were left" % [seed_value, id])
			used.append(id)
			previous = id


# Q137: the takes looking along the default autopilot view's line never open the run-in, and the near-copies never follow each
# other, whichever way round.
func test_takes_along_the_default_view_never_open_and_near_copies_never_meet() -> void:
	assert_eq(Array(pool.openers(GateShotPool.APPROACH)), ["gate_side", "high_over", "quarter_low", "fly_past"])
	assert_true(pool.apart(GateShotPool.APPROACH, "beside_behind", "trail_wide"))
	assert_true(pool.apart(GateShotPool.APPROACH, "trail_wide", "beside_behind"), "either way round")
	assert_false(pool.apart(GateShotPool.APPROACH, "gate_side", "trail_wide"))
	var none_clear: Callable = func(_slot: StringName, _id: String) -> bool: return false
	for seed_value: int in 200:
		for usable: Callable in [_all, none_clear]:
			var first: String = pool.next(_rng(seed_value), GateShotPool.APPROACH, PackedStringArray(), "", "", usable)
			assert_true(pool.opens(GateShotPool.APPROACH, first), "seed %d opens on %s" % [seed_value, first])
		var rng: RandomNumberGenerator = _rng(seed_value)
		var used := PackedStringArray()
		var previous: String = ""
		for take: int in 8:
			var id: String = pool.next(rng, GateShotPool.APPROACH, used, previous, "", _all)
			assert_false(pool.apart(GateShotPool.APPROACH, id, previous), "seed %d: %s right after %s" % [seed_value, id, previous])
			used.append(id)
			previous = id


# Q137: the opening comes from this round's bag and never from the last openings while another is left; a spent bag or an
# opener the camera cannot take gives way in that order.
func test_the_opener_pick_prefers_the_round_then_avoids_the_recent_ones() -> void:
	var legal := PackedStringArray(["gate_side", "high_over", "quarter_low", "fly_past"])
	for seed_value: int in 50:
		var got: String = GateShotPool.pick_opener(_rng(seed_value), legal, PackedStringArray(["high_over", "fly_past"]),
				PackedStringArray(["fly_past"]))
		assert_eq(got, "high_over", "the round's opener not used lately")
		got = GateShotPool.pick_opener(_rng(seed_value), legal, PackedStringArray(["fly_past"]), PackedStringArray(["fly_past"]))
		assert_true(got in ["gate_side", "high_over", "quarter_low"], "not a recent one, out of the round if need be: %s" % got)
		got = GateShotPool.pick_opener(_rng(seed_value), PackedStringArray(["fly_past"]), PackedStringArray(), PackedStringArray(["fly_past"]))
		assert_eq(got, "fly_past", "the only legal opener plays again")


func test_the_entry_slice_gets_an_entry_take_and_blocked_takes_never_play() -> void:
	for seed_value: int in 50:
		var entry: String = pool.next(_rng(seed_value), GateShotPool.MOUTH, PackedStringArray(), "", "", _all, GateShotPool.ENTRY)
		assert_eq(pool.when(GateShotPool.MOUTH, entry), GateShotPool.ENTRY, "seed %d: %s at the entry" % [seed_value, entry])
		var before: String = pool.next(_rng(seed_value), GateShotPool.MOUTH, PackedStringArray(), "", "", _all, GateShotPool.BEFORE)
		assert_ne(pool.when(GateShotPool.MOUTH, before), GateShotPool.ENTRY, "before the entry an entry take waits")
		for slice: String in [GateShotPool.ENTRY, GateShotPool.AFTER]:
			var used := PackedStringArray(["trail_mid", "pull_out"])
			var late: String = pool.next(_rng(seed_value), GateShotPool.MOUTH, used, "trail_mid", "", _all, slice)
			assert_false(pool.when(GateShotPool.MOUTH, late) == GateShotPool.BEFORE, "seed %d: %s at or after the entry" % [seed_value, late])
	var no_side: Callable = func(slot: StringName, id: String) -> bool: return not (slot == GateShotPool.APPROACH and id == "gate_side")
	for seed_value: int in 100:
		assert_ne(pool.next(_rng(seed_value), GateShotPool.APPROACH, PackedStringArray(), "", "", no_side), "gate_side")
	var only_one: Callable = func(_slot: StringName, id: String) -> bool: return id == "wide_burst"
	assert_eq(pool.next(_rng(1), GateShotPool.ARRIVAL_OPEN, PackedStringArray(), "wide_burst", "", only_one), "wide_burst",
			"the only clear take is played again rather than a blocked one")


func test_the_picks_are_seeded() -> void:
	var a: String = pool.next(_rng(42), GateShotPool.ARRIVAL_OUT, PackedStringArray(), "", "", _all)
	assert_eq(pool.next(_rng(42), GateShotPool.ARRIVAL_OUT, PackedStringArray(), "", "", _all), a)
	var seen: Dictionary = {}
	for seed_value: int in 100:
		var slice: String = GateShotPool.BEFORE if seed_value % 2 == 0 else GateShotPool.AFTER
		seen[pool.next(_rng(seed_value), GateShotPool.ARRIVAL_OPEN, PackedStringArray(), "", "", _all, slice)] = true
	assert_eq(seen.size(), pool.openers(GateShotPool.ARRIVAL_OPEN).size(), "every opening take comes up")
	for id: String in pool.forming(GateShotPool.ARRIVAL_OPEN):
		assert_false(seen.has(id), "%s follows the opening take, never is one" % id)


func test_the_camera_path_follows_the_predicted_poses() -> void:
	var shot: CinematicShot = CinematicShot.from_dict(&"m", {"keys": pool.keys(GateShotPool.MOUTH, "close_behind", "gate:G")})["shot"]
	var poses: Array[Transform3D] = [Transform3D(Basis.IDENTITY, Vector3.ZERO), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -500.0))]
	var path: PackedVector3Array = GateShotPool.camera_path(shot, PackedFloat32Array([0.0, 1.0]),
			func(_actor: String, i: int) -> Variant: return poses[i])
	assert_almost_eq(path[0].z, 26.0, 1e-3, "behind the ship")
	assert_almost_eq(path[1].z - path[0].z, -500.0, 1e-3, "and moving with it")


# Q161: every hold take that rides with a wingman keeps its camera at least `HOLD_WINGMAN_CLEAR_M` from it at every key, and a
# fighter's hull (a Starfury's box, flying the way its frame points) spans at most `HOLD_WINGMAN_SHARE` of the picture's height.
func test_the_holds_wingman_takes_stay_zoomed_out() -> void:
	var hull := AABB(Vector3(-7.7, -4.05, -4.9), Vector3(15.4, 8.1, 9.8))
	var checked: int = 0
	for id: String in pool.ids(GateShotPool.HOLD):
		for key: Dictionary in pool.keys(GateShotPool.HOLD, id, "gate:G"):
			var where: Dictionary = key["position"]
			var actor: String = where.get("actor", "")
			if actor != GateShotPool.WINGMAN_ACTOR and actor != GateShotPool.LAST_WINGMAN_ACTOR:
				continue
			checked += 1
			var raw: Array = where.get("offset", [0.0, 0.0, 0.0])
			var camera := Vector3(raw[0], raw[1], raw[2])
			var aim: Dictionary = key["look_at"]
			var raw_aim: Array = aim.get("offset", [0.0, 0.0, 0.0])
			assert_eq(String(aim.get("actor", "")), actor, "%s aims in its wingman's frame" % id)
			assert_gte(camera.length(), GateShotPool.HOLD_WINGMAN_CLEAR_M, "%s at %.1f s: %.0f m from the wingman" % [id,
					float(key["t"]), camera.length()])
			var view: Transform3D = Transform3D.IDENTITY.translated(camera).looking_at(Vector3(raw_aim[0], raw_aim[1], raw_aim[2]))
			var low: float = INF
			var high: float = -INF
			for i: int in 8:
				var corner: Vector3 = view.affine_inverse() * hull.get_endpoint(i)
				low = minf(low, corner.y / -corner.z)
				high = maxf(high, corner.y / -corner.z)
			var share: float = (high - low) / (2.0 * tan(deg_to_rad(float(key["fov"])) * 0.5) * 0.76)
			assert_lte(share, GateShotPool.HOLD_WINGMAN_SHARE, "%s at %.1f s: the hull spans %.1f%% of the picture" % [id,
					float(key["t"]), share * 100.0])
	assert_eq(checked, 6, "three wingman takes of two keys each")


# On a capital the takes that ride with the player's ship stand off in proportion; the gate's own takes stay where they are.
func test_a_capitals_takes_stand_farther_off() -> void:
	var plain: Array = pool.keys(GateShotPool.APPROACH, "trail_wide", "gate:G")
	pool.player_scale = 10.0
	var scaled: Array = pool.keys(GateShotPool.APPROACH, "trail_wide", "gate:G")
	for k: int in plain.size():
		for i: int in 3:
			assert_almost_eq(float(scaled[k]["position"]["offset"][i]), 10.0 * float(plain[k]["position"]["offset"][i]), 0.001)
	for slot: StringName in [GateShotPool.APPROACH, GateShotPool.MOUTH, GateShotPool.ARRIVAL_OPEN, GateShotPool.ARRIVAL_OUT]:
		for id: String in pool.ids(slot):
			for key: Dictionary in pool.keys(slot, id, "gate:G"):
				assert_true(key.has("position"), "%s keeps its keys" % id)
