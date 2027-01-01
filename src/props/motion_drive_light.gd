class_name MotionDriveLight
extends RefCounted
## The light in the nozzles of a craft that flies a set path instead of by its engines (a maintenance bot, a cargo pod): `DriveLight`
## at the levels its motion would need. The nozzles that push it on light while it speeds up, those that hold it back while it brakes,
## and all are dark while it coasts, holds still or stands in a line-up. The nozzles across its nose stay dark: nothing here says when
## it turns.

## The change of speed that takes a nozzle's full light, m/s^2: what bots and pods speed up and brake at.
const FULL_MPS2: float = 4.0
## How fast a light comes and goes, of its full strength a second, so a step in the speed is no flash.
const RATE: float = 5.0

## Each way the craft's nozzles blow, in its own frame, and that way's level.
var exhausts := PackedVector3Array()
var levels := PackedFloat64Array()

## The plumes at its nozzles; null for a craft that shows none.
var plumes: MotionPlumes = null

var _light: DriveLight = null
var _speed_mps: float = 0.0


## The light of the craft drawn by `nodes`, its nozzles read from its `hardpoints`; null for one that paints none. With `plumes_on`
## its nozzles blow plumes too, drawn by a child of that node.
static func on(nodes: Array[MeshInstance3D], hardpoints: Dictionary, plumes_on: Node3D = null) -> MotionDriveLight:
	var out := MotionDriveLight.new()
	out.plumes = MotionPlumes.new() if plumes_on != null else null
	var places: PackedVector3Array = out._read(hardpoints)
	out._light = DriveLight.on(nodes, places, 0.0)
	if out._light == null:
		if out.plumes != null:
			out.plumes.free()
		return null
	if out.plumes != null:
		out.plumes.build()
		plumes_on.add_child(out.plumes)
	out._show()
	return out


## Follows the craft `delta` seconds on, now flying `nose_mps` toward its nose (negative while it backs).
func follow(nose_mps: float, delta: float) -> void:
	if delta <= 0.0:
		return
	var push: float = (nose_mps - _speed_mps) / delta / FULL_MPS2
	_speed_mps = nose_mps
	for i: int in levels.size():
		levels[i] = move_toward(levels[i], clampf(push * exhausts[i].z, 0.0, 1.0), RATE * delta)  # the nose is -Z
	_show()


## Dark at once, at `nose_mps`: the craft comes out of the hull it was hidden in.
func reset(nose_mps: float) -> void:
	_speed_mps = nose_mps
	levels.fill(0.0)
	_show()


func _show() -> void:
	_light.show_levels(levels)
	if plumes != null:
		plumes.show_levels(levels)


# The nozzles that blow the same way count as one engine, at their middle.
func _read(hardpoints: Dictionary) -> PackedVector3Array:
	var nozzles: Array = (hardpoints.get("rcs", []) as Array).duplicate()
	if hardpoints.has("main_thruster"):
		nozzles.append(hardpoints["main_thruster"])
	var sums := PackedVector3Array()
	var counts := PackedInt32Array()
	for nozzle: Dictionary in nozzles:
		var at: Array = nozzle["position"]
		var blows: Array = nozzle["exhaust"]
		var way := Vector3(float(blows[0]), float(blows[1]), float(blows[2])).normalized()
		var k: int = exhausts.find(way)
		if k < 0:
			k = exhausts.size()
			exhausts.append(way)
			sums.append(Vector3.ZERO)
			counts.append(0)
		sums[k] += Vector3(float(at[0]), float(at[1]), float(at[2]))
		counts[k] += 1
		if plumes != null:
			plumes.add_nozzle(Vector3(float(at[0]), float(at[1]), float(at[2])), way, float(nozzle.get("radius", 0.05)), k)
	for k: int in sums.size():
		sums[k] /= counts[k]
	levels.resize(exhausts.size())
	return sums
