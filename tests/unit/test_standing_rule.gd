extends GutTest
## What the player's hits on ships that are not his enemies count as: attacks by side, accidents by ship.

const NARN: StringName = &"narn"
const SHIP: int = 11
const OTHER: int = 12

var rule: StandingRule


func before_each() -> void:
	rule = StandingRule.from_file()


func _attack(share: float, now_s: float, ship: int = SHIP) -> StandingRule.Verdict:
	return rule.attack(NARN, ship, rule.fired_at(NARN, now_s), share)


func test_the_files_numbers_are_the_agreed_ones() -> void:
	assert_eq(rule.number("attack_share"), 0.05)
	assert_eq(rule.number("attack_pause_s"), 5.0)
	assert_eq(rule.number("accidents"), 3.0)
	assert_eq(rule.number("station_accidents"), 5.0)
	assert_eq(rule.number("accident_window_s"), 90.0)
	assert_eq(rule.number("one_accident_s"), 2.0)
	assert_eq(rule.number("interfere_m"), 3000.0)


func test_a_first_attack_of_four_percent_brings_a_warning() -> void:
	assert_eq(_attack(0.04, 10.0), StandingRule.Verdict.ATTACK_WARNING)
	assert_true(rule.has_warned(NARN))


func test_a_first_attack_of_exactly_five_percent_is_still_a_warning() -> void:
	assert_eq(_attack(0.05, 10.0), StandingRule.Verdict.ATTACK_WARNING)


func test_a_first_attack_of_six_percent_makes_him_hostile() -> void:
	assert_eq(_attack(0.06, 10.0), StandingRule.Verdict.HOSTILE)


func test_the_shots_of_one_attack_add_up() -> void:
	assert_eq(_attack(0.03, 10.0), StandingRule.Verdict.ATTACK_WARNING)
	assert_eq(_attack(0.015, 13.0), StandingRule.Verdict.NONE)
	assert_eq(_attack(0.01, 16.0), StandingRule.Verdict.HOSTILE)


func test_two_attacks_of_one_percent_make_him_hostile() -> void:
	assert_eq(_attack(0.01, 10.0), StandingRule.Verdict.ATTACK_WARNING)
	assert_eq(_attack(0.01, 15.5), StandingRule.Verdict.HOSTILE)


func test_what_was_in_flight_when_he_held_his_fire_is_the_same_attack() -> void:
	var bout: int = rule.fired_at(NARN, 10.0)
	assert_eq(rule.attack(NARN, SHIP, bout, 0.01), StandingRule.Verdict.ATTACK_WARNING)
	assert_eq(rule.attack(NARN, SHIP, bout, 0.01), StandingRule.Verdict.NONE)


func test_a_second_attack_on_another_ship_of_the_side_counts() -> void:
	assert_eq(_attack(0.01, 10.0), StandingRule.Verdict.ATTACK_WARNING)
	assert_eq(_attack(0.01, 20.0, OTHER), StandingRule.Verdict.HOSTILE)


func test_a_missed_attack_does_not_use_up_the_warning() -> void:
	rule.fired_at(NARN, 10.0)
	assert_eq(_attack(0.01, 30.0), StandingRule.Verdict.ATTACK_WARNING)


func _accident_at(times: Array, chances: int = 3) -> Array:
	var out: Array = []
	for i: int in times.size():
		out.append(rule.accident(SHIP, i + 1, times[i], chances))
	return out


func test_three_accidents_in_ninety_seconds_are_let_pass() -> void:
	assert_eq(_accident_at([0.0, 30.0, 89.0]), [StandingRule.Verdict.WATCH_FIRE, StandingRule.Verdict.WATCH_FIRE,
			StandingRule.Verdict.LAST_CHANCE])


func test_a_fourth_in_ninety_seconds_makes_him_hostile() -> void:
	assert_eq(_accident_at([0.0, 30.0, 60.0, 90.0]).back(), StandingRule.Verdict.HOSTILE)


func test_four_in_a_hundred_seconds_do_not() -> void:
	assert_eq(_accident_at([0.0, 30.0, 60.0, 100.0]).back(), StandingRule.Verdict.LAST_CHANCE)


func test_babylon_five_lets_five_pass_and_not_a_sixth() -> void:
	var got: Array = _accident_at([0.0, 10.0, 20.0, 30.0, 40.0, 50.0], 5)
	assert_eq(got[4], StandingRule.Verdict.LAST_CHANCE)
	assert_eq(got[5], StandingRule.Verdict.HOSTILE)


func test_a_held_trigger_is_one_accident() -> void:
	assert_eq(rule.accident(SHIP, 7, 0.0, 3), StandingRule.Verdict.WATCH_FIRE)
	for i: int in range(1, 200):
		assert_eq(rule.accident(SHIP, 7, i * 0.5, 3), StandingRule.Verdict.NONE)
	assert_eq(rule.accidents_of(SHIP, 80.0), 1)


func test_hits_within_two_seconds_are_one_accident() -> void:
	assert_eq(rule.accident(SHIP, 1, 0.0, 3), StandingRule.Verdict.WATCH_FIRE)
	assert_eq(rule.accident(SHIP, 2, 1.9, 3), StandingRule.Verdict.NONE)
	assert_eq(rule.accident(SHIP, 3, 2.1, 3), StandingRule.Verdict.WATCH_FIRE)


func test_each_ship_counts_its_own_accidents() -> void:
	_accident_at([0.0, 10.0, 20.0])
	assert_eq(rule.accident(OTHER, 9, 30.0, 3), StandingRule.Verdict.WATCH_FIRE)
