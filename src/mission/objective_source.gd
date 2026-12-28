class_name ObjectiveSource
extends RefCounted
## The one place that the target menu, the HUD's list and the pause menu read the objectives from, whoever has them: a running mission
## (`MissionRunner`) or free flight's events (`FreeFlightObjectives`) fills it (`GameServices.objectives`).

var _snapshot: Callable = Callable()
var _targets: Callable = Callable()


## `p_snapshot` returns every objective as `ObjectiveBook.snapshot` does; `p_targets` the active ones that a ship or a place stands for:
## `{text, label, target_id (0 for a bare place), point (UniversePos or null), position (World-local), near}`.
func fill(p_snapshot: Callable, p_targets: Callable) -> void:
	_snapshot = p_snapshot
	_targets = p_targets


## Whoever filled it with `p_snapshot` is gone.
func leave(p_snapshot: Callable) -> void:
	if _snapshot == p_snapshot:
		fill(Callable(), Callable())


func snapshot() -> Array[Dictionary]:
	return _snapshot.call() if _snapshot.is_valid() else ([] as Array[Dictionary])


func active() -> Array[Dictionary]:
	return snapshot().filter(func(objective: Dictionary) -> bool: return objective["state"] == ObjectiveBook.ACTIVE)


func targets() -> Array[Dictionary]:
	return _targets.call() if _targets.is_valid() else ([] as Array[Dictionary])
