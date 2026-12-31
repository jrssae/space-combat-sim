class_name MouthPlumes
extends MultiMeshInstance3D
## The main plumes of a ship whose hardpoints describe its openings (`NozzleMouth`): each has its mouth's outline, and there is one a mouth,
## however many nozzles feed it. All the mouths of one outline are one draw call, near and far, for the player's ship and any other; they
## shine at their nozzles' levels and none is drawn while the drive is out. Made by `ThrusterVisuals`, which then draws no round plume at
## those nozzles and keeps their lights.

## Floats per instance in the multimesh buffer: a 3x4 transform and a color, whose alpha is the level.
const STRIDE: int = 16

var mouths: Array[NozzleMouth] = []
var _buffer := PackedFloat32Array()
# Per mouth: its axes, and half its plume's width, its length and half its height at full thrust.
var _seats: Array[Basis] = []
var _sizes := PackedVector3Array()


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


## Plumes on `parent` for the mouths of `layout`, one node an outline. `per_nozzle`: a plume's width for its mouth's; `length_m`: the length
## of a Starfury-sized one.
static func on(parent: Node3D, layout: ThrusterLayout, per_nozzle: float, length_m: float, color: Color) -> Array[MouthPlumes]:
	var by_mesh: Dictionary[Mesh, MouthPlumes] = {}
	for mouth: NozzleMouth in layout.mouths:
		var mesh: Mesh = PlumeMeshes.mouth_mesh(mouth)
		if not by_mesh.has(mesh):
			by_mesh[mesh] = MouthPlumes.new()
			by_mesh[mesh].name = "MouthPlumes%d" % by_mesh.size()
		var size: float = ThrusterVisuals.plume_scale(mouth.radius_m(), ThrusterVisuals.REFERENCE_MAIN_NOZZLE_M)
		by_mesh[mesh]._add(mouth, Vector3(mouth.half_m.x * per_nozzle, length_m * size, mouth.half_m.y * per_nozzle))
	var out: Array[MouthPlumes] = []
	for mesh: Mesh in by_mesh:
		by_mesh[mesh]._build(mesh, color)
		parent.add_child(by_mesh[mesh])
		out.append(by_mesh[mesh])
	return out


func _add(mouth: NozzleMouth, size: Vector3) -> void:
	mouths.append(mouth)
	_seats.append(mouth.basis())
	_sizes.append(size)


func _build(mesh: Mesh, color: Color) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = mouths.size()
	multimesh = mm
	material_override = PlumeMeshes.instanced_material(color)
	_buffer.resize(mouths.size() * STRIDE)


## Half a plume's width, its length and half its height at full thrust, m.
func size_of(index: int) -> Vector3:
	return _sizes[index]


## The pose, scale included, the plume of `mouths[index]` was last drawn with, in the ship's frame.
func pose(index: int) -> Transform3D:
	var b: int = index * STRIDE
	return Transform3D(Vector3(_buffer[b], _buffer[b + 4], _buffer[b + 8]), Vector3(_buffer[b + 1], _buffer[b + 5], _buffer[b + 9]),
			Vector3(_buffer[b + 2], _buffer[b + 6], _buffer[b + 10]), Vector3(_buffer[b + 3], _buffer[b + 7], _buffer[b + 11]))


## The level the plume of `mouths[index]` was last drawn at, 0 for one that is out.
func level(index: int) -> float:
	return _buffer[index * STRIDE + STRIDE - 1]


## The plumes at their nozzles' of all the ship's plumes' `levels` (0 to 1), out below `hide_below`.
func shine(levels: PackedFloat64Array, hide_below: float) -> void:
	var lit: bool = false
	for i: int in mouths.size():
		var burning: float = 0.0
		for nozzle: int in mouths[i].nozzles:
			burning += levels[nozzle] / float(mouths[i].nozzles.size())
		var shown: float = maxf(burning, hide_below)
		var wide: float = lerpf(ThrusterVisuals.MIN_RADIUS_FRACTION, 1.0, shown)
		var seat: Basis = _seats[i] * Basis.from_scale(_sizes[i] * Vector3(wide, shown, wide))
		var at: Vector3 = mouths[i].position
		var row := PackedFloat32Array([seat.x.x, seat.y.x, seat.z.x, at.x, seat.x.y, seat.y.y, seat.z.y, at.y, seat.x.z, seat.y.z, seat.z.z, at.z,
				1.0, 1.0, 1.0, burning if burning >= hide_below else 0.0])
		for k: int in STRIDE:
			_buffer[i * STRIDE + k] = row[k]
		lit = lit or burning >= hide_below
	visible = lit
	if lit:
		MultiMeshUpload.set_buffer(multimesh, _buffer)
