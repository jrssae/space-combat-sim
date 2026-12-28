class_name Mooring
extends Node
## What makes a hull of the capital framework a station: one whose loadout says `moored`. It is built, hit, shot from and lit as any
## `CapitalShip`, but it is tied to the World's anchor (as Babylon 5), so nothing pushes it, and has no helm, brain or drive. The core
## and the player's sensors take it for a station.
##
## - **Its guns** are the capital mounts it carries. Its people never fire first: they share the weapons-free latch of Babylon 5's
##   defense grid (`ScsSimCore.set_post`), so a side is a target from the first hit it lands on the station or on a friend in reach.
## - **Its berths** (`berths` in the loadout) are blocks of space no shot of its own crosses while a ship lies there or comes in to dock;
##   an empty one is free to fire through.
## - **On the radar** one longer than `HULL_SHOWN_M` is its hull, and as far off as its nearest skin, as Babylon 5 is (`radar_hull`).
## - **Its turning sections** (`CapitalRotor`) turn as a ship's do; it has no flight step, so it turns them itself.
##
## Console: the `capital` command and provider count it among the capitals.

const NODE_NAME: String = "Mooring"
## Every moored hull in play.
const GROUP: StringName = &"moored_hulls"

## A station longer than this shows its hull on the radar, m; a smaller one would be no more than a dot there.
const HULL_SHOWN_M: float = 500.0

var ship: CapitalShip = null
## Its berths as the core's rows take them (`keep_clear.rs`): 12 numbers a block.
var berths := PackedFloat64Array()
## How far its longest gun reaches, m.
var reach_m: float = 0.0
## Its hull for the player's radar, then each turning section (`radar_places`); null for a small one.
var radar_hull: Object = null


## Ties `p_ship` down when its loadout says so; null for every other hull.
static func add_to(p_ship: CapitalShip) -> Mooring:
	var entry: Dictionary = CapitalData.hull_entry(String(p_ship.type_id))
	if not bool(entry.get("moored", false)):
		return null
	var made := Mooring.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made.berths = packed_berths(entry.get("berths", []))
	made.reach_m = reach_of(p_ship.hardpoints())
	p_ship.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	p_ship.freeze = true
	p_ship.collision_layer = CollisionLayers.layer_of(Station.COLLISION_KIND)
	p_ship.collision_mask = CollisionLayers.mask_of(Station.COLLISION_KIND)
	p_ship.tier_exempt = true
	p_ship.cruise_velocity = Vector3.ZERO
	p_ship.linear_velocity = Vector3.ZERO
	p_ship.targetable.kind = Targetable.Kind.PROP
	p_ship.targetable.station = true
	p_ship.add_to_group(WorldFrame.ANCHORED_GROUP)
	p_ship.add_child(made)
	if p_ship.outline().get_longest_axis_size() > HULL_SHOWN_M:
		made.radar_hull = NativeLib.instantiate(StationSurfaces.RADAR_CLASS)
		made.radar_hull.add_piece(p_ship.surfaces.packed_volumes, p_ship.surfaces.packed_hulls)
		for rotor: CapitalRotor in p_ship.rotors:
			made.radar_hull.add_piece(rotor.packed_volumes, rotor.packed_hulls)
	return made


## Where the pieces of `radar_hull` are now, World frame.
func radar_places() -> Array[Transform3D]:
	var out: Array[Transform3D] = [ship.global_transform]
	for rotor: CapitalRotor in ship.rotors:
		out.append(rotor.global_transform)
	return out


## The point of its hull nearest to `from` (both World): where the player's instruments count the distance to it from.
func nearest_hull(from: Vector3) -> Vector3:
	return radar_hull.nearest(radar_places(), from) if radar_hull != null else ship.global_position


## The loadout's `berths` (`at`, `out`, `up`, `half_m` along, across and up) packed for the rows.
static func packed_berths(list: Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for berth: Dictionary in list:
		for key: String in ["at", "out", "up", "half_m"]:
			for number: Variant in berth[key]:
				out.append(float(number))
	return out


## How far the longest gun in `hardpoints` reaches, m.
static func reach_of(hardpoints: Dictionary) -> float:
	var out: float = 0.0
	for weapon: Dictionary in hardpoints.get("weapons", []):
		out = maxf(out, float(CapitalData.weapon_entry(str(weapon.get("weapon", ""))).get("range_m", 0.0)))
	return out


func _enter_tree() -> void:
	add_to_group(GROUP)


func _exit_tree() -> void:
	_set_post(0.0)


# Its flight would turn its turning sections and count a disabled hull's stages; it has none, so both are done here.
func _physics_process(delta: float) -> void:
	var sim: SimCore = SimCore.for_tree(get_tree()) if not ship.rotors.is_empty() else null
	if sim != null and sim.ensure_synced():
		CapitalRotorRows.turn_on(sim.core, [ship] as Array[CapitalShip], delta)
	if ship.is_hulk() and not ship.hulk_stages.is_cold():
		ship.advance_hulk(delta)


## Its guns stand in the core's rows: they answer to the latch and keep the berths clear.
func join(world: WorldFrame) -> void:
	for table: CapitalWeapons in [CapitalBeams.of(world), CapitalGuns.of(world)]:
		if table != null and table.native() != null:
			table.native().set_berths(ship.get_instance_id(), berths)
	_set_post(reach_m)


## How many of its berths are closed to its guns now: a ship lies there, or is on its way in.
func closed_berths() -> int:
	var guns: CapitalGuns = CapitalGuns.of(WorldFrame.of(ship))
	return guns.native().closed_berths(ship.get_instance_id()) if guns != null and guns.native() != null else 0


func _set_post(reach: float) -> void:
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	if sim != null and sim.core != null:
		sim.core.set_post(ship.get_instance_id(), reach)


## The sides its guns are free against now.
func free_sides() -> PackedStringArray:
	var out := PackedStringArray()
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	var pairs: PackedStringArray = sim.core.grid_free_sides() if sim != null and sim.core != null else PackedStringArray()
	for i: int in range(0, pairs.size() - 1, 2):
		if StringName(pairs[i]) == ship.faction:
			out.append(pairs[i + 1])
	return out
