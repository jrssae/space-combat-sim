extends GutTest
## The screen over a first shader build: how far it is as a percentage, after a while that it is needed only once, and it goes away.


func test_the_status_is_a_percentage_only() -> void:
	assert_eq(ShaderPlate.status(0.0), "0 %")
	assert_eq(ShaderPlate.status(0.459), "45 %")
	assert_eq(ShaderPlate.status(1.0), "100 %")
	assert_eq(ShaderPlate.status(1.2), "100 %", "never past the end")


func test_it_says_the_wait_is_needed_once() -> void:
	assert_string_contains(ShaderPlate.WHY, "only once")
	assert_string_contains(ShaderPlate.WHY, "Future launches are much faster")


func test_the_fonts_have_every_letter_of_it() -> void:
	for letter: String in ShaderPlate.TITLE:
		assert_true(GameFonts.title().has_char(letter.unicode_at(0)), letter)
	for letter: String in (ShaderPlate.WHY + ShaderPlate.STARTING + ShaderPlate.CLOSING + "0123456789 %").replace("\n", ""):
		assert_true(GameFonts.body().has_char(letter.unicode_at(0)), letter)


func test_it_opens_with_the_first_drawing_and_closes() -> void:
	var plate := ShaderPlate.new()
	plate.close()  # nothing to close yet
	assert_false(plate.is_open())
	plate.draw(get_viewport(), 0.25, ShaderPlate.status(0.25))
	plate.draw(get_viewport(), 0.5, ShaderPlate.status(0.5))
	assert_true(plate.is_open())
	plate.close()
	assert_false(plate.is_open())


func test_the_explanation_waits_until_the_bar_was_up_for_two_seconds() -> void:
	var now: Array[int] = [5000]
	var plate := ShaderPlate.new()
	plate.clock_ms = func() -> int: return now[0]
	assert_false(plate.explains(), "nothing is up")
	plate.draw(get_viewport(), 0.1, "10 %")
	now[0] += ShaderPlate.WHY_AFTER_MS - 1
	assert_false(plate.explains())
	assert_false(plate.add_explanation())
	now[0] += 1
	assert_true(plate.explains())
	assert_true(plate.add_explanation(), "it joins a bar that has not moved")
	assert_false(plate.add_explanation(), "once")
	plate.close()
	plate.draw(get_viewport(), 0.0, "0 %")
	assert_false(plate.explains(), "the next build starts over")
	plate.close()
