class_name CapitalTubes
extends RefCounted
## The launch tubes of every capital's missile and torpedo launchers and the rounds their ships carry, on `CapitalGuns`' rows
## (`one_by_one.rs`). Each tube reloads by itself from the moment it fired, from the one stock its ship has for that weapon. The hull's
## loadout says how many tubes a launcher has and how many rounds a tube the ship brings (`tubes`); nothing fills the stock again but a
## new ship. A lost launcher takes its tubes with it, not the rounds.

var _guns: CapitalGuns = null
var _stocks: Dictionary[CapitalShip, PackedStringArray] = {}  # a ship's weapons with a stock, in the rows' order


func _init(guns: CapitalGuns) -> void:
	_guns = guns


## The launcher on row `index` of `ship` (its `CapitalGunMounts` entry `m`) gets its tubes, and its ship their rounds.
func add(rows: Object, index: int, ship: CapitalShip, m: Dictionary) -> void:
	if int(m.get("tubes", 0)) <= 0:
		return
	var weapons: PackedStringArray = _stocks.get(ship, PackedStringArray())
	if not weapons.has(m["weapon"]):
		weapons.append(m["weapon"])
		_stocks[ship] = weapons
	rows.set_mount_tubes(index, int(m["tubes"]), weapons.find(m["weapon"]), int(m["tubes"]) * int(m["rounds_a_tube"]))
	var mouths: PackedVector3Array = m["tube_mouths"]
	if not mouths.is_empty():
		rows.set_mount_tube_mouths(index, mouths)


func leave(ship: CapitalShip) -> void:
	_stocks.erase(ship)


## `ship`'s tubes that still stand: how many are loaded, how many there are, and the rounds the ship has left for them, those in the tubes
## counted. All zero for a ship without.
func of(ship: CapitalShip) -> Vector3i:
	var out := Vector3i.ZERO
	var rows: Object = _guns.native()
	if rows == null or not _stocks.has(ship):
		return out
	var left: PackedInt32Array = rows.rounds_left(ship.get_instance_id())
	for slot: int in left.size():
		var loaded: int = 0
		for k: int in _launchers(ship):
			var m: Dictionary = _guns.mount_entry(k)
			if m["weapon"] == _stocks[ship][slot] and ship.mount_works(str(m["name"])):
				var tubes: PackedInt64Array = rows.mount_tubes(k, SimClock.now())
				loaded += tubes[0]
				out.y += tubes[1]
		out.x += mini(loaded, left[slot])
		out.z += left[slot]
	return out


## Whether `ship` has launchers with tubes.
func has(ship: CapitalShip) -> bool:
	return _stocks.has(ship)


## The weapon the numbers of `rounds` give at place `slot` for `ship`.
func weapon_of(ship: CapitalShip, slot: int) -> String:
	return _stocks[ship][slot]


## The names of `ship`'s launchers that have no round left.
func dry(ship: CapitalShip) -> PackedStringArray:
	var out := PackedStringArray()
	for k: int in _launchers(ship) if _stocks.has(ship) else PackedInt32Array():
		if _guns.native().is_dry(k):
			out.append(str(_guns.mount_entry(k)["name"]))
	return out


## The rounds `ship` has left for each of its weapons, to `put` back when its mounts join again; empty for one that never joined.
func rounds(ship: CapitalShip) -> PackedInt32Array:
	return _guns.native().rounds_left(ship.get_instance_id()) if _stocks.has(ship) else PackedInt32Array()


func put(ship: CapitalShip, left: PackedInt32Array) -> void:
	if not left.is_empty():
		_guns.native().set_rounds_left(ship.get_instance_id(), left)


## `ship` is a new one: every tube loaded and its whole stock aboard.
func refill(ship: CapitalShip) -> void:
	if _stocks.has(ship):
		_guns.native().refill_magazines(ship.get_instance_id())
		_tell_brain(ship)


## The rounds that show in `ship`'s tubes are those it has loaded: a tube with no round left to load stays empty.
func draw(ship: CapitalShip) -> void:
	var drawn: CapitalTubeRounds = CapitalTubeRounds.of(ship)
	if drawn == null or not _stocks.has(ship):
		return
	var left: PackedInt32Array = rounds(ship)
	var launchers: PackedInt32Array = _launchers(ship)
	for n: int in launchers.size():
		var m: Dictionary = _guns.mount_entry(launchers[n])
		# The last rounds of the ship are shared out among its launchers, the first of them one more when it comes out uneven.
		var share: int = ceili(float(left[_stocks[ship].find(m["weapon"])] - n) / launchers.size())
		drawn.show_loaded(str(m["name"]), _guns.native().tubes_loaded(launchers[n], SimClock.now(), maxi(share, 0)))


## After the rows' step: the brains of the ships that fired their last round learn it.
func take(rows: Object) -> void:
	for id: int in rows.take_ran_dry():
		_tell_brain(instance_from_id(id) as CapitalShip)


func _tell_brain(ship: CapitalShip) -> void:
	var brains: CapitalBrains = CapitalBrains.of(_guns.get_parent())
	if brains != null and ship != null:
		brains.refresh(ship)


func _launchers(ship: CapitalShip) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k: int in _guns.mounts_of(ship):
		if int(_guns.mount_entry(k).get("tubes", 0)) > 0:
			out.append(k)
	return out
