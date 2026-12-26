extends GutTest
## When a ship's beams start and end (`BeamEvents`): its emitters of a weapon are one beam, a blink is no end, pulses in one volley are one.

const SHIP: int = 7
const TICK: float = 1.0 / 60.0

var events: BeamEvents
var log: Array = []


func before_each() -> void:
	events = BeamEvents.new()
	log = []
	events.started.connect(func(_at: Vector3, weapon: String, ship: int, stays: bool) -> void: log.append(["on", weapon, ship, stays]))
	events.ended.connect(func(weapon: String, ship: int) -> void: log.append(["off", weapon, ship]))


# `ticks` ticks of `emitters` emitters of a beam that stays on, lit since the first tick when `fresh`.
func _burn(ticks: int, emitters: int, fresh: bool) -> void:
	for t: int in ticks:
		for _e: int in emitters:
			events.line(SHIP, "big", Vector3.ZERO, true, fresh and t == 0)
		events.finish(TICK)


func _dark(seconds: float) -> void:
	for _t: int in roundi(seconds / TICK):
		events.finish(TICK)


func test_a_beam_that_stays_on_starts_once_and_ends_once() -> void:
	_burn(180, 3, true)
	assert_eq(log, [["on", "big", SHIP, true]], "three emitters, one beam, one start")
	_dark(BeamEvents.LINGER_S + 0.05)
	assert_eq(log.slice(1), [["off", "big", SHIP]])
	_dark(1.0)
	assert_eq([log.size(), events.count()], [2, 0], "and nothing is kept of it")


func test_a_blink_is_the_same_beam() -> void:
	_burn(60, 1, true)
	_dark(0.05)
	_burn(60, 1, true)
	assert_eq(log.size(), 1, "neither an end nor a new start")


func test_an_emitter_that_joins_late_is_a_new_beam() -> void:
	_burn(60, 1, true)
	events.line(SHIP, "big", Vector3.ZERO, true, false)
	events.line(SHIP, "big", Vector3.ONE, true, true)
	events.finish(TICK)
	assert_eq(log.size(), 2)
	_burn(2, 2, false)
	assert_eq(log.size(), 2)


func test_pulses_of_a_volley_are_one_and_have_no_end() -> void:
	for _t: int in 3:
		events.line(SHIP, "small", Vector3.ZERO, false, true)
		events.line(SHIP, "small", Vector3.ONE, false, true)
		events.finish(TICK)
	assert_eq(log, [["on", "small", SHIP, false]])
	_dark(0.2)
	events.line(SHIP, "small", Vector3.ZERO, false, true)
	_dark(1.0)
	assert_eq(log.size(), 2, "the next volley is heard, and none ends")


func test_ships_and_weapons_are_apart_and_a_ship_that_leaves_ends_its_beams() -> void:
	events.line(SHIP, "big", Vector3.ZERO, true, true)
	events.line(SHIP, "small", Vector3.ZERO, true, true)
	events.line(SHIP + 1, "big", Vector3.ZERO, true, true)
	events.finish(TICK)
	assert_eq(log.size(), 3)
	events.drop(SHIP)
	assert_eq(log.slice(3), [["off", "big", SHIP], ["off", "small", SHIP]])
	assert_eq(events.count(), 1)
