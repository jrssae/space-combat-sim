class_name Targetable
extends Node3D
## Marks its parent as something the targeting system can select (architecture §6.3). A component, not a base
## class: add one as a child of a buoy, a ship or a station, at the point the bracket should sit on. It joins group
## `targetable`, which `TargetingController` reads every physics tick.
##
## Do not add it to `world_shiftable`: it moves with its parent, which is the shiftable node.

const GROUP: StringName = &"targetable"
## The capitals' own group (M8-T08), so the HUD finds its few far capitals without a walk of every target.
const CAPITAL_GROUP: StringName = &"targetable_capital"
## Metadata on a body with no marker of its own, naming the `Targetable` that speaks for it (the station's turning drum, whose
## guns fire for the station): a pilot hit by that body's shots knows whom to answer.
const SPEAKS_FOR: StringName = &"speaks_for"

## What sort of thing it marks (M4-T07): later scans, broad phases and the tier read it so a rock or a mine never fills a
## fighter's contacts. Ships are the default; capitals, mines and the rest set their own.
enum Kind { SHIP, CAPITAL, TURRET, MISSILE, MINE, STATIC, PROP }

## What it is to a pilot picking from the target menu (M5-T25): civilians and navigation targets get their own categories.
## BEACON is every navigation target: nav buoys, jumpgates and the station's bays (M7-T27), drawn in the HUD's navigation look.
enum Role { SHIP, CIVILIAN, BEACON }

## What the radar reads beside the faction to pick a contact's category and shape (`radar_kernel::MARK_*`): a ship,
## a civilian hull, a navigation target or a station.
enum RadarMark { SHIP, CIVILIAN, NAVIGATION, STATION }

## What the pilot reads ("NAV ALPHA"); the console selects targets by it.
@export var display_name: String = ""
## IFF (§14.9, `Factions`). Navigation marks are `Factions.NAVIGATION`; ships carry their own.
@export var faction: StringName = &"neutral"
## The faction this ship broadcasts instead of its own while it is disguised (M10-T02): `&""` for none. Everyone but its own side
## reads it in place of `faction`, the HUD, the radar, the target lists and the AI alike, until `reveal` takes it off.
var transponder: StringName = &""
## Its `Kind` (M4-T07).
@export var kind: Kind = Kind.SHIP
## Its `Role` (M5-T25).
var role: Role = Role.SHIP:
	set(value):
		role = value
		_sync_radar_mark()
## A station (Babylon 5 and any other): the radar draws it as a rectangle in its relation's colour.
var station: bool = false:
	set(value):
		station = value
		_sync_radar_mark()
## A capital's class as the HUD's far marker names it ("STRIKE CARRIER", M8-T08); empty uses `display_name`.
var class_label: String = ""
## What a long hold of the auto-track button does to it while selected (M7-T27): a gate's jump, a bay's placeholder; null = nothing.
var interaction: TargetInteraction = null
## How far this target is heard beyond the sensors (M3-T17, Q21), m: 0 = not at all, `INF` = everywhere. Nav buoys use
## 1 000 km, allied ships 100 km. Broadcasters are kept in one list (`broadcasters`) so the AI's
## `ContactScan.shared_broadcasts` need not sweep every body.
@export var broadcast_range_m: float = 0.0:
	set(value):
		broadcast_range_m = maxf(value, 0.0)
		_sync_broadcaster()
		if is_inside_tree():
			ContactScan.touch(get_parent())  # the core keeps the reach with the body's other attributes
## A warship is silent to its enemies until they are near enough to tell what it is, unless a mission keeps its transponder on.
var transponder_on: bool = false:
	set(value):
		transponder_on = value
		set_stealth(_stealth)
## World-frame velocity of the marked object, m/s, for owners that move kinematically (a drifting buoy keeps it
## current). Ignored when the parent is a RigidBody3D: its `linear_velocity` is the truth.
var velocity: Vector3 = Vector3.ZERO


## Lookups of an owner's hull so far (M4-T34): a work count for tests and profiling, never gameplay.
static var hull_lookups: int = 0

# The stealth it was given last (`set_stealth`).
var _stealth: Stealth.Level = Stealth.Level.NONE

static var _broadcasters: Array[Targetable] = []
# The radar marks the native core's rows do not carry, by marker id: navigation targets, stations and civilian hulls that are
# not ships (a liner, a capital). Few, so the radar finds each in its contacts every frame.
static var _radar_marks: Dictionary = {}

# The owner's hull as `Damageable.of` last gave it, kept while in the tree until the owner's children change.
var _hull: Damageable = null
var _hull_known: bool = false


func _init() -> void:
	add_to_group(GROUP)


func _enter_tree() -> void:
	_sync_broadcaster()
	_sync_radar_mark()
	if kind == Kind.CAPITAL:
		add_to_group(CAPITAL_GROUP)
	_hull_known = false
	var parent: Node = get_parent()
	if parent != null and not parent.child_order_changed.is_connected(_forget_hull):
		parent.child_order_changed.connect(_forget_hull)


func _exit_tree() -> void:
	_broadcasters.erase(self)
	_radar_marks.erase(get_instance_id())
	_hull_known = false
	var parent: Node = get_parent()
	if parent != null and parent.child_order_changed.is_connected(_forget_hull):
		parent.child_order_changed.disconnect(_forget_hull)


## Every targetable in the tree with a broadcast range above 0, active or not (callers check `is_active()`). Read, never
## write.
static func broadcasters() -> Array[Targetable]:
	return _broadcasters


## The radar marks of the targetables in the tree whose rows do not carry them, `{marker id: RadarMark}`. Read, never write.
static func radar_marks() -> Dictionary:
	return _radar_marks


## This target's radar mark: a station, a navigation target, a civilian hull, else a ship.
func radar_mark() -> RadarMark:
	if station:
		return RadarMark.STATION
	match role:
		Role.BEACON:
			return RadarMark.NAVIGATION
		Role.CIVILIAN:
			return RadarMark.CIVILIAN
	return RadarMark.SHIP


# A civilian ship's row says it is one (`SimCore.set_civilian`); every other mark but a plain ship's is listed here.
func _sync_radar_mark() -> void:
	var mark: RadarMark = radar_mark()
	var listed: bool = is_inside_tree() and mark != RadarMark.SHIP and not (mark == RadarMark.CIVILIAN and kind == Kind.SHIP)
	if listed:
		_radar_marks[get_instance_id()] = mark
	else:
		_radar_marks.erase(get_instance_id())


func _sync_broadcaster() -> void:
	var listed: bool = _broadcasters.has(self)
	var wanted: bool = broadcast_range_m > 0.0 and is_inside_tree()
	if wanted and not listed:
		_broadcasters.append(self)
	elif listed and not wanted:
		_broadcasters.erase(self)


## True while the target can be selected: visible and its parent processing (parked and destroyed ships are neither), and not a
## ship inside a station (M7-T62) or one that still waits inside its jump point.
func is_active() -> bool:
	if not is_inside_tree() or not is_visible_in_tree():
		return false
	var parent: Node = get_parent()
	return parent != null and parent.can_process() and not (parent is Ship and (parent as Ship).inside_station) and not VortexCover.hides(parent)


## The hull points left of the owner, 0..1 (its `Damageable` sibling), or -1 when it has none (a buoy). What the pilot reads is
## `ShipLife`.
func get_hull_fraction() -> float:
	var damageable: Damageable = _owner_hull()
	return damageable.hull.fraction() if damageable != null else -1.0


## Radius of a sphere around the owner that holds it (its `Damageable`'s bounding radius), 0 when it has none.
func get_bounding_radius() -> float:
	var damageable: Damageable = _owner_hull()
	return damageable.bounding_radius if damageable != null else 0.0


func get_target_velocity() -> Vector3:
	var body := get_parent() as RigidBody3D
	if body != null and not body.is_in_group(WorldFrame.ANCHORED_GROUP):
		return body.linear_velocity
	# A marker on something tied to the World's anchor (a buoy, a gate, a navigation point) holds its own motion against the
	# anchor (M6-T08).
	var owner_node: Node = get_parent()
	if owner_node != null and (owner_node is NavPoint or owner_node.is_in_group(WorldFrame.ANCHORED_GROUP)):
		var world: WorldFrame = WorldFrame.of(owner_node)
		if world != null:
			return velocity + world.anchored_velocity()
	return velocity


## Broadcasts `as_faction` (`&""` for the ship's own) from now on, in the native core's rows too.
func disguise_as(as_faction: StringName) -> void:
	if as_faction == faction:
		as_faction = &""
	transponder = as_faction
	var body: Node = get_parent()
	if body != null:
		SimCore.set_disguise(body.get_instance_id(), as_faction)


## A first hostile act gives the ship away for the rest of its life: its true faction shows from the next tick on.
func reveal() -> void:
	if not transponder.is_empty():
		disguise_as(&"")


func is_disguised() -> bool:
	return not transponder.is_empty()


## The faction a ship of `observer` takes this one to be.
func faction_seen_by(observer: StringName) -> StringName:
	return Transponder.seen_faction(faction, transponder, observer)


## Gives this ship stealth of `level` (`Stealth`), or takes it away: a warship without any is still silent to its enemies.
func set_stealth(level: Stealth.Level) -> void:
	_stealth = level
	var body: Node = get_parent()
	if body == null:
		return
	if level == Stealth.Level.NONE and kind == Kind.CAPITAL and role != Role.CIVILIAN and not transponder_on:
		level = Stealth.Level.QUIET
	Stealth.set_level(body.get_instance_id(), level)


## How far ship `observer_id` (its body) hears this one, m: its broadcast range, but a hostile stealthy ship is silent until locked, and
## any other hostile warship until it is near (`Stealth.reach_to`).
func broadcast_to(observer_id: int) -> float:
	if not Stealth.any() or get_parent() == null:
		return broadcast_range_m
	return Stealth.reach_to(observer_id, get_parent().get_instance_id(), broadcast_range_m)


## The `Targetable` among `body`'s children, or null.
static func of(body: Node) -> Targetable:
	if body == null:
		return null
	for child: Node in body.get_children():
		if child is Targetable:
			return child as Targetable
	return null


## A snapshot for `TargetingSystem`: this tick's position and velocity, never kept across ticks.
func to_target_info() -> TargetInfo:
	var damageable: Damageable = _owner_hull()
	var info := TargetInfo.new(get_instance_id(), display_name, transponder if not transponder.is_empty() else faction, global_position, get_target_velocity(),
			damageable.hull.fraction() if damageable != null else -1.0,
			damageable.bounding_radius if damageable != null else 0.0)
	info.broadcast_range_m = broadcast_range_m
	info.role = role
	info.station = station
	if station and get_parent() is Station:
		info.skin = (get_parent() as Station).nearest_hull
	elif shown_mooring(self) != null:
		info.skin = shown_mooring(self).nearest_hull
	info.disabled = StoppedShips.cannot_move(get_parent())
	info.interaction_kind = interaction.kind if interaction != null else &""
	if damageable != null:
		var parent: Node = get_parent()
		if parent is CapitalShip or parent is Station:
			note_life(info, parent)
		info.damage_layout = damageable.zones.layout
		info.damage_zones = damageable.zone_severities()
	return info


## Where the distance from `from` to the target with this id is counted to: the nearest hull of a station, else `at`, where it is.
static func near_point_of(id: int, from: Vector3, at: Vector3) -> Vector3:
	var marker := instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
	var its_station := marker.get_parent() as Station if marker != null and marker.station else null
	if its_station != null:
		return its_station.nearest_hull(from)
	var mooring: Mooring = shown_mooring(marker)
	return mooring.nearest_hull(from) if mooring != null else at


## The point of the owner's hull nearest to `from` (both World): a station's own hull, else its hit volumes; the owner's middle without any.
func nearest_hull(from: Vector3) -> Vector3:
	var at: Vector3 = (get_parent() as Node3D).global_position
	var skin: Vector3 = near_point_of(get_instance_id(), from, at)
	var damageable: Damageable = _owner_hull()
	if skin != at or damageable == null or damageable.shapes.is_empty():
		return skin
	var pose: Transform3D = (get_parent() as Node3D).global_transform
	var local: Vector3 = pose.affine_inverse() * from
	var best := Vector3.INF
	for shape: HitShape in damageable.shapes:
		var near: Vector3 = shape.nearest_point(local)
		if near.distance_squared_to(local) < best.distance_squared_to(local):
			best = near
	return pose * best


## The mooring of the station `marker` stands for when it is large enough to go by its hull, else null.
static func shown_mooring(marker: Targetable) -> Mooring:
	var body := marker.get_parent() as CapitalBody if marker != null and marker.station else null
	return body.mooring if body != null and body.mooring != null and body.mooring.radar_hull != null else null


## Puts how near `ship`, one with sections, is to being lost on `info`, and what its hull warns of.
static func note_life(info: TargetInfo, ship: Node) -> void:
	var life: ShipLife = ShipLife.of(ship)
	if life != null:
		info.hull_fraction = life.share
		info.hull_part = life.part
	info.warning = CapitalOverheat.warning_of(ship)


# The owner's hull (`Damageable.of(parent)`), found once while in the tree: the player's candidate list asks for it for
# every targetable every tick (M4-T34).
func _owner_hull() -> Damageable:
	if _hull_known and (_hull == null or is_instance_valid(_hull)):
		return _hull
	hull_lookups += 1
	_hull = Damageable.of(get_parent())
	_hull_known = is_inside_tree()
	return _hull


func _forget_hull() -> void:
	_hull_known = false
