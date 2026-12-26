class_name StationSurfaces
extends RefCounted
## The station's hit volumes as the native core's surfaces (`ScsSimCore.set_surface`): the frame's and the drum's volumes and the
## convex hulls they are fitted to, so the hit sweep lands bolts on the shape Jolt collides with. Also the volume packing the
## capital ships share.

const VOLUME_LEN: int = 16  # the numbers a packed volume holds (`pack_volumes`)

var _frame_volumes := PackedFloat64Array()
var _drum_volumes := PackedFloat64Array()
var _frame_hulls := PackedFloat64Array()
var _drum_hulls := PackedFloat64Array()
var _core: Object = null  # the native core the surfaces were given to

const RADAR_CLASS: StringName = &"ScsRadarHull"
## The same hull for the player's radar: the frame, then the drum (`Station.radar_places`).
var radar_hull: Object = null


## Packs both pieces' hit volumes and hulls for the core.
func fill(collision: CollisionPieces, frame_volumes: Array[HitShape], drum_volumes: Array[HitShape]) -> void:
	_frame_volumes = pack_volumes(frame_volumes)
	_drum_volumes = pack_volumes(drum_volumes)
	_frame_hulls = pack_hulls(collision.piece("frame")["shapes"], frame_volumes)
	_drum_hulls = pack_hulls(collision.piece("drum")["shapes"], drum_volumes)
	radar_hull = NativeLib.instantiate(RADAR_CLASS)
	radar_hull.add_piece(_frame_volumes, _frame_hulls)
	radar_hull.add_piece(_drum_volumes, _drum_hulls)


## Gives the surfaces to the tree's core, if it has one.
## `vital`: its bridge section's box in the frame's axes, whose hull its attackers aim at (null: a station without one).
func register(tree: SceneTree, frame_id: int, drum: Node, drum_rate: float, vital: Variant = null) -> void:
	var sim: SimCore = SimCore.for_tree(tree)
	if sim == null or sim.core == null:
		return
	_core = sim.core
	var drum_id: int = drum.get_instance_id()
	_core.set_surface(frame_id, _frame_volumes, _frame_hulls, 0.0)
	_core.set_surface(drum_id, _drum_volumes, _drum_hulls, drum_rate)
	# A neutral port: any people's fleeing civilians shelter here; the drum goes by the station's name.
	_core.set_surface_owner(frame_id, 0, true)
	_core.set_surface_owner(drum_id, frame_id, true)
	var middle: Variant = middle_in(_frame_volumes, vital) if vital is AABB else null
	if middle is Vector3:
		_core.set_surface_vital(frame_id, middle)


## Takes the surfaces back out of the core; `drum` may be null.
func clear(frame_id: int, drum: Node) -> void:
	if _core != null and is_instance_valid(_core):
		_core.clear_surface(frame_id)
		if drum != null:
			_core.clear_surface(drum.get_instance_id())
	_core = null


## The drum's skin speed in the core, after the drum is started or stopped.
func set_drum_rate(drum_id: int, rate: float) -> void:
	if _core != null and is_instance_valid(_core):
		_core.set_surface(drum_id, _drum_volumes, _drum_hulls, rate)


## Whether the core holds the frame's surface.
func holds(frame_id: int) -> bool:
	return _core != null and is_instance_valid(_core) and int(_core.surface_volume_count(frame_id)) > 0


## A piece's hull: its hit volumes and the station's faction; its points are set with the damage model.
static func hull(volumes: Array[HitShape], layout: StringName) -> Damageable:
	var entries: Array[Dictionary] = []
	for v: HitShape in volumes:
		entries.append(volume_entry(v))
	var piece := Damageable.new()
	piece.setup(entries, 1.0, Factions.EARTH_ALLIANCE, false, false, layout)
	piece.stops_friendly_bolts = true
	return piece


## The damage sections' boxes in the station's frame, for the HUD's damage wireframe (`WireDamage.for_sections`).
static func section_boxes(sections: StationSections, drum_origin: Vector3) -> Array[Dictionary]:
	var drawn: Array[Dictionary] = []
	for i: int in sections.count():
		var box: AABB = sections.sections[i]["aabb"]
		if sections.sections[i]["body"] == StationHardpoints.DRUM:
			box.position += drum_origin
		drawn.append({"zone": i, "aabb": box})
	return drawn


## A hit volume back in `Hardpoints.collision`'s form, for `Damageable.setup`.
static func volume_entry(v: HitShape) -> Dictionary:
	if v.kind == HitShape.Kind.CAPSULE:
		var capsule := CapsuleShape3D.new()
		capsule.radius = v.radius
		capsule.height = 2.0 * (v.half_segment + v.radius)
		return {"name": v.shape_name, "shape": capsule, "transform": v.transform}
	var box := BoxShape3D.new()
	box.size = v.half_extents * 2.0
	return {"name": v.shape_name, "shape": box, "transform": v.transform}


## Hit volumes as the core's surfaces take them (`surface::VOLUME_LEN` numbers each): capsule flag, the volume's x, y and z
## axes, its centre, its size (a box's half extents; a capsule's half segment, radius, 0).
static func pack_volumes(volumes: Array[HitShape]) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for v: HitShape in volumes:
		var b: Basis = v.transform.basis
		var o: Vector3 = v.transform.origin
		var capsule: bool = v.kind == HitShape.Kind.CAPSULE
		out.append_array([1.0 if capsule else 0.0, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, o.x, o.y, o.z])
		if capsule:
			out.append_array([v.half_segment, v.radius, 0.0])
		else:
			out.append_array([v.half_extents.x, v.half_extents.y, v.half_extents.z])
	return out


## The middle of the hull inside `box`: that of the packed volumes centered there, each by its size, for a box may be mostly empty
## space. Null when none is.
static func middle_in(packed: PackedFloat64Array, box: AABB) -> Variant:
	var sum := Vector3.ZERO
	var total: float = 0.0
	for k: int in range(0, packed.size() - VOLUME_LEN + 1, VOLUME_LEN):
		var at := Vector3(packed[k + 10], packed[k + 11], packed[k + 12])
		if not box.has_point(at):
			continue
		var size: float = packed[k + 13] * packed[k + 14] * packed[k + 15]
		if packed[k] != 0.0:
			size = packed[k + 14] * packed[k + 14] * (packed[k + 13] + packed[k + 14])
		sum += at * size
		total += size
	return sum / total if total > 0.0 else null


## The convex hulls behind the hit volumes, as the core's surfaces take them (`surface::add_hulls`): per hull shape its
## volume's index, its point count and its points. A volume is fitted to the shape of the same place and name, so a bolt stops
## on the shape Jolt collides with; a shape whose name does not match its volume is left to the box.
static func pack_hulls(shapes: Array[Dictionary], volumes: Array[HitShape]) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i: int in mini(shapes.size(), volumes.size()):
		var shape: Dictionary = shapes[i]
		var hull_shape := shape["shape"] as ConvexPolygonShape3D
		if hull_shape == null or str(shape["name"]) != volumes[i].shape_name:
			continue
		var xform: Transform3D = shape["transform"]
		out.append_array([float(i), float(hull_shape.points.size())])
		for p: Vector3 in hull_shape.points:
			var q: Vector3 = xform * p
			out.append_array([q.x, q.y, q.z])
	return out
