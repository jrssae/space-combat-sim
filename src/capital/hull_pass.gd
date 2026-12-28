class_name HullPass
extends RefCounted
## The craft told to follow a ship into its jump point, which pass through its hull (a collision exception each) until they are
## through, stay behind or are called off. One craft is given one exception and loses that one only: a dock keeps its own beside it.

var _hull: CapitalBody = null
var _passing: Array[Ship] = []


func _init(hull: CapitalBody) -> void:
	_hull = hull


func let_through(craft: Ship) -> void:
	if not _passing.has(craft):
		_passing.append(craft)
		craft.add_collision_exception_with(_hull)


## `craft` meets the hull again; nothing for one that was not let through.
func end(craft: Ship) -> void:
	if not _passing.has(craft):
		return
	_passing.erase(craft)
	if is_instance_valid(_hull):
		craft.remove_collision_exception_with(_hull)


func end_all() -> void:
	for craft: Ship in _passing.duplicate():
		if is_instance_valid(craft):
			end(craft)
	_passing.clear()


## Takes every collision exception off `craft` (back in its pool, it owes nobody a free way), or only those `which` says (`func(body)`).
static func clear(craft: Ship, which: Callable = Callable()) -> void:
	for body: PhysicsBody3D in craft.get_collision_exceptions():
		if which.is_null() or bool(which.call(body)):
			craft.remove_collision_exception_with(body)
			body.remove_collision_exception_with(craft)
