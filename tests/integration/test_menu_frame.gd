extends GutTest
## MenuFrame (architecture §18, D57, Q15): the three panels read their providers, the stack of pages goes forward and back,
## and a rebind reaches the diagram at once. The pause menu and the front end are tested through it in their own files.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")

var profile: ControlProfile
var objectives: Array[Dictionary] = []
var request: Dictionary = {}
var sounds: Array[StringName] = []


func before_each() -> void:
	profile = ControlProfile.new()
	profile.bindings[&"fire"] = ["pad:button:0", "key:Space"]
	profile.bindings[&"toggle_camera"] = ["pad:button:3"]
	objectives = []
	request = {}
	sounds = []


func after_each() -> void:
	ControlProfiles.use(ControlProfile.DEFAULT_NAME)  # a test that rebinds leaves the project's map as it found it


func _frame() -> MenuFrame:
	var frame: MenuFrame = FrameScene.instantiate() as MenuFrame
	frame.bindings_source = func() -> ControlProfile: return profile
	frame.objectives_source = func() -> Array[Dictionary]: return objectives
	frame.request_source = func() -> Dictionary: return request
	add_child_autofree(frame)
	return frame


func _page(title: String, options: Array[String]) -> ChoiceListScreen:
	var page := ChoiceListScreen.new()
	var entries: Array[Dictionary] = []
	for text: String in options:
		entries.append({"id": StringName(text.to_lower()), "text": text})
	page.setup(title, entries)
	return page


func test_the_diagram_reads_the_bindings_source() -> void:
	var frame: MenuFrame = _frame()
	assert_eq(frame.pad_diagram().legend.label_for(&"a"), "Fire")
	assert_eq(frame.pad_diagram().legend.label_for(&"y"), "Camera")


func test_the_legend_follows_a_rebind() -> void:
	var frame: MenuFrame = _frame()
	profile.bindings[&"fire"] = ["pad:button:2", "key:Space"]  # fire moves from A to X
	frame.refresh()
	assert_eq(frame.pad_diagram().legend.label_for(&"a"), "", "A no longer fires")
	assert_eq(frame.pad_diagram().legend.label_for(&"x"), "Fire")
	assert_has(frame.pad_diagram().rows_text(), "X  Fire")


func test_the_legend_follows_the_live_input_map_without_a_source() -> void:
	var frame: MenuFrame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(frame)
	assert_eq(frame.pad_diagram().legend.label_for(&"a"), "Fire", "the project's own map")
	assert_true(ControlProfiles.bind(&"fire", "pad:button:2")["ok"])
	assert_string_contains(frame.pad_diagram().legend.label_for(&"x"), "Fire")
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])  # and back
	assert_eq(frame.pad_diagram().legend.label_for(&"a"), "Fire")
	assert_eq(frame.pad_diagram().legend.label_for(&"x"), "Auto-track")


func test_highlighting_an_action_lights_its_buttons() -> void:
	var frame: MenuFrame = _frame()
	frame.highlight_actions([&"fire"] as Array[StringName])
	assert_eq(frame.pad_diagram().highlighted(), [&"a"] as Array[StringName])
	frame.highlight_actions([] as Array[StringName])
	assert_eq(frame.pad_diagram().highlighted().size(), 0)


func test_the_right_panel_prefers_the_objectives_then_the_run_then_nothing() -> void:
	var frame: MenuFrame = _frame()
	frame.set_root(_page("Root", ["One"]))
	assert_eq(frame.right_content()["lines"].size(), 0, "nothing to say")
	request = GameFlow.make_request(&"free_flight", &"free_flight", true)
	assert_eq(frame.right_content()["lines"][0]["text"], "Free flight")
	objectives = [{"id": &"a", "text": "Do it", "primary": true, "state": &"active"}]
	assert_eq(frame.right_content()["lines"][0]["text"], "Do it", "objectives win over the run")


func test_pages_stack_and_go_back() -> void:
	var frame: MenuFrame = _frame()
	var closed: Array[bool] = []
	frame.closed.connect(func() -> void: closed.append(true))
	var root: ChoiceListScreen = _page("Root", ["One", "Two"])
	frame.set_root(root)
	frame.push_screen(_page("Child", ["Three"]))
	assert_eq(frame.depth(), 2)
	assert_eq(frame.current_page().title, "Child")
	assert_false(root.visible, "the page below is hidden")
	assert_true(frame.go_back())
	assert_eq(frame.depth(), 1)
	assert_true(root.visible)
	assert_false(frame.go_back(), "the root cannot be left")
	assert_eq(closed.size(), 1, "asking to leave the root closes the frame")
	assert_eq(frame.depth(), 1)


func test_a_page_that_asks_to_go_back_goes_back() -> void:
	var frame: MenuFrame = _frame()
	frame.set_root(_page("Root", ["One"]))
	var child: ChoiceListScreen = _page("Child", ["Two"])
	frame.push_screen(child)
	child.back_requested.emit()
	assert_eq(frame.current_page().title, "Root")


func test_leaving_the_root_closes_the_frame_without_a_sound() -> void:
	var frame: MenuFrame = _frame()
	frame.set_root(_page("Root", ["One"]))
	var closed: Array[bool] = []
	frame.closed.connect(func() -> void: closed.append(true))
	assert_false(frame.go_back())
	assert_eq(closed.size(), 1)


func test_clear_drops_every_page() -> void:
	var frame: MenuFrame = _frame()
	frame.set_root(_page("A", ["One"]))
	frame.push_screen(_page("B", ["Two"]))
	frame.clear()
	assert_eq(frame.depth(), 0)
	assert_null(frame.current_page())
	assert_eq(frame.right_content()["lines"].size(), 0, "a frame with no page still answers")


func test_the_page_title_heads_the_options() -> void:
	var frame: MenuFrame = _frame()
	frame.set_root(_page("PAUSED", ["Resume"]))
	assert_eq((frame.get_node(^"%Title") as Label).text, "PAUSED")


func test_set_root_replaces_every_page() -> void:
	var frame: MenuFrame = _frame()
	frame.set_root(_page("A", ["One"]))
	frame.push_screen(_page("B", ["Two"]))
	frame.set_root(_page("C", ["Three"]))
	assert_eq(frame.depth(), 1)
	assert_eq(frame.current_page().title, "C")


# --- One read, one highlight --------------------------------------------------------------------------------------


class CountingPage extends ChoiceListScreen:
	var reads: int = 0

	func info() -> Dictionary:
		reads += 1
		return ObjectivesModel.briefing("A mission", "Its text.")


func test_a_page_is_asked_once_for_what_it_says() -> void:
	var frame: MenuFrame = _frame()
	var page := CountingPage.new()
	page.setup("Counting", [{"id": &"one", "text": "One"}, {"id": &"two", "text": "Two"}] as Array[Dictionary])
	page.show_right = false  # its text shows under the list too
	frame.set_root(page)
	page.reads = 0
	frame.refresh_panel()
	assert_eq(page.reads, 1)
	page.button_of(&"two").grab_focus()
	assert_eq(page.reads, 2, "and once for a move")


# The mouse over `button`, moved by `relative` since the last event.
func _point(button: Button, relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = relative
	button.gui_input.emit(event)


func test_a_mouse_that_moves_takes_the_focus_and_one_at_rest_does_not() -> void:
	var frame: MenuFrame = _frame()
	var page: ChoiceListScreen = _page("Root", ["One", "Two", "Three"])
	frame.set_root(page)
	_point(page.button_of(&"two"), Vector2.ZERO)
	assert_true(page.button_of(&"one").has_focus(), "a list that moves under a resting mouse keeps its focus")
	_point(page.button_of(&"two"), Vector2(4.0, 0.0))
	assert_true(page.button_of(&"two").has_focus())
	page.button_of(&"three").grab_focus()
	_point(page.button_of(&"two"), Vector2.ZERO)
	assert_true(page.button_of(&"three").has_focus(), "and the pad moves on with the mouse left where it was")


func test_a_page_to_read_leaves_no_other_box() -> void:
	var frame: MenuFrame = _frame()
	var page: ChoiceListScreen = _page("Wide", ["One"])
	page.full_page = true
	page.show_pad = false
	page.show_right = false
	page.title_color = Color.RED
	frame.set_root(page)
	await wait_process_frames(3)
	for other: NodePath in [^"%PadPanel", ^"%RightPanel"] as Array[NodePath]:
		assert_false((frame.get_node(other) as Control).visible)
	assert_eq((frame.get_node(^"%Title") as Label).get_theme_color(&"font_color"), Color.RED)
	frame.push_screen(_page("Plain", ["Two"]))
	assert_ne((frame.get_node(^"%Title") as Label).get_theme_color(&"font_color"), Color.RED, "the next page's title is the theme's")
