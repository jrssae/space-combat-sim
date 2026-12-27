class_name BayPlate
extends RefCounted
## One plate of a door that opens in plates (the White Star's, `PlateDoorNode`): where it stands when the door is open by a
## share. The generator writes each plate's way into the door's entry of `hardpoints.json` (`plates`). Pure.

## The plate's mesh file, in the hull's folder.
var file: String = ""
## The point it turns about, in the hull's frame.
var joint: Vector3 = Vector3.ZERO
## The corners of its solid where it lies shut, in the hull's frame; empty for a plate that stops nothing.
var hull: PackedVector3Array = []
# Its way: the shares of the opening, and at each how far it has moved, m, and how far its aft end has tipped down, rad.
var _shares: PackedFloat32Array = []
var _moves: PackedVector3Array = []
var _tips: PackedFloat32Array = []


## The plates of a `doors` entry, in its order; none for a door that rolls up.
static func all_of(door: Dictionary) -> Array[BayPlate]:
	var out: Array[BayPlate] = []
	for entry: Dictionary in door.get("plates", []):
		var plate := BayPlate.new()
		plate.file = str(entry["file"])
		plate.joint = JsonFile.vec3(entry["joint"])
		for corner: Array in entry.get("hull", []):
			plate.hull.append(JsonFile.vec3(corner))
		for step: Array in entry["way"]:
			plate._shares.append(float(step[0]))
			plate._moves.append(JsonFile.vec3(step[1]))
			plate._tips.append(deg_to_rad(float(step[2])))
		out.append(plate)
	return out


## Where the plate stands with the door `share` open (0 shut, 1 open), in the hull's frame: its mesh lies there where the plate is shut.
func pose(share: float) -> Transform3D:
	var last: int = _shares.size() - 1
	var k: int = clampi(_shares.bsearch(share, false), 1, last)
	var part: float = clampf(inverse_lerp(_shares[k - 1], _shares[k], share), 0.0, 1.0)
	var move: Vector3 = _moves[k - 1].lerp(_moves[k], part)
	var basis := Basis(Vector3.RIGHT, lerpf(_tips[k - 1], _tips[k], part))
	return Transform3D(basis, joint + move - basis * joint)
