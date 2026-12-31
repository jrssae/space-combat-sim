class_name MenuViewLoader
extends RefCounted
## Gets one `MenuView` ready while the menu runs on: its files are read by the engine's loading threads, then it is built a few
## steps a frame, so that no frame waits for all of it. `MenuViews` starts one some time before a change, and takes the view when it is done.

enum Progress { WORKING, DONE, FAILED }

## A frame starts no further step once this much of it has gone into the building, ms.
const FRAME_MS: float = 5.0

var id: StringName = &""
## The view, unbuilt at first; whoever made this loader puts it in the scene before the first `build` and owns it.
var view: MenuView = null

var _asked: PackedStringArray = []
var _held: Array[Resource] = []  # what was read stays until the view is built from it
var _steps: Array[Callable] = []
var _begun: bool = false


func _init(p_id: StringName, p_view: MenuView) -> void:
	id = p_id
	view = p_view
	for path: String in view.files():
		if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
			_asked.append(path)


## Whether every file has been read.
func files_read() -> bool:
	for k: int in range(_asked.size() - 1, -1, -1):
		if ResourceLoader.load_threaded_get_status(_asked[k]) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_held.append(ResourceLoader.load_threaded_get(_asked[k]))
			_asked.remove_at(k)
	return _asked.is_empty()


## A frame's share of the building, once the files are read; it may take `budget_ms`, and the last step begun within that.
func build(budget_ms: float = FRAME_MS) -> Progress:
	if not files_read():
		return Progress.WORKING
	var from_us: int = Time.get_ticks_usec()  # the pace of a load, never gameplay time
	var progress: Progress = _step()
	while progress == Progress.WORKING and (Time.get_ticks_usec() - from_us) / 1000.0 < budget_ms:
		progress = _step()
	return progress


func _step() -> Progress:
	if not _begun:
		_begun = true
		_steps = view.build_steps()
	if not _steps.is_empty() and not bool((_steps.pop_front() as Callable).call()):
		return Progress.FAILED
	return Progress.WORKING if not _steps.is_empty() else Progress.DONE


## Builds all of it now, waiting for the files; false when it cannot be built.
func finish() -> bool:
	wait_for_files()
	return build(INF) == Progress.DONE


## Takes back every file asked for: one never fetched would stay in the engine's list.
func wait_for_files() -> void:
	for path: String in _asked:
		_held.append(ResourceLoader.load_threaded_get(path))
	_asked.clear()
