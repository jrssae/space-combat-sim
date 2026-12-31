extends GutTest
## The player's hit cue: `HitCue` hears the hull and remembers for 0.6 s where from, `HudHitsLayout` turns that into arcs round the crosshair
## in both views.


func _frame(sides: Array[Vector4], cockpit: bool = false) -> HudFrame:
	var input := HudInput.new()
	input.projection = Projection.create_perspective(75.0, 16.0 / 9.0, 0.05, 100000.0)
	input.cockpit = cockpit
	input.screen_sizes = {&"left": Vector2(500.0, 360.0)} if cockpit else {}
	input.hit_sides = sides
	input.hit_flash = 1.0 if not sides.is_empty() else 0.0
	return HudLayout.compute(input)


func _hull() -> Damageable:
	var body := Node3D.new()
	add_child_autofree(body)
	var hull := Damageable.new()
	body.add_child(hull)
	return hull


func test_a_hit_fades_over_six_tenths_of_a_second() -> void:
	var cue := HitCue.new()
	assert_eq(cue.flash(10.0), 0.0, "nothing before the first")
	cue.note(Vector3(5.0, 0.0, 0.0), 10.0)
	assert_eq(cue.flash(10.0), 1.0)
	assert_almost_eq(cue.flash(10.3), 0.5, 1e-3)
	assert_eq(cue.sides(10.3).size(), 1)
	assert_almost_eq(cue.sides(10.3)[0], Vector4(1.0, 0.0, 0.0, 0.5), Vector4.ONE * 1e-3)
	assert_almost_eq(cue.flash(10.6), 0.0, 1e-3)
	assert_eq(cue.sides(10.61).size(), 0)


func test_hits_from_one_side_are_one_arc_and_from_two_sides_two() -> void:
	var cue := HitCue.new()
	cue.note(Vector3(1.0, 0.0, 0.0), 1.0)
	cue.note(Vector3(1.0, 0.1, 0.0), 1.1)
	assert_eq(cue.sides(1.1).size(), 1)
	assert_almost_eq(cue.sides(1.1)[0].w, 1.0, 1e-3, "the later one shows")
	cue.note(Vector3(-1.0, 0.0, 0.0), 1.2)
	assert_eq(cue.sides(1.2).size(), 2)
	for k: int in 12:
		cue.note(Vector3(cos(k), sin(k), 0.0), 1.3)
	assert_lte(cue.sides(1.3).size(), HitCue.MOST_ARCS)


func test_a_hit_from_nowhere_flashes_and_shows_no_side() -> void:
	var cue := HitCue.new()
	cue.note(Vector3.ZERO, 2.0)
	assert_eq(cue.flash(2.0), 1.0)
	assert_eq(cue.sides(2.0).size(), 0)


func test_it_hears_the_hull_it_watches_and_points_at_who_shot() -> void:
	var cue := HitCue.new()
	var hull: Damageable = _hull()
	cue.watch(hull)
	cue.watch(hull)
	var shooter := Node3D.new()
	add_child_autofree(shooter)
	shooter.global_position = Vector3(0.0, 0.0, 300.0)
	var info := HitInfo.new()
	info.shooter_id = shooter.get_instance_id()
	info.point = Vector3(0.0, 0.0, -4.0)
	hull.hit_taken.emit(info)
	var now: float = SimClock.now()
	assert_eq(cue.flash(now), 1.0)
	assert_almost_eq(cue.sides(now)[0], Vector4(0.0, 0.0, 1.0, 1.0), Vector4.ONE * 1e-3, "toward the shooter, not the point it hit")
	var other: Damageable = _hull()
	cue.watch(other)
	assert_eq(cue.flash(now), 0.0, "another ship: its hits only")
	hull.hit_taken.emit(info)
	assert_eq(cue.flash(now), 0.0, "and it no longer hears the old one")
	info.shooter_id = 0
	info.point = Vector3(4.0, 0.0, 0.0)
	other.hit_taken.emit(info)
	assert_almost_eq(cue.sides(now)[0], Vector4(1.0, 0.0, 0.0, 1.0), Vector4.ONE * 1e-3, "nobody shot: toward where it was hit")


func test_an_arc_points_the_way_the_shot_came_from_in_both_views() -> void:
	for cockpit: bool in [false, true]:
		for way: Array in [[Vector4(1.0, 0.0, 0.0, 1.0), 0.0], [Vector4(-1.0, 0.0, 0.0, 1.0), PI], [Vector4(0.0, 1.0, 0.0, 1.0), -PI * 0.5], [Vector4(0.0, 0.0, 1.0, 1.0), PI * 0.5],
				[Vector4(0.0, 0.0, -1.0, 1.0), -PI * 0.5]]:
			var f: HudFrame = _frame([way[0]], cockpit)
			assert_true(f.items.has(HudSurface.HIT))
			assert_eq(f.hit_arcs.size(), 1)
			assert_almost_eq(absf(angle_difference(f.hit_arcs[0].x, way[1])), 0.0, 1e-3, "%s, cockpit %s" % [way[0], cockpit])
		assert_gt(_frame([Vector4(0.0, 0.0, -1.0, 1.0)], cockpit).hit_arcs[0].y, _frame([Vector4(1.0, 0.0, 0.0, 1.0)], cockpit).hit_arcs[0].y, "from ahead: wider")
	assert_false(_frame([]).items.has(HudSurface.HIT), "nothing without a hit")
	assert_almost_eq(_frame([Vector4(1.0, 0.0, 0.0, 0.4)]).hit_arcs[0].z, 0.4, 1e-4, "as strong as the hit still shows")


# The arc's middle for a shot from `up` degrees above and `side` degrees right of dead astern.
func _from_astern(up: float, side: float) -> Vector3:
	var a: float = deg_to_rad(up)
	var b: float = deg_to_rad(side)
	return _frame([Vector4(cos(a) * sin(b), sin(a), cos(a) * cos(b), 1.0)]).hit_arcs[0]


func test_a_shot_from_astern_and_above_or_beside_still_reads_as_from_behind() -> void:
	for up: float in [15.0, 30.0, 45.0]:
		assert_almost_eq(_from_astern(up, 0.0).x, PI * 0.5, 1e-3, "%.0f degrees up from dead astern: down" % up)
	for side: float in [45.0, -45.0]:
		var arc: Vector3 = _from_astern(0.0, side)
		assert_gt(sin(arc.x), 0.7, "%.0f degrees to the side: more down than across" % side)
		assert_eq(signf(cos(arc.x)), signf(side), "and to its side")
	assert_almost_eq(_from_astern(80.0, 0.0).x, -PI * 0.5, 1e-3, "nearly overhead: up")


func test_only_a_shot_from_ahead_has_a_wide_arc() -> void:
	for up: float in range(0.0, 90.0, 5.0):
		assert_almost_eq(_from_astern(up, 0.0).y, HudHitsLayout.SIDE_HALF, 1e-3, "%.0f degrees up from dead astern" % up)
	assert_almost_eq(_frame([Vector4(0.0, 0.0, -1.0, 1.0)]).hit_arcs[0].y, HudHitsLayout.AHEAD_HALF, 1e-3)
