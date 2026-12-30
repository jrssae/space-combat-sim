extends GutTest
## The owner of free flight's event in progress: when it is free, how an event ends, and that each one does.

var events: FreeFlightEvents


func before_each() -> void:
	events = FreeFlightEvents.new()
	events.set_physics_process(false)
	add_child_autofree(events)


func _goes_on() -> StringName:
	return &""


func test_an_event_is_in_progress_until_its_watch_says_how_it_ended() -> void:
	var how: Array[StringName] = [&""]
	assert_true(events.is_free())
	var event: FreeFlightEvent = events.begin(FreeFlightEvent.RAID, "three raiders", 100.0, func() -> StringName: return how[0])
	watch_signals(events)
	events.check()
	assert_false(events.is_free())
	assert_eq(events.now(), event)
	how[0] = FreeFlightEvent.WON
	events.check()
	assert_true(events.is_free())
	assert_signal_emitted_with_parameters(events, "ended", [event])
	assert_eq(event.how, FreeFlightEvent.WON)
	assert_string_contains(event.summary(), "won")


func test_an_event_whose_watch_never_says_so_is_over_when_its_time_is_up() -> void:
	var event: FreeFlightEvent = events.begin(FreeFlightEvent.CAPITAL, "two fighters", 100.0, _goes_on)
	event.since_s = SimClock.now() - 99.0
	events.check()
	assert_false(events.is_free())
	event.since_s = SimClock.now() - 100.0
	events.check()
	assert_true(events.is_free())
	assert_eq(event.how, FreeFlightEvent.OVER)


func test_a_watch_that_is_gone_holds_nothing_open() -> void:
	events.begin(FreeFlightEvent.CAPITAL, "a cruiser", 100.0, Callable())
	events.check()
	assert_true(events.is_free())


func test_with_one_forced_during_another_it_is_free_when_both_are_over() -> void:
	var first: FreeFlightEvent = events.begin(FreeFlightEvent.RAID, "one", 100.0, _goes_on)
	var second: FreeFlightEvent = events.begin(FreeFlightEvent.CAPITAL, "two", 100.0, _goes_on)
	events.end(first, FreeFlightEvent.WON)
	assert_false(events.is_free())
	assert_eq(events.now(), second)
	events.end(second, FreeFlightEvent.LOST)
	events.end(second, FreeFlightEvent.WON)
	assert_true(events.is_free())
	assert_eq(second.how, FreeFlightEvent.LOST, "an event ends once")
	assert_eq(events.past.size(), 2)
