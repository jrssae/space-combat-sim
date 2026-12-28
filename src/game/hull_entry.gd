class_name HullEntry
extends RefCounted
## Whether a hull that is about to appear in flight would come down on a ship, and the nearest place where it would not. The
## hull is its own hit volumes, a ship a ball of its bounding radius with a margin, along the way it goes in the next second.

## Room kept round a ship beyond its bounding radius, and how far ahead its motion counts.
const MARGIN_M: float = 5.0
const AHEAD_S: float = 1.0
## The search for room: its shortest step, the steps as a share of the hull's reach, and how many.
const STEP_M: float = 25.0
const STEP_SHARE: float = 0.25
const STEPS: int = 80

var type: StringName = &""
## The hull's hit volumes in its body frame, how far the farthest reaches from its origin, and half its size each way.
var volumes: Array[HitShape] = []
var reach_m: float = 0.0
var half: Vector3 = Vector3.ZERO


static func of_type(hull_type: StringName) -> HullEntry:
	var out := HullEntry.new()
	out.type = hull_type
	var spec: ShipSpec = ShipCatalog.hull_spec(hull_type)
	if spec == null:
		return out
	if ShipCatalog.is_capital(hull_type):
		var manifest: Dictionary = spec.manifest()
		var sections: CapitalSections = CapitalSections.from_manifest(manifest)
		var pieces: Dictionary = manifest.get("pieces", {})
		for piece: String in sections.bodies():
			# A turning piece's volumes are about its pivot.
			var pivot: Vector3 = JsonFile.vec3((pieces.get(piece, {}) as Dictionary).get("pivot", [0.0, 0.0, 0.0])) \
					if piece != CapitalSections.HULL else Vector3.ZERO
			for volume: HitShape in sections.volumes_of(piece):
				out._add(volume, pivot)
		var size: Dictionary = manifest.get("dimensions_m", {})
		out.half = 0.5 * Vector3(float(size.get("span", 0.0)), float(size.get("height", 0.0)), float(size.get("length", 0.0)))
	else:
		for entry: Dictionary in Hardpoints.load_collision_only(spec.hardpoints_path()):
			var volume: HitShape = HitShape.from_collision(entry)
			if volume != null:
				out._add(volume, Vector3.ZERO)
		out.half = Vector3.ONE * out.reach_m
	return out


func _add(volume: HitShape, at: Vector3) -> void:
	var placed: HitShape = volume.scaled(1.0)
	placed.transform = Transform3D(volume.transform.basis, volume.transform.origin + at)
	volumes.append(placed)
	reach_m = maxf(reach_m, placed.extent_radius())


## Whether the hull at `pose` (engine frame) going at `velocity` comes within the margin of `other` in the next second.
func touches(pose: Transform3D, velocity: Vector3, other: Combatant) -> bool:
	var inverse: Transform3D = pose.affine_inverse()
	var at: Vector3 = inverse * other.ship.global_position
	var closing: Vector3 = inverse.basis * (other.ship.linear_velocity - velocity) * AHEAD_S
	var room: float = other.damageable.bounding_radius + MARGIN_M
	if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, at, at + closing).length() > reach_m + room:
		return false
	var steps: int = ceili(closing.length() / room)
	for i: int in steps + 1:
		var point: Vector3 = at + closing * (float(i) / maxi(steps, 1))
		for volume: HitShape in volumes:
			if CapitalSections.distance(volume, point) <= room:
				return true
	return false


## Those of `ships` the hull at `pose` would touch.
func touched(pose: Transform3D, velocity: Vector3, ships: Array[Combatant]) -> Array[Combatant]:
	return ships.filter(func(c: Combatant) -> bool: return touches(pose, velocity, c))


## The pose nearest `pose`, the same way round, at which the hull touches none of `ships` and `open` (a `Transform3D` -> bool)
## lets it stand; `pose` itself when the search finds nothing.
func nearest_room(pose: Transform3D, velocity: Vector3, ships: Array[Combatant], open: Callable) -> Transform3D:
	var ways: Array[Vector3] = [Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]
	for x: float in [1.0, -1.0]:
		for y: float in [1.0, -1.0]:
			for z: float in [1.0, -1.0]:
				ways.append(Vector3(x, y, z).normalized())
	var step: float = maxf(STEP_M, reach_m * STEP_SHARE)
	for i: int in range(1, STEPS + 1):
		for way: Vector3 in ways:
			var there := Transform3D(pose.basis, pose.origin + pose.basis * way * step * i)
			if open.call(there) and touched(there, velocity, ships).is_empty():
				return there
	return pose


## How far `ships` must move together, all the same way, to be out of the way of the hull at `pose`: up, else down or aside.
func shift_clear(pose: Transform3D, velocity: Vector3, ships: Array[Combatant]) -> Vector3:
	var step: float = maxf(STEP_M, reach_m * STEP_SHARE)
	for i: int in range(1, STEPS + 1):
		for way: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK]:
			var shift: Vector3 = pose.basis * way * step * i
			# Moving every ship one way is moving the hull the other.
			if touched(Transform3D(pose.basis, pose.origin - shift), velocity, ships).is_empty():
				return shift
	return Vector3.ZERO
