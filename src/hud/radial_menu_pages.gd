class_name RadialMenuPages
extends RefCounted
## What the pages of every menu on a `RadialMenu` have in common, pure: the ring, and select, back and close on it. `CommsMenu` and
## `TargetMenu` add what their entries open and mean.

var radial: RadialMenu = RadialMenu.new()


func is_open() -> bool:
	return radial.is_open()


## A: the entry that the pilot confirmed, the menu closed on it; {} when it opened another page, or there is none.
func select() -> Dictionary:
	return {}


## B: one page back, or out of the menu from the first. Returns whether it is still open.
func back() -> bool:
	return radial.back()


func close(reason: StringName = &"close") -> void:
	radial.close(reason)
