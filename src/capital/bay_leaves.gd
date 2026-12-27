class_name BayLeaves
extends RefCounted
## The leaves of a capital's bay door as part of its hull (a `PlateDoorNode` whose plates have a solid of their own, `BayPlate.hull`).
## How many there are and which way each goes is the door's data. While the door is not open they stop shots and craft where they stand
## and pilots keep off them; open, they are not there.
##
## - They are shapes on the ship's body for Jolt, and the last volumes of its hull in the core (`CapitalSurfaces.lay_doors`), for shots and
##   for pilots. They are hit as the damage section their bay stands on: a hit never stops the door.
## - The bay lost, its door is gone with it, until the ship is whole again.
## - The door does not shut on a craft in its way (`is_blocked`).

## Room kept before and behind the leaves for a craft in the doorway, m.
const DOORWAY_ROOM_M: float = 3.0
## For Jolt a leaf is this much thicker toward the hall, where nobody can be while it is shut: a fast craft would step over a thin one.
const BACKING_M: float = 8.0
## They follow a moving door in steps of this share of its way, since each step tells the core or Jolt the whole hull anew: in the core under
## a meter, for shots; in Jolt coarser, for nobody flies at a door that moves.
const STEP: float = 0.04
const SHAPE_STEP: float = 0.2

var door: BayDoorNode = null
## The damage section the leaves are hit as.
var section: String = ""

var _at: float = 0.0  # how far open the door is as they stand
var _shapes_at: float = 0.0  # and as their shapes stand
var _ship: CapitalShip = null
var _plates: Array[BayPlate] = []
var _shapes: Array[ConvexPolygonShape3D] = []  # each leaf's solid, in the hull's frame as it lies shut
var _boxes: Array[HitShape] = []  # and the box round it, square to the door
var _owners := PackedInt32Array()  # its shape on the ship's body


## The leaves of `p_door` on `ship`, built from its `doors` entry; null for a door whose plates have no solid.
static func make(ship: CapitalShip, p_door: BayDoorNode, entry: Dictionary) -> BayLeaves:
	var plates: Array[BayPlate] = BayPlate.all_of(entry).filter(func(plate: BayPlate) -> bool: return plate.hull.size() >= 4)
	if plates.is_empty():
		return null
	var made := BayLeaves.new()
	made.door = p_door
	made.section = str(entry.get("section", ""))
	made._ship = ship
	made._plates = plates
	var frame: Transform3D = BayDoors.frame(entry)
	for plate: BayPlate in plates:
		var shape := ConvexPolygonShape3D.new()
		shape.points = plate.hull
		made._shapes.append(shape)
		var backed := ConvexPolygonShape3D.new()
		backed.points = plate.hull + Transform3D(Basis.IDENTITY, -frame.basis.z * BACKING_M) * plate.hull
		made._boxes.append(_box_round(plate, frame))
		var owner_id: int = ship.create_shape_owner(ship)
		ship.shape_owner_add_shape(owner_id, backed)
		made._owners.append(owner_id)
	p_door.moved.connect(made._on_moved)
	return made


static func _box_round(plate: BayPlate, frame: Transform3D) -> HitShape:
	var points: PackedVector3Array = frame.affine_inverse() * plate.hull
	var box := AABB(points[0], Vector3.ZERO)
	for p: Vector3 in points:
		box = box.expand(p)
	return HitShape.make_box(frame.translated_local(box.get_center()), box.size, plate.file.get_basename())


## Whether they are there: the door is not wide open, nor gone.
func stand() -> bool:
	return _at < 1.0


## The leaves' collision shapes where they stand now, in the hull's frame, as `CapitalSections.shapes_of` gives a hull's.
func shapes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i: int in _plates.size() if stand() else 0:
		out.append({"name": _boxes[i].shape_name, "shape": _shapes[i], "transform": _plates[i].pose(_at)})
	return out


## The boxes round them there, one for each of `shapes`.
func volumes() -> Array[HitShape]:
	var out: Array[HitShape] = []
	for i: int in _plates.size() if stand() else 0:
		out.append(HitShape.make_box(_plates[i].pose(_at) * _boxes[i].transform, 2.0 * _boxes[i].half_extents, _boxes[i].shape_name))
	return out


## Whether a craft is in the doorway, where the shut leaves would be.
func is_blocked() -> bool:
	if not _ship.is_inside_tree() or _ship.is_tier_parked():
		return false
	var room := BoxShape3D.new()
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = room
	query.exclude = [_ship.get_rid()]
	query.collision_mask = 0xFFFFFFFF
	var space: PhysicsDirectSpaceState3D = _ship.get_world_3d().direct_space_state
	for box: HitShape in _boxes:
		room.size = 2.0 * box.half_extents + Vector3.BACK * 2.0 * DOORWAY_ROOM_M
		query.transform = _ship.global_transform * box.transform
		for hit: Dictionary in space.intersect_shape(query):
			if hit["collider"] is Ship or hit["collider"] is CapitalBody:
				return true
	return false


## Goes with its bay from now on: lost when `damage` says the bay is, back when the ship is whole again.
func follow(damage: CapitalDamage, damageable: Damageable) -> void:
	if damage.section_changed.is_connected(_on_section_changed):
		return
	damage.section_changed.connect(_on_section_changed)
	damage.part_lost.connect(_on_part_lost)
	damageable.restored.connect(_match_bay)
	damageable.volumes_changed.connect(lay_shapes)


## Puts the shapes on the ship's body where the leaves stand, at the size it has in a jump vortex's funnel.
func lay_shapes() -> void:
	_shapes_at = _at
	var size := Transform3D(Basis.from_scale(Vector3.ONE * _ship.damageable.hull_scale), Vector3.ZERO)
	for i: int in _owners.size():
		if _ship.is_shape_owner_disabled(_owners[i]) == stand():
			_ship.shape_owner_set_disabled(_owners[i], not stand())
		if stand():
			_ship.shape_owner_set_transform(_owners[i], size * _plates[i].pose(_at))


func _on_moved() -> void:
	var ends: bool = door.amount <= 0.0 or door.amount >= 1.0
	if not ends and absf(door.amount - _at) < STEP:
		return
	_at = door.amount
	if ends or absf(_at - _shapes_at) >= SHAPE_STEP:
		lay_shapes()
	_ship.surfaces.lay_doors(_ship)


func _on_section_changed(_section: String, _state: int) -> void:
	_match_bay()


func _on_part_lost(_part: String) -> void:
	_match_bay()


func _match_bay() -> void:
	door.set_gone(_ship.damage.bay_lost(door.bay))
