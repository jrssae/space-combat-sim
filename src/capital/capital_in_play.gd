class_name CapitalInPlay
extends RefCounted
## Keeps capitals on their way out in play (`CapitalBrains.in_play`). However far from the player, such a ship is a real body until it has
## left or stays: parked in the low-attention tier its body stands where it was parked while its row flies on, so its point would open
## there and nothing would ever cross the mouth.

var _before: Dictionary = {}  # ship -> whether it was kept out of the tier before


## `ship` is a real body from now on. False when it was kept so already.
func keep(ship: CapitalShip) -> bool:
	if _before.has(ship):
		return false
	_before[ship] = ship.tier_exempt
	FleetWings.stay_real(ship)
	return true


## `ship` may be parked again, as before `keep`.
func let_park(ship: CapitalShip) -> void:
	if _before.has(ship) and is_instance_valid(ship):
		ship.tier_exempt = _before[ship]
	_before.erase(ship)


## A ship freed meanwhile.
func forget(ship: Variant) -> void:
	_before.erase(ship)
