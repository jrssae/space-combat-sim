extends GutTest
## Formation slots (M3-T07, architecture §16 D36) and the native formation behaviour on hand-built perceptions: no ship, no
## physics.
## Offsets are in the leader's body frame: x right, y up, +z behind (the nose is -Z).

const S: float = Formation.DEFAULT_SPACING_M
const TOL: float = 1e-4
const DT: float = 1.0 / 60.0
## The formation's closure caps near its slot and far from it (over the pilot's cruise), m/s, its gain, and its look-ahead.
const NEAR_CLOSURE_MPS: float = 60.0
const FAR_EXTRA_MPS: float = 100.0
const K_PER_S: float = 0.4
const LEAD_S: float = 0.5
const IDLE_SCORE: float = 0.05
## The least any attack scores.
const ATTACK_SCORE_MIN: float = 0.3

var _native: NativeThink


func before_each() -> void:
	_native = NativeThink.new()


# --- Formation ---------------------------------------------------------------------------------------------------


func test_the_default_is_a_finger_four_at_40_m() -> void:
	var f := Formation.new()
	assert_eq(f.shape, Formation.Shape.FINGER_FOUR)
	assert_eq(f.shape_name(), &"finger_four")
	assert_eq(f.spacing_m, 40.0)


func test_finger_four_two_left_and_behind_three_right_and_behind_four_right_of_three_and_further_back() -> void:
	var f := Formation.new()
	assert_eq(f.offset(0), Vector3.ZERO, "the leader sits at the origin")
	var two: Vector3 = f.offset(1)
	var three: Vector3 = f.offset(2)
	var four: Vector3 = f.offset(3)
	assert_lt(two.x, 0.0, "#2 left")
	assert_gt(two.z, 0.0, "#2 behind")
	assert_gt(three.x, 0.0, "#3 right")
	assert_gt(three.z, 0.0, "#3 behind")
	assert_gt(four.x, three.x, "#4 right of #3")
	assert_gt(four.z, three.z, "#4 further back than #3")
	for v: Vector3 in [two, three, four]:
		assert_eq(v.y, 0.0, "level")
	assert_eq(two, Vector3(-S, 0.0, S))
	assert_eq(three, Vector3(S, 0.0, S))
	assert_eq(four, Vector3(2.0 * S, 0.0, 2.0 * S))


func test_offsets_scale_with_the_spacing() -> void:
	var f := Formation.new(Formation.Shape.FINGER_FOUR, 60.0)
	assert_eq(f.offset(3), Vector3(120.0, 0.0, 120.0))
	f.spacing_m = 40.0
	assert_eq(f.offset(3), Vector3(80.0, 0.0, 80.0))


func test_wedge_is_a_v_with_four_on_the_left() -> void:
	var f := Formation.new(Formation.Shape.WEDGE)
	assert_eq(f.offset(1), Vector3(-S, 0.0, S))
	assert_eq(f.offset(2), Vector3(S, 0.0, S))
	assert_eq(f.offset(3), Vector3(-2.0 * S, 0.0, 2.0 * S), "#4 left of #2, further back")
	assert_eq(f.offset(4), Vector3(2.0 * S, 0.0, 2.0 * S))


func test_line_abreast_is_the_finger_four_on_the_leaders_line() -> void:
	var f := Formation.new(Formation.Shape.LINE_ABREAST)
	var finger := Formation.new()
	for slot: int in range(1, 4):
		assert_eq(f.offset(slot).z, 0.0, "slot %d abreast" % slot)
		assert_eq(f.offset(slot).x, finger.offset(slot).x, "slot %d keeps its side and order" % slot)


func test_no_two_slots_are_closer_than_the_spacing() -> void:
	# Avoidance pushes ships closer than about 35 m apart (two bounding radii plus 15 m), so slots never ask for that.
	for shape: int in Formation.NAMES.size():
		var f := Formation.new(shape as Formation.Shape)
		for a: int in 4:
			for b: int in range(a + 1, 4):
				assert_gte(f.offset(a).distance_to(f.offset(b)), S - TOL, "%s slots %d and %d" % [Formation.NAMES[shape], a, b])


# --- Big wings (M7-T74: Alpha grown to eleven formed up on one side of the V) ---------------------------------------


# Left and right counts among slots 1..`upto` of a wing of `size`.
func _arms(f: Formation, size: int, upto: int) -> Vector2i:
	var arms := Vector2i.ZERO
	for slot: int in range(1, upto + 1):
		var side: int = f.side(slot, size)
		arms.x += 1 if side < 0 else 0
		arms.y += 1 if side > 0 else 0
	return arms


func test_wings_of_two_to_twelve_keep_their_arms_within_one_ship_and_centre_the_odd_wingman() -> void:
	for shape: int in Formation.NAMES.size():
		var f := Formation.new(shape as Formation.Shape)
		for size: int in range(1, 12):  # member slots: wings of 2 to 12 ships with the leader
			var arms: Vector2i = _arms(f, size, size)
			var what: String = "%s, %d wingmen" % [Formation.NAMES[shape], size]
			assert_lte(absi(arms.x - arms.y), 1, "%s: arms %d left, %d right" % [what, arms.x, arms.y])
			if size > Formation.FINGER_FOUR_SLOTS and size % 2 == 1:
				var centre: Vector3 = f.offset(size, size)
				assert_eq(Formation.centre_slot(size), size, what)
				assert_eq(centre.x, 0.0, "%s: the odd one on the centreline" % what)
				assert_gt(centre.z, 0.0, "%s: behind the leader" % what)
				assert_eq(arms.x, arms.y, "%s: even arms beside it" % what)
			elif size > Formation.FINGER_FOUR_SLOTS:
				assert_eq(Formation.centre_slot(size), 0, what)
				assert_eq(arms.x, arms.y, "%s: even arms" % what)


func test_a_big_wings_arms_stay_within_one_ship_as_its_slots_fill_in_order() -> void:
	for shape: int in Formation.NAMES.size():
		var f := Formation.new(shape as Formation.Shape)
		for upto: int in range(1, 11):
			var arms: Vector2i = _arms(f, 11, upto)
			assert_lte(absi(arms.x - arms.y), 1, "%s, slots 1..%d of 11" % [Formation.NAMES[shape], upto])


func test_alpha_grown_to_eleven_flies_a_v_of_five_a_side_and_its_twelfth_between_the_second_pair() -> void:
	var f := Formation.new()
	var expected: Array[Vector3] = [Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(2, 0, 2), Vector3(-2, 0, 2), Vector3(-3, 0, 3),
			Vector3(3, 0, 3), Vector3(4, 0, 4), Vector3(-4, 0, 4), Vector3(-5, 0, 5), Vector3(5, 0, 5), Vector3(0, 0, 2)]
	for slot: int in range(1, 12):
		assert_eq(f.offset(slot, 11), expected[slot - 1] * S, "ALPHA %d" % (slot + 1))


func test_the_finger_four_and_the_three_ship_wedge_keep_their_look() -> void:
	assert_eq(Formation.centre_slot(3), 0, "no centre slot in a finger-four")
	assert_eq(Formation.centre_slot(1), 0, "a lone wingman stays on the left")
	var finger := Formation.new()
	assert_eq(finger.offset(1, 1), Vector3(-S, 0.0, S))
	assert_eq(finger.offset(3, 3), Vector3(2.0 * S, 0.0, 2.0 * S), "#4 right of #3")
	assert_eq(Formation.new(Formation.Shape.WEDGE).offset(3, 3), Vector3(-2.0 * S, 0.0, 2.0 * S), "#4 left of #2")


func test_a_wings_size_moves_no_arm_slot() -> void:
	# A wing growing for a launch (three slots to eleven) or shrinking back moves nobody on an arm.
	for shape: int in Formation.NAMES.size():
		var f := Formation.new(shape as Formation.Shape)
		for size: int in range(1, 12):
			for slot: int in range(1, size + 1):
				if slot != Formation.centre_slot(size):
					assert_eq(f.offset(slot, size), f.offset(slot, 11 if slot < 11 else 12), "%s slot %d of %d" % [
							Formation.NAMES[shape], slot, size])


func test_no_two_slots_of_any_wing_up_to_twelve_are_closer_than_the_spacing() -> void:
	for shape: int in Formation.NAMES.size():
		var f := Formation.new(shape as Formation.Shape)
		for size: int in range(1, 12):
			for a: int in size + 1:
				for b: int in range(a + 1, size + 1):
					assert_gte(f.offset(a, size).distance_to(f.offset(b, size)), S - TOL, "%s, %d wingmen: slots %d and %d" % [
							Formation.NAMES[shape], size, a, b])


func test_names_round_trip_and_unknown_names_are_minus_one() -> void:
	for shape: int in Formation.NAMES.size():
		assert_eq(Formation.shape_from_name(String(Formation.NAMES[shape])), shape)
	assert_eq(Formation.shape_from_name("WEDGE"), Formation.Shape.WEDGE, "case-insensitive")
	assert_eq(Formation.shape_from_name("box"), -1)
	assert_eq(Formation.NAMES, [&"finger_four", &"wedge", &"line_abreast"] as Array[StringName])


func test_slot_point_rotates_the_offset_into_the_leaders_frame() -> void:
	var at := Vector3(100.0, 50.0, -20.0)
	var o := Vector3(-40.0, 0.0, 40.0)
	assert_true(Formation.slot_point(at, Vector3.FORWARD, Vector3.UP, o).is_equal_approx(at + o), "identity frame")
	# Nose along world +X (yawed 90 degrees right): the leader's left is world -Z, its back world -X.
	var turned: Vector3 = Formation.slot_point(at, Vector3.RIGHT, Vector3.UP, o)
	assert_true(turned.is_equal_approx(at + Vector3(-40.0, 0.0, -40.0)), "left = -Z, behind = -X, got %s" % turned)
	# Rolled onto its side (up = world -X, nose -Z): the leader's left is world -Y.
	var rolled: Vector3 = Formation.slot_point(at, Vector3.FORWARD, Vector3.LEFT, Vector3(-40.0, 0.0, 0.0))
	assert_true(rolled.is_equal_approx(at + Vector3(0.0, -40.0, 0.0)), "got %s" % rolled)


# --- the formation behaviour --------------------------------------------------------------------------------------------


func _profile() -> AiProfile:
	var pr := AiProfile.new()
	pr.tactics = load(BrainFactory.DEFAULT_TACTICS_PATH) as RaiderTactics
	pr.cruise_mps = 100.0
	return pr


func _capability() -> ShipCapability:
	var cap := ShipCapability.new()
	cap.a_main = 30.0
	cap.a_retro = 15.0
	cap.a_rcs = Vector2(10.0, 10.0)
	cap.rate_max_rad = Vector3(1.0, 1.0, 1.5)
	return cap


func _contact(id: int, relation: Factions.Relation, at: Vector3, velocity: Vector3 = Vector3.ZERO,
		forward: Vector3 = Vector3.FORWARD, up: Vector3 = Vector3.UP) -> Contact:
	var c := Contact.new()
	c.id = id
	c.name = "C%d" % id
	c.relation = relation
	c.faction = Factions.RAIDERS if relation == Factions.Relation.HOSTILE else Factions.EARTH_ALLIANCE
	c.position = at
	c.velocity = velocity
	c.forward = forward
	c.up = up
	c.bounding_radius = 10.0
	c.is_ship = true
	c.hull_fraction = 1.0
	return c


## A pilot that only holds its place, in slot 1 of a finger-four led by contact 30.
func _member(order: AiContext.Order = AiContext.Order.COVER_ME) -> AiPilot:
	var pilot := AiPilot.new(_profile(), 1, [AiBehaviour.new(&"formation"), AiBehaviour.new(&"idle")])
	pilot.context.order = order
	pilot.context.leader_id = 30
	pilot.context.has_slot = true
	pilot.context.slot_offset = Formation.new().offset(1)
	return pilot


## One think of `pilot` at `at` (velocity `velocity`, nose -Z).
func _think(pilot: AiPilot, at: Vector3, velocity: Vector3, contacts: Array[Contact], now_s: float = 0.0) -> PilotCommand:
	var p := Perception.new()
	p.faction = Factions.EARTH_ALLIANCE
	p.capability = _capability()
	p.position = at
	p.velocity = velocity
	p.contacts = contacts
	p.self_id = 1
	p.now_s = now_s
	return _native.think(pilot, p, DT)


## What a member under `order` scores its formation, 60 m from the leader's place, with `contacts` in sight.
func _score(contacts: Array[Contact], order: AiContext.Order, leader_target_id: int = 0) -> float:
	var pilot := _member(order)
	pilot.context.leader_target_id = leader_target_id
	_think(pilot, Vector3(-60.0, 0.0, 0.0), Vector3.ZERO, contacts)
	return pilot.raw_score_of(&"formation")


func test_formation_scores_nothing_without_a_slot_or_a_leader() -> void:
	var at := Vector3(-40.0, 0.0, 40.0)
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO)
	var pilot := _member()
	_think(pilot, at, Vector3.ZERO, [leader])
	assert_gt(pilot.raw_score_of(&"formation"), 0.0, "a slot and the leader in sight")
	pilot.context.has_slot = false
	_think(pilot, at, Vector3.ZERO, [leader])
	assert_eq(pilot.raw_score_of(&"formation"), 0.0, "no slot: not in a wing")
	var alone := _member()
	_think(alone, at, Vector3.ZERO, [])
	assert_eq(alone.raw_score_of(&"formation"), 0.0, "the leader neither in sight nor on the wing's link")
	alone.context.leader_link_position = UniversePos.new(0.0, 0.0, -9000.0)
	_think(alone, at, Vector3.ZERO, [])
	assert_gt(alone.raw_score_of(&"formation"), 0.0, "the wing's link says where the leader is")


func test_formation_beats_idle_and_stands_aside_whenever_the_orders_allow_an_attack() -> void:
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO)
	var raider := _contact(20, Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -4500.0))
	var stickiness: float = _profile().stickiness
	var quiet: float = _score([leader], AiContext.Order.COVER_ME)
	assert_gt(quiet, IDLE_SCORE + stickiness, "takes over from idle")
	assert_eq(_score([leader, raider], AiContext.Order.COVER_ME), quiet, "cover me: a raider 4.5 km out may not be attacked")
	assert_eq(_score([leader, raider], AiContext.Order.FORM_ON_ME), quiet)
	var at_will: float = _score([leader, raider], AiContext.Order.ENGAGE_AT_WILL)
	assert_lt(at_will + stickiness, ATTACK_SCORE_MIN, "any attack takes over from it")
	assert_gt(at_will, 0.0)
	assert_eq(_score([leader, raider], AiContext.Order.ATTACK_MY_TARGET), quiet, "attack my target, but the leader has none")
	assert_eq(_score([leader, raider], AiContext.Order.ATTACK_MY_TARGET, 20), at_will, "the leader's target is in sight")


func test_in_its_slot_it_matches_the_leaders_velocity_and_faces_its_nose() -> void:
	var pilot := _member()
	var v_l := Vector3(0.0, 0.0, -100.0)
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)
	var cmd: PilotCommand = _think(pilot, Vector3(-40.0, 0.0, 40.0), v_l, [leader])
	assert_true(pilot.has_desired_velocity, "it seeks a velocity (the avoidance filter sees it)")
	assert_true(pilot.desired_velocity.is_equal_approx(v_l), "in the slot at the leader's velocity: %s" % pilot.desired_velocity)
	assert_eq(cmd.flight.rot, Vector3.ZERO, "already facing the leader's nose, level")
	assert_eq(cmd.flight.main_left + cmd.flight.retro_left, 0.0, "no thrust")
	assert_eq(pilot.describe()["state"], "in slot")


func test_when_the_rcs_cannot_keep_up_the_nose_leans_toward_the_acceleration() -> void:
	var pilot := _member()
	var v_l := Vector3(0.0, 0.0, -100.0)
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)
	# In the slot but sliding left at 20 m/s: the wish asks for 24 m/s^2 to the right, more than the 10 the RCS gives.
	var cmd: PilotCommand = _think(pilot, Formation.new().offset(1), v_l + Vector3(-20.0, 0.0, 0.0), [leader])
	assert_gt(cmd.flight.rot.y, 0.0, "yaws right, toward the acceleration")
	assert_true(pilot.desired_all_axes, "and its mains work at the angle")
	assert_gt((cmd.flight.strafe as Vector2).x, 0.0)


func test_a_turning_leader_feeds_its_flight_paths_swing_forward() -> void:
	var pilot := _member()
	var slot: Vector3 = Formation.new().offset(1)
	var v_l := Vector3(0.0, 0.0, -100.0)
	_think(pilot, slot, v_l, [_contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)])
	assert_almost_eq(pilot.desired_velocity.x, 0.0, 1e-4, "one look at the leader: no turn known yet")
	# A tick later the leader's velocity has turned left at 10 degrees/s (17.5 m/s^2 toward -X).
	var rate: float = deg_to_rad(10.0)
	var v_turned: Vector3 = v_l.rotated(Vector3.UP, rate * DT)
	var leader := _contact(30, Factions.Relation.FRIENDLY, v_turned * DT, v_turned)
	_think(pilot, slot + v_l * DT, v_l, [leader], DT)
	# The leader's 17.5 m/s^2 over the 1 s horizon, less the slot's swing to the right (w x arm: a slot behind a leader
	# turning left moves right, about 7 m/s here), plus the small error terms.
	assert_lt(pilot.desired_velocity.x, -5.0, "the wish leans into the turn: %s" % pilot.desired_velocity)
	pilot.context.has_slot = false
	_think(pilot, slot + v_l * DT, v_l, [leader], 2.0 * DT)
	assert_eq(pilot.current.id, &"idle", "out of its wing for a tick")
	pilot.context.has_slot = true
	_think(pilot, slot + v_l * DT, v_l, [leader], 3.0 * DT)
	assert_gt(pilot.desired_velocity.x, -1.0, "control handed over afresh: the estimate starts again")


func test_a_slow_leaders_thrust_does_not_fling_the_far_slot() -> void:
	# A leader at 5 m/s pulling 20 m/s^2 at 30 degrees off its path: v x a / |v|^2 reads as a 2 rad/s turn, and on the
	# far slot's 113 m arm that would add some 230 m/s (and 450 m/s^2) to a wish for a slot that hardly moved.
	var pilot := _member()
	var slot: Vector3 = Formation.new().offset(3)
	var v_l := Vector3(0.0, 0.0, -5.0)
	pilot.context.slot_offset = slot
	_think(pilot, slot, v_l, [_contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)])
	var accel := Vector3(0.5, 0.0, -0.866) * 20.0
	var v_next: Vector3 = v_l + accel * DT
	_think(pilot, slot + v_l * DT, v_l, [_contact(30, Factions.Relation.FRIENDLY, v_next * DT, v_next)], DT)
	# The leader's own 20 m/s^2 over the 1 s horizon, plus a few m/s of swing at most.
	assert_lt((pilot.desired_velocity - v_l).length(), 30.0, "the wish stays near the leader's: %s" % pilot.desired_velocity)


func test_the_error_closes_at_k_with_a_lead_on_both_ships() -> void:
	var pilot := _member()
	var v_l := Vector3(0.0, 0.0, -100.0)
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)
	# 50 m behind the slot, 10 m/s slower than the leader.
	var cmd: PilotCommand = _think(pilot, Vector3(-40.0, 0.0, 90.0), v_l + Vector3(0.0, 0.0, 10.0), [leader])
	var error: Vector3 = Vector3(0.0, 0.0, -50.0) + Vector3(0.0, 0.0, -10.0) * LEAD_S
	assert_true(pilot.desired_velocity.is_equal_approx(v_l + error * K_PER_S),
			"v_des = v_L + k (slot error + lead x velocity error): %s" % pilot.desired_velocity)


func test_closure_is_capped_near_and_faster_beyond_a_kilometre_and_a_half() -> void:
	var pilot := _member()
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO)
	var slot: Vector3 = Formation.new().offset(1)
	_think(pilot, slot + Vector3(0.0, 0.0, 600.0), Vector3.ZERO, [leader])
	assert_almost_eq(pilot.desired_velocity.length(), NEAR_CLOSURE_MPS, 1e-3, "600 m out: 60 m/s")
	assert_gt(pilot.desired_velocity.normalized().dot(Vector3.FORWARD), 0.999, "toward the slot")
	_think(pilot, slot + Vector3(0.0, 0.0, 2000.0), Vector3.ZERO, [leader])
	assert_almost_eq(pilot.desired_velocity.length(), _profile().cruise_mps + FAR_EXTRA_MPS, 1e-3,
			"2 km out: cruise + 100 m/s")
	assert_eq(pilot.describe()["state"], "joining")


func test_inside_150_m_it_faces_the_leaders_nose_and_rolls_to_its_up() -> void:
	var pilot := _member()
	var lean: Vector3 = Vector3(sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0)), 0.0)  # rolled 20 degrees right
	var yawed: Vector3 = Vector3(sin(deg_to_rad(10.0)), 0.0, -cos(deg_to_rad(10.0)))  # nose 10 degrees right
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, Vector3.ZERO, yawed, lean.rotated(Vector3.UP,
			deg_to_rad(-10.0)))
	var cmd: PilotCommand = _think(pilot, Formation.slot_point(Vector3.ZERO, yawed, Vector3.UP, Formation.new().offset(1)),
			Vector3.ZERO, [leader])
	assert_gt(cmd.flight.rot.y, 0.0, "yaws right onto the leader's nose")
	assert_gt(cmd.flight.rot.z, 0.0, "rolls right toward the leader's up")


func test_beyond_150_m_it_faces_the_way_it_needs_to_go_and_does_not_roll() -> void:
	var pilot := _member()
	var leader := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, Vector3.ZERO, Vector3.FORWARD,
			Vector3(1.0, 1.0, 0.0).normalized())
	# 400 m to the right of the slot, at rest: it has to go left.
	var cmd: PilotCommand = _think(pilot, Formation.new().offset(1) + Vector3(400.0, 0.0, 0.0), Vector3.ZERO, [leader])
	assert_lt(cmd.flight.rot.y, 0.0, "yaws left toward the slot")
	assert_eq(cmd.flight.rot.z, 0.0, "no roll until it is close")
	# Overshot: 400 m ahead of the slot at the leader's speed, it slows with the retros rather than flipping round.
	var v_l := Vector3(0.0, 0.0, -100.0)
	var moving := _contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)
	var braking: PilotCommand = _think(pilot, Formation.new().offset(1) + Vector3(0.0, 0.0, -400.0), v_l, [moving])
	assert_almost_eq(braking.flight.rot.length(), 0.0, 1e-6, "keeps its nose along its travel")
	assert_gt(braking.flight.retro_left, 0.0, "and brakes")


func test_out_of_sight_it_flies_to_the_leaders_position_on_the_link() -> void:
	var pilot := _member()
	pilot.context.leader_link_position = UniversePos.new(0.0, 0.0, -9000.0)
	pilot.context.leader_link_velocity = Vector3(0.0, 0.0, -100.0)
	_think(pilot, Vector3.ZERO, Vector3.ZERO, [])
	var v: Vector3 = pilot.desired_velocity
	assert_gt(v.normalized().dot(Vector3.FORWARD), 0.999, "toward the leader 9 km ahead: %s" % v)
	assert_almost_eq(v.length(), 100.0 + _profile().cruise_mps + FAR_EXTRA_MPS, 1e-3,
			"its velocity plus the far closure")


func test_the_pilot_forwards_the_formation_wish_to_the_driver() -> void:
	var pilot := AiPilot.new(_profile(), 1)
	pilot.add_behaviour(AiBehaviour.new(&"formation"))
	pilot.context.leader_id = 30
	pilot.context.has_slot = true
	pilot.context.slot_offset = Formation.new().offset(1)
	pilot.context.order = AiContext.Order.FORM_ON_ME
	var v_l := Vector3(0.0, 0.0, -100.0)
	var p := Perception.new()
	p.faction = Factions.EARTH_ALLIANCE
	p.capability = _capability()
	p.position = Vector3(-40.0, 0.0, 300.0)
	p.velocity = v_l
	p.contacts = [_contact(30, Factions.Relation.FRIENDLY, Vector3.ZERO, v_l)] as Array[Contact]
	_native.think(pilot, p, DT)
	assert_eq(pilot.current.id, &"formation")
	assert_true(pilot.has_desired_velocity)
	assert_gt((pilot.desired_velocity - v_l).dot(Vector3.FORWARD), 0.0, "closing on the slot ahead")
	assert_eq(pilot.wanted_target_id, PilotBrain.TARGET_NONE, "shows no target")
