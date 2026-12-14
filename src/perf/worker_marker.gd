class_name WorkerMarker
extends RefCounted
## A bookmark in one of the engine's two queues of work for its threads: the shaders the picture waits for (`SHADERS`), and the
## faster variants of them that it compiles in the background (`VARIANTS`). Each queue runs in order, so once the bookmark is
## reached everything that was waiting before it has started. The engine gives no other way to ask; the task itself does nothing.

enum Queue { SHADERS, VARIANTS }

var _task: int = -1


func _init(queue: Queue) -> void:
	# An engine method, so no script runs off the main thread.
	_task = WorkerThreadPool.add_task(Callable(Time, &"get_ticks_msec"), queue == Queue.SHADERS, "queue marker")


## Whether the queue has got this far. Asked from the main thread.
func passed() -> bool:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)  # gives the finished task back
		_task = -1
	return _task < 0
