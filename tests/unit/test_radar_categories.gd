extends GutTest
## Friend or foe by shape: every contact on the radar takes its shape and colour from its category alone (ally,
## enemy, civilian, navigation, unknown), as the target menu files it; a station is a rectangle in its relation's colour; no
## hull type has a colour of its own; and the radar, the far capitals' marks, the preview's title and the target menu all
## read each category's colour from `TargetCategories.COLORS`.

const EA: StringName = Factions.EARTH_ALLIANCE
const VIEW := Vector2(1920.0, 1080.0)
const C = TargetCategories.Category


func after_each() -> void:
	Factions.reset()


func _info(id: int, faction: StringName, range_m: float, role: int = Targetable.Role.SHIP, broadcast_m: float = 0.0,
		station: bool = false) -> TargetInfo:
	var info := TargetInfo.new(id, "CONTACT %d" % id, faction, Vector3(0.0, 0.0, -range_m))
	info.role = role
	info.broadcast_range_m = broadcast_m
	info.station = station
	return info


# The radar's dots for `infos` seen by a pilot of `viewer` at the origin, by id.
func _dots(infos: Array[TargetInfo], viewer: StringName = EA) -> Dictionary:
	var out: Dictionary = {}
	for dot: RadarModel.Dot in RadarModel.plot(RadarContacts.from_infos(infos), 0, Vector3.ZERO, Basis.IDENTITY, viewer).to_dots():
		out[dot.id] = dot
	return out


func _assert_mark(dot: RadarModel.Dot, category: TargetCategories.Category, shape: int, what: String) -> void:
	assert_eq(dot.category, category, "%s: its category" % what)
	assert_eq(dot.shape, shape, "%s: its shape" % what)
	assert_eq(dot.color, TargetCategories.COLORS[category], "%s: its category's colour" % what)


func test_each_category_has_its_own_shape_and_colour() -> void:
	var dots: Dictionary = _dots([
		_info(1, EA, 1000.0),
		_info(2, Factions.RAIDERS, 1500.0),
		_info(3, EA, 2000.0, Targetable.Role.CIVILIAN),
		_info(4, Factions.NEUTRAL, 2500.0),
		_info(5, Factions.NEUTRAL, 3000.0, Targetable.Role.BEACON, 1.0e6),
		_info(6, Factions.RAIDERS, 9000.0),
		_info(7, Factions.RAIDERS, 3500.0, Targetable.Role.CIVILIAN),
		_info(8, &"narn", 3800.0),
	] as Array[TargetInfo])
	_assert_mark(dots[1], C.ALLIES, RadarMarks.CIRCLE, "a wingman")
	_assert_mark(dots[2], C.ENEMIES, RadarMarks.DIAMOND, "a raider")
	_assert_mark(dots[3], C.CIVILIAN, RadarMarks.TRIANGLE, "an Earth Alliance freighter")
	_assert_mark(dots[4], C.CIVILIAN, RadarMarks.TRIANGLE, "a neutral warship of no people")
	_assert_mark(dots[8], C.MILITARY, RadarMarks.TRIANGLE, "a neutral people's warship")
	_assert_mark(dots[5], C.NAVIGATION, RadarMarks.PLUS, "a nav buoy")
	_assert_mark(dots[6], C.UNKNOWN, RadarMarks.CROSS, "a silent contact at 9 km")
	_assert_mark(dots[7], C.ENEMIES, RadarMarks.DIAMOND, "a hostile civilian")


func test_the_radar_files_each_contact_as_the_target_menu_does() -> void:
	var infos: Array[TargetInfo] = [_info(1, EA, 1000.0), _info(2, Factions.RAIDERS, 1500.0),
		_info(3, Factions.NEUTRAL, 2000.0, Targetable.Role.CIVILIAN), _info(4, &"narn", 2500.0),
		_info(5, Factions.NEUTRAL, 30000.0, Targetable.Role.BEACON, 1.0e6), _info(6, Factions.RAIDERS, 7000.0),
		_info(7, EA, 40000.0, Targetable.Role.SHIP, 1.0e5)]
	var dots: Dictionary = _dots(infos)
	for info: TargetInfo in infos:
		assert_eq((dots[info.id] as RadarModel.Dot).category, TargetCategories.category_of(info, Vector3.ZERO, EA), info.display_name)


func test_a_broadcast_beyond_the_sensors_keeps_its_shape_hollow_on_the_rim() -> void:
	var dots: Dictionary = _dots([_info(1, Factions.NEUTRAL, 40000.0, Targetable.Role.BEACON, 1.0e6),
		_info(2, EA, 40000.0, Targetable.Role.SHIP, 1.0e5)] as Array[TargetInfo])
	assert_true((dots[1] as RadarModel.Dot).rim)
	_assert_mark(dots[1], C.NAVIGATION, RadarMarks.PLUS, "a far buoy")
	_assert_mark(dots[2], C.ALLIES, RadarMarks.CIRCLE, "a far ally")


func test_stations_draw_as_rectangles_in_their_relations_colour() -> void:
	var dots: Dictionary = _dots([
		_info(1, EA, 3000.0, Targetable.Role.SHIP, 1.0e6, true),
		_info(2, Factions.RAIDERS, 3000.0, Targetable.Role.SHIP, 1.0e6, true),
		_info(3, Factions.NEUTRAL, 3000.0, Targetable.Role.SHIP, 1.0e6, true),
		_info(4, EA, 60000.0, Targetable.Role.SHIP, 1.0e6, true),
	] as Array[TargetInfo])
	_assert_mark(dots[1], C.ALLIES, RadarMarks.STATION, "our station")
	_assert_mark(dots[2], C.ENEMIES, RadarMarks.STATION, "a hostile station")
	_assert_mark(dots[3], C.CIVILIAN, RadarMarks.STATION, "another people's station")
	_assert_mark(dots[4], C.ALLIES, RadarMarks.STATION, "a far station on the rim")
	assert_true((dots[4] as RadarModel.Dot).rim)


# The maintainer's review: "babylon 5 is a small rectangle no matter how close to it you are". Closing on a station 4 km in
# radius, its rectangle keeps today's size far out, then grows to its real size on the display, capped short of the display.
func test_a_stations_rectangle_grows_as_the_range_falls() -> void:
	var radius_px: float = HudRadarPainter.MARKS_RADIUS_PX
	var dot_px: float = 3.0
	var cap: float = 0.25 * radius_px / RadarMarks.STATION_HALF_WIDTH
	var scales: Array[float] = []
	for range_m: float in [60000.0, 24000.0, 15000.0, 11000.0, 9000.0, 7000.0, 5000.0, 3000.0, 500.0]:
		var station: TargetInfo = _info(1, EA, range_m, Targetable.Role.SHIP, 1.0e6, true)
		station.bounding_radius = 4000.0
		var plot: RadarPlot = RadarModel.plot(RadarContacts.from_infos([station, _info(2, EA, 2000.0)] as Array[TargetInfo]),
				0, Vector3.ZERO, Basis.IDENTITY, EA)
		var buffers: RadarDotBuffers = RadarModel.dot_buffers(plot, Vector2.ZERO, radius_px, 6.0, dot_px, Color.BLACK, false,
				PackedInt32Array())
		var drawn: PackedFloat32Array = buffers.rim[RadarMarks.STATION] if range_m > RadarModel.MAX_RANGE_M \
				else buffers.plain[RadarMarks.STATION]
		scales.append(drawn[0])
		assert_eq(buffers.plain[RadarMarks.CIRCLE][0], dot_px, "a ship keeps its size at %d m" % range_m)
		var k: int = plot.ids.find(1)
		assert_almost_eq(RadarModel.mark_scale(plot, k, radius_px, dot_px), drawn[0], 1e-4, "the selection's size rule")
	assert_eq(scales[0], dot_px, "on the rim, today's rectangle")
	assert_eq(scales[1], dot_px, "at the display's edge, today's rectangle")
	for i: int in range(1, scales.size()):
		assert_true(scales[i] >= scales[i - 1], "never smaller nearer: %s" % [scales])
	assert_gt(scales[5], 2.0 * dot_px, "grown well before 5 km: %s" % [scales])
	assert_almost_eq(scales[scales.size() - 1], cap, 1e-4, "alongside, capped at a quarter of the radius for its half-width")


func test_a_station_target_is_listed_for_the_radar_and_leaves_with_the_tree() -> void:
	var station := Targetable.new()
	station.station = true
	var beacon := Targetable.new()
	beacon.role = Targetable.Role.BEACON
	var liner := Targetable.new()
	liner.kind = Targetable.Kind.CAPITAL
	liner.role = Targetable.Role.CIVILIAN
	var freighter := Targetable.new()
	freighter.role = Targetable.Role.CIVILIAN  # a ship: its core row says it is a civilian
	for t: Targetable in [station, beacon, liner, freighter]:
		add_child_autofree(t)
	var marks: Dictionary = Targetable.radar_marks()
	assert_eq(marks.get(station.get_instance_id()), Targetable.RadarMark.STATION)
	assert_eq(marks.get(beacon.get_instance_id()), Targetable.RadarMark.NAVIGATION)
	assert_eq(marks.get(liner.get_instance_id()), Targetable.RadarMark.CIVILIAN, "the Asimov's row is a big hull's, not a civilian's")
	assert_false(marks.has(freighter.get_instance_id()))
	# The radar's contacts take the listed marks over the rows'.
	var contacts := RadarContacts.new()
	contacts.ids = PackedInt64Array([freighter.get_instance_id(), station.get_instance_id(), liner.get_instance_id()])
	contacts.marks = PackedByteArray([Targetable.RadarMark.CIVILIAN, 0, 0])
	RadarContacts._add_marks(contacts)
	assert_eq(contacts.marks, PackedByteArray([Targetable.RadarMark.CIVILIAN, Targetable.RadarMark.STATION,
			Targetable.RadarMark.CIVILIAN]))
	assert_eq(contacts.extents, PackedFloat64Array([0.0, 0.0, 0.0]), "an extent per contact; a station without a hull has none")
	remove_child(station)
	assert_false(Targetable.radar_marks().has(station.get_instance_id()), "out of the tree, off the list")
	station.free()


func test_no_hull_type_sets_its_own_colour() -> void:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var infos: Array[TargetInfo] = []
	var asimov_id: int = 0
	for type: StringName in catalog.ids():
		var civilian: bool = catalog.role(type) == &"civilian" or catalog.is_civilian_capital(type)
		var info := _info(100 + infos.size(), catalog.faction(type), 1000.0 + 10.0 * infos.size(),
				Targetable.Role.CIVILIAN if civilian else Targetable.Role.SHIP)
		if type == &"ea_asimov":
			asimov_id = info.id
		infos.append(info)
	assert_gt(infos.size(), 10, "the catalogue's hulls")
	var palette: Array = TargetCategories.COLORS.values()
	for viewer: StringName in [EA, Factions.RAIDERS, &"narn"]:
		var off: Array[int] = []
		for dot: RadarModel.Dot in _dots(infos, viewer).values():
			if dot.color != TargetCategories.COLORS[dot.category] or not palette.has(dot.color):
				off.append(dot.id)
		assert_eq(off, [] as Array[int], "every hull in its category's colour, seen by %s" % viewer)
	assert_ne(asimov_id, 0)
	_assert_mark(_dots(infos)[asimov_id], C.CIVILIAN, RadarMarks.TRIANGLE, "the Asimov")


func test_the_native_plot_paints_from_the_category_palette_only() -> void:
	# Distinct stand-in colours per category: whatever the faction or mark, a contact's colour is its category's entry.
	var palette := PackedColorArray([Color(0.1, 0, 0), Color(0.2, 0, 0), Color(0.3, 0, 0), Color(0.4, 0, 0), Color(0.5, 0, 0),
			Color(0.6, 0, 0)])
	var native: Object = NativeLib.instantiate(RadarModel.NATIVE_CLASS)
	var r: Array = native.plot(PackedInt64Array([1, 2, 3, 4, 5]), PackedVector3Array([Vector3(0, 0, -100), Vector3(0, 0, -200),
			Vector3(0, 0, -300), Vector3(0, 0, -400), Vector3(0, 0, -9000)]), PackedFloat64Array([0, 0, 0, 0, 0]),
			PackedInt32Array([0, 1, 2, 2, 1]), PackedByteArray([0, 3, 1, 2, 0]), PackedFloat64Array([0, 0, 0, 0, 0]),
			PackedByteArray([0, 2, 1]), palette, Vector3.ZERO, Basis.IDENTITY, 0, 5000.0, 0)
	var colours: PackedColorArray = r[4]
	var categories: PackedByteArray = r[10]
	assert_eq(colours.size(), 5)
	for k: int in colours.size():
		assert_eq(colours[k], palette[categories[k]], "drawn contact %d" % k)
	r = native.plot(PackedInt64Array([1]), PackedVector3Array([Vector3(0, 0, -100)]), PackedFloat64Array([0]),
			PackedInt32Array([0]), PackedByteArray([0]), PackedFloat64Array([0]), PackedByteArray([0]), PackedColorArray([Color.RED]),
			Vector3.ZERO, Basis.IDENTITY, 0, 5000.0, 0)
	assert_engine_error("palette")
	assert_eq((r[0] as PackedInt32Array).size(), 0, "a palette short of a category is refused")


# --- one source: the menu, the radar, the far capitals' marks and the preview's title ----------------------------------------


func _menu_colours(info: TargetInfo) -> Array[Color]:
	var menu := TargetMenu.new()
	menu.open([info] as Array[TargetInfo], Vector3.ZERO, EA)
	var c: TargetCategories.Category = TargetCategories.category_of(info, Vector3.ZERO, EA)
	var section: int = TargetCategories.section_of(c, info.faction)
	var out: Array[Color] = []
	for slot: Dictionary in menu.radial.slots():
		if slot["payload"] == section:
			out.append(slot["color"])
	menu._open_category(section)
	out.append(menu.radial.slots()[0]["color"])
	return out


func _capital_mark_colour(faction: StringName, role: int) -> Color:
	var input := HudInput.new()
	input.camera_transform = Transform3D.IDENTITY
	input.projection = Projection.create_perspective(70.0, VIEW.x / VIEW.y, 0.05, 100000.0)
	input.viewport_size = VIEW
	input.faction = EA
	input.capitals = [{"id": 5, "position": Vector3(0.0, 0.0, -8500.0), "radius_m": 82.0, "label": "CAPITAL", "faction": faction,
			"role": role}] as Array[Dictionary]
	var rules := CapitalMarkerRules.new()
	rules.enabled = true
	rules.relations.assign(Factions.Relation.values())
	rules.max_range_m = 30000.0
	rules.hide_above_px = 14.0
	rules.max_markers = 4
	input.capital_rules = rules
	var marks: Array[Dictionary] = HudLayout.compute(input).capital_marks
	return marks[0]["color"] if marks.size() == 1 else Color.BLACK


func test_every_hud_colour_of_a_category_comes_from_one_source() -> void:
	var cases: Array = [
		[C.ENEMIES, Factions.RAIDERS, Targetable.Role.SHIP, 8500.0, 1.0e5],
		[C.ALLIES, EA, Targetable.Role.SHIP, 8500.0, 1.0e5],
		[C.CIVILIAN, EA, Targetable.Role.CIVILIAN, 8500.0, 1.0e5],
		[C.MILITARY, &"narn", Targetable.Role.SHIP, 8500.0, 1.0e5],
		[C.NAVIGATION, Factions.NEUTRAL, Targetable.Role.BEACON, 8500.0, 1.0e6],
		[C.UNKNOWN, Factions.RAIDERS, Targetable.Role.SHIP, 8500.0, 0.0],
	]
	for case: Array in cases:
		var category: TargetCategories.Category = case[0]
		var want: Color = TargetCategories.COLORS[category]
		var info: TargetInfo = _info(9, case[1], case[3], case[2], case[4])
		var what: String = "%s (%s)" % [TargetCategories.NAMES[category], case[1]]
		assert_eq(TargetCategories.category_of(info, Vector3.ZERO, EA), category, what)
		assert_eq(_menu_colours(info), [want, want] as Array[Color], "the target menu: " + what)
		assert_eq((_dots([info] as Array[TargetInfo])[9] as RadarModel.Dot).color, want, "the radar: " + what)
		var preview: TargetPreviewModel = TargetPreviewModel.contact(info, Vector3.ZERO, Vector3.ZERO, EA, {})
		assert_eq(preview.title_color, want, "the preview's title: " + what)
		if category != C.UNKNOWN and category != C.NAVIGATION:  # capitals broadcast and are ships
			assert_eq(_capital_mark_colour(case[1], case[2]), want, "the far capital's mark: " + what)


# --- the marks themselves ----------------------------------------------------------------------------------------------


func test_the_shapes_differ_in_outline_not_only_in_size() -> void:
	var outlines: Array[PackedVector2Array] = []
	for shape: int in RadarMarks.COUNT:
		var points: PackedVector2Array = RadarMarks.outline(shape)
		assert_gt(Geometry2D.triangulate_polygon(points).size(), 0, "shape %d fills" % shape)
		assert_gt(RadarMarks.filled_mesh(shape).get_surface_count(), 0)
		outlines.append(points)
	var corners: Array[int] = []
	for points: PackedVector2Array in outlines:
		corners.append(points.size())
	# Circle 16, diamond 4, triangle 3, plus and X 12 (one turned 45 degrees from the other), station 4 (twice as wide as tall).
	assert_eq(corners, [4, 12, 12, 3, RadarMarks.CIRCLE_SEGMENTS, 4] as Array[int])
	var station: Rect2 = _bounds(outlines[RadarMarks.STATION])
	assert_gt(station.size.x, 1.7 * station.size.y, "the station is a wide rectangle, not a square")
	assert_almost_eq(outlines[RadarMarks.DIAMOND][0].x, 0.0, 1e-6, "the diamond stands on a point")
	var upright: int = 0
	for p: Vector2 in outlines[RadarMarks.CROSS]:
		var q: Vector2 = p.rotated(-PI / 4.0)
		upright += 1 if is_equal_approx(absf(q.x), 1.5) or is_equal_approx(absf(q.y), 1.5) else 0
	assert_eq(upright, 8, "the X is a plus turned 45 degrees: its arm ends square to the arms")


func test_a_hollow_mark_is_a_band_round_its_outline() -> void:
	for shape: int in RadarMarks.COUNT:
		var band: ArrayMesh = RadarMarks.outline_mesh(shape, 0.4)
		var vertices: PackedVector2Array = band.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var outline: PackedVector2Array = RadarMarks.outline(shape)
		assert_eq(vertices.size(), 2 * outline.size())
		var inside: int = 0
		for i: int in outline.size():
			inside += 1 if Geometry2D.is_point_in_polygon(vertices[2 * i], outline) else 0
			assert_false(Geometry2D.is_point_in_polygon(vertices[2 * i + 1], outline), "shape %d: the outer edge outside" % shape)
		assert_eq(inside, outline.size(), "shape %d: the inner edge inside" % shape)
	assert_same(RadarMarks.outline_mesh(RadarMarks.PLUS, 0.4), RadarMarks.outline_mesh(RadarMarks.PLUS, 0.4), "kept")


func test_the_waypoint_is_a_square_bracket_pair_not_a_diamond() -> void:
	var brackets: Array[PackedVector2Array] = RadarMarks.waypoint_brackets(Vector2(100.0, 50.0), 8.0)
	assert_eq(brackets.size(), 2)
	for bracket: PackedVector2Array in brackets:
		assert_eq(bracket.size(), 4)
		assert_almost_eq(bracket[1].x, bracket[2].x, 1e-6, "an upright side")
		assert_almost_eq(bracket[0].y, bracket[1].y, 1e-6, "a level serif")
	assert_eq(_bounds(brackets[0] + brackets[1]), Rect2(92.0, 42.0, 16.0, 16.0), "a square round the contact")


static func _bounds(points: PackedVector2Array) -> Rect2:
	var r := Rect2(points[0], Vector2.ZERO)
	for p: Vector2 in points:
		r = r.expand(p)
	return r
