extends GutTest
## The ways the station is seen to come apart (`data/station/death.json`, `StationDeathPlan`): every one reads, its fire reaches the whole
## hull before the last blast, nothing but the wreckage is left at its end, and its shot is as long as a cut scene of it may be.

const HULL_ENDS := Vector2(-10275.0, 10275.0)
const SHOT_S := Vector2(12.0, 20.0)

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


func test_a_scrap_burns_up_before_the_fire_is_over_and_one_that_stays_does_not() -> void:
	for plan: StationDeathPlan in _plans():
		var latest: float = maxf(plan.front_s(HULL_ENDS.x), plan.front_s(HULL_ENDS.y))
		assert_eq(plan.burnt(latest, latest, false), 0.0, "%s: whole as the fire gets there" % plan.id)
		assert_eq(plan.burnt(latest, plan.over_s, false), 1.0, "%s: nothing left at the end" % plan.id)
		assert_lt(plan.burnt(latest, plan.over_s, true), 0.6, "%s: wreckage stays" % plan.id)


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
