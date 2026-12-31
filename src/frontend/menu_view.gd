class_name MenuView
extends Node3D
## One of the views behind the main menu (`MenuViews`): a place built from the game's own assets and the camera's way through it.
## Each kind says how it is built, where the camera is and how it lights itself.

## Where the generated assets are read from (tests point it elsewhere).
var asset_root: String = ShipSpec.ASSET_ROOT
## The sky's environment, whose light the view may take over; null leaves the light alone.
var environment: SpaceEnvironment = null

var _elapsed_s: float = 0.0


## The resources the view is built from, to be read beforehand (`MenuViewLoader`): what is missing here is read while building.
func files() -> PackedStringArray:
	return []


## The files of all of a manifest surface's maps in the texture set in use, each once, for `files`.
static func maps_of(surface: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for key: String in MeshAssets.MAP_KEYS:
		var file: String = MeshAssets.map_file(surface, key)
		if not file.is_empty() and not out.has(file):
			out.append(file)
	return out


## The building in steps, each a `func() -> bool` for one frame of a running menu: false (and `release` cleans up) when an asset
## the view needs is missing or not imported. The last one takes over the scene's light, so the view before must be gone by then.
func build_steps() -> Array[Callable]:
	return [func() -> bool: return false]


## Gives back what the view took of the scene's light. `MenuViews` calls it before it drops the view.
func release() -> void:
	pass


func is_loaded() -> bool:
	return false


## The camera's upright field of view here, degrees.
func fov_deg() -> float:
	return 75.0


## One time through the camera's way, s; then the next view takes over.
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


## The part of the way the camera is on, for the console.
func leg_name() -> String:
	return ""


## What the console adds about this view.
func fighters() -> Array[MeshInstance3D]:
	return []


func emitters() -> Array[LightEmitter]:
	return []
