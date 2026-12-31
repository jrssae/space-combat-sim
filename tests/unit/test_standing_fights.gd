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


func test_nobody_asks_the_pilot_they_are_after_to_join_in() -> void:
	var fight: Array[StandingFights.Party] = [_party(EA, 0.0, true), _party(Factions.RAIDERS, 4000.0, true)]
	var hunters: Array[StringName] = [Factions.RAIDERS]
	assert_eq(fights.step(fight, EA, REACH_M, OVER_S, 1.0, EA, hunters).size(), 0)
	assert_eq(fights.step(fight, EA, REACH_M, OVER_S, 2.0, EA).size(), 0, "nor once that raid is over: it is the same fight")
	fights.forget()
	assert_eq(fights.step(fight, EA, REACH_M, OVER_S, 3.0, EA).size(), 1, "one they have among themselves")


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


# The rule told ship by ship, every one against every other: what `step` must say with far fewer questions.
class ShipByShip extends RefCounted:
	var seen_s: Dictionary[String, float] = {}
	var told: Dictionary[String, StringName] = {}

	func step(parties: Array[StandingFights.Party], own: StringName, now_s: float, kin: StringName) -> Array:
		for key: String in seen_s.keys():
			if now_s - seen_s[key] > OVER_S:
				seen_s.erase(key)
				told.erase(key)
		var out: Array = []
		for one: StandingFights.Party in parties:
			for other: StandingFights.Party in parties:
				if not Factions.is_hostile(one.faction, other.faction) or one.position.distance_to(other.position) > REACH_M:
					continue
				var with_kin: bool = not kin.is_empty() and (one.faction == kin or other.faction == kin)
				var his_enemy: bool = Factions.is_hostile(own, one.faction) or Factions.is_hostile(own, other.faction)
				if his_enemy and not with_kin:
					continue
				var key: String = StandingFights.key_of(one.faction, other.faction)
				seen_s[key] = now_s
				if not one.met or (told.has(key) and (not with_kin or told[key] == kin)):
					continue
				var known: bool = told.has(key)
				var asked: bool = with_kin and told.keys().any(func(each: String) -> bool:
						return told[each] == kin and each.split("|").has(String(kin)))
				told[key] = kin
				for each: StandingFights.Party in [one, StandingFights._nearest_of(parties, other.faction, one.position)]:
					if with_kin and each.faction == kin:
						if not asked and (kin == Factions.RAIDERS or not Factions.is_hostile(own, kin)):
							out.push_front([parties.find(each), "chased_off" if kin == Factions.RAIDERS else "join_in"])
					elif not known and not his_enemy:
						out.append([parties.find(each), "stay_out"])
		return out


func test_by_sides_it_says_the_same_as_ship_by_ship() -> void:
	var sides: Array[StringName] = [&"narn", &"centauri", &"minbari", &"drazi", EA, Factions.RAIDERS, &"shadows"]
	Factions.table().set_relation(&"drazi", &"minbari", Factions.Relation.HOSTILE)
	Factions.table().set_relation(&"drazi", &"centauri", Factions.Relation.HOSTILE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 287
	var calls: int = 0
	for round_no: int in 60:
		fights = StandingFights.new()
		var plain := ShipByShip.new()
		for look: int in 12:
			var parties: Array[StandingFights.Party] = []
			for i: int in rng.randi_range(0, 24):
				var p: StandingFights.Party = _party(sides[rng.randi_range(0, sides.size() - 1)], rng.randf_range(-20000.0, 20000.0), rng.randf() < 0.2)
				p.position.z = rng.randf_range(-20000.0, 20000.0)
				parties.append(p)
			var kin: StringName = ([&"", &"narn", &"drazi", EA, Factions.RAIDERS] as Array[StringName])[rng.randi_range(0, 4)]
			var now_s: float = look * 50.0
			var want: Array = plain.step(parties, EA, now_s, kin)
			var got: Array = fights.step(parties, EA, REACH_M, OVER_S, now_s, kin).map(func(p: StandingFights.Party) -> Array:
				return [parties.find(p), p.says])
			calls += want.size()
			var going: Array = Array(fights.going())
			var plain_going: Array = plain.seen_s.keys()
			going.sort()
			plain_going.sort()
			if got != want or going != plain_going:
				fail_test("round %d look %d: %s, not %s" % [round_no, look, got, want])
				return
	assert_gt(calls, 200, "there was something to say")


func test_a_look_does_not_grow_with_the_square_of_the_ships() -> void:
	var parties: Array[StandingFights.Party] = []
	for i: int in 100:
		parties.append(_party(&"narn" if i % 2 == 0 else &"centauri", i * 50.0, false))
	fights.step(parties, EA, REACH_M, OVER_S, 1.0)
	assert_true(fights.is_going(&"narn", &"centauri"))
	assert_lt(fights.measured, 101, "two fleets in reach of each other")
	for i: int in 10:
		parties[i * 7].met = true
	assert_eq(fights.step(parties, EA, REACH_M, OVER_S, 2.0).size(), 2)
	assert_lt(fights.measured, 101, "ships he has met")
	fights.step(parties, EA, REACH_M, OVER_S, 3.0)
	assert_lt(fights.measured, 101, "a fight he was called for")
	for i: int in range(1, 100, 2):
		parties[i].position.x += 60000.0
	fights.step(parties, EA, REACH_M, OVER_S, 4.0)
	assert_lt(fights.measured, 101, "two fleets out of reach")


func test_an_enemy_near_a_civilian_is_looked_for_by_sides() -> void:
	var sides: Array[SideShips] = []
	for i: int in 100:
		SideShips.of(sides, &"narn" if i % 2 == 0 else &"minbari").add(i, Vector3(i * 10.0, 0.0, 0.0))
	var foes: Dictionary[StringName, Array] = {}
	assert_true(SideShips.enemy_near(sides, foes, &"centauri", Vector3(400.0, 0.0, 0.0), REACH_M))
	assert_false(SideShips.enemy_near(sides, foes, &"centauri", Vector3(40000.0, 0.0, 0.0), REACH_M))
	assert_false(SideShips.enemy_near(sides, foes, EA, Vector3.ZERO, REACH_M))
	assert_eq(sides[0].measured + sides[1].measured, 1)
