extends GutTest
## The bookmark in the engine's work queues: reached only once everything that waited before it has started.

const WAIT_S: float = 10.0


func test_a_marker_passes_in_both_queues() -> void:
	for queue: WorkerMarker.Queue in [WorkerMarker.Queue.SHADERS, WorkerMarker.Queue.VARIANTS]:
		var marker := WorkerMarker.new(queue)
		assert_true(await wait_until(marker.passed, WAIT_S), WorkerMarker.Queue.keys()[queue])
		assert_true(marker.passed(), "asked again, it still has")


func test_it_waits_behind_the_work_queued_before_it() -> void:
	var tasks: Array[int] = []
	# More than the engine runs at once in this queue, so some of them wait.
	for i: int in OS.get_processor_count() * 2:
		tasks.append(WorkerThreadPool.add_task(Callable(OS, &"delay_msec").bind(20), false))
	var marker := WorkerMarker.new(WorkerMarker.Queue.VARIANTS)
	assert_false(marker.passed(), "the work before it still waits")
	assert_true(await wait_until(marker.passed, WAIT_S))
	assert_true(WorkerThreadPool.is_task_completed(tasks[0]), "the first of them is long done")
	for task: int in tasks:
		WorkerThreadPool.wait_for_task_completion(task)
