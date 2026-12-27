extends GutTest
## Whose fight the player has come into: one call from each side, once a fight.

const EA: StringName = Factions.EARTH_ALLIANCE
const REACH_M: float = 15000.0
const OVER_S: float = 120.0

var fights: StandingFights


func before_each() -> void:
	Factions.reset()
	Factions.table().set_relation(&"narn", &"centauri", Factions.Relation.HOSTILE)
	fights = StandingFights.new()


func after_each() -> void:
	Factions.reset()


func _party(faction: StringName, x: float, met: bool) -> StandingFights.Party:
	return StandingFights.Party.new(null, faction, Vector3(x, 0.0, 0.0), met)


func _called(parties: Array[StandingFights.Party], now_s: float) -> Array:
	return fights.step(parties, EA, REACH_M, OVER_S, now_s).map(func(p: StandingFights.Party) -> StringName: return p.faction)


func test_each_side_calls_once() -> void:
	var far: Array[StandingFights.Party] = [_party(&"narn", 0.0, false), _party(&"centauri", 4000.0, false)]
	assert_eq(_called(far, 1.0), [], "he is not near")
	var near: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(&"centauri", 9000.0, false), _party(&"centauri", 4000.0, false)]
	var got: Array[StandingFights.Party] = fights.step(near, EA, REACH_M, OVER_S, 2.0)
	assert_eq(got.size(), 2)
	assert_eq(got[1].position.x, 4000.0, "the enemy nearest to the ship he met")
	for t: int in range(3, 200):
		assert_eq(_called(near, float(t)), [], "never again in the same fight")


func test_a_new_fight_brings_the_calls_again() -> void:
	var near: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(&"centauri", 4000.0, true)]
	assert_eq(_called(near, 1.0).size(), 2)
	assert_eq(_called([], 200.0), [])
	assert_eq(_called(near, 201.0).size(), 2)


func test_no_call_from_ships_that_do_not_fight() -> void:
	var peace: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(&"minbari", 1000.0, true)]
	assert_eq(_called(peace, 1.0), [])
	var apart: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(&"centauri", 16000.0, true)]
	assert_eq(_called(apart, 2.0), [])


func test_a_fight_against_his_own_enemy_is_no_interference() -> void:
	var raid: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(Factions.RAIDERS, 1000.0, true)]
	assert_eq(_called(raid, 1.0), [])


# Who calls in `parties` and what, with the player in a ship of `kin`.
func _said(parties: Array[StandingFights.Party], now_s: float, kin: StringName) -> Array:
	return fights.step(parties, EA, REACH_M, OVER_S, now_s, kin).map(func(p: StandingFights.Party) -> Array: return [p.faction, p.says])


func test_his_kin_ask_him_in_and_their_enemy_tells_him_to_stay_out() -> void:
	var near: Array[StandingFights.Party] = [_party(&"centauri", 0.0, true), _party(&"narn", 4000.0, true)]
	assert_eq(_said(near, 1.0, &"narn"), [[&"narn", "join_in"], [&"centauri", "stay_out"]])
	assert_eq(_said(near, 2.0, &"narn"), [])


func test_his_kin_ask_him_in_against_an_enemy_he_shares() -> void:
	var raid: Array[StandingFights.Party] = [_party(EA, 0.0, true), _party(Factions.RAIDERS, 1000.0, true)]
	assert_eq(_said(raid, 1.0, EA), [[EA, "join_in"]])
	raid.append(_party(&"shadows", 2000.0, true))
	assert_eq(_said(raid, 2.0, EA), [], "a second enemy brings no second call")


func test_a_change_of_ship_in_the_fight_brings_the_call_of_his_new_kin() -> void:
	var near: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(&"centauri", 4000.0, true)]
	assert_eq(_said(near, 1.0, EA).size(), 2)
	assert_eq(_said(near, 2.0, &"narn"), [[&"narn", "join_in"]])


func test_who_has_joined_is_not_asked() -> void:
	var near: Array[StandingFights.Party] = [_party(&"narn", 0.0, false), _party(&"centauri", 4000.0, false)]
	assert_eq(_said(near, 1.0, &"narn"), [])
	fights.join(&"narn", &"centauri")
	near[0].met = true
	assert_eq(_said(near, 2.0, &"narn"), [])
	assert_true(fights.is_going(&"centauri", &"narn"))


func test_raiders_chase_off_one_in_a_raider_ship() -> void:
	var raid: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(Factions.RAIDERS, 1000.0, true)]
	assert_eq(_said(raid, 1.0, Factions.RAIDERS), [[Factions.RAIDERS, "chased_off"]])


func test_kin_that_are_his_enemies_say_nothing() -> void:
	Factions.table().set_relation(&"narn", EA, Factions.Relation.HOSTILE)
	var near: Array[StandingFights.Party] = [_party(&"narn", 0.0, true), _party(&"centauri", 4000.0, true)]
	assert_eq(_said(near, 1.0, &"narn"), [])
