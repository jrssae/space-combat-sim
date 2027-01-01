extends "res://tests/unit/hud_text_case.gd"
## The panels that draw their own text (the radio line, the radial menus, the contact list, the target preview, the control hint) at every
## text size and window shape: all of it in the window, none over another, nothing cut that is whole at the default size. The radial menus'
## ring grows with larger text and keeps its size for smaller.

const Rig = preload("res://tests/unit/hud_panel_rig.gd")
const SIZES: PackedInt32Array = [18, 24, 30, 36]
const DEFAULT: int = 24

# How far the radio's plate reaches toward the middle at the default size.
var _reach_by_default: float = 0.0


func after_each() -> void:
	Settings.reset(MenuText.SETTING)


func _size_text(px: int) -> void:
	HudText.follow()
	Settings.set_value(MenuText.SETTING, px)


# What is wrong with `texts` in a window of `view`: pairs over each other, and texts past its edge.
func _wrong(texts: Array[Dictionary], view: Vector2) -> PackedStringArray:
	var whole: Array[Dictionary] = texts.filter(func(text: Dictionary) -> bool: return not texts.any(_holds.bind(text)))
	return _clashes(whole, {}, _surface(view))


# Whether `part` is a piece of `text` beside one of its controls' symbols, which is drawn as a text of its own.
static func _holds(text: Dictionary, part: Dictionary) -> bool:
	return text["text"] != part["text"] and String(text["text"]).contains(ControlSymbols.OPEN) and String(text["text"]).contains(part["text"]) \
			and (text["rect"] as Rect2).grow(3.0).encloses(part["rect"])


static func _surface(view: Vector2) -> HudSurface:
	var surface := HudSurface.new()
	surface.size = view
	return surface


static func _cut(texts: Array[Dictionary]) -> PackedStringArray:
	var out := PackedStringArray()
	for text: Dictionary in texts:
		if String(text["text"]).ends_with("…"):
			out.append(text["text"])
	return out


# Draws what `build` makes at every size and window, and hands the texts to `check` (size, window, texts, the node's own numbers).
func _each(build: Callable, shown: Callable, check: Callable = Callable()) -> void:
	for view: Vector2 in VIEWS:
		var cut_by_default: int = 0
		for px: int in [DEFAULT, 18, 30, 36]:
			_size_text(px)
			var node: Node = build.call()
			var texts: Array[Dictionary] = await Rig.drawn(self, node, view, shown.bind(node), check.bind(px, view) if check.is_valid() else Callable())
			var what: String = "at %d in %s" % [px, view]
			assert_gt(texts.size(), 0, "drawn %s" % what)
			assert_eq(_wrong(texts, view), PackedStringArray(), what)
			var cut: PackedStringArray = _cut(texts)
			if px == DEFAULT:
				cut_by_default = cut.size()
			assert_true(cut.size() <= cut_by_default, "%s cut, %d by default, %s" % [cut, cut_by_default, what])


func test_the_fullest_wheel() -> void:
	await _each(func() -> Node: return Rig.wheel(Rig.WHEEL), func(view: RadialMenuView) -> void: view.set_showing(true), _check_wheel)


func _check_wheel(wheel: RadialMenuView, texts: Array[Dictionary], px: int, view: Vector2) -> void:
	var what: String = "at %d in %s" % [px, view]
	var ring := Rect2(wheel.drawn_centre, Vector2.ZERO).grow(wheel.drawn_radius)
	var window := Rect2(Vector2.ZERO, view)
	assert_true(window.encloses(ring) and window.encloses(wheel.drawn_plate), "the ring and the lines under it are in the window %s" % what)
	assert_lt(ring.end.x, view.x * 0.5, "the ring keeps to its half %s" % what)
	if px <= DEFAULT:
		assert_almost_eq(wheel.drawn_radius, RadialLayout.default_radius(view), 0.01, "the ring keeps its size %s" % what)
		assert_almost_eq(wheel.drawn_centre.y, view.y * 0.5, 0.01, "and its place %s" % what)
	else:
		assert_gt(wheel.drawn_radius, RadialLayout.default_radius(view) * (1.15 if view.x > view.y * 1.7 else 1.08), "the ring grows %s" % what)
	var labels: String = ""
	for text: Dictionary in texts:
		var box: Rect2 = text["rect"]
		if not ring.encloses(box):  # the heading over it, and the plate's lines
			assert_false(ring.intersects(box) and box.get_center().distance_to(wheel.drawn_centre) < wheel.drawn_radius, "%s is off the ring %s" % [text["text"], what])
			continue
		labels += " " + String(text["text"])
		var slice: int = _slice_of(box.get_center() - wheel.drawn_centre)
		for corner: Vector2 in [box.position, box.end, Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y)]:
			assert_eq(_slice_of(corner - wheel.drawn_centre), slice, "%s keeps to its slice %s" % [text["text"], what])
			assert_lt(corner.distance_to(wheel.drawn_centre), wheel.drawn_radius, "%s is inside the rim %s" % [text["text"], what])
		var nearest: Vector2 = wheel.drawn_centre.clamp(box.position, box.end)
		assert_gt(nearest.distance_to(wheel.drawn_centre), RadialLayout.inner_radius(view), "%s is off the hub %s" % [text["text"], what])
	for entry: Array in Rig.WHEEL:
		for word: String in ("%s %s" % entry).split(" "):
			assert_string_contains(labels, word, "every word is drawn %s" % what)


static func _slice_of(from_center: Vector2) -> int:
	return RadialMenu.slice_at(Vector2(from_center.x, -from_center.y).normalized(), Rig.WHEEL.size())


# The stick and the mouse give a direction alone: pointing where an entry's label stands lights that entry on a ring of any size.
func test_pointing_follows_the_ring() -> void:
	for px: int in SIZES:
		_size_text(px)
		for view: Vector2 in VIEWS:
			var wheel: RadialMenuView = Rig.wheel(Rig.WHEEL)
			for i: int in Rig.WHEEL.size():
				var at: Vector2 = RadialLayout.label_pos(Vector2.ZERO, RadialLayout.label_radius(view), i, Rig.WHEEL.size()).normalized()
				assert_eq(RadialMenu.slice_at(Vector2(at.x, -at.y), Rig.WHEEL.size()), i, "entry %d at %d in %s" % [i, px, view])
			wheel.free()


func test_the_list_and_the_preview() -> void:
	await _each(Rig.contacts, func(view: TargetListView) -> void: view.set_showing(true))
	for model: TargetPreviewModel in [Rig.ship_model(), Rig.objective_model()]:
		await _each(func() -> Node: return TargetPreview.new(), func(view: TargetPreview) -> void: view.show_model(model))
	for px: int in SIZES:
		_size_text(px)
		for view: Vector2 in VIEWS:
			var panel: Rect2 = TargetPreviewLayout.panel_rect(view)
			var ring := Rect2(RadialLayout.centre(view), Vector2.ZERO).grow(RadialLayout.outer_radius(view))
			assert_true(Rect2(Vector2.ZERO, view).encloses(panel), "the preview is in the window at %d in %s: %s" % [px, view, panel])
			assert_false(panel.intersects(ring), "and off the ring at %d in %s" % [px, view])
			assert_gt(panel.position.y, RadialLayout.HEADING_Y_PX * RadialLayout.scale_for(view) + 0.6 * HudText.of(RadialMenuView.HEADING_PX) * RadialLayout.scale_for(view),
					"and under the heading at %d in %s" % [px, view])


func test_the_control_hint() -> void:
	await _each(Rig.check_hint, func(_hint: ControlHint) -> void: pass)


func test_the_radio_line() -> void:
	for line: String in [Rig.LINE, Rig.LONG_LINE]:
		for cockpit: bool in [false, true]:
			await _each(Rig.radio.bind(line, cockpit), func(_panel: CommsPanel) -> void: pass, _check_radio.bind(cockpit))


func _check_radio(panel: CommsPanel, _texts: Array[Dictionary], px: int, view: Vector2, cockpit: bool) -> void:
	var what: String = "at %d in %s, cockpit %s" % [px, view, cockpit]
	var plate: Rect2 = panel.drawn_plate
	assert_true(Rect2(Vector2.ZERO, view).encloses(plate), "the plate is in the window %s: %s" % [what, plate])
	var reach: float = plate.end.y if cockpit else view.y - plate.position.y
	if px == DEFAULT:
		_reach_by_default = reach
	var most: float = CommsLayout.COCKPIT_LOWEST if cockpit else 1.0 - CommsLayout.CHASE_HIGHEST
	assert_true(reach <= maxf(most * view.y, _reach_by_default + 0.5), "the plate leaves the middle clear %s: %s" % [what, plate])
	if cockpit:
		return
	var input: HudInput = _hud_input(view, false)
	input.target = _target()
	for gauge: Rect2 in HudLayout.compute(input).plates:
		assert_false(gauge.intersects(plate), "the plate is off the gauges %s: %s, %s" % [what, plate, gauge])


# The station tour's captions, on one line each.
func test_a_tours_caption_fits_the_window() -> void:
	var book: Dictionary = TourBook.load_file()
	var captions: Array[String] = []
	_collect_captions(JSON.parse_string(FileAccess.get_file_as_string(TourBook.DEFAULT_PATH)), captions)
	assert_true(book["ok"])
	assert_gt(captions.size(), 3)
	for view: Vector2 in VIEWS:
		for text: String in captions:
			_size_text(DEFAULT)
			var by_default: int = TourDirector.caption_px(text, view)
			assert_eq(by_default, int(maxf(12.0, view.y * TourDirector.CAPTION_SIZE_FRACTION)))
			_size_text(36)
			var large: int = TourDirector.caption_px(text, view)
			assert_true(large >= by_default and large <= roundi(1.5 * view.y * TourDirector.CAPTION_SIZE_FRACTION), "%s at %d" % [text, large])
			assert_true(large == by_default or GameFonts.line_width(GameFonts.body(), text, large) <= view.x, "%s fits %s" % [text, view])


static func _collect_captions(data: Variant, out: Array[String]) -> void:
	if data is Dictionary:
		if (data as Dictionary).has("caption"):
			out.append(str(data["caption"]))
		for value: Variant in (data as Dictionary).values():
			_collect_captions(value, out)
	elif data is Array:
		for value: Variant in data:
			_collect_captions(value, out)


# The notice about a controller takes the size as the setting moves, without a new notice.
func test_the_controllers_notice_follows_at_once() -> void:
	var toast := JoypadToast.new()
	add_child_autofree(toast)
	toast.show_text("CONTROLLER DISCONNECTED")
	for px: int in SIZES:
		_size_text(px)
		toast._process(0.0)
		assert_eq(toast._label.get_theme_font_size(&"font_size"), roundi(HudText.of(JoypadToast.TEXT_PX)), "at %d" % px)
