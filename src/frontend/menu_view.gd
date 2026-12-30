class_name MenuView
extends Node3D
## One of the views behind the main menu (`MenuViews`): a place built from the game's own assets and the camera's way through it.
## Each kind says how it is built, where the camera is and how it lights itself.

## Where the generated assets are read from (tests point it elsewhere).
var asset_root: String = ShipSpec.ASSET_ROOT
## The sky's environment, whose light the view may take over; null leaves the light alone.
var environment: SpaceEnvironment = null

var _elapsed_s: float = 0.0


## Builds the view; false (and nothing built) when an asset it needs is missing or not imported.
func load_view() -> bool:
	return false


## Gives back what the view took of the scene's light. `MenuViews` calls it before it drops the view.
func release() -> void:
	pass


func is_loaded() -> bool:
	return false


## The camera's upright field of view here, degrees.
func fov_deg() -> float:
	return 75.0


## How dark the picture is shaded behind the menu's column, 0 to 1: for a view with bright things in it.
func shade() -> float:
	return 0.0


## One time through the camera's way, s.
func period() -> float:
	return 0.0


func time_s() -> float:
	return _elapsed_s


## Puts the camera `value` seconds into its way.
func set_time(value: float) -> void:
	_elapsed_s = maxf(value, 0.0)


## The camera's pose after `delta` more seconds.
func advance(delta: float) -> Transform3D:
	_elapsed_s += delta
	return camera_pose()


func camera_pose() -> Transform3D:
	return Transform3D.IDENTITY


## Goes up by one at each cut of the camera's way; always 0 for a loop without one.
func shot() -> int:
	return 0


## The part of the way the camera is on, for the console.
func leg_name() -> String:
	return ""


## What the console adds about this view.
func fighters() -> Array[MeshInstance3D]:
	return []


func emitters() -> Array[LightEmitter]:
	return []
