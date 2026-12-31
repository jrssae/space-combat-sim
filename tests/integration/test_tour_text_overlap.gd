extends TutorialSteps
## No text covers another while the instructor and Control speak: the comms panel's line keeps off the station tour's caption and
## the control check's hint, in the chase and the cockpit view, at every window size the HUD is tested at and at every text
## size of the menus.

const SIZES: Array[Vector2i] = [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(3840, 2160)]
const TEXT_SIZES: Array[int] = [18, 24, 36]

var _window_size: Vector2i
var _text_size: Variant


func before_each() -> void:
	super()
	_window_size = get_window().size
	_text_size = Settings.get_value(&"menu_text_size")


func after_each() -> void:
	get_window().size = _window_size
	Settings.set_value(&"menu_text_size", _text_size)
	super()


# The longest line of the tutorial, on the panel now.
func _say_the_longest() -> void:
	var longest: DialogBook.Line = null
	for id: StringName in api().dialog_book.line_ids():
		var line: DialogBook.Line = api().dialog_book.line(id)
		if longest == null or line.text.length() > longest.text.length():
			longest = line
	api().dialog.say(longest, true)


# At each size of the window and of the text, `check` is given what is on screen once it has been drawn.
func _at_every_size(check: Callable) -> void:
	for size: Vector2i in SIZES:
		get_window().size = size
		for text_size: int in TEXT_SIZES:
			Settings.set_value(&"menu_text_size", text_size)
			_say_the_longest()
			for _i: int in 3:
				await get_tree().process_frame
			check.call("%s, text %d" % [size, text_size])


func test_a_radio_line_never_covers_the_tours_caption() -> void:
	await _fly()
	# The view is kept between flights, and in the cockpit the line stands at the top.
	assert_true(run("camera chase").ok)
	await goto(&"tour")
	await wait_for("the first stop", func() -> bool: return main.tours.playing, 1200)
	assert_eq(run("tour stop").ok, true)
	assert_true(run("mission goto jumpgate").ok)
	await _ticks(10)
	main.tours.captions = true
	assert_eq(main.tours.start("heavy_cannons"), "")
	var caption: Label = main.tours._caption
	await _at_every_size(func(what: String) -> void:
		assert_true(main.tours.playing and caption.visible, "%s: the stop plays with its caption" % what)
		var plate: Rect2 = main.mission.comms.drawn_plate
		assert_true(plate.has_area())
		assert_false(plate.intersects(caption.get_global_rect()), "%s: the line %s keeps off the caption %s" % [what, plate, caption.get_global_rect()])
		assert_true(main.get_viewport().get_visible_rect().encloses(plate), "%s: and stays in the window" % what))
	main.tours.stop()
	for _i: int in 3:
		await get_tree().process_frame
	var layout: CommsLayout = CommsLayout.compute(main.get_viewport().get_visible_rect().size)
	assert_almost_eq(main.mission.comms.drawn_plate.end.y, layout.bottom_y, 0.5, "the caption gone, the line that is up goes back down")


func test_a_radio_line_never_covers_the_control_hint_in_either_view() -> void:
	await _fly()
	await goto(&"flight_checks")
	for view: String in ["chase", "cockpit"]:
		assert_true(run("camera %s" % view).ok)
		api().checks.stop()
		assert_true(run("checks start roll").ok)
		main.mission.hint.acknowledge(["SWITCH THE GUNS TO ALTERNATING FIRE", "PITCH THE NOSE UP OR DOWN"] as Array[String])
		main.mission.hint.done_left_s = 1000.0
		await _at_every_size(func(what: String) -> void:
			var window: Vector2 = main.get_viewport().get_visible_rect().size
			assert_true(main.mission.hint.is_showing())
			var place: Dictionary = ControlHint.place(window)
			var top: float = (place["label_pos"] as Vector2).y - ControlHint.LABEL_PX * float(place["scale"])
			var hint := Rect2(0.0, top, window.x, (place["done_pos"] as Vector2).y + 8.0 * float(place["scale"]) - top)
			assert_false(main.mission.comms.drawn_plate.intersects(hint), "%s, %s view: the line keeps off the hint" % [what, view]))
