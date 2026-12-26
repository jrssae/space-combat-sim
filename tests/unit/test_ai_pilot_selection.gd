extends AiPilotCase
## AiPilot selection (M3-T06, AC8, architecture §16 D34) in the native brain on hand-built perceptions: no ship, no physics.
## The selection rule (weighted score, stickiness, minimum dwell, emergency margin, tie order) on a route, whose score never
## moves, and a retreat, whose score follows the hull; then order gating, `describe()`, the scores of evade, retreat and idle,
## attack's target choice and aim wander, and that the same seed makes the same choices.
## The hit reaction is `test_ai_pilot_reaction`.

const IDLE_SCORE: float = 0.05
const ROUTE_SCORE: float = 0.5
const GUARD_SCORE: float = 0.25
## A retreat scores this at its hull threshold, up to 1 at no hull.
const RETREAT_SCORE_MIN: float = 0.85


# --- the selection rule ------------------------------------------------------------------------------------------


# A pilot leading a route and able to retreat, weighted so.
func _leading(route_weight: float, retreat_weight: float) -> AiPilot:
	profile = _profile({&"follow_path": route_weight, &"retreat": retreat_weight})
	var pilot := _pilot_of([AiBehaviour.new(&"retreat"), AiBehaviour.new(&"idle")])
	var route := Route.new()
	route.pace = Route.PACE_NONE
	route.add(UniversePos.new(0.0, 0.0, -50000.0))
	BehaviourFollowPath.attach(pilot, route)
	return pilot


# A hostile far enough off to fight nobody, and a hull at which a retreat of `weight` scores `weighted` (1: a whole hull).
func _scene(weighted: float = 0.0, weight: float = 1.0) -> Perception:
	var hull: float = 1.0
	if weighted > 0.0:
		hull = profile.retreat_below * (1.0 - (weighted / weight - RETREAT_SCORE_MIN) / (1.0 - RETREAT_SCORE_MIN))
	return _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -4000.0))], hull)


func test_the_highest_weighted_score_wins() -> void:
	var pilot := _leading(1.0, 0.6)
	_tick(pilot, _scene(0.53, 0.6))
	assert_eq(pilot.current.id, &"retreat")
	assert_almost_eq(pilot.score_of(&"retreat"), 0.53, 1e-6)
	assert_almost_eq(pilot.raw_score_of(&"retreat"), 0.53 / 0.6, 1e-6)
	assert_almost_eq(pilot.score_of(&"follow_path"), ROUTE_SCORE, 1e-6)
	var again := _leading(1.0, 0.5)
	_tick(again, _scene(0.47, 0.5))
	assert_eq(again.current.id, &"follow_path", "the weight multiplies the score")
	assert_almost_eq(again.raw_score_of(&"retreat"), 0.94, 1e-6, "though the retreat scores more")


func test_the_current_behaviour_keeps_a_stickiness_bonus() -> void:
	var pilot := _leading(1.0, 0.7)
	_tick(pilot, _scene(), 2.0)  # long past the dwell
	_tick(pilot, _scene(ROUTE_SCORE + profile.stickiness - 0.01, 0.7), 0.5)
	assert_eq(pilot.current.id, &"follow_path", "a challenger inside the stickiness bonus does not take over")
	var switches: int = pilot.switches
	_tick(pilot, _scene(ROUTE_SCORE + profile.stickiness + 0.01, 0.7))
	assert_eq(pilot.current.id, &"retreat", "one that beats it does")
	assert_eq(pilot.switches, switches + 1)
	assert_eq(pilot.dwell_s, 0.0, "and starts its own dwell")


func test_the_current_behaviour_keeps_control_for_the_minimum_dwell() -> void:
	var pilot := _leading(0.4, 0.5)
	_tick(pilot, _scene())
	assert_eq(pilot.current.id, &"follow_path")
	# Beats stickiness (0.15) but not the emergency margin (0.4): it must wait out the dwell.
	var hurt := _scene(0.45, 0.5)
	_tick(pilot, hurt, profile.min_dwell_s - 0.1)
	assert_eq(pilot.current.id, &"follow_path", "inside the dwell")
	_tick(pilot, hurt, 0.2)
	assert_eq(pilot.current.id, &"retreat", "after the dwell")


func test_an_emergency_challenger_takes_over_inside_the_dwell() -> void:
	var pilot := _leading(0.4, 0.7)
	_tick(pilot, _scene())
	var level: float = 0.4 * ROUTE_SCORE + profile.emergency_margin
	_tick(pilot, _scene(level - 0.002, 0.7))
	assert_eq(pilot.current.id, &"follow_path", "just short of the emergency margin")
	_tick(pilot, _scene(level + 0.002, 0.7))
	assert_eq(pilot.current.id, &"retreat", "past it: at once")


func test_ties_break_by_the_fixed_behaviour_order_not_by_insertion() -> void:
	# Out of its slot with nothing to attack, a wingman with a post scores both alike.
	var pilot := _pilot_of([AiBehaviour.new(&"idle"), AiBehaviour.new(&"formation"), AiBehaviour.new(&"evade")])
	BehaviourGuard.attach(pilot, UniversePos.new(0.0, 0.0, -900.0))
	pilot.context.leader_id = 30
	pilot.context.has_slot = true
	pilot.context.slot_offset = Vector3(60.0, 0.0, 60.0)
	_tick(pilot, _p([_contact(30, "ALPHA 1", Factions.Relation.FRIENDLY, Vector3(0.0, 0.0, -600.0))]))
	assert_eq(pilot.score_of(&"guard"), pilot.score_of(&"formation"))
	assert_almost_eq(pilot.score_of(&"guard"), GUARD_SCORE, 1e-6)
	assert_eq(pilot.current.id, &"guard")
	var ids: Array[StringName] = []
	for b: AiBehaviour in pilot.behaviours:
		ids.append(b.id)
	assert_eq(ids, [&"evade", &"guard", &"formation", &"idle"] as Array[StringName], "kept in AiPilot.TIE_ORDER")


func test_a_behaviour_that_scores_nothing_gives_up_control_at_once() -> void:
	var pilot := AiPilot.new(profile, 3)
	_tick(pilot, _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0))]))
	assert_eq(pilot.current.id, &"attack")
	_tick(pilot, _p())  # its target is gone: nothing to do, dwell or not
	assert_eq(pilot.current.id, &"idle")


# --- the behaviours ----------------------------------------------------------------------------------------------


func test_a_default_pilot_has_retreat_evade_attack_and_idle() -> void:
	var pilot := AiPilot.new(profile, 3)
	var ids: Array[StringName] = []
	for b: AiBehaviour in pilot.behaviours:
		ids.append(b.id)
	assert_eq(ids, [&"ram", &"retreat", &"evade", &"attack", &"idle"] as Array[StringName])
	_tick(pilot, _p())
	assert_eq(pilot.current.id, &"idle", "nothing around: the 0.05 fallback")
	assert_almost_eq(pilot.score_of(&"idle"), IDLE_SCORE, 1e-6)


func test_with_a_hostile_in_sight_it_attacks_and_wants_it_selected() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 3)
	_tick(pilot, _p([raider]))
	assert_eq(pilot.current.id, &"attack")
	assert_eq(pilot.wanted_target_id, 20, "the driver selects the attack's target")


func test_describe_names_the_behaviour_its_state_and_every_score() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 3)
	assert_eq(pilot.describe()["behaviour"], "none", "before the first tick")
	_tick(pilot, _p([raider]))
	var d: Dictionary = pilot.describe()
	assert_eq(d["behaviour"], "attack")
	assert_eq(d["state"], "approach")
	assert_eq(d["target"], "RAIDER 1")
	var scores: Dictionary = d["scores"]
	assert_eq(scores.keys(), ["ram", "retreat", "evade", "attack", "idle"])
	assert_gt(float(scores["attack"]), float(scores["idle"]))


func test_form_on_me_never_attacks() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -300.0), Vector3.BACK, Vector3.ZERO, 1)
	var pilot := AiPilot.new(profile, 3)
	pilot.context.order = AiContext.Order.FORM_ON_ME
	for i: int in 120:
		_tick(pilot, _p([raider]))
		assert_ne(pilot.current.id, &"attack")
		assert_eq(pilot.score_of(&"attack"), 0.0)


func test_attack_my_target_attacks_only_the_leaders_target() -> void:
	var near := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -400.0), Vector3.BACK, Vector3.ZERO, 1)
	var leaders := _contact(21, "RAIDER 2", Factions.Relation.HOSTILE, Vector3(2500.0, 0.0, -2500.0))
	var pilot := AiPilot.new(profile, 3)
	pilot.context.order = AiContext.Order.ATTACK_MY_TARGET
	pilot.context.leader_target_id = 21
	_tick(pilot, _p([near, leaders]))
	assert_eq(pilot.current.id, &"attack")
	assert_eq(pilot.wanted_target_id, 21, "the leader's target, not the nearer one attacking us")
	pilot.context.leader_target_id = 0
	_tick(pilot, _p([near, leaders]))
	assert_eq(pilot.score_of(&"attack"), 0.0, "no leader's target: no attack")


func test_cover_me_attacks_only_near_the_leader_and_stays_on_its_leash() -> void:
	var leader := _contact(30, "ALPHA 1", Factions.Relation.FRIENDLY, Vector3(0.0, 0.0, 100.0))
	var far := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -3000.0))
	var pilot := AiPilot.new(profile, 3)
	pilot.context.order = AiContext.Order.COVER_ME
	pilot.context.leader_id = 30
	_tick(pilot, _p([leader, far]))
	assert_eq(pilot.score_of(&"attack"), 0.0, "3 km from the leader, attacking nobody")
	# One with the leader selected, 3.5 km out: not yet a threat to cover against (every wave raider selects the player).
	var attacker := _contact(22, "RAIDER 3", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -3500.0), Vector3.BACK,
			Vector3.ZERO, 30)
	_tick(pilot, _p([leader, far, attacker]))
	assert_eq(pilot.score_of(&"attack"), 0.0, "far out, even though it has the leader selected")
	var close := _contact(23, "RAIDER 4", Factions.Relation.HOSTILE, Vector3(500.0, 0.0, 600.0))
	_tick(pilot, _p([leader, far, close]))
	assert_gt(pilot.score_of(&"attack"), 0.0, "within engage_radius_m of the leader")
	assert_eq(pilot.describe().get("target", ""), "RAIDER 4")
	# The leash: a wingman 3.5 km from its leader breaks off, whatever is near the leader.
	_tick(pilot, _p([_contact(30, "ALPHA 1", Factions.Relation.FRIENDLY, Vector3(0.0, 0.0, 3500.0)),
			_contact(24, "RAIDER 5", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 3000.0))]))
	assert_eq(pilot.score_of(&"attack"), 0.0, "too far from the leader: rejoin first")
	# The leader out of sight but alive (the wing's link): rejoin, do not hunt.
	pilot.context.leader_link_position = UniversePos.new(0.0, 0.0, 20000.0)
	_tick(pilot, _p([far]))
	assert_eq(pilot.score_of(&"attack"), 0.0, "leader out of sight: no hunting")
	pilot.context.leader_link_position = null
	_tick(pilot, _p([far]))
	assert_gt(pilot.score_of(&"attack"), 0.0, "no leader at all: at will")


func test_engage_at_will_is_the_default_order() -> void:
	assert_eq(AiPilot.new(profile, 3).context.order, AiContext.Order.ENGAGE_AT_WILL)
	assert_eq(AiContext.order_from_word("cover"), AiContext.Order.COVER_ME)
	assert_eq(AiContext.order_from_word("attack"), AiContext.Order.ATTACK_MY_TARGET)
	assert_eq(AiContext.order_from_word("dance"), -1)


func test_attack_prefers_a_hostile_attacking_a_friend_then_the_nearer_and_the_damaged() -> void:
	var ally := _contact(40, "ALPHA 3", Factions.Relation.FRIENDLY, Vector3(800.0, 0.0, 0.0))
	var near := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -900.0))
	var on_ally := _contact(21, "RAIDER 2", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1600.0), Vector3.FORWARD,
			Vector3.ZERO, 40)
	assert_eq(_target_of([ally, near, on_ally]), 21, "attacking a friend outweighs a few hundred metres")
	assert_eq(_target_of([ally, near]), 20)
	var damaged := _contact(22, "RAIDER 3", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -950.0), Vector3.FORWARD,
			Vector3.ZERO, -1, 0.2)
	assert_eq(_target_of([near, damaged]), 22, "the damaged one at about the same range")


# What a fresh attacker goes for among `contacts`.
func _target_of(contacts: Array[Contact]) -> int:
	var pilot := _pilot_of([BehaviourAttack.new()])
	_tick(pilot, _p(contacts))
	return pilot.wanted_target_id


# The turn commands of an attacker with its nose on a hostile at rest, a tick each: how far its aim wanders off it.
func _aim_wander(seed_value: int, ticks: int) -> PackedVector2Array:
	var pilot := _pilot_of([BehaviourAttack.new()], seed_value)
	var p := _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1400.0))])
	p.velocity = Vector3(0.0, 0.0, -profile.tactics.closing_near_mps)
	var out := PackedVector2Array()
	for i: int in ticks:
		var rot: Vector3 = _tick(pilot, p).flight.rot
		out.append(Vector2(rot.y, rot.x) / PilotSteering.K_FACE)  # radians off, for a rate maximum of 1 rad/s
	return out


func test_aim_error_is_a_slow_seeded_wander_within_the_profiles_bound() -> void:
	profile.aim_error_deg = 0.5
	var a: PackedVector2Array = _aim_wander(11, 1200)
	assert_eq(a, _aim_wander(11, 1200), "same seed, same offset")
	assert_ne(a, _aim_wander(12, 1200), "another seed wanders elsewhere")
	var bound: float = deg_to_rad(profile.aim_error_deg) * sqrt(2.0) + 1e-6
	var biggest: float = 0.0
	var biggest_step: float = 0.0
	for i: int in a.size():
		biggest = maxf(biggest, a[i].length())
		if i > 0:
			biggest_step = maxf(biggest_step, a[i].distance_to(a[i - 1]))
	assert_between(biggest, 0.3 * bound, bound)
	assert_lt(biggest_step, deg_to_rad(profile.aim_error_deg) * 0.05, "under 5 % of the bound per tick: not per-tick noise")
	profile.aim_error_deg = 0.0
	for offset: Vector2 in _aim_wander(11, 200):
		assert_almost_eq(offset, Vector2.ZERO, Vector2.ONE * 1e-6)


func test_evade_scores_a_hostile_on_our_tail_pointing_at_us() -> void:
	# Behind us (the nose is -Z, so +Z is behind) at 800 m, its nose on us.
	var tail := _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 800.0), Vector3.FORWARD)])
	var pilot := _pilot_of([BehaviourEvade.new()])
	_tick(pilot, tail, 0.5)
	assert_gt(pilot.raw_score_of(&"evade"), 0.0, "on our tail")
	assert_eq(pilot.describe()["threat"], "RAIDER 1")
	var off: Vector3 = Basis(Vector3.UP, deg_to_rad(18.0)) * Vector3.FORWARD
	assert_eq(_raw_score(&"evade", _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 800.0), off)])), 0.0,
			"its nose 18 degrees off us")
	assert_eq(_raw_score(&"evade", _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -800.0),
			Vector3.BACK)])), 0.0, "ahead of us: not the rear hemisphere")
	assert_eq(_raw_score(&"evade", _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 1250.0),
			Vector3.FORWARD)])), 0.0, "beyond 1.2 km")
	assert_eq(_raw_score(&"evade", _p([_contact(20, "ALPHA 2", Factions.Relation.FRIENDLY, Vector3(0.0, 0.0, 300.0),
			Vector3.FORWARD)])), 0.0, "a friend on our tail is no threat")


func test_evade_scores_incoming_fire_and_a_recent_hit() -> void:
	var pilot := _pilot_of([BehaviourEvade.new()])
	var p := _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0), Vector3.BACK)])
	_tick(pilot, p, 0.5)
	assert_eq(pilot.raw_score_of(&"evade"), 0.0, "nothing yet")
	native.incoming_fire = 2
	_tick(pilot, p, 0.5)
	assert_gt(pilot.raw_score_of(&"evade"), 0.0, "bolts about to pass close")
	assert_eq(pilot.describe()["threat"], "RAIDER 1", "the shooter: the hostile pointing at us")
	native.incoming_fire = 0
	p.now_s = 100.0
	p.last_hit_s = 98.5
	_think(pilot, p)
	assert_gt(pilot.raw_score_of(&"evade"), 0.0, "hit 1.5 s ago")
	p.last_hit_s = 97.5
	_think(pilot, p)
	assert_eq(pilot.raw_score_of(&"evade"), 0.0, "hit 2.5 s ago")


func test_an_evading_pilot_jinks_across_the_line_of_fire_and_reverses() -> void:
	var tail := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 600.0), Vector3.FORWARD)
	var pilot := AiPilot.new(profile, 9)
	var p := _p([tail])
	# The threat counts after the reaction time; the attack that took the first ticks then keeps its dwell.
	_tick(pilot, p, pilot.temperament.reaction_s() + profile.min_dwell_s + 2.0 * DT)
	assert_eq(pilot.current.id, &"evade", "a tail threat outranks attacking it, once the pilot has reacted")
	assert_true(pilot.has_desired_velocity)
	var first: Vector3 = pilot.desired_velocity - p.velocity
	assert_almost_eq(first.length(), 100.0, 1e-2, "it seeks 100 m/s to a side")
	assert_almost_eq(first.dot(Vector3.BACK), 0.0, 1e-2, "across the line of fire (the threat is straight behind)")
	assert_between(_evasion(pilot).jink_left_s, 2.0 - DT, 4.0)
	_tick(pilot, p, _evasion(pilot).jink_left_s + DT)
	assert_eq(_evasion(pilot).jinks, 2, "a reversal")
	assert_lt((pilot.desired_velocity - p.velocity).dot(first), 0.0, "the other way")
	assert_eq(pilot.describe()["behaviour"], "evade")
	assert_string_contains(String(pilot.describe()["state"]), "jink")


func test_retreat_scores_below_the_profiles_threshold_with_a_hostile_around() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1000.0))
	assert_gt(_raw_score(&"retreat", _p([raider], 0.2)), 0.0)
	assert_eq(_raw_score(&"retreat", _p([raider], 0.3)), 0.0, "above 25 %")
	assert_eq(_raw_score(&"retreat", _p([], 0.2)), 0.0, "nothing to retreat from")
	profile.retreat_below = 0.0
	assert_eq(_raw_score(&"retreat", _p([raider], 0.01)), 0.0, "a profile that fights to the death")


func test_a_retreating_pilot_flies_away_at_cruise_plus_50() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -800.0), Vector3.RIGHT)
	var pilot := AiPilot.new(profile, 3)
	_tick(pilot, _p([raider], 0.1))
	assert_eq(pilot.current.id, &"retreat", "retreat outranks attack")
	assert_true(pilot.has_desired_velocity)
	assert_almost_eq(pilot.desired_velocity, Vector3.BACK * (profile.cruise_mps + 50.0),
			Vector3.ONE * 1e-3)
	assert_false(_tick(pilot, _p([raider], 0.1)).combat.fire, "no fire while retreating")


func test_idle_holds_or_coasts_by_profile() -> void:
	profile.idle_hold = true
	var pilot := AiPilot.new(profile, 3)
	assert_true(_tick(pilot, _p()).flight.brake, "hold position")
	assert_eq(pilot.describe()["state"], "hold")
	profile.idle_hold = false
	var coasting := AiPilot.new(profile, 3)
	var cmd: PilotCommand = _tick(coasting, _p())
	assert_false(cmd.flight.brake)
	assert_false(coasting.has_desired_velocity, "coasting: the current velocity is the wish")


func test_a_profile_that_never_fires_holds_the_trigger_whatever_the_behaviour() -> void:
	profile.fires = false
	profile.tactics = load(BrainFactory.DEFAULT_TACTICS_PATH) as RaiderTactics
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -600.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 3)
	var p := _p([raider])
	p.muzzle_speed_mps = 350.0
	for i: int in 120:
		assert_false(_tick(pilot, p).combat.fire)
	var attack := pilot.behaviour(&"attack") as BehaviourAttack
	assert_eq(pilot.current, attack)
	assert_true(attack.firing, "the attack would have fired: nose on the lead, in range")


func test_the_same_seed_makes_the_same_choices_and_commands() -> void:
	var runs: Array = []
	for run: int in 2:
		var pilot := AiPilot.new(profile, 77)
		var picks: Array[String] = []
		for i: int in 900:
			# A raider swinging round from ahead to our tail and away again, firing now and then.
			var angle: float = float(i) / 900.0 * TAU
			var at := Vector3(sin(angle) * 900.0, 0.0, -cos(angle) * 900.0)
			var p := _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, at, -at.normalized())], 1.0 if i < 600 else 0.2)
			p.now_s = float(i) * DT
			native.incoming_fire = 1 if i % 200 < 20 else 0
			var cmd: PilotCommand = _think(pilot, p)
			picks.append("%s %s %s %s" % [pilot.current.id, cmd.flight.rot, cmd.flight.strafe, cmd.combat.fire])
		runs.append(picks)
	assert_eq(runs[0], runs[1])
	var behaviours: Dictionary = {}
	for line: String in runs[0] as Array[String]:
		behaviours[line.get_slice(" ", 0)] = true
	assert_true(behaviours.has("attack") and behaviours.has("evade") and behaviours.has("retreat"),
			"the run went through attack, evade and retreat: %s" % str(behaviours.keys()))


func test_reset_starts_over() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 3)
	_tick(pilot, _p([raider]), 0.5)
	pilot.reset()
	assert_null(pilot.current)
	assert_eq(pilot.wanted_target_id, PilotBrain.TARGET_NONE)
	assert_eq(pilot.describe()["behaviour"], "none")


func test_when_nothing_scores_it_falls_back_to_idle_never_to_a_zero_score() -> void:
	profile.weights[&"idle"] = 0.0
	var pilot := AiPilot.new(profile, 3)
	_tick(pilot, _p())
	assert_eq(pilot.current.id, &"idle", "the first pick with nothing scoring is idle, not the first in the tie order")
	_tick(pilot, _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0))]))
	assert_eq(pilot.current.id, &"attack")
	_tick(pilot, _p())
	assert_eq(pilot.current.id, &"idle", "attack has nothing to do: idle, not an attack at 0")
	var without_idle := _pilot_of([BehaviourAttack.new()])
	_tick(without_idle, _p())
	assert_null(without_idle.current, "no idle: nobody flies")
	assert_eq(without_idle.wanted_target_id, PilotBrain.TARGET_NONE)


func test_a_behaviour_weighted_zero_is_not_scored() -> void:
	profile.weights[&"attack"] = 0.0
	var pilot := AiPilot.new(profile, 3)
	_tick(pilot, _p([_contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0))]), 0.5)
	assert_eq(pilot.current.id, &"idle")
	assert_eq(pilot.raw_score_of(&"attack"), 0.0, "weighted 0: not asked")


func test_only_the_attack_advertises_a_target() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -1500.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 3)
	assert_eq(pilot.wanted_target_id, PilotBrain.TARGET_NONE, "before the first tick")
	_tick(pilot, _p([raider]))
	assert_eq(pilot.wanted_target_id, 20, "attacking it")
	_tick(pilot, _p([raider], 0.1), 1.2)
	assert_eq(pilot.current.id, &"retreat")
	assert_eq(pilot.wanted_target_id, PilotBrain.TARGET_NONE, "retreating: no target, not the driver's nearest hostile")
	var tail := _contact(21, "RAIDER 2", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 600.0), Vector3.FORWARD)
	var evading := AiPilot.new(profile, 3)
	_tick(evading, _p([tail]), evading.temperament.reaction_s() + profile.min_dwell_s + 2.0 * DT)
	assert_eq(evading.current.id, &"evade")
	assert_eq(evading.wanted_target_id, PilotBrain.TARGET_NONE, "evading: no target")


func test_the_engaged_target_is_seen_past_the_contact_cut() -> void:
	# A pilot perceives only its nearest contacts and the nearest hostile (here one contact, a friend). The target it is
	# attacking stays with it past the cut; a fresh pilot, which would pick that badly hurt ship too, never sees it.
	var hurt := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -2000.0), Vector3.FORWARD, Vector3.ZERO, -1, 0.05)
	var nearer := _contact(21, "RAIDER 2", Factions.Relation.HOSTILE, Vector3(200.0, 0.0, -1800.0))
	var friend := _contact(30, "ALPHA 2", Factions.Relation.FRIENDLY, Vector3(150.0, 0.0, -300.0))
	var crowd := _p([hurt, nearer, friend])
	assert_eq(_target_of(crowd.contacts), 20, "without a cut the hurt one is the better target")
	var pilot := _pilot_of([BehaviourAttack.new()])
	_tick(pilot, _p([hurt]))
	native.host.set_settings(1, 16)
	_tick(pilot, crowd)
	assert_eq(pilot.wanted_target_id, 20, "its target is kept past the cut")
	assert_eq(_target_of(crowd.contacts), 21, "a pilot that never saw it goes for the nearest hostile")
