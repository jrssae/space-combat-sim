extends GutTest
## The ways the station is seen to come apart (`data/station/death.json`, `StationDeathPlan`): every one reads, its fire reaches the whole
## hull before the last blast, nothing but the wreckage is left at its end, and its shot is as long as a cut scene of it may be.

const HULL_ENDS := Vector2(-10275.0, 10275.0)
const SHOT_S := Vector2(12.0, 27.0)

var _data: Dictionary = JsonFile.object_if_any(StationDeathPlan.PATH)


func _plans() -> Array[StationDeathPlan]:
	var out: Array[StationDeathPlan] = []
	for variant: String in StationDeathPlan.names():
		var plan: StationDeathPlan = StationDeathPlan.load_variant(StringName(variant))
		assert_not_null(plan, "%s reads" % variant)
		if plan != null:
			out.append(plan)
	return out


func test_every_variant_reads_and_its_shot_has_a_cut_scenes_length() -> void:
	assert_true(StationDeathPlan.names().has("pullback"), "the one long pull back is there")
	for plan: StationDeathPlan in _plans():
		assert_between(plan.shot.duration_s, SHOT_S.x, SHOT_S.y, "%s: the shot's length, s" % plan.id)
		assert_gt(plan.over_s, plan.shot.duration_s, "%s: the fire goes on for as long as it is watched" % plan.id)
		assert_between(plan.last_s, 6.0, plan.shot.duration_s - 3.0, "%s: the last blast is seen, and what comes after it" % plan.id)
	assert_null(StationDeathPlan.load_variant(&"no_such"), "an unknown one is none")


func test_the_fire_walks_the_hull_and_reaches_all_of_it_before_the_last_blast() -> void:
	for plan: StationDeathPlan in _plans():
		var opens: Array[float] = []
		for k: int in 41:
			opens.append(plan.front_s(lerpf(HULL_ENDS.x, HULL_ENDS.y, k / 40.0)))
		var up: Array[float] = opens.duplicate()
		up.sort()
		var down: Array[float] = up.duplicate()
		down.reverse()
		assert_true(opens == up or opens == down, "%s: from one end to the other" % plan.id)
		assert_lt(up.back(), plan.last_s, "%s: all of it before the last blast" % plan.id)
		for flash: Array in plan.flashes:
			assert_lt(float(flash[0]), plan.last_s, "%s: a small blast comes first" % plan.id)


# A view of the docking bay whole again after the ring has taken the station would run the story backward.
func test_a_ring_ends_the_station_and_no_cut_follows_it() -> void:
	var rings: int = 0
	for plan: StationDeathPlan in _plans():
		if plan.ring.is_empty():
			continue
		rings += 1
		assert_gte(float(plan.ring[0]), plan.last_s - 0.1, "%s: the ring comes with the last blast" % plan.id)
		assert_lte(float(plan.ring[0]) + float(plan.ring[3]), plan.shot.duration_s, "%s: all of it is seen" % plan.id)
		assert_gt(float(plan.ring[0]), plan.shot.keys[plan.shot.take_starts[-1]].t, "%s: in the last view" % plan.id)
	assert_gt(rings, 0, "one has a ring")


func test_a_scrap_burns_up_before_the_fire_is_over_and_one_that_stays_does_not() -> void:
	for plan: StationDeathPlan in _plans():
		var latest: float = maxf(plan.front_s(HULL_ENDS.x), plan.front_s(HULL_ENDS.y))
		assert_eq(plan.burnt(latest, latest, false), 0.0, "%s: whole as the fire gets there" % plan.id)
		assert_eq(plan.burnt(latest, plan.over_s, false), 1.0, "%s: nothing left at the end" % plan.id)
		assert_lt(plan.burnt(latest, plan.over_s, true), 0.6, "%s: wreckage stays" % plan.id)


func test_the_plating_drops_out_of_the_frame_before_the_fire_is_there() -> void:
	for plan: StationDeathPlan in _plans():
		assert_eq(plan.bared(5.0, 5.0 - plan.lead_of(5.0)), 0.0, "%s: whole until then" % plan.id)
		assert_between(plan.bared(5.0, 5.0), 0.2, 0.8, "%s: a bare frame as the fire comes" % plan.id)
		assert_between(plan.bared(5.0, 5.0 + plan.loose_s), 0.8, 1.0, "%s: little else as it tears" % plan.id)


func test_the_wreckage_is_a_few_of_the_scraps_there_are() -> void:
	var plan: StationDeathPlan = _plans()[0]
	var kept: int = 0
	for section: String in _data["wreck"]:
		for k: Variant in _data["wreck"][section]:
			assert_lt(int(k), plan.scraps_of(section), "%s has scrap %d" % [section, int(k)])
			assert_true(plan.stays(section, int(k)))
			kept += 1
	assert_between(kept, 6, 24, "some wreckage, not a cloud of bodies")


func test_a_section_tears_the_same_way_every_time_round_seeds_inside_it() -> void:
	var tube := AABB(Vector3(-1000.0, -1000.0, 200.0), Vector3(2000.0, 2000.0, 900.0))
	var boom := AABB(Vector3(-100.0, 700.0, -9000.0), Vector3(200.0, 180.0, 3000.0))
	for box: AABB in [tube, boom]:
		var seeds: PackedVector3Array = StationDeathPlan.seeds_for(box, 6, 77)
		assert_eq(seeds.size(), 6)
		assert_eq(seeds, StationDeathPlan.seeds_for(box, 6, 77), "the same seed, the same scraps")
		assert_ne(seeds, StationDeathPlan.seeds_for(box, 6, 78), "another seed, others")
		for at: Vector3 in seeds:
			assert_true(box.grow(1.0).has_point(at), "inside its section")


func test_its_sounds_are_ones_the_game_has_in_the_order_they_come() -> void:
	for plan: StationDeathPlan in _plans():
		assert_gt(plan.sounds.size(), 6, "%s: blast upon blast" % plan.id)
		var last: float = 0.0
		for row: Array in plan.sounds:
			assert_gte(float(row[0]), last, "%s: in order" % plan.id)
			last = float(row[0])
			assert_true(StringName(str(row[1])) in AudioDirector.SOUND_NAMES or StringName(str(row[1])) in AudioDirector.PICK_NAMES, "%s is a sound" % row[1])


# The poses a shot is measured by: the station at the middle, its planet along `to_planet`.
func _actors(to_planet: Vector3) -> Callable:
	return func(actor: String) -> Variant:
		return Transform3D.IDENTITY if actor == StationDeathDirector.SHOT_ACTOR else StationDeathPlan.far_side(Transform3D.IDENTITY, to_planet)


func test_no_cut_lands_on_nearly_the_same_angle_wherever_the_planet_is() -> void:
	for plan: StationDeathPlan in _plans():
		assert_between(plan.shot.duration_s, SHOT_S.x, SHOT_S.y, "%s: a whole scene" % plan.id)
		for k: int in 72:
			var way := Vector3(sin(TAU * k / 36.0), 0.0 if k < 36 else 0.7, cos(TAU * k / 36.0)).normalized()
			for take: int in range(1, plan.shot.take_starts.size()):
				var t: float = plan.shot.keys[plan.shot.take_starts[take]].t
				var before: CinematicShot.Pose = plan.shot.pose_at(t - 0.001, _actors(way), Callable())
				var after: CinematicShot.Pose = plan.shot.pose_at(t + 0.001, _actors(way), Callable())
				assert_true(CutAngle.is_new(before.transform, after.transform, after.look_at), "%s, cut %d, planet %s: %s" % [plan.id, take, way,
						CutAngle.describe(before.transform, after.transform, after.look_at)])


func test_a_far_view_has_the_planet_behind_the_station() -> void:
	var side: Transform3D = StationDeathPlan.far_side(Transform3D.IDENTITY, Vector3.RIGHT)
	assert_almost_eq(-side.basis.z, Vector3.RIGHT, Vector3.ONE * 1e-4)
	assert_almost_eq(side.basis.x, Vector3.FORWARD, Vector3.ONE * 1e-4, "the docking bay to the right")
	assert_almost_eq(side.basis.determinant(), 1.0, 1e-4)


func test_the_next_one_shown_is_never_the_last_again() -> void:
	var seen: Dictionary = {}
	var last: StringName = &""
	for k: int in 60:
		var next: StringName = StationDeathPlan.drawn(k, last)
		assert_ne(next, last)
		assert_eq(next, StationDeathPlan.drawn(k, last), "the same seed, the same draw")
		seen[next] = true
		last = next
	assert_eq(seen.size(), StationDeathPlan.names().size(), "every one gets its turn")
