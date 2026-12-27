class_name PoolHolder
extends RefCounted
## Somebody with craft aboard, for the ship pool (`ShipPool.hold_for`): a carrier's hangar without the carrier.

var aboard: Dictionary[StringName, int] = {}


func _init(p_aboard: Dictionary[StringName, int] = {}) -> void:
	aboard = p_aboard


func craft_held() -> Dictionary[StringName, int]:
	return aboard
