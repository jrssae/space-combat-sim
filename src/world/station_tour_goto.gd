class_name StationTourGoto
extends RefCounted
## The console's `station goto`: puts the player at a tour point, or, while a launch still carries the player with the drum,
## skips the launch and places the player once it lets go.

## The tour point a goto during a launch waits to place the player at ("" when none waits).
var pending: String = ""
var _services: GameServices = null
var _place: Callable


## Puts the player at tour point `point_name` through `place` (the station's), at rest against the station.
func go(point_name: String, services: GameServices, hardpoints: StationHardpoints, place: Callable) -> ConsoleResult:
	var point: Dictionary = hardpoints.tour(point_name)
	if point.is_empty():
		var names := PackedStringArray()
		for entry: Dictionary in hardpoints.tour_points:
			names.append(String(entry["name"]))
		return ConsoleResult.failure("station goto <%s>" % "|".join(names))
	if services == null or not services.player_alive:
		return ConsoleResult.failure("station goto: no player to move")
	# A launch in progress still carries the player with the drum: end it first, then place the player once it lets go.
	if services.launches != null and services.launches.locks_controls():
		services.launches.skip()
		pending = point_name  # the last goto asked wins
		_services = services
		_place = place
		if not services.launches.player_released.is_connected(_place_after_launch):
			services.launches.player_released.connect(_place_after_launch)
			services.player_died.connect(_forget)
		return ConsoleResult.line("launch skipped; at tour point %s once the player is away" % point_name)
	place.call(point_name)
	return ConsoleResult.line("at tour point %s" % point_name)


# The launch let the player go: on to the tour point asked for during it.
func _place_after_launch() -> void:
	var point_name: String = pending
	_forget()
	_place.call(point_name)


# A goto waiting on a launch is dropped once it is done, or when the player dies first, so no later launch carries it out.
func _forget() -> void:
	pending = ""
	if _services.launches.player_released.is_connected(_place_after_launch):
		_services.launches.player_released.disconnect(_place_after_launch)
	if _services.player_died.is_connected(_forget):
		_services.player_died.disconnect(_forget)
