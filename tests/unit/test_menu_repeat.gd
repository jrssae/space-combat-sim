extends GutTest
## The held-direction repeat (M10-T98): the press moves once, then a delay, then a steady rate; release, a direction change
## and the OS key echo behave.

var _r: MenuRepeat = null


func before_each() -> void:
	_r = MenuRepeat.new()


func _steps_over(seconds: float) -> int:
	var total: int = 0
	var frame: float = 1.0 / 60.0
	var t: float = 0.0
	while t < seconds:
		total += _r.advance(frame)
		t += frame
	return total


func test_the_press_moves_once_and_nothing_repeats_before_the_delay() -> void:
	assert_true(_r.press(MenuRepeat.DOWN))
	assert_eq(_steps_over(MenuRepeat.INITIAL_DELAY - 0.05), 0)


func test_after_the_delay_it_repeats_at_the_interval() -> void:
	_r.press(MenuRepeat.DOWN)
	_steps_over(MenuRepeat.INITIAL_DELAY)
	var steps: int = _steps_over(1.0)
	assert_between(steps, 9, 11, "about ten moves in a second at 0.1 s")


func test_a_long_hold_speeds_up() -> void:
	_r.press(MenuRepeat.DOWN)
	_steps_over(MenuRepeat.FAST_AFTER + 0.2)
	assert_between(_steps_over(1.0), 19, 21, "the fast interval is 0.05 s")


func test_release_stops_it() -> void:
	_r.press(MenuRepeat.DOWN)
	_steps_over(0.6)
	_r.release(MenuRepeat.DOWN)
	assert_eq(_r.active(), &"")
	assert_eq(_steps_over(1.0), 0)


func test_an_echo_is_not_a_new_press() -> void:
	assert_true(_r.press(MenuRepeat.DOWN))
	assert_false(_r.press(MenuRepeat.DOWN), "the OS echo or a jittering stick does not move again")
	assert_false(_r.press(MenuRepeat.DOWN))
	assert_eq(_steps_over(MenuRepeat.INITIAL_DELAY - 0.05), 0, "and does not restart or shorten the delay")


func test_a_direction_change_restarts_the_delay() -> void:
	_r.press(MenuRepeat.DOWN)
	_steps_over(0.8)
	assert_true(_r.press(MenuRepeat.UP), "the stick snapped across")
	assert_eq(_r.active(), MenuRepeat.UP)
	assert_eq(_steps_over(MenuRepeat.INITIAL_DELAY - 0.05), 0)
	assert_gt(_steps_over(0.2), 0)


func test_releasing_the_newer_of_two_directions_falls_back_to_the_older() -> void:
	_r.press(MenuRepeat.DOWN)
	_r.press(MenuRepeat.RIGHT)
	assert_eq(_r.active(), MenuRepeat.RIGHT)
	_r.release(MenuRepeat.RIGHT)
	assert_eq(_r.active(), MenuRepeat.DOWN)
	assert_eq(_steps_over(MenuRepeat.INITIAL_DELAY - 0.05), 0, "the older one starts its own delay")


func test_a_long_frame_sends_a_few_steps_not_a_flood() -> void:
	_r.press(MenuRepeat.DOWN)
	assert_lte(_r.advance(5.0), MenuRepeat.MAX_STEPS_PER_ADVANCE)


func test_nothing_held_nothing_due() -> void:
	assert_eq(_r.advance(10.0), 0)
	_r.press(MenuRepeat.UP)
	_r.clear()
	assert_eq(_r.advance(10.0), 0)
