class_name FighterGrowth
extends RefCounted
## A ship that grows its lost fighters again (the battlecrab): one every `regrow_s` (`carrier_launch`; 0, every other ship: none) while
## it has fewer than it was given. The first is there that long after the loss, each further one as long after the one before, by the
## game's clock, so also while the ship is parked or gone. It grows nothing once the section its fighters leave by is lost, nor dead.
##
## A new one is one more aboard. It goes out with the next wave; when every wave is out already it follows them, into the
## one with the fewest. A carrier that flies by orders (the player's) launches it on an order as it does the others.

## How many it has when none is missing, and of which type.
var full: int = 0
var type: StringName = &""
## Those grown so far (a readout).
var grown: int = 0

var _hangar: CapitalHangar = null
var _since_s: float = -1.0  # when the next one began, sim time; below 0 with none missing
var _to_send: int = 0  # grown and still aboard


func _init(hangar: CapitalHangar) -> void:
	_hangar = hangar


## The ship was given its fighters anew: `count` at most, all its loadout has by default.
func stocked(count: int = -1) -> void:
	type = FleetData.fighter_of(_hangar.ship.type_id)
	var most: int = HangarRules.carried(_hangar.ship.type_id)
	full = most if count < 0 else mini(count, most)
	_since_s = -1.0
	_to_send = 0


## Whether one is on its way: the hangar stays awake for it.
func is_growing() -> bool:
	return _since_s >= 0.0


## Seconds until the next one is there; -1 with none on its way.
func next_in_s() -> float:
	return maxf(_since_s + float(_hangar.options["regrow_s"]) - SimClock.now(), 0.0) if is_growing() else -1.0


## Several times a second: what has grown since.
func step() -> void:
	var every_s: float = _hangar.options["regrow_s"]
	if every_s <= 0.0:
		return
	var missing: int = _missing()
	if missing <= 0:
		_since_s = -1.0
	elif not is_growing():
		_since_s = SimClock.now()
	while missing > 0 and SimClock.now() - _since_s >= every_s:
		_since_s = _since_s + every_s if missing > 1 else -1.0
		missing -= 1
		_add()
	_send()


## How many of its full number are gone, whatever room its bays have now.
func lost_count() -> int:
	return maxi(full - _own(), 0)


## A new one comes aboard from outside (a repair at a station). Whether there was one missing and room for it.
func replace_one() -> bool:
	if _missing() <= 0:
		return false
	_add()
	return true


# How many it could have more: up to its number, and to what the ways out that stand have room for.
func _missing() -> int:
	if not _hangar.has_power() or JumpCapability.is_destroyed(_hangar.ship):
		return 0
	return mini(full, roundi(BayLoss.room(_hangar.cradles, type))) - _own()


# Aboard and out.
func _own() -> int:
	var own: int = int(_hangar.count_aboard().get(type, 0))
	for entry: Dictionary in _hangar.craft_out():
		own += 1 if entry["type"] == type else 0
	return own


func _add() -> void:
	_hangar.stock[type] = int(_hangar.stock.get(type, 0)) + 1
	_join_wing()
	grown += 1
	_to_send += 1
	_hangar.prepare_pool()  # one that its ship left behind still flies


# The new one is of the wing that misses the most.
func _join_wing() -> void:
	var sizes: Array = _hangar.options["wings"]
	var short: CarrierWing = _hangar.wings.list[0]
	for w: CarrierWing in _hangar.wings.list:
		if int(sizes[w.index]) - w.strength > int(sizes[short.index]) - short.strength:
			short = w
	short.strength += 1
	short.lost = maxi(short.lost - 1, 0)


# With every wave out and an enemy near, those grown since follow them.
func _send() -> void:
	_to_send = mini(_to_send, _hangar.fighters_aboard())
	if _to_send <= 0 or not _hangar.auto or _hangar.jumping or _hangar.recalling or _hangar.launch_held or _hangar.next_wing() >= 0 \
			or _hangar.threat_fighters + _hangar.threat_warships <= 0:
		return
	var short: CarrierWing = _hangar.wings.list[0]
	for w: CarrierWing in _hangar.wings.list:
		if _hangar.wings.left_of(w) < _hangar.wings.left_of(short):
			short = w
	var sent: int = _hangar.launch_fighters(short.index, _to_send)
	_hangar.wing_fighters += sent
	_to_send -= sent
