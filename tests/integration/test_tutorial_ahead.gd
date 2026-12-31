extends TutorialSteps
## A pilot ahead of the instructor in the tutorial: his line about a step done already stops, those still to come about it are dropped, he
## says one of his five remarks, once for the jump, and the title and his voice go on with the next step not yet done. The lines about
## the pilot's safety come however far ahead he is.


func test_a_move_made_during_the_first_words_is_passed_with_a_remark_and_the_next_is_asked_for() -> void:
	await _fly()
	await goto(&"flight_checks")
	await wait_for("the first words", func() -> bool: return _line() == &"instructor_box", 600)
	source.hold(InputAdapter.PITCH_UP)
	await wait_for("the pitch shown", func() -> bool: return api().checks.has_shown(&"pitch"), 1200)
	source.release_all()
	await wait_for("the first move not made yet", func() -> bool: return _check_open(&"yaw"), 1800)
	assert_true(journal_has("check pitch already done"))
	assert_false(journal_has("check pitch hint"), "no word on it")
	assert_eq(api().remarks_said().size(), 1)
	assert_has(Script_.AHEAD, api().remarks_said()[0])
	assert_eq(main.mission.hint.label, api().check_book.make(&"yaw").title(), "the title is the next step's")
	await wait_for("the voice at the title's step", func() -> bool: return _line() == &"check_yaw", 900)


func test_a_pilot_who_flies_the_course_at_once_hears_no_more_of_how_it_starts() -> void:
	await _fly()
	await goto(&"course")
	await wait_for("his first words on it", func() -> bool: return _line() == &"instructor_course_intro", 1200)
	_put_player(Script_.COURSE_AT[0] + Vector3(0.0, 120.0, 0.0))
	await _ticks(3)
	assert_eq(api().waypoint_name, "NAV 2", "the course goes on")
	assert_eq(api().remarks_said().size(), 1)
	var heard: Array[StringName] = []
	for _i: int in 400:
		await _ticks(1)
		if _line() != &"" and not heard.has(_line()):
			heard.append(_line())
	assert_false(heard.has(&"instructor_course_cue") or heard.has(&"instructor_course_go"), "not: %s" % [heard])
	assert_has(heard, &"instructor_course_clock", "the next thing is what he says")


func test_the_warning_of_vortexes_comes_also_for_a_pilot_already_at_the_gate() -> void:
	await _fly()
	await goto(&"jumpgate")
	assert_true(main.ship.targeting.select_by_name(Script_.GATE))
	var near: UniversePos = api().gate_point(1500.0)
	main.mission.stage.place("player", near)
	await wait_for("the gate's offer", func() -> bool: return api().fact(&"gate_offer") >= 1.0, 600)
	await wait_for("the warning", func() -> bool: return _line() == &"instructor_gate_caution", 1800)
	assert_false(_said(&"instructor_gate_cue") and api().remarks_said().is_empty(), "how to fly there is behind him")
	var text: String = api().dialog_book.line(&"instructor_gate_caution").text
	for word: String in ["caution", "jumpgates", "jump points", "energy", "destroy"]:
		assert_string_contains(text, word)


# The five lines, the two asked for among them.
func test_the_instructor_has_five_remarks() -> void:
	var book: DialogBook = DialogBook.load_file("res://data/dialog/tutorial.json")["book"]
	assert_eq(Script_.AHEAD.size(), 5)
	assert_eq(book.line(Script_.AHEAD[0]).text, "I see you've jumped ahead in the checklist.")
	assert_eq(book.line(Script_.AHEAD[1]).text, "Aren't you eager to dive in?")
	for id: StringName in Script_.AHEAD:
		assert_eq(book.line(id).speaker, &"instructor")
		assert_lt(book.line(id).text.length(), 60, "short: %s" % id)
