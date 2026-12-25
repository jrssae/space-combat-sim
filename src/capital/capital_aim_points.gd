class_name CapitalAimPoints
extends RefCounted
## Where to aim to hit a capital's parts: points inside its collision, the hull's frame with the rotating pieces at rest. A
## section's own middle can be open space (an open truss, two tanks with a gap between), and a nozzle or a turret's base lies on
## the skin. Worked out once per hull by the native core (`ScsSimCore.solid_points`) and kept for the next ship of its type.

## A hull this thick every way round its middle is one to lay a line of fire on, m (`BULKY_M` in `aim.rs`).
const THICK_M: float = 20.0

# Per hull type: `[hash of its collision, section name -> point, place -> point]`.
static var _kept: Dictionary[StringName, Array] = {}


## A point inside the largest collision volume of each of `ship`'s sections that has one, by section name.
static func sections(ship: CapitalShip) -> Dictionary[String, Vector3]:
	return _of(ship)[1]


## The solid spots nearest `places` on `ship`; a place itself on a hull with no collision.
static func nearest(ship: CapitalShip, places: PackedVector3Array) -> PackedVector3Array:
	var known: Dictionary[Vector3, Vector3] = _of(ship)[2]
	var missing := PackedVector3Array()
	for at: Vector3 in places:
		if not known.has(at):
			missing.append(at)
	if not missing.is_empty():
		var best := PackedFloat64Array()
		best.resize(missing.size())
		best.fill(INF)
		for piece: Array in _pieces(ship):
			var offset: Vector3 = piece[3]
			var there := PackedVector3Array()
			for at: Vector3 in missing:
				there.append(at - offset)
			var found: PackedVector3Array = _solid(piece, there)
			var volumes: int = found.size() - there.size()
			for i: int in (missing.size() if volumes > 0 else 0):
				var spot: Vector3 = found[volumes + i] + offset
				if spot.distance_squared_to(missing[i]) < best[i]:
					best[i] = spot.distance_squared_to(missing[i])
					known[missing[i]] = spot
	var out := PackedVector3Array()
	for at: Vector3 in places:
		out.append(known.get(at, at))
	return out


## Whether `ship`'s very middle lies in a collision volume thick every way.
static func solid_in_the_middle(ship: CapitalShip) -> bool:
	if ship.sections == null or nearest(ship, PackedVector3Array([Vector3.ZERO]))[0] != Vector3.ZERO:
		return false
	for piece: Array in _pieces(ship):
		for v: HitShape in ship.sections.volumes_of(piece[0]):
			var half: Vector3 = v.half_extents if v.kind == HitShape.Kind.BOX else Vector3.ONE * v.radius
			if v.contains(-(piece[3] as Vector3)) and 2.0 * half[half.min_axis_index()] >= THICK_M:
				return true
	return false


static func _of(ship: CapitalShip) -> Array:
	var pieces: Array[Array] = _pieces(ship)
	var key: int = hash(pieces)
	var kept: Array = _kept.get(ship.type_id, [])
	if not kept.is_empty() and int(kept[0]) == key:
		return kept
	var middles: Dictionary[String, Vector3] = {}
	var largest: Dictionary[String, float] = {}
	for piece: Array in pieces:
		var volumes: Array[HitShape] = ship.sections.volumes_of(piece[0]) if ship.sections != null else [] as Array[HitShape]
		var names: PackedStringArray = ship.sections.volume_sections(piece[0]) if ship.sections != null else PackedStringArray()
		var found: PackedVector3Array = _solid(piece, PackedVector3Array())
		if found.size() != volumes.size():
			continue  # a volume that is not finite: its parts keep their boxes' middles
		for k: int in found.size():
			var size: float = CapitalBrainSpec.volume_box(volumes[k])[1]
			if size > float(largest.get(names[k], -1.0)):
				largest[names[k]] = size
				middles[names[k]] = found[k] + (piece[3] as Vector3)
	kept = [key, middles, {} as Dictionary[Vector3, Vector3]]
	_kept[ship.type_id] = kept
	return kept


# The hull's and each rotating piece's collision as the core takes it: `[piece name, volumes, hulls, its place on the hull]`.
static func _pieces(ship: CapitalShip) -> Array[Array]:
	var out: Array[Array] = [[CapitalSections.HULL, ship.surfaces.packed_volumes, ship.surfaces.packed_hulls, Vector3.ZERO]]
	for rotor: CapitalRotor in ship.rotors:
		out.append([rotor.piece_name, rotor.packed_volumes, rotor.packed_hulls, rotor.pivot])
	return out


static func _solid(piece: Array, places: PackedVector3Array) -> PackedVector3Array:
	return ClassDB.class_call_static(&"ScsSimCore", &"solid_points", piece[1], piece[2], places)
