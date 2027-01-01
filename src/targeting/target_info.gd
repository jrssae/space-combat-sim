class_name TargetInfo
extends RefCounted
## One targeting candidate as `TargetingSystem` sees it (architecture §6.3): plain data, rebuilt every physics tick
## from the live `Targetable`s, so nothing holds a stale world position across a `World.rebase()`.
##
## `position` and `velocity` are `World`-local (metres, m/s): candidates are within sensor range (25 km) of the ship,
## where float32 is still millimetre-accurate. `faction` is the IFF seam (§14.9): `Factions.NAVIGATION` for every buoy;
## allies and enemies arrive with M2.

## Identity of the target for as long as it exists (the `Targetable` node's instance id). Never 0: 0 means "none".
var id: int = 0
## What the pilot reads ("NAV ALPHA"); the console selects targets by it.
var display_name: String = ""
var faction: StringName = &"neutral"
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
## How far the target is from being lost, 0..1 (`ShipLife`: its hull's, for any ship without sections), or -1 when it has no hull:
## the HUD's hull bar (M2-T08). `hull_part` is the kind of section that sets it, "" while the hull does.
var hull_fraction: float = -1.0
var hull_part: String = ""
## What its hull warns whoever looks at it of, such as a reactor about to blow (`CapitalOverheat`); "" for nothing.
var warning: String = ""
## Radius of a sphere around the target that holds it (its `Damageable`'s), metres; 0 when unknown. Sizes the HUD's target box.
var bounding_radius: float = 0.0
## Damage by main component, 0..1 per zone of `damage_layout` (empty without zones): the HUD's target silhouette.
var damage_layout: DamageZones.Layout = DamageZones.Layout.NONE
var damage_zones: PackedFloat32Array = PackedFloat32Array()
## The target's broadcast range (`Targetable.broadcast_range_m`, M3-T17), m: 0 for none, `INF` for everywhere.
var broadcast_range_m: float = 0.0

## What the target is to a pilot picking from a menu (`Targetable.Role`, M5-T25): a ship, a civilian ship or a nav beacon.
var role: int = 0
## What a long hold of X does to it (`TargetInteraction.kind`, M7-T27), or empty: a navigation target that offers one (a bay, the
## gate) is picked from the target menu as the target, a plain nav buoy as the waypoint.
var interaction_kind: StringName = &""
## A station (`Targetable.station`): the radar draws it as a rectangle.
var station: bool = false
## Gives the point of its hull nearest to a point (both World): a station's (`Station.nearest_hull`), whose middle is kilometers inside
## it. Unset for everything else, whose distance is to `position`.
var skin: Callable = Callable()
## What raiders or a tender have made of a civilian ship (`StoppedShips.word_of`), such as "DISABLED"; "" for one that flies.
var condition: String = ""

## How many have been built in this process (M4-T02): a work count for tests and profiling, never gameplay.
static var built_count: int = 0


func _init(p_id: int = 0, p_display_name: String = "", p_faction: StringName = &"neutral",
		p_position: Vector3 = Vector3.ZERO, p_velocity: Vector3 = Vector3.ZERO, p_hull_fraction: float = -1.0,
		p_bounding_radius: float = 0.0) -> void:
	built_count += 1
	id = p_id
	display_name = p_display_name
	faction = p_faction
	position = p_position
	velocity = p_velocity
	hull_fraction = p_hull_fraction
	bounding_radius = p_bounding_radius


## Where the distance from `from` to it is counted to.
func near_point(from: Vector3) -> Vector3:
	return skin.call(from) if skin.is_valid() else position


## The distance the pilot reads, m.
func range_from(from: Vector3) -> float:
	return TargetingSystem.range_between(from, near_point(from))


func _to_string() -> String:
	return "TargetInfo(%d %s %s at %s)" % [id, display_name, faction, position]
