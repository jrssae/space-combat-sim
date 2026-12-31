extends GutTest
## The change from one view behind the main menu to the next: it happens in full black, in order, passes over what cannot be built,
## leaves the scene's light and the node count as it found them, and the menu in front keeps its focus and its input throughout.

const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const NO_ASSETS: String = "res://tests/fixtures/no_such_assets"
## No change takes longer than this here, s.
const LONGEST_S: float = 30.0

var game: RecordingGame


func before_each() -> void:
	get_tree().paused = false
	game = RecordingGame.new()
	autofree(game)


func _front_end(view: StringName, kept: bool = false) -> FrontEnd:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	front.quit_game = func() -> void: pass
	front.menu_turns = MenuViewTurns.new(view, kept)
	add_child_autofree(front)
	await wait_process_frames(2)
	return front


func _is_lit(views: MenuViews) -> bool:
	return views.is_loaded() and views.darkness() <= 0.0


# Takes `front` from just before the end of its view to the next picture in full light.
func _change(front: FrontEnd) -> void:
	var views: MenuViews = front.backdrop()
	var before: MenuView = views.view()
	views.view().set_time(views.view().period() - 0.2)
	await wait_until(func() -> bool: return views.darkness() >= 1.0, LONGEST_S)
	await wait_until(func() -> bool: return _is_lit(views), LONGEST_S)
	assert_true(_is_lit(views), "the picture comes back")
	if not front.menu_turns.kept:
		assert_false(is_instance_valid(before), "the old view is freed")


func test_the_picture_fades_out_and_in() -> void:
	assert_eq(MenuViews.dark_at(0.0, 60.0), 1.0, "black when the view comes up")
	assert_eq(MenuViews.dark_at(MenuViews.FADE_IN_S, 60.0), 0.0)
	assert_eq(MenuViews.dark_at(INF, MenuViews.FADE_OUT_S), 0.0)
	assert_almost_eq(MenuViews.dark_at(INF, MenuViews.FADE_OUT_S * 0.5), 0.5, 1e-4)
	assert_eq(MenuViews.dark_at(INF, 0.0), 1.0, "black at the end of the camera's way")
	var last: float = 0.0
	for k: int in 31:
		var dark: float = MenuViews.dark_at(INF, MenuViews.FADE_OUT_S * (1.0 - k / 30.0))
		assert_gte(dark, last)
		last = dark


func test_the_views_follow_one_another_in_full_black() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.HALL_ALPHA)
	var views: MenuViews = front.backdrop()
	var black := front.get_node(^"%Dark") as ColorRect
	var space := front.get_node(^"Sky/SpaceEnvironment") as SpaceEnvironment
	assert_true(views.cut.is_connected(space.post_effects.note_cut), "the motion blur hears of a change")
	var seen: Array[StringName] = []
	var black_at_change: Array[float] = []
	views.cut.connect(func() -> void:
		seen.append(views.id())
		black_at_change.append(black.color.a))
	watch_signals(views)
	var lamps: int = space.light_rig.candidate_count()
	await _change(front)
	assert_true(views.view() is StationFlyby)
	assert_eq(front.menu_turns.current(), views.id())
	assert_eq(space.light_rig.candidate_count(), 0, "the hall's lamps are gone")
	assert_true(space.scaled_space.has_sun())
	assert_signal_emit_count(views, "cut", 1)
	var nodes: int = front.find_children("*", "", true, false).size()
	var ahead: StringName = front.menu_turns.following()[0]
	await _change(front)
	assert_eq(views.id(), ahead, "the one that was read ahead")
	assert_true(MenuViewPick.is_bay(ahead) and ahead != MenuViewPick.HALL_ALPHA, "another bay after the flyby")
	assert_false(space.scaled_space.has_sun(), "no star in the hall")
	assert_eq(space.light_rig.candidate_count(), lamps)
	assert_almost_eq(space.key_star.light_energy, HangarBackdrop.FILL_ENERGY, 1e-4)
	for _k: int in 7:
		await _change(front)
	assert_true(views.view() is StationFlyby)
	assert_eq(front.find_children("*", "", true, false).size(), nodes, "a round of the views leaves nothing behind")
	assert_eq(seen.size(), 9)
	seen.append(MenuViewPick.HALL_ALPHA)  # the one it began with; whether it comes again so soon is chance
	for id: StringName in MenuViewPick.IDS:
		assert_true(seen.has(id), "%s had its turn" % id)
	assert_eq(black_at_change.min(), 1.0, "each came in the dark")
	assert_false(black.visible, "and nothing is left over the picture")


func test_a_view_asked_for_starts_itself_again() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.SEASON_4, true)
	var views: MenuViews = front.backdrop()
	var view: MenuView = views.view()
	watch_signals(views)
	await _change(front)
	assert_eq(views.view(), view, "the same one")
	assert_lt(view.time_s(), 10.0, "from its start")
	assert_signal_emit_count(views, "cut", 1)
	assert_eq(DebugConsole.registry.read("backdrop.kept").get("value"), true)


func test_a_view_that_cannot_be_built_is_passed_over() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.HALL_ALPHA)
	var views: MenuViews = front.backdrop()
	var flybys: Array[StringName] = front.menu_turns.following().slice(0, 2)
	views._next = MenuViewLoader.new(flybys[0], _unbuildable())
	await _change(front)
	assert_eq(views.id(), flybys[1], "the other flyby, not a second bay")


func test_the_first_launch_builds_the_shaders_of_one_bay_for_all() -> void:
	var before: String = ShaderLedger.path
	ShaderLedger.path = "user://test_views_built.cfg"
	DirAccess.remove_absolute(ShaderLedger.path)
	assert_eq(FrontEnd.views_to_warm(MenuViewPick.HALL_DELTA), [MenuViewPick.SEASON_3, MenuViewPick.SEASON_4] as Array[StringName])
	assert_eq(FrontEnd.views_to_warm(MenuViewPick.SEASON_4), [MenuViewPick.HALL_ALPHA, MenuViewPick.SEASON_3] as Array[StringName])
	ShaderLedger.mark_built(&"menu_view_hall")
	assert_eq(FrontEnd.views_to_warm(MenuViewPick.SEASON_4), [MenuViewPick.SEASON_3] as Array[StringName], "built before")
	DirAccess.remove_absolute(ShaderLedger.path)
	ShaderLedger.path = before


func test_with_no_view_left_the_sky_drifts() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.HALL_ALPHA)
	var views: MenuViews = front.backdrop()
	views.asset_root = NO_ASSETS
	views.view().set_time(views.view().period() - 0.2)
	await wait_until(func() -> bool: return not views.is_running(), LONGEST_S)
	assert_false(views.is_running())
	await wait_process_frames(3)
	assert_eq(views.darkness(), 0.0, "not left in the dark")
	assert_false((front.get_node(^"%Dark") as ColorRect).visible)
	assert_eq((front.get_node(^"%Camera") as Camera3D).position, Vector3.ZERO, "the camera is back in the sky's middle")


func test_the_menu_keeps_its_focus_and_input_in_the_dark() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.SEASON_3)
	var views: MenuViews = front.backdrop()
	var black := front.get_node(^"%Dark") as ColorRect
	assert_eq(black.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the mouse goes through it")
	assert_lt(black.get_index(), front.get_node(^"%Frame").get_index(), "it lies behind the menu")
	var focused: Control = get_viewport().gui_get_focus_owner()
	assert_not_null(focused)
	views.view().set_time(views.view().period() - 0.1)
	await wait_until(func() -> bool: return views.darkness() >= 1.0, LONGEST_S)
	assert_eq(get_viewport().gui_get_focus_owner(), focused, "the same choice is in focus")
	var press := InputEventAction.new()
	press.action = &"ui_down"
	press.pressed = true
	get_viewport().push_input(press)
	var moved: Control = get_viewport().gui_get_focus_owner()
	assert_ne(moved, focused, "and the menu answers")
	await wait_until(func() -> bool: return _is_lit(views), LONGEST_S)
	assert_eq(get_viewport().gui_get_focus_owner(), moved)


func test_leaving_the_menu_during_a_change_leaves_nothing_behind() -> void:
	var front: FrontEnd = await _front_end(MenuViewPick.HALL_ALPHA)
	var views: MenuViews = front.backdrop()
	views.view().set_time(views.view().period() - 0.05)
	# Looks each frame itself: a view may take one frame to build, and wait_until answers later than that.
	var frames_left: int = 6000
	while frames_left > 0 and not (views._stage == MenuViews.Stage.BUILDING and views._next != null):
		frames_left -= 1
		await get_tree().process_frame
	assert_gt(frames_left, 0, "a next view is on its way")
	if views._next == null:
		return
	var coming: WeakRef = weakref(views._next.view)
	remove_child(front)
	front.queue_free()
	await wait_process_frames(3)
	assert_null(coming.get_ref(), "the view being built goes too")


func _unbuildable() -> MenuView:
	var view := StationFlyby.new()
	view.asset_root = NO_ASSETS
	return view
