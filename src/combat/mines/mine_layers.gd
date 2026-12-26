class_name MineLayers
extends Node
## The capitals that lay mines in battle (M10-T15, Q20): the G'Quan's energy mines and the Vorchan's guided ones, all dropped astern.
## A ship's `mine` mounts (its hardpoints' `weapons[]` of kind `mine`, whose weapon id names the kind in `loadouts.json`) become
## layers of the battle's `MineField`; the core decides when and what each lays (`mine_layers.rs`: a hostile the ship perceives
## in range, a cycle, a cap of mines in play); a mine leaves the ship slowly and lies there. This node only joins a ship's
## mounts to the rows and pushes whether each still works (a lost section, a hulk, a wreck). A child of `World`, made when the
## first ship with a mine mount joins.

## A mine left `ship_id` at `at` (World); `weapon` is the mount's.
signal dropped(at: Vector3, weapon: String, ship_id: int)

const NODE_NAME: StringName = &"MineLayers"

## What `standing` holds of a ship's mines in play: live, not live yet, made safe; then the most it may have, and 1 while it lays
## them safe.
enum Standing { LIVE = 0, ARMING = 1, SAFE = 2, MOST = 3, LAYS_SAFE = 4 }

const NONE_LAID: PackedInt64Array = [0, 0, 0, 0, 0]

var _field: MineField = null
var _ships: Array[CapitalShip] = []
var _layers: Dictionary = {}  # ship -> Array[Dictionary]: {"index": the rows' layer, "name": the mount's}
var _links: Dictionary = {}


## Every `mine` mount of `hardpoints` for hull `type_id`: `{name, weapon, kind (an index of `MineKinds`), section, position,
## forward, blast_scale (the hull's own mine damage over the kind's)}` in the file's order. A mount whose weapon is not a laid
## kind is left out with a warning.
static func of_hardpoints(hardpoints: Dictionary, type_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var weapons: Variant = hardpoints.get("weapons", [])
	if not (weapons is Array):
		return out
	for raw: Variant in weapons:
		var entry: Dictionary = raw if raw is Dictionary else {}
		if str(entry.get("kind", "")) != "mine":
			continue
		var weapon: String = str(entry.get("weapon", ""))
		if weapon.is_empty():
			continue  # a mount no weapon is assigned to yet (a framework hull's)
		var kind: int = MineKinds.index_of(StringName(CapitalData.weapon_kind(weapon)))
		if kind <= MineKinds.PROX or MineKinds.laying(kind).is_empty():
			push_warning("MineLayers: %s's mount %s names %s, which is not a mine laid in battle" % [type_id, entry.get("name", ""), weapon])
			continue
		out.append({"name": str(entry.get("name", "")), "weapon": weapon, "kind": kind, "section": str(entry.get("section", "")),
				"position": _vec3(entry.get("position"), Vector3.ZERO), "forward": _vec3(entry.get("forward"), Vector3.FORWARD),
				"blast_scale": CapitalData.weapon_damage_ratio(String(type_id), weapon)})
	return out


## Joins `ship`'s mine mounts to its world's battle field; nothing for a hull without any.
static func join_ship(ship: CapitalShip, world: WorldFrame) -> void:
	if ship == null or world == null:
		return
	var mounts: Array[Dictionary] = of_hardpoints(ship.hardpoints(), ship.type_id)
	if mounts.is_empty():
		return
	var layers: MineLayers = world.get_node_or_null(NodePath(NODE_NAME)) as MineLayers
	if layers == null:
		layers = MineLayers.new()
		layers.name = NODE_NAME
		world.add_child(layers)
	layers._join(ship, mounts, world)


static func of(world: Node) -> MineLayers:
	return world.get_node_or_null(NodePath(NODE_NAME)) as MineLayers if world != null and is_instance_valid(world) else null


## Takes `ship`'s mounts out of the rows (it left the tree).
func leave(ship: CapitalShip) -> void:
	if not _ships.has(ship):
		return
	_ships.erase(ship)
	if _field != null and is_instance_valid(_field) and _field.rows != null:
		_field.rows.remove_owner(ship.get_instance_id())
	_layers.erase(ship)
	for link: Array in _links.get(ship, []):
		if (link[0] as Signal).is_connected(link[1]):
			(link[0] as Signal).disconnect(link[1])
	_links.erase(ship)


## Pushes whether each of `ship`'s mine mounts works: its hull, its section and its mount alive, the ship not in shock.
func refresh(ship: CapitalShip) -> void:
	if not is_instance_valid(ship) or not _layers.has(ship) or _field == null or _field.rows == null:
		return
	var alive: bool = not ship.damageable.hull.destroyed and not ship.in_shock and not VortexCover.hides(ship)
	for layer: Dictionary in _layers[ship]:
		_field.rows.set_layer_works(int(layer["index"]), alive and ship.mount_works(str(layer["name"])))


## The pilot of `ship` holds the trigger in weapon mode `mode` (`FlownWeapons.Mode`, 0: lets go).
func pull_trigger(ship: CapitalShip, mode: int) -> void:
	if _layers.has(ship) and _field != null and is_instance_valid(_field) and _field.rows != null:
		_field.rows.pull_trigger(ship.get_instance_id(), mode)


## How ready each working layer of `ship` is, 0 to 1.
func readiness(ship: CapitalShip) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if _field == null or not is_instance_valid(_field) or _field.rows == null:
		return out
	for layer: Dictionary in _layers.get(ship, []):
		if ship.mount_works(str(layer["name"])):
			out.append(FlownWeapons.share_ready(float(_field.rows.layer_ready_at(int(layer["index"]))), float(layer["cycle_s"])))
	return out


## Whether hull `ship` has mounts that lay mines.
static func lays(ship: CapitalShip) -> bool:
	return ship != null and not of_hardpoints(ship.hardpoints(), ship.type_id).is_empty()


## `ship`'s mines (`Standing`), `NONE_LAID` for a hull that lays none.
static func standing(ship: CapitalShip) -> PackedInt64Array:
	var rows: Object = _rows_of(ship)
	return rows.standing(ship.get_instance_id()) if rows != null else NONE_LAID


## Every mine `ship` laid, however far off, is safe (no trigger, no homing, no fuse) or live again, and those it lays from now on.
## A touch, a shot or another blast still sets a safe one off.
static func make_safe(ship: CapitalShip, safe: bool) -> void:
	var rows: Object = _rows_of(ship)
	if rows != null:
		rows.make_safe(ship.get_instance_id(), safe)


## `ship` lays live mines again; those in play stay as they are.
static func forget_safe(ship: CapitalShip) -> void:
	var rows: Object = _rows_of(ship)
	if rows != null:
		rows.forget_safe(ship.get_instance_id())


## How many layers the battle's rows hold.
func layer_count() -> int:
	return int(_field.rows.layer_count()) if _field != null and _field.rows != null else 0


# The rows `ship` lays its mines into, null for a hull that lays none.
static func _rows_of(ship: CapitalShip) -> Object:
	var layers: MineLayers = of(ship.get_parent()) if ship != null and ship.is_inside_tree() else null
	return layers._field.rows if layers != null and layers._layers.has(ship) and is_instance_valid(layers._field) else null


func _join(ship: CapitalShip, mounts: Array[Dictionary], world: WorldFrame) -> void:
	if _field == null or not is_instance_valid(_field):
		_field = MineField.battle(world)
		if not _field.dropped.is_connected(_on_dropped):
			_field.dropped.connect(_on_dropped)
	if _field.rows == null:
		return
	if _ships.has(ship):
		leave(ship)
	var made: Array[Dictionary] = []
	for m: Dictionary in mounts:
		var index: int = _field.add_layer(ship.get_instance_id(), m["position"], m["forward"], int(m["kind"]), MineKinds.laying(int(m["kind"])))
		if index >= 0:
			_field.rows.set_layer_blast_scale(index, float(m["blast_scale"]))
			if ship.pilot != null:
				_field.rows.set_layer_trigger(index, FlownWeapons.Mode.MINES)
			made.append({"index": index, "name": m["name"], "weapon": m["weapon"], "kind": m["kind"],
					"cycle_s": float(MineKinds.laying(int(m["kind"]))[2])})
	if made.is_empty():
		return
	_ships.append(ship)
	_layers[ship] = made
	var changed: Callable = refresh.bind(ship)
	var links: Array = [[ship.mount_lost, changed.unbind(1)], [ship.section_changed, changed.unbind(2)],
			[ship.ship_disabled, changed], [ship.damageable.restored, changed], [ship.damageable.destroyed, changed.unbind(1)]]
	for link: Array in links:
		(link[0] as Signal).connect(link[1])
	_links[ship] = links
	refresh(ship)


func _on_dropped(at: Vector3, kind: int, owner_id: int) -> void:
	var ship: CapitalShip = CapitalShip.of_body(owner_id)
	for layer: Dictionary in _layers.get(ship, []):
		if int(layer["kind"]) == kind:
			dropped.emit(at, layer["weapon"], owner_id)
			return


static func _vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if raw is Array and (raw as Array).size() == 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return fallback
