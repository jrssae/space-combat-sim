extends GutTest
## M9-T22: the pipeline tally behind the `pipelines` readout counts what compiled since it started, by source, and keeps the
## first frame apart from the worst. Pure: the counts are made up.


func _counts(surface: int, specialization: int = 0, canvas: int = 0) -> Dictionary:
	return {&"surface": surface, &"specialization": specialization, &"canvas": canvas, &"mesh": 0, &"draw": 0}


func test_counts_only_what_compiled_after_the_start() -> void:
	var tally := PipelineTally.new()
	tally.start(_counts(100, 20, 3))
	tally.sample(_counts(110, 22, 3), 40.0)
	tally.sample(_counts(112, 22, 4), 10.0)
	assert_eq(tally.compiled(&"surface"), 12)
	assert_eq(tally.compiled(&"specialization"), 2)
	assert_eq(tally.compiled(&"canvas"), 1)
	assert_eq(tally.total(), 15)
	assert_eq(tally.frames, 2)


func test_a_missing_source_counts_as_none() -> void:
	var tally := PipelineTally.new()
	tally.start({&"surface": 5})
	tally.sample({&"surface": 6}, 5.0)
	assert_eq(tally.total(), 1)
	assert_eq(tally.compiled(&"draw"), 0)


func test_the_first_frame_is_kept_apart_from_the_worst() -> void:
	var tally := PipelineTally.new()
	tally.start(_counts(0))
	tally.sample(_counts(0), 600.0)
	tally.sample(_counts(0), 12.0)
	tally.sample(_counts(0), 30.0)
	tally.sample(_counts(0), 8.0)
	assert_eq(tally.first_ms, 600.0)
	assert_eq(tally.worst_ms, 30.0)
	assert_eq(tally.worst_frame, 2, "frames after the first count from 1")
	assert_eq(tally.hitch_count, 0)
	assert_eq(tally.hitches_text(), "none")


func test_hitches_are_kept_longest_first_with_their_pipelines() -> void:
	var tally := PipelineTally.new()
	tally.start(_counts(0))
	tally.sample(_counts(0), 100.0)  # the first frame: never a hitch
	var surface: int = 0
	for ms: float in [60.0, 10.0, 90.0, 55.0, 70.0, 80.0, 51.0]:
		surface += 2
		tally.sample(_counts(surface), ms)
	assert_eq(tally.hitch_count, 6)
	assert_eq(tally.hitches_text(), "3:90ms:+2 6:80ms:+2 5:70ms:+2 1:60ms:+2 4:55ms:+2",
			"the five longest, each with the pipelines compiled in it")


func test_start_forgets_the_last_count() -> void:
	var tally := PipelineTally.new()
	tally.start(_counts(0))
	tally.sample(_counts(0), 10.0)
	tally.sample(_counts(50), 300.0)
	tally.start(_counts(50))
	assert_eq(tally.total(), 0)
	assert_eq(tally.frames, 0)
	assert_eq(tally.worst_ms, 0.0)
	assert_eq(tally.hitch_count, 0)
	assert_eq(tally.hitches_text(), "none")


func test_reads_every_source_from_the_monitors() -> void:
	var counts: Dictionary = PipelineTally.read_monitors()
	for source: StringName in PipelineTally.SOURCES:
		assert_true(counts.has(source), String(source))
