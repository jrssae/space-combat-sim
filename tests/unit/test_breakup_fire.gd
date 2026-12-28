extends GutTest
## The fire of a special death (`BreakupFire`): when holes open in a section and how far they have grown, the order it sets, its flames,
## sprays, and failing lights, and the hulls that have one.

const ROW: Dictionary = {
	"rim": [1.0, 0.5, 0.6], "flame": [1.0, 0.4, 0.7], "lights_out_s": [1.0, 3.0],
	"sections": {
		"bow": {"opens_s": 4.0, "goes_s": 6.0, "held": 0.5, "most": 0.9, "loose_s": 2.0},
		"stern": {"opens_s": 0.0, "goes_s": 2.0, "held": 0.4, "most": 0.8, "loose_s": 1.0, "from": [0, 0, 50], "reach_m": 80}},
	"flames": [{"from_s": 0.5, "to_s": 2.5, "every_s": 0.2, "radius_m": [5, 9], "low": [-1, -2, 10], "high": [1, 2, 30]}],
	"sprays": [{"at_s": 3.0, "at": [0, 5, 0], "way": [0, 0, 2]}, {"at_s": 1.0, "at": [0, 0, 0], "way": [1, 0, 0]}],
}


func test_a_section_is_whole_until_its_fire_opens_and_only_loses_skin() -> void:
	var fire: BreakupFire = BreakupFire.from_row(ROW, 7)
	assert_eq(fire.eaten("bow", 3.9), 0.0)
	assert_almost_eq(fire.eaten("bow", 5.0), 0.25, 1e-6, "half way to its going")
	assert_almost_eq(fire.eaten("bow", 6.0), 0.5, 1e-6)
	assert_almost_eq(fire.eaten("bow", 20.0), 0.9, 1e-6)
	assert_eq(fire.eaten("hold", 20.0), 0.0, "a section the row does not name never burns")
	var before: float = 0.0
	for i: int in 100:
		assert_true(fire.eaten("stern", 0.05 * i) >= before)
		before = fire.eaten("stern", 0.05 * i)


func test_it_starts_where_the_row_says() -> void:
	var fire: BreakupFire = BreakupFire.from_row(ROW, 7)
	assert_eq(fire.spreads("stern"), Vector4(0.0, 0.0, 50.0, 80.0))
	assert_eq(fire.spreads("bow"), Vector4.ZERO, "everywhere at once")


func test_its_times_stand_in_the_plan_when_it_times_every_section() -> void:
	var fire: BreakupFire = BreakupFire.from_row(ROW, 7)
	assert_eq(fire.times(["bow", "stern", "hold"]), PackedFloat64Array(), "one it does not time leaves the rule's order")
	var plan: BreakupPlan = BreakupPlan.for_sections([Vector3.ZERO, Vector3(0, 0, 50)], ["reactor", "engine"], 0, [0, 0], {}, 7)
	assert_eq(plan.order, PackedInt32Array([0, 1]))
	plan.retime(fire.times(["bow", "stern"]))
	assert_eq(plan.order, PackedInt32Array([1, 0]))
	assert_eq(plan.release_s, PackedFloat64Array([6.0, 2.0]))
	assert_eq(plan.span_s(), 6.0)


func test_the_same_seed_burns_the_same_flames_in_their_box_and_time() -> void:
	var whole: Array[Dictionary] = BreakupFire.from_row(ROW, 7).flames_due(10.0)
	var fire: BreakupFire = BreakupFire.from_row(ROW, 7)
	var stepped: Array[Dictionary] = []
	assert_eq(fire.flames_due(0.4), [] as Array[Dictionary])
	for i: int in 600:
		stepped.append_array(fire.flames_due(i / 60.0))
	assert_eq(stepped, whole, "however the time is cut")
	assert_between(whole.size(), 7, 15, "about one every fifth of a second for two seconds")
	for flame: Dictionary in whole:
		assert_true(AABB(Vector3(-1, -2, 10), Vector3(2, 4, 20)).has_point(flame["at"]))
		assert_between(float(flame["radius_m"]), 5.0, 9.0)
	assert_ne(BreakupFire.from_row(ROW, 8).flames_due(10.0), whole, "another ship burns otherwise")


func test_each_spray_is_thrown_once_and_the_lights_fail() -> void:
	var fire: BreakupFire = BreakupFire.from_row(ROW, 7)
	assert_eq(fire.sprays_due(1.5), [{"at": Vector3.ZERO, "way": Vector3.RIGHT}] as Array[Dictionary], "in the order of their times")
	assert_false(fire.finished(2.9))
	assert_eq(fire.sprays_due(9.0).size(), 1)
	assert_eq(fire.sprays_due(9.0).size(), 0)
	assert_true(fire.finished(2.9))
	assert_eq([fire.lights_level(0.5), fire.lights_level(2.0), fire.lights_level(5.0)], [1.0, 0.5, 0.0])


func test_only_earthforce_one_burns_and_her_row_names_her_own_sections() -> void:
	var rows: Dictionary = CapitalData.table("breakup").get("burns", {})
	assert_eq(rows.keys(), ["ea_earthforce_one"], "for special deaths only")
	assert_null(BreakupFire.of(&"ea_omega", 1))
	var fire: BreakupFire = BreakupFire.of(&"ea_earthforce_one", 1)
	assert_ne(fire.flame, Color.WHITE)
	var sections: Dictionary = rows["ea_earthforce_one"]["sections"]
	assert_eq(sections.size(), 11)
	var saucer: float = sections["saucer"]["goes_s"]
	for section: String in sections:
		var row: Dictionary = sections[section]
		assert_lt(float(row["opens_s"]), float(row["goes_s"]), section)
		assert_true(float(row["goes_s"]) <= saucer, "the saucer goes last: %s" % section)
