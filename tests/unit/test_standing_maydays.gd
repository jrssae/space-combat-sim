extends GutTest
## Which civilian ship under fire calls for help: not each hit, not each ship, and never one that only bumped into something.

const GAP_S: float = 60.0
const SHIP_GAP_S: float = 240.0

var maydays: StandingMaydays


func before_each() -> void:
	maydays = StandingMaydays.new()


# The id of the ship that calls at `now_s`, 0 for none; `hulls` is `{id: hull}`.
func _caller(hulls: Dictionary, now_s: float, hunted: bool = true) -> int:
	var ships: Array[StandingMaydays.Civilian] = []
	for id: int in hulls:
		ships.append(StandingMaydays.Civilian.new(null, id, hulls[id], hunted))
	var caller: StandingMaydays.Civilian = maydays.step(ships, GAP_S, SHIP_GAP_S, now_s)
	if caller == null:
		return 0
	maydays.called(caller, now_s)
	return caller.id


func test_the_ship_that_lost_most_calls() -> void:
	assert_eq(_caller({1: 1.0, 2: 0.8, 3: 1.0}, 1.0), 0, "damage from before is no fire")
	assert_eq(_caller({1: 0.95, 2: 0.7, 3: 1.0}, 2.0), 2)


func test_one_call_a_minute_and_the_same_ship_not_again_for_four() -> void:
	_caller({1: 1.0, 2: 1.0}, 0.0)
	assert_eq(_caller({1: 0.9, 2: 1.0}, 1.0), 1)
	assert_eq(_caller({1: 0.9, 2: 0.9}, 30.0), 0, "the radio has just carried one")
	assert_eq(_caller({1: 0.8, 2: 0.9}, 62.0), 0, "ship 1 has called")
	assert_eq(_caller({1: 0.7, 2: 0.8}, 63.0), 2)
	assert_eq(_caller({1: 0.6, 2: 0.7}, 242.0), 1)


func test_no_enemy_about_no_call() -> void:
	_caller({1: 1.0}, 0.0)
	assert_eq(_caller({1: 0.5}, 1.0, false), 0)


func test_a_ship_with_no_room_on_the_radio_tries_again() -> void:
	var ship: Array[StandingMaydays.Civilian] = [StandingMaydays.Civilian.new(null, 1, 1.0, true)]
	maydays.step(ship, GAP_S, SHIP_GAP_S, 0.0)
	ship[0].hull = 0.9
	assert_not_null(maydays.step(ship, GAP_S, SHIP_GAP_S, 1.0))
	ship[0].hull = 0.8
	assert_not_null(maydays.step(ship, GAP_S, SHIP_GAP_S, 2.0), "nobody heard the first")


func test_a_ship_forgotten_may_call_again() -> void:
	var ship := StandingMaydays.Civilian.new(null, 1, 1.0, true)
	maydays.step([ship], GAP_S, SHIP_GAP_S, 0.0)
	maydays.called(ship, 0.0)
	maydays.forget_ship(1)
	ship.hull = 0.9
	assert_null(maydays.step([ship], GAP_S, SHIP_GAP_S, GAP_S + 1.0), "another ship: its hull was never seen whole")
	ship.hull = 0.8
	assert_eq(maydays.step([ship], GAP_S, SHIP_GAP_S, GAP_S + 2.0), ship)
