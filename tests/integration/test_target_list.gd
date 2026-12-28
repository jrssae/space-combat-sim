extends TestSteps
## The target menu's "more" list on the real main scene (architecture §18.19, Q176, Q177): a ring never has more than eight
## slices; MORE opens the list in the ring's place at the first contact the ring left out; the pad, the keyboard and the mouse
## each step, page, jump groups, go back and pick (keyboard parity); rows wrap; the preview follows the list with the hull's
## state in it, and frames each hull for its own size on the ring and in the list. Neutral peoples' ships stand in their own
## sections, all of which the pad and the keyboard reach, past eight slices through the first ring's MORE.

const DT: float = 1.0 / 60.0
const OMEGA: StringName = &"ea_omega"
const RAIDERS: int = 10

var main: Main
var source: FakeInputSource


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = RAIDERS
	add_child_autofree(main)
	await _ticks(2)
	for i: int in RAIDERS:
		var at: UniversePos = main.world.to_universe(main.ship.global_position).plus_local(Vector3(30.0 * float(i), 0.0,
				-600.0 - 250.0 * float(i)))
		var raider: Combatant = main.ships.acquire("RAIDER %d" % (i + 1), at, Basis.IDENTITY, Vector3.ZERO, IdleBrain.new())
		raider.damageable.invulnerable = true
	await _ticks(3)


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _read(path: String) -> Variant:
	var read: Dictionary = DebugConsole.registry.read(path)
	assert_true(read["ok"], "%s: %s" % [path, read["error"]])
	return read["value"]


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _press(action: StringName, from_keyboard: bool = false) -> void:
	source.hold(action, 1.0, from_keyboard)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func _hold_open() -> void:
	source.hold(InputAdapter.TARGET_CYCLE)
	await _ticks(ceili(main.adapter.target_hold_s / DT) + 3)
	source.release(InputAdapter.TARGET_CYCLE)
	await _ticks(2)


# Opens ENEMIES and MORE with the pad or the keyboard: A (Enter), then the stick (arrows) up and left to MORE, then A.
func _open_list(from_keyboard: bool = false) -> void:
	await _hold_open()
	await _press(InputAdapter.RADIAL_SELECT, from_keyboard)
	assert_eq(_read("target_menu.page"), "enemies")
	var entries: PackedStringArray = _read("target_menu.entries")
	assert_eq(entries.size(), TargetMenu.RING_SLICES, "ten enemies: a ring of eight, never more")
	assert_eq(entries[7], "more", "the nearest six, NONE down and MORE: %s" % [entries])
	source.hold(InputAdapter.RADIAL_UP, 1.0, from_keyboard)
	source.hold(InputAdapter.RADIAL_LEFT, 1.0, from_keyboard)
	await _ticks(2)
	assert_eq(_read("target_menu.highlight"), "MORE")
	# Selected while the stick still leans: the list must not take that lean as a step.
	await _press(InputAdapter.RADIAL_SELECT, from_keyboard)
	assert_eq(_read("target_menu.page"), "list")
	await _ticks(3)
	source.release(InputAdapter.RADIAL_UP)
	source.release(InputAdapter.RADIAL_LEFT)
	await _ticks(2)
	assert_eq(_read("target_menu.highlight"), "RAIDER 7", "the first enemy the ring left out; the held lean moved nothing")


func _highlight() -> String:
	return str(_read("target_menu.highlight"))


func test_the_pad_steps_pages_jumps_goes_back_and_picks() -> void:
	await _open_list()
	assert_true(get_tree().paused, "the game stays paused")
	assert_true(main.target_menu.view.ring_hidden, "the list takes the ring's place")
	assert_true(main.target_menu.list_view.visible)
	await _press(InputAdapter.RADIAL_DOWN)
	assert_eq(_highlight(), "RAIDER 8", "the stick down: the next row")
	await _press(InputAdapter.RADIAL_UP)
	assert_eq(_highlight(), "RAIDER 7")
	source.hold(InputAdapter.RADIAL_DOWN)
	await _ticks(45)
	source.release(InputAdapter.RADIAL_DOWN)
	await _ticks(2)
	var held: int = main.target_menu.menu.list.highlight()
	assert_gt(held, 7, "held down, it repeats")
	await _press(InputAdapter.RADIAL_PAGE_DOWN)
	assert_ne(main.target_menu.menu.list.highlight(), held, "RB pages")
	await _press(InputAdapter.RADIAL_PAGE_UP)
	_run("targetmenu highlight 0")
	await _press(InputAdapter.RADIAL_RIGHT)
	assert_eq(main.target_menu.menu.list.highlighted()["category"], TargetCategories.Category.ALLIES, "the stick right: the next group")
	await _press(InputAdapter.RADIAL_LEFT)
	assert_eq(_highlight(), "RAIDER 1", "the stick left: back to ENEMIES' first")
	await _press(InputAdapter.RADIAL_BACK)
	assert_eq(_read("target_menu.page"), "enemies", "B: back to the ring")
	assert_false(main.target_menu.view.ring_hidden)
	assert_false(main.target_menu.list_view.visible)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq(_read("target_menu.page"), "list", "A on MORE again")
	await _press(InputAdapter.RADIAL_DOWN)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_false(main.target_menu.is_open(), "A on a row picks and closes")
	assert_false(get_tree().paused)
	assert_eq(main.ship.targeting.selected_name(), "RAIDER 8")
	assert_false(main.target_menu.list_view.visible)


func test_the_keyboard_does_what_the_pad_does() -> void:
	await _open_list(true)
	await _press(InputAdapter.RADIAL_DOWN, true)
	assert_eq(_highlight(), "RAIDER 8", "Down arrow")
	await _press(InputAdapter.RADIAL_PAGE_DOWN, true)
	assert_ne(_highlight(), "RAIDER 8", "Page Down")
	await _press(InputAdapter.RADIAL_PAGE_UP, true)
	await _press(InputAdapter.RADIAL_RIGHT, true)
	assert_eq(main.target_menu.menu.list.highlighted()["category"], TargetCategories.Category.ALLIES, "Right arrow: the next group")
	await _press(InputAdapter.RADIAL_LEFT, true)
	assert_eq(_highlight(), "RAIDER 1", "Left arrow: the group before")
	await _press(InputAdapter.RADIAL_BACK, true)
	assert_eq(_read("target_menu.page"), "enemies", "Backspace")
	await _press(InputAdapter.RADIAL_SELECT, true)
	await _press(InputAdapter.RADIAL_SELECT, true)
	assert_false(main.target_menu.is_open(), "Enter picks")
	assert_eq(main.ship.targeting.selected_name(), "RAIDER 7")
	for action: StringName in [InputAdapter.RADIAL_UP, InputAdapter.RADIAL_DOWN, InputAdapter.RADIAL_LEFT, InputAdapter.RADIAL_RIGHT,
			InputAdapter.RADIAL_SELECT, InputAdapter.RADIAL_BACK, InputAdapter.RADIAL_PAGE_UP, InputAdapter.RADIAL_PAGE_DOWN]:
		var key: bool = false
		var pad: bool = false
		for event: InputEvent in InputMap.action_get_events(action):
			key = key or event is InputEventKey
			pad = pad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		assert_true(key and pad, "%s is on the pad and a key" % action)


func test_the_mouse_steps_with_its_travel_and_wheel_and_clicks() -> void:
	await _open_list()
	source.push_mouse(Vector2(0.0, ListDriver.MOUSE_ROW_PX * 2.5))
	await _ticks(2)
	assert_eq(_highlight(), "RAIDER 9", "travel down: a row every 40 px")
	source.push_wheel(-1)
	await _ticks(2)
	assert_eq(_highlight(), "RAIDER 8", "a notch up")
	source.push_wheel(3)
	await _ticks(2)
	assert_eq(main.target_menu.menu.list.highlighted()["category"], TargetCategories.Category.ALLIES,
			"past the last enemy into ALLIES")
	await _press(InputAdapter.RADIAL_BACK)  # the right button
	assert_eq(_read("target_menu.page"), "enemies")
	await _press(InputAdapter.RADIAL_SELECT)  # the left button
	source.push_wheel(1)
	await _ticks(2)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq(main.ship.targeting.selected_name(), "RAIDER 8", "a click picks")
	var events: Array[InputEvent] = InputMap.action_get_events(InputAdapter.RADIAL_SELECT)
	assert_true(events.any(func(e: InputEvent) -> bool: return e is InputEventMouseButton), "select is on a mouse button")


func test_rows_wrap_round_the_whole_list() -> void:
	await _open_list()
	var list: TargetList = main.target_menu.menu.list
	list.set_highlight(list.entry_count() - 1)
	await _press(InputAdapter.RADIAL_DOWN)
	assert_eq(list.highlight(), 0, "down from the bottom: the top")
	assert_eq(list.first, 0, "scrolled back to the top")
	await _press(InputAdapter.RADIAL_UP)
	assert_eq(list.highlight(), list.entry_count() - 1, "up from the top: the bottom")


func test_the_list_draws_its_groups_and_rows_with_full_names() -> void:
	await _open_list()
	assert_gt(main.target_menu.list_view.draws, 0, "drawn in the game's window")
	# Drawn again at 1920 x 1080 (the headless window is tiny), from a menu of its own so one view sizes its list.
	main.target_menu.close()
	var menu := TargetMenu.new()
	menu.class_of = TargetMenuFacts.class_text
	menu.open(main.ship.targeting.candidates(), main.ship.global_position, main.combatant.faction)
	menu.select()
	menu.radial.set_highlight(menu.radial.slice_count() - 1)
	menu.select()
	assert_true(menu.is_listing())
	var port := SubViewport.new()
	port.size = Vector2i(1920, 1080)
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(port)
	var view := TargetListView.new()
	view.list = menu.list
	port.add_child(view)
	view.set_showing(true)
	for _i: int in 3:
		await get_tree().process_frame
	assert_eq(view.list.window, TargetListView.window_for(TargetListView.panel_rect(Vector2(1920, 1080)), 1.0))
	assert_gte(view.list.window, 20, "about twenty lines at 1080p")
	assert_gt(view.draws, 0)
	assert_true(view.drawn_lines.has("ENEMIES"), "a group header")
	assert_true(view.drawn_lines.has("ALLIES"))
	assert_true(view.drawn_lines.has("RAIDER 7"))
	assert_true(view.drawn_lines.has("Delta-V raider".to_upper()), "the class column")
	assert_false(view.drawn_lines.any(func(line: String) -> bool: return line.contains("%")), "no hull column (Q176)")
	assert_gt(view.drawn_highlight.size.x, 0.0, "the highlight band")
	var font: Font = HudPainter.font()
	var fitted: Array = TargetListView.fit_text(font, "SATURN 8 TRANSPORT", TargetListView.NAME_PX, 400.0)
	assert_eq(fitted[0], "SATURN 8 TRANSPORT", "a long name fits whole in the name column")
	var cut: Array = TargetListView.fit_text(font, "SATURN 8 TRANSPORT", TargetListView.NAME_PX, 60.0)
	assert_true(String(cut[0]).ends_with(TargetListView.ELLIPSIS), "only a far too narrow column cuts it, with an ellipsis")


func test_the_preview_follows_the_list_with_the_hulls_state() -> void:
	await _open_list()
	var preview: TargetPreview = main.target_menu.preview
	assert_true(preview.is_showing())
	assert_eq(preview.model.title, "RAIDER 7", "the list's highlight")
	assert_eq(preview.model.row(&"hull")["value"], "100 %", "the hull's state in the detail panel")
	await _press(InputAdapter.RADIAL_DOWN)
	assert_eq(preview.model.title, "RAIDER 8")
	await _press(InputAdapter.RADIAL_BACK)
	_run("targetmenu highlight 0")
	assert_eq(preview.model.title, "RAIDER 1", "on the ring")
	assert_eq(preview.model.row(&"hull")["value"], "100 %", "the ring's detail has the hull's state too")
	_run("targetmenu highlight more")
	assert_eq(preview.model.title, TargetMenu.MORE_LABEL)
	assert_eq(preview.model.subtitle, TargetMenuDirector.MORE_OPENS_LIST, "MORE says what it opens")
	assert_eq(TargetMenuFacts.class_text(main.target_menu.launch_base_id()), TargetMenuFacts.STATION_CLASS, "Babylon 5's class")


func test_each_hull_is_framed_for_its_own_size_on_the_ring_and_in_the_list() -> void:
	var cap: CapitalShip = CapitalShip.create(OMEGA, Factions.EARTH_ALLIANCE, "EAS Agamemnon", main.world.rest_velocity())
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), Basis.IDENTITY)
	await _ticks(3)
	var wire: WirePreview = main.target_menu.preview.wire
	assert_eq(wire.physics_interpolation_mode, Node.PHYSICS_INTERPOLATION_MODE_OFF, "drawn where it stands, not blended")
	assert_true(_run("targetmenu open").ok)
	assert_true(_run("targetmenu pick enemies").ok)
	for name: String in ["raider 1", "eas agamemnon", "raider 1"]:
		if name == "eas agamemnon":
			_run("targetmenu back")
			_run("targetmenu pick allies")
		elif _read("target_menu.page") == "allies":
			_run("targetmenu back")
			_run("targetmenu pick enemies")
		assert_true(_run("targetmenu highlight \"%s\"" % name).ok, name)
		_framed(wire, "ring: %s" % name)
	_run("targetmenu back")
	_run("targetmenu pick enemies")
	_run("targetmenu pick more")
	assert_eq(_read("target_menu.page"), "list")
	for name: String in ["raider 1", "eas agamemnon", "raider 3", "eas agamemnon"]:
		assert_true(_run("targetmenu highlight \"%s\"" % name).ok, name)
		_framed(wire, "list: %s" % name)
		await get_tree().process_frame
		_framed(wire, "list: %s, a frame later" % name)


# A ship of `type` from the pool, parked `range_m` ahead and `side_m` aside.
func _parked(type: StringName, label: String, range_m: float, side_m: float) -> Combatant:
	main.ships.prepare(type, 1)
	var at: UniversePos = main.world.to_universe(main.ship.global_position).plus_local(Vector3(side_m, 0.0, -range_m))
	var out: Combatant = main.ships.acquire(label, at, Basis.IDENTITY, Vector3.ZERO, IdleBrain.new(), type)
	out.damageable.invulnerable = true
	return out


func _warship(type: StringName, faction: StringName, label: String, range_m: float, side_m: float) -> void:
	var cap: CapitalShip = CapitalShip.create(type, faction, label, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(side_m, 0.0, -range_m)), Basis.IDENTITY)


func test_neutral_peoples_sections_are_all_reached_by_the_pad_and_the_keyboard() -> void:
	_warship(&"narn_gquan", &"narn", "NRN G'TOK", 2500.0, -900.0)
	_parked(&"narn_frazi", "FRAZI 1", 900.0, 200.0)
	_parked(&"narn_transport", "NARN HAULER", 1100.0, -200.0)
	await _ticks(3)
	await _hold_open()
	var ring: PackedStringArray = _read("target_menu.entries")
	assert_eq(ring, PackedStringArray(["enemies", "allies", "civilian", "unknown", "navigation", "objectives",
			"narn military"]), "one neutral people: its own slice")
	await _press(InputAdapter.RADIAL_ENTRIES[6], true)
	assert_eq(_read("target_menu.page"), "narn military", "key 7")
	var narn: PackedStringArray = _read("target_menu.entries")  # the G'Quan's own wing may be out by now
	assert_true(narn.has("frazi 1") and narn.has("nrn g'tok"), "its warship and fighter: %s" % [narn])
	assert_false(narn.has("narn hauler"), "a freighter is a civilian")
	assert_true(main.target_menu.preview.is_showing())
	assert_eq(main.target_menu.preview.model.title_color, Factions.MILITARY_COLOR)
	await _press(InputAdapter.RADIAL_SELECT)
	assert_eq(main.ship.targeting.selected_name(), "FRAZI 1")
	# Two more peoples: MORE takes the military slice's place and opens the list at the first of them.
	_warship(&"centauri_primus", &"centauri", "PRIMUS VALERIUS", 3000.0, 900.0)
	_warship(&"minbari_sharlin", &"minbari", "SHARLIN ONE", 3500.0, 0.0)
	await _ticks(3)
	for from_keyboard: bool in [false, true]:
		var way: String = "keyboard" if from_keyboard else "pad"
		await _hold_open()
		ring = _read("target_menu.entries")
		assert_eq(ring, PackedStringArray(["enemies", "allies", "civilian", "unknown", "navigation", "objectives", "more"]), way)
		source.hold(InputAdapter.RADIAL_UP, 1.0, from_keyboard)
		source.hold(InputAdapter.RADIAL_LEFT, 1.0, from_keyboard)
		await _ticks(2)
		assert_eq(_read("target_menu.highlight"), "MORE", way)
		await _press(InputAdapter.RADIAL_SELECT, from_keyboard)
		source.release(InputAdapter.RADIAL_UP)
		source.release(InputAdapter.RADIAL_LEFT)
		await _ticks(2)
		assert_eq(_read("target_menu.page"), "list", way)
		assert_eq(_highlight(), "FRAZI 1", "%s: the first military section" % way)
		assert_eq(main.target_menu.preview.model.title, "FRAZI 1", "%s: the preview follows the list from the first ring" % way)
		await _press(InputAdapter.RADIAL_RIGHT, from_keyboard)
		assert_eq(_highlight(), "PRIMUS VALERIUS", "%s: the next people" % way)
		await _press(InputAdapter.RADIAL_RIGHT, from_keyboard)
		assert_eq(_highlight(), "SHARLIN ONE", "%s: and the next" % way)
		await _press(InputAdapter.RADIAL_LEFT, from_keyboard)
		await _press(InputAdapter.RADIAL_LEFT, from_keyboard)
		assert_eq(_highlight(), "FRAZI 1", "%s: and back" % way)
		await _press(InputAdapter.RADIAL_BACK, from_keyboard)
		assert_eq(_read("target_menu.page"), "categories", "%s: back to the first ring" % way)
		assert_false(main.target_menu.preview.is_showing())
		assert_eq(main.target_menu.view.hint, TargetMenuDirector.HINT_ROOT)
		# Into the list again, to the last military section, and pick its capital: its subsystem ring, then the ship.
		await _press(InputAdapter.RADIAL_ENTRIES[6], true) if from_keyboard else await _press(InputAdapter.RADIAL_SELECT)
		await _press(InputAdapter.RADIAL_RIGHT, from_keyboard)
		await _press(InputAdapter.RADIAL_RIGHT, from_keyboard)
		await _press(InputAdapter.RADIAL_SELECT, from_keyboard)
		assert_eq(_read("target_menu.page"), "subsystems", way)
		assert_eq(main.target_menu.view.hint, TargetMenuDirector.HINT_SUBSYSTEM, way)
		await _press(InputAdapter.RADIAL_SELECT, from_keyboard)
		assert_false(main.target_menu.is_open(), way)
		assert_eq(main.ship.targeting.selected_name(), "SHARLIN ONE", way)


# The wireframe as shown now: the hull's own parts, the camera framed for their size (not the last hull's), turned from the start.
func _framed(wire: WirePreview, label: String) -> void:
	var id: int = main.target_menu.preview.model.target_id
	var parts: Array[Dictionary] = TargetMenuFacts.parts(id)
	assert_false(parts.is_empty(), "%s: a hull to draw" % label)
	var bounds := AABB()
	for i: int in parts.size():
		var box: AABB = (parts[i]["transform"] as Transform3D) * (parts[i]["mesh"] as Mesh).get_aabb()
		bounds = box if i == 0 else bounds.merge(box)
	var camera := wire.get_node("Camera") as Camera3D
	var hull := wire.get_node("Pivot/Hull") as Node3D
	var aspect: float = float(wire.size.x) / float(maxi(wire.size.y, 1))
	assert_almost_eq(camera.size, WireFraming.view_height(bounds, aspect), camera.size * 1e-4, "%s: framed for its own size" % label)
	assert_almost_eq(hull.position, -bounds.get_center(), Vector3.ONE * 1e-3, "%s: centred" % label)
	assert_eq(wire.hull_key, TargetMenuFacts.hull_key(id, ""), label)
