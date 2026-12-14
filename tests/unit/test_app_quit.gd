extends GutTest
## The way out of the game: a quit waits for the shaders still waiting to be compiled, no longer than its limit, and then either
## shuts the engine down with a limit on that too, or ends the process. The queues, the clock and both endings are stand-ins.

const AppQuitScript := preload("res://src/autoload/app_quit.gd")


class FakeMarker:
	extends RefCounted
	var reached: bool = false

	func passed() -> bool:
		return reached


var way_out: AppQuitScript
var markers: Array[FakeMarker]
var now_ms: int
var quits: Array[int]
var ends: Array[Dictionary]
var drawing: bool


func before_each() -> void:
	markers = []
	quits = []
	ends = []
	now_ms = 1000
	drawing = true
	way_out = AppQuitScript.new()
	autofree(way_out)  # never in the tree: the autoload holds the provider and the window's close button
	way_out.headless = false
	way_out.stop_drawing = func() -> void: drawing = false
	way_out.clock_ms = func() -> int: return now_ms
	way_out.make_marker = func(_queue: WorkerMarker.Queue) -> FakeMarker:
		markers.append(FakeMarker.new())
		return markers.back()
	way_out.quit_tree = func(code: int) -> void: quits.append(code)
	way_out.end_process = func(code: int, after_s: float) -> void: ends.append({"code": code, "after_s": after_s})


func test_it_draws_nothing_more_and_waits_for_both_queues() -> void:
	assert_false(way_out.asked())
	way_out.request(3)
	assert_true(way_out.asked())
	assert_false(drawing, "a frame would ask for more shaders")
	way_out._process(0.0)
	assert_eq(markers.size(), 2, "the shaders the picture waits for, and their variants")
	markers[0].reached = true
	way_out._process(0.0)
	assert_eq(quits, [] as Array[int], "the variants are still waiting")
	now_ms += 250
	assert_eq(way_out.waited_ms(), 250)
	markers[1].reached = true
	way_out._process(0.0)
	assert_eq(quits, [3] as Array[int])
	assert_eq(ends, [{"code": 3, "after_s": AppQuitScript.ENGINE_LIMIT_S}] as Array[Dictionary], "the engine's shutdown has a limit too")
	assert_false(way_out.is_processing())


func test_past_the_limit_it_ends_the_process_instead() -> void:
	way_out.request()
	way_out._process(0.0)
	now_ms += int(AppQuitScript.SHADERS_LIMIT_S * 1000.0)
	way_out._process(0.0)
	assert_eq(ends.size(), 0, "not before the limit")
	now_ms += 1
	way_out._process(0.0)
	assert_eq(ends, [{"code": 0, "after_s": 0.0}] as Array[Dictionary])
	assert_eq(quits, [] as Array[int], "the engine's own shutdown would hang")


func test_asking_again_ends_it_at_once() -> void:
	way_out.request(2)
	way_out._process(0.0)
	way_out.request()
	assert_eq(ends, [{"code": 2, "after_s": 0.0}] as Array[Dictionary], "with the first one's exit code")


func test_the_close_button_asks() -> void:
	way_out.notification(NOTIFICATION_WM_CLOSE_REQUEST)
	assert_true(way_out.asked())
	assert_false(get_tree().auto_accept_quit, "the engine leaves the close button to the autoload")


func test_without_a_display_the_quit_is_the_engines_own() -> void:
	way_out.headless = true
	way_out.request(5)
	assert_eq(quits, [5] as Array[int])
	assert_false(way_out.asked())
	assert_true(drawing)
	assert_eq(markers.size(), 0)


func test_the_library_can_end_the_process() -> void:
	var native: Object = NativeLib.instantiate(AppQuitScript.PROCESS_EXIT)
	assert_not_null(native)
	assert_true(native.has_method(&"exit_now") and native.has_method(&"exit_after"))
