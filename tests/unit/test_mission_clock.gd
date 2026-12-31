extends GutTest
## A mission's timed run (`MissionClock`) and its place on the HUD (`HudClock`): the mark says at every time what `TutorialRules` would rate
## it; the time stands still and is held after the stop; it is drawn in both views, clear of the lines round it, its digits in slots of one
## width; each mark is a shape of its own.

const VIEWS: Array[Vector2] = [Vector2(1920.0, 1080.0), Vector2(1280.0, 720.0), Vector2(960.0, 540.0), Vector2(3440.0, 1440.0)]
const RATED: Dictionary = {MissionClock.BEST: TutorialRules.EXEMPLARY, MissionClock.GOOD: TutorialRules.PAR,
		MissionClock.SLOW: TutorialRules.BELOW_PAR, MissionClock.STRUCK: TutorialRules.BUOY_STRUCK}


class Canvas extends Control:
	var painter: HudPainter = null
	var frame: HudFrame = null

	func _init() -> void:
		painter = HudPainter.new(self)
		painter.record_text = true

	func _draw() -> void:
		painter.paint(frame, frame)


var world: MissionWorld
var clock: MissionClock


func before_each() -> void:
	world = MissionWorld.new()
	world.time_s = 40.0
	clock = MissionClock.new(world)


func test_the_mark_is_what_the_course_would_be_rated() -> void:
	var rules: TutorialRules = TutorialRules.load_file()["rules"]
	clock.start(rules.exemplary_time_s(), rules.par_time_s())
	for time_s: float in [0.0, 50.0, rules.exemplary_time_s() - 0.01, rules.exemplary_time_s() + 0.01, rules.par_time_s() - 0.01,
			rules.par_time_s() + 0.01, 400.0]:
		world.time_s = 40.0 + time_s
		assert_eq(RATED[clock.mark()], rules.rating(time_s, false), "at %.2f s" % time_s)
	clock.strike()
	assert_eq(RATED[clock.mark()], rules.rating(400.0, false, true))


func test_it_counts_milliseconds_from_its_start_and_holds_its_end_a_while() -> void:
	assert_false(clock.is_showing())
	clock.start(60.0, 80.0)
	world.time_s += 48.327
	assert_true(clock.is_showing())
	assert_eq(clock.text(), "0:48.32")
	assert_almost_eq(clock.stop(), 48.327, 1e-6)
	world.time_s += MissionClock.HOLD_S - 0.1
	assert_eq(clock.text(), "0:48.32", "held")
	assert_eq(clock.mark(), MissionClock.BEST)
	clock.strike()
	assert_eq(clock.mark(), MissionClock.STRUCK, "a buoy hit just past the end still shows")
	world.time_s += 0.2
	assert_false(clock.is_showing())
	clock.start(60.0, 80.0)
	assert_eq(clock.mark(), MissionClock.BEST, "a new run is not spoiled")
	clock.clear()
	assert_false(clock.is_showing())


func _hud_input(view: Vector2, cockpit: bool, mark: StringName = MissionClock.BEST) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = view
	input.projection = Projection.create_perspective(75.0, view.x / view.y, 0.05, 100000.0)
	input.cockpit = cockpit
	input.screen_sizes = {&"octagon": Vector2(560.0, 430.0), &"left": Vector2(500.0, 360.0), &"right": Vector2(500.0, 360.0)} if cockpit else {}
	input.tracking = true
	input.status_line = "CHECKPOINT SAVED"
	input.ack_line = "WILCO, ATTACKING RAIDER 12"
	input.objectives = [{"id": &"a", "text": "Fly the qualification check", "primary": true, "state": &"active"}]
	input.clock_text = "2:28.32"
	input.clock_mark = mark
	return input


func test_it_stands_in_both_views_clear_of_the_lines_and_the_radio() -> void:
	for view: Vector2 in VIEWS:
		for cockpit: bool in [false, true]:
			var canvas := Canvas.new()
			canvas.frame = HudLayout.compute(_hud_input(view, cockpit))
			canvas.size = view
			add_child_autofree(canvas)
			await wait_process_frames(2)
			var where: String = "%s, %s" % [view, "cockpit" if cockpit else "chase"]
			var mine: Array = canvas.painter.text_boxes.filter(func(b: Dictionary) -> bool: return b["text"] == "2:28.32")
			assert_eq(mine.size(), 1, where)
			var box: Rect2 = HudClock.box(view)
			assert_true(box.encloses(mine[0]["rect"]), "%s: inside the box it is given" % where)
			for other: Dictionary in canvas.painter.text_boxes:
				if other["text"] != "2:28.32":
					assert_false(box.intersects(other["rect"]), "%s: clear of %s" % [where, other["text"]])
			var plate: Rect2 = CommsLayout.compute(view, cockpit).plate(float(CommsLayout.compute(view, cockpit).text_px) * 1.3 * 4.0, [box] as Array[Rect2])
			assert_false(box.intersects(plate), "%s: clear of a radio line of four rows" % where)


func test_the_digits_stand_still_as_they_change() -> void:
	var font: Font = GameFonts.body()
	assert_eq(GameFonts.line_width(font, "1:11.11", 34), GameFonts.line_width(font, "8:48.88", 34))


func test_each_mark_is_drawn_and_none_without_a_run() -> void:
	for mark: StringName in RATED:
		var canvas := Canvas.new()
		canvas.frame = HudLayout.compute(_hud_input(VIEWS[0], false, mark))
		canvas.size = VIEWS[0]
		add_child_autofree(canvas)
		await wait_process_frames(2)
		assert_eq(canvas.painter.shapes.filter(func(shape: Dictionary) -> bool: return RATED.has(shape["what"])).size(), 1)
		assert_eq(canvas.painter.shapes.filter(func(shape: Dictionary) -> bool: return shape["what"] == mark).size(), 1, String(mark))
	var without: HudInput = _hud_input(VIEWS[0], false)
	without.clock_text = ""
	assert_false(HudLayout.compute(without).items.has(HudSurface.CLOCK))


func test_the_time_reads_in_minutes_seconds_and_hundredths() -> void:
	assert_eq(MissionClock.in_minutes(0.0), "0:00.00")
	assert_eq(MissionClock.in_minutes(0.29), "0:00.29", "a whole hundredth is not lost to rounding")
	assert_eq(MissionClock.in_minutes(59.999), "0:59.99", "cut off, not rounded up")
	assert_eq(MissionClock.in_minutes(60.0), "1:00.00")
	assert_eq(MissionClock.in_minutes(110.725), "1:50.72")
	assert_eq(MissionClock.in_minutes(754.05), "12:34.05")


## The lines over it may draw a control's symbol, taller than their letters, and a hold's bar.
func test_it_is_clear_of_the_symbols_and_the_bar_of_a_prompt() -> void:
	for view: Vector2 in VIEWS:
		var box: Rect2 = HudClock.box(view)
		for abort: bool in [false, true]:
			var text: String = "HOLD %s: ABORT" % ControlSymbols.mark("pad:x")
			var frame: HudFrame = HudStatusLayout.prompt_frame(view, text, 0.5, abort)
			var px: int = HudBrush.px_of(frame.ack_text_size)
			var bottom: float = frame.interact_rect.end.y
			for symbol: Dictionary in SymbolText.of(HudPainter.font(), text, px).symbols():
				bottom = maxf(bottom, frame.ack_pos.y + (symbol["rect"] as Rect2).end.y)
			assert_lt(bottom, box.position.y, "%s, %s" % [view, "an autopilot's abort" if abort else "a prompt"])
