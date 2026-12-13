class_name AppIdentity
extends RefCounted
## The name the player sees (M9-T30, Q14): the window title on every OS. `application/config/name` stays `space-combat-sim`
## because it also names the `user://` folder, which must not move; the title is set here, once, where the game starts.

const DISPLAY_NAME: String = "B5 Space Combat Sim"


## Gives `window` the display name as its title.
static func apply(window: Window) -> void:
	window.title = DISPLAY_NAME
