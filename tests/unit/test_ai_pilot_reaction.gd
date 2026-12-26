extends AiPilotCase
## AiPilot's hit reaction: a bolt hit hands control to evade after the reaction time, a burst is answered once,
## a ram or console hit is no interrupt, and awareness scales the evasion.

# --- hit reaction --------------------------------------------------------------------------------------------------


# A pilot attacking a raider 800 m ahead, just past its first tick (inside the minimum dwell).
func _attacking() -> Array:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -800.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 5)
	var p := _p([raider])
	_tick(pilot, p, 0.1)
	return [pilot, p]


func _advance(pilot: AiPilot, p: Perception, seconds: float) -> void:
	for i: int in maxi(1, roundi(seconds / DT)):
		p.now_s += DT
		_think(pilot, p)


func test_a_bolt_hit_hands_control_to_evade_after_the_reaction_time_even_inside_the_dwell() -> void:
	var setup: Array = _attacking()
	var pilot: AiPilot = setup[0]
	var p: Perception = setup[1]
	assert_eq(pilot.current.id, &"attack")
	p.last_bolt_hit_s = p.now_s
	p.last_hit_s = p.now_s
	var reaction: float = pilot.temperament.reaction_s()
	assert_almost_eq(reaction, 0.25, 1e-9, "a regular pilot: 0.25 s")
	_advance(pilot, p, reaction - 2.0 * DT)
	assert_eq(pilot.current.id, &"attack", "not yet")
	assert_lt(pilot.dwell_s, profile.min_dwell_s, "still inside the dwell")
	_advance(pilot, p, 2.0 * DT)
	assert_eq(pilot.current.id, &"evade", "at the reaction time")
	assert_true(_evasion(pilot).locked())
	assert_eq(_evasion(pilot).jinks, 1)
	# It holds through the whole first jink, though the hit's score fades after 2 s; then the attack resumes.
	var first_jink_s: float = _evasion(pilot).jink_left_s
	_advance(pilot, p, first_jink_s - 2.0 * DT)
	assert_eq(pilot.current.id, &"evade", "the first jink is flown in full")
	_advance(pilot, p, 4.0 * DT)
	assert_eq(pilot.current.id, &"attack", "one full jink done, then normal selection: back to the attack")


func test_further_hits_keep_it_evading() -> void:
	var setup: Array = _attacking()
	var pilot: AiPilot = setup[0]
	var p: Perception = setup[1]
	p.last_bolt_hit_s = p.now_s
	_advance(pilot, p, pilot.temperament.reaction_s() + DT)
	_advance(pilot, p, 1.0)
	p.last_bolt_hit_s = p.now_s  # hit again mid-jink: this jink, then one more
	_think(pilot, p)
	assert_eq(_evasion(pilot).jinks, 1)
	_advance(pilot, p, _evasion(pilot).jink_left_s + DT)
	assert_eq(_evasion(pilot).jinks, 2)
	assert_true(_evasion(pilot).locked(), "still held through the next full jink")
	assert_eq(pilot.current.id, &"evade")


# Ticks from a hit to its answer: the reaction is checked against the end of the tick.
func _reaction_ticks(pilot: AiPilot) -> int:
	return ceili((pilot.temperament.reaction_s() - 1e-6) / DT)


func test_a_burst_faster_than_the_reaction_is_answered_at_the_first_hit_plus_the_reaction() -> void:
	# Alternating fire hits every 0.125 s, inside a regular pilot's 0.25 s; the latest hit kept resetting the clock.
	var setup: Array = _attacking()
	var pilot: AiPilot = setup[0]
	var p: Perception = setup[1]
	var first_s: float = p.now_s + DT
	var answer_tick: int = _reaction_ticks(pilot) - 1
	for k: int in answer_tick + 1:
		p.now_s += DT
		if k % 7 == 0:
			p.last_bolt_hit_s = p.now_s
		_think(pilot, p)
		if k < answer_tick:
			assert_eq(pilot.current.id, &"attack", "not yet at %.3f s after the first hit" % (p.now_s - first_s))
	assert_gt(p.last_bolt_hit_s, first_s, "the burst is still on")
	assert_eq(pilot.current.id, &"evade", "evading at the first hit plus the reaction")


func test_an_answered_hit_does_not_fire_again_until_a_new_one_lands() -> void:
	var setup: Array = _attacking()
	var pilot: AiPilot = setup[0]
	var p: Perception = setup[1]
	p.last_bolt_hit_s = p.now_s + DT
	_advance(pilot, p, 7.0 * DT)
	p.last_bolt_hit_s = p.now_s  # a second hit inside the reaction: answered with the first
	_advance(pilot, p, pilot.temperament.reaction_s())
	assert_eq(pilot.current.id, &"evade", "it evades")
	assert_eq(_evasion(pilot).jinks, 1)
	_advance(pilot, p, _evasion(pilot).jink_left_s + 2.0 * DT)
	assert_eq(pilot.current.id, &"attack", "one reaction for both hits: back to the attack after a single jink")
	p.last_bolt_hit_s = p.now_s
	_advance(pilot, p, pilot.temperament.reaction_s() + DT)
	assert_eq(pilot.current.id, &"evade", "a new hit is answered after its own reaction time")


func test_a_ram_or_console_hit_is_no_interrupt() -> void:
	var setup: Array = _attacking()
	var pilot: AiPilot = setup[0]
	var p: Perception = setup[1]
	p.last_hit_s = p.now_s  # a ram: last_hit_s only
	_think(pilot, p)
	assert_eq(pilot.current.id, &"attack", "no bolt, no interrupt (the hit score alone does not outrank the attack in the dwell)")


func test_a_pilot_that_weighs_evade_zero_never_reacts() -> void:
	profile = _profile({&"attack": 1.0, &"evade": 0.0, &"retreat": 1.0, &"idle": 1.0})
	var setup: Array = _attacking()
	var pilot: AiPilot = setup[0]
	var p: Perception = setup[1]
	p.last_bolt_hit_s = p.now_s
	_think(pilot, p)
	assert_eq(pilot.current.id, &"attack")


func test_a_retreating_ship_that_is_hit_jinks_then_retreats_again() -> void:
	var raider := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -800.0), Vector3.BACK)
	var pilot := AiPilot.new(profile, 5)
	var p := _p([raider], 0.1)
	_tick(pilot, p, 0.1)
	assert_eq(pilot.current.id, &"retreat")
	p.last_bolt_hit_s = p.now_s
	_advance(pilot, p, pilot.temperament.reaction_s() + DT)
	assert_eq(pilot.current.id, &"evade", "it jinks")
	_advance(pilot, p, _evasion(pilot).jink_left_s + 0.5)
	assert_eq(pilot.current.id, &"retreat", "then keeps retreating")


func test_awareness_scales_evasion_for_threats_other_than_the_attack_target() -> void:
	# Two raiders: one it is attacking ahead, one on its tail. A rookie barely notices the tail; an ace breaks off for it.
	var target := _contact(20, "RAIDER 1", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, -300.0), Vector3.BACK)
	var tail := _contact(21, "RAIDER 2", Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 900.0), Vector3.FORWARD)
	var rookie: float = _tail_score(0.2, target, tail)
	assert_lt(rookie, _tail_score(0.95, target, tail), "the rookie's tail threat counts less")
	# The tail ship is its own target: no discount.
	assert_gt(_tail_score(0.2, null, tail), rookie, "its own target's threat is never discounted")


# What a pilot of `skill` that has gone for `ahead` (null: for the tail ship itself) scores its evasion of `tail`.
func _tail_score(skill: float, ahead: Contact, tail: Contact) -> float:
	profile = _profile({&"evade": 0.01})  # noticed, never flown: the attack keeps its target
	var pilot := AiPilot.new(profile, 1, [BehaviourEvade.new(), BehaviourAttack.new()], AiTemperament.new(skill, 0.5))
	var first: Contact = ahead if ahead != null else tail
	_tick(pilot, _p([first]))
	assert_eq(pilot.wanted_target_id, first.id)
	var both: Array[Contact] = [tail]
	if ahead != null:
		both.append(ahead)
	_tick(pilot, _p(both), 1.0)  # past the reaction time
	assert_eq(pilot.wanted_target_id, first.id, "still attacking it")
	return pilot.raw_score_of(&"evade")
