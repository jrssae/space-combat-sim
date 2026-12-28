class_name CapitalWreckPart
extends RefCounted
## One body of a capital's wreckage as `CapitalBreakup` plans it. Most sections are one part. A section whose shell breaks, or whose
## pieces hang together by nothing (`fragments` of its chunk entry, `core/chunk_groups.py`), is several, which let go together and part.
## A section that lies loose inside another (`rides`) has no part: its meshes and shapes are carried by the other's.

## The section it leaves with (`CapitalBreakup.names`).
var section: int = 0
## Its chunk's place in the ship's body frame: what everything below is laid out in.
var pose := Transform3D.IDENTITY
var mesh: Mesh = null
## How its mesh lies in it (a part that had drawn in is narrower than it was built).
var drawn := Transform3D.IDENTITY
## From its piece's frame into its own.
var to_part := Transform3D.IDENTITY
## Its collision shapes, in its piece's frame, and those of what it carries, in its own.
var shapes: Array[Dictionary] = []
var carried_shapes: Array[Dictionary] = []
## What it carries besides: `{mesh, transform}` in its own frame, `piece_offset` too for a mesh with the hull's shaders.
var pictures: Array[Dictionary] = []
## Where its fires burn, in its own frame.
var box := AABB()
var mass_kg: float = 0.0
## How it leaves (`CapitalParting`): the seconds after the death it starts, the way it is kicked in the ship's body frame (zero: not at
## all) and how fast, and its own tumble (World frame), once it flies free.
var leaves_s: float = 0.0
var way := Vector3.ZERO
var kick_mps: float = 0.0
var tumble := Vector3.ZERO
## Until it is clear of its neighbors the wreck carries it round, sliding out: how far and how fast it goes (negative: not yet), whether it
## waits behind another, and how the wreck's turning flings it on: its acceleration at 1 rad/s is `flung_m` plus `flung_share` of `out_m`.
var free: bool = false
var free_at_s: float = 0.0
## Where its middle was and how fast it went as it flew free, against the wreck's (World axes).
var free_from := Vector3.ZERO
var free_mps := Vector3.ZERO
var wreck_box := AABB()  # its box at rest, in the wreck's body frame
var out_m: float = 0.0
var out_mps: float = -1.0
var waits: bool = false
var flung_share: float = 0.0
var flung_m: float = 0.0


## Its place in the wreck's body frame, while the wreck carries it.
func place() -> Transform3D:
	return Transform3D(pose.basis, pose.origin + way * out_m)


## Whether there is anything to it.
func is_empty() -> bool:
	return mesh == null and shapes.is_empty() and carried_shapes.is_empty() and pictures.is_empty()


## Takes `other`, a part that lies loose in this one, with it.
func carry(other: CapitalWreckPart) -> void:
	var move: Transform3D = pose.affine_inverse() * other.pose
	for shape: Dictionary in other.shapes:
		carried_shapes.append(shape.merged({"transform": move * other.to_part * (shape["transform"] as Transform3D)}, true))
	if other.mesh != null:
		pictures.append({"mesh": other.mesh, "transform": move * other.drawn, "piece_offset": other.to_part.affine_inverse().origin})


## What section entry `chunk` (`hardpoints.json` `chunks[]`) comes apart in: itself, then its further fragments.
static func entries_of(chunk: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = [chunk]
	out.append_array(chunk.get("fragments", []))
	return out


## All of section `section` of `ship` as one part, for one that comes off a ship still in play; null for one with no chunk of its own.
static func of_section(ship: CapitalShip, section_name: String) -> CapitalWreckPart:
	for chunk: Dictionary in ship.hardpoints().get("chunks", []):
		if str(chunk.get("name", "")) != section_name:
			continue
		var by_section: Dictionary = {}
		for entry: Dictionary in ship.sections.pieces:
			by_section[str(entry["name"])] = entry.get("shapes", [])
		var pivot := Vector3.ZERO
		for rotor: CapitalRotor in ship.rotors:
			if rotor.piece_name == str(chunk.get("piece", "")):
				pivot = rotor.pivot
		var part := CapitalWreckPart.new()
		var at: Vector3 = JsonFile.vec3(chunk["offset"])
		part.pose = Transform3D(Basis.IDENTITY, at)
		part.to_part = Transform3D(Basis.IDENTITY, pivot - at)
		part.mesh = ship.chunk_mesh(section_name)
		part.shapes = shapes_for(chunk, section_name, by_section)
		part.mass_kg = ship.mass * float((ship.sections.by_name.get(section_name, {}) as Dictionary).get("hull_share", 0.0))
		return part
	return null


## Loads the meshes `ship` comes apart in: once a type at its spawn, not in the frame it dies.
static func load_meshes(ship: CapitalShip) -> void:
	for chunk: Dictionary in ship.hardpoints().get("chunks", []):
		for k: int in entries_of(chunk).size():
			ship.chunk_mesh(str(chunk.get("name", "")), k)


## The shapes of `by_section` (each section's, in order) that a chunk entry or one of its fragments, `entry`, takes: those it names, or
## all of its own section `section_name` for an entry that names none. Besides those, the halves of the shapes a tear parted (`cut`).
static func shapes_for(entry: Dictionary, section_name: String, by_section: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for corners: Array in entry.get("cut", []):
		var half := ConvexPolygonShape3D.new()
		half.points = PackedVector3Array(corners.map(func(at: Array) -> Vector3: return JsonFile.vec3(at)))
		out.append({"name": "torn", "shape": half, "transform": Transform3D.IDENTITY})
	var named: Dictionary = entry.get("shapes", {})
	if named.is_empty():
		out.append_array(by_section.get(section_name, []))
		return out
	for from: String in named:
		var all: Array = by_section.get(from, [])
		for k: float in named[from]:  # numbers from JSON
			if int(k) < all.size():
				out.append(all[int(k)])
	return out
