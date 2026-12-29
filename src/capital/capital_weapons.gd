class_name CapitalWeapons
extends Node
## What `CapitalGuns` and `CapitalBeams` share: which ships' mounts stand in their native rows, in the rows' order, and the orders that
## go to a whole ship. A ship's mounts leave together, and the rows and the lists here must drop the same ones.

var _rows: Object = null
var _ships: Array[CapitalShip] = []
# Per mount, in the rows' order: its ship and its entry (`CapitalGunMounts`, `BeamMounts`).
var _owners: Array[CapitalShip] = []
var _mounts: Array[Dictionary] = []
var _held: Dictionary = {}  # ship -> true: told to hold its fire
var _stunned: Dictionary = {}  # ship -> true: in shock (`stun`)
var _links: Dictionary = {}  # ship -> [[signal, callable], ...]: what tells it a ship's mounts changed


## The native rows, made on the first call; null without the core.
func native() -> Object:
	if _rows == null:
		var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
		if sim == null or sim.core == null:
			return null
		_rows = _make_rows(sim)
		if _rows != null:
			_rows.attach_core(sim.core)
			_rows.attach_store(DamageStore.store)
	return _rows


# The rows themselves, of the weapons' own class.
func _make_rows(_sim: SimCore) -> Object:
	return null


# `ship` joins the rows with its own bodies, its mounts still to come.
func _add_owner(ship: CapitalShip) -> void:
	_ships.append(ship)
	var bodies := PackedInt64Array([ship.get_instance_id()])
	for rotor: CapitalRotor in ship.rotors:
		bodies.append(rotor.get_instance_id())
	_rows.add_owner(ship.get_instance_id(), bodies)


# `ship`'s mounts are looked at again (`refresh`) whenever one is lost, a section falls, or it is disabled, made whole or destroyed.
func _watch(ship: CapitalShip) -> void:
	var changed: Callable = refresh.bind(ship)
	var links: Array = [[ship.mount_lost, changed.unbind(1)], [ship.section_changed, changed.unbind(2)],
			[ship.ship_disabled, changed], [ship.damageable.restored, changed], [ship.damageable.destroyed, changed.unbind(1)]]
	for link: Array in links:
		(link[0] as Signal).connect(link[1])
	_links[ship] = links


## Takes `ship`'s mounts out of the rows.
func leave(ship: CapitalShip) -> void:
	if not _ships.has(ship):
		return
	_ships.erase(ship)
	_rows.remove_owner(ship.get_instance_id())
	for k: int in range(_owners.size() - 1, -1, -1):
		if _owners[k] == ship:
			_owners.remove_at(k)
			_mounts.remove_at(k)
	for link: Array in _links.get(ship, []):
		if (link[0] as Signal).is_connected(link[1]):
			(link[0] as Signal).disconnect(link[1])
	_links.erase(ship)
	_held.erase(ship)
	_stunned.erase(ship)


## Pushes whether each of `ship`'s mounts works, and its rate of fire, to the rows: none does on a hulk, a wreck or a stunned ship, nor
## one that is lost or told to hold. One that left with a piece of the ship is not counted as the ship's either.
func refresh(ship: CapitalShip) -> void:
	if not is_instance_valid(ship) or not _ships.has(ship):
		return
	var rate: float = ship.damage.fire_rate()
	var alive: bool = not ship.damageable.hull.destroyed and not _stunned.has(ship) and not VortexCover.hides(ship)
	for k: int in _owners.size():
		if _owners[k] == ship:
			_rows.set_works(k, alive and not _holds(ship, k) and _stands(ship, k), rate)
			_rows.set_away(k, ship.damage.is_away_mount(str(_mounts[k]["name"])))


# Whether `ship`'s mount `index` is there and has power.
func _stands(ship: CapitalShip, index: int) -> bool:
	return ship.mount_works(str(_mounts[index]["name"]))


# Whether `ship`'s mount `index` was told to hold its fire.
func _holds(ship: CapitalShip, _index: int) -> bool:
	return _held.has(ship)


## `ship` holds its fire (`held`), or is free to fire again: an order for the AI and the missions.
func hold(ship: CapitalShip, held: bool) -> void:
	if held:
		_held[ship] = true
	else:
		_held.erase(ship)
	refresh(ship)


func is_held(ship: CapitalShip) -> bool:
	return _held.has(ship)


## `ship` is stunned (`on`) and fires nothing, a beam that is on stopped, or comes round again (`CapitalRecovery`'s shock): apart from
## `hold`, so the end of a shock frees no ship that was told to hold.
func stun(ship: CapitalShip, on: bool) -> void:
	if on:
		_stunned[ship] = true
	else:
		_stunned.erase(ship)
	refresh(ship)


## The target `ship`'s brain gives its weapons (null: they pick their own); of the guns, the anti-capital and dual ones.
func set_order(ship: CapitalShip, target: Node3D) -> void:
	if _rows != null and ship != null:
		_rows.set_order(ship.get_instance_id(), target.get_instance_id() if target != null else 0)


## What `ship`'s pilot orders its weapons that fire by themselves (`TurretOrders`): hold their fire, or leave their own targets for
## the one selected, and aim at the part picked there. All false: at will. Not its interceptors. A beam that is on stops at once.
func set_fire_order(ship: CapitalShip, cease: bool, on_target: bool, on_part: bool) -> void:
	if _rows != null:
		_rows.set_fire_order(ship.get_instance_id(), cease, on_target, on_part)


## `ship`'s weapons that fire by themselves (the interceptors too), counted in the rows, as the first `CapitalStatus.Count`s (a readout).
func standing(ship: CapitalShip) -> PackedInt64Array:
	return _rows.standing(ship.get_instance_id()) if _rows != null else PackedInt64Array()


## How long `ship`'s weapons held their fire for a friend in the line since it joined: `[ticks held, ticks with something to fire at, the
## longest hold in ticks]` over all its mounts (a readout).
func friend_waits(ship: CapitalShip) -> PackedInt64Array:
	return _rows.friend_waits(ship.get_instance_id()) if _rows != null and ship != null else PackedInt64Array([0, 0, 0])


## Where the shots of `ship`'s weapons on the trigger in weapon mode `mode` cross: how far ahead their lines close on, m, and how far they
## have closed from parallel, 0 to 1 (both 0: parallel, or none crosses).
func crossing(ship: CapitalShip, mode: int) -> Vector2:
	return _rows.trigger_crossing(ship.get_instance_id(), mode) if _rows != null else Vector2.ZERO


## The lines `ship`'s locked weapons fire down now for `target` (null: none, so parallel; a pilot's trigger: its own): each muzzle or lens
## and its way, World.
func crossing_lines(ship: CapitalShip, target: Node3D) -> PackedVector3Array:
	return _rows.crossing_lines(ship.get_instance_id(), target.get_instance_id() if target != null else 0) if _rows != null else PackedVector3Array()


## The capital ships with mounts here, in join order.
func ships() -> Array[CapitalShip]:
	return _ships


## `ship`'s mounts ready at once and looking for a target now (the console's test shot); how many it has.
func ready_now(ship: CapitalShip) -> int:
	return int(_rows.ready_now(ship.get_instance_id())) if _rows != null and ship != null else 0
