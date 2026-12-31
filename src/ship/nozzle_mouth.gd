class_name NozzleMouth
extends RefCounted
## One opening a ship's main exhaust leaves by, as its `hardpoints.json` gives it (`mouths[]`), for a hull whose openings are not one round
## nozzle a pod: a slot, an oval, a pair of bores, a bell two pods share. Only for the plumes (`MouthPlumes`): the thrust acts at the pods'
## own nozzles, whatever leaves where.
##
## - `position`, `exhaust`, `up` (which way its height runs, for a slot that lies tilted);
## - `half_m`: half its width and half its height;
## - `corner_m`: the radius of its rounded corners; none given, the mouth is an oval;
## - `taper`: its height at the right end over its height at the left end, seen from astern with `up` upward (1: the same);
## - `of`: the main nozzles (`<pod>_main`) whose thrust leaves by it: it burns at the mean of theirs.

## Points along one rounded corner, and round an oval.
const CORNER_POINTS: int = 6
const OVAL_POINTS: int = 16

var name: String = ""
var position: Vector3 = Vector3.ZERO
var exhaust: Vector3 = Vector3.BACK
var up: Vector3 = Vector3.UP
var half_m: Vector2 = Vector2.ONE
## Below 0: an oval.
var corner_m: float = -1.0
var taper: float = 1.0
## The nozzles that feed it, by their index in the `ThrusterLayout`.
var nozzles: PackedInt32Array = PackedInt32Array()


## The mouths in a hardpoints document's `mouths` (`value`) for the nozzles `nozzle_names`. A malformed one, or one no nozzle feeds, is left out.
static func read_all(value: Variant, nozzle_names: PackedStringArray) -> Array[NozzleMouth]:
	var out: Array[NozzleMouth] = []
	if not (value is Array):
		return out
	for entry: Variant in value as Array:
		var mouth: NozzleMouth = _read(entry as Dictionary, nozzle_names) if entry is Dictionary else null
		if mouth != null:
			out.append(mouth)
	return out


static func _read(entry: Dictionary, nozzle_names: PackedStringArray) -> NozzleMouth:
	var half: Variant = entry.get("half_m")
	if not JsonFile.is_vec3(entry.get("position")) or not JsonFile.is_vec3(entry.get("exhaust")) or not (half is Array) or (half as Array).size() != 2:
		return null
	var out := NozzleMouth.new()
	out.name = str(entry.get("name", ""))
	out.position = JsonFile.vec3(entry["position"])
	out.exhaust = JsonFile.vec3(entry["exhaust"]).normalized()
	out.up = JsonFile.vec3(entry["up"]) if JsonFile.is_vec3(entry.get("up")) else Vector3.UP
	out.half_m = Vector2(float(half[0]), float(half[1]))
	out.corner_m = minf(float(entry["corner_m"]), minf(out.half_m.x, out.half_m.y)) if entry.has("corner_m") else -1.0
	out.taper = float(entry.get("taper", 1.0))
	for nozzle: Variant in entry.get("of", []) as Array:
		var index: int = nozzle_names.find(str(nozzle))
		if index >= 0:
			out.nozzles.append(index)
	var usable: bool = out.half_m.x > 0.0 and out.half_m.y > 0.0 and out.taper > 0.0 and out.exhaust.is_normalized()
	return out if usable and not out.nozzles.is_empty() else null


func is_oval() -> bool:
	return corner_m < 0.0


## The radius of a round nozzle as big as this mouth: what a plume's length goes by.
func radius_m() -> float:
	return sqrt(half_m.x * half_m.y)


## Its outline seen from astern, x to the right and y up, in halves of its width and height (an oval's is the unit circle), the way round
## a circle's angle runs.
func outline() -> PackedVector2Array:
	var out := PackedVector2Array()
	if is_oval():
		for i: int in OVAL_POINTS:
			out.append(Vector2.from_angle(TAU * float(i) / float(OVAL_POINTS)))
		return out
	for quarter: int in 4:
		var toward := Vector2(1.0 if quarter == 0 or quarter == 3 else -1.0, 1.0 if quarter < 2 else -1.0)
		for i: int in CORNER_POINTS:
			var turn: Vector2 = Vector2.from_angle(0.5 * PI * (float(quarter) + float(i) / float(CORNER_POINTS - 1))) * corner_m
			var at: Vector2 = (toward * (half_m - Vector2.ONE * corner_m) + turn) / half_m
			var tall: float = lerpf(2.0 / (1.0 + taper), 2.0 * taper / (1.0 + taper), 0.5 * (at.x + 1.0))
			out.append(Vector2(at.x, at.y * tall))
	return out


## Its axes: X across it to the right, Y the exhaust, Z down its height.
func basis() -> Basis:
	return PlumeMeshes.seat_basis(exhaust, up)
