class_name MotionPlumes
extends MultiMeshInstance3D
## The thrust plumes of a small craft that flies a set path (`MotionDriveLight`): one at each of its nozzles, as long and as bright as that
## nozzle's level, all in one draw call. Their look is the fighters' (`PlumeMeshes`).

## A plume's radius and length at full thrust for its nozzle's radius.
const RADIUS_PER_NOZZLE: float = 1.8
const LENGTH_PER_NOZZLE: float = 18.0
const HIDE_BELOW: float = 0.01

var _seats: Array[Transform3D] = []
var _radii := PackedFloat32Array()
var _engines := PackedInt32Array()


func _init() -> void:
	name = "Plumes"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	visible = false


## A plume at `at` blowing along `exhaust` out of a nozzle of `radius_m`, at the level of engine `engine`.
func add_nozzle(at: Vector3, exhaust: Vector3, radius_m: float, engine: int) -> void:
	_seats.append(Transform3D(PlumeMeshes.plume_basis(exhaust), at))
	_radii.append(radius_m)
	_engines.append(engine)


## Makes the draw call for the nozzles added.
func build() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = PlumeMeshes.plume_mesh()
	mm.instance_count = _seats.size()
	multimesh = mm
	material_override = PlumeMeshes.instanced_material(ThrusterVisuals.DEFAULT_GLOW_COLOR)


## Shows each plume at its engine's level, 0 to 1.
func show_levels(levels: PackedFloat64Array) -> void:
	var lit: bool = false
	for level: float in levels:
		lit = lit or level >= HIDE_BELOW
	visible = lit
	if not lit:
		return
	for i: int in _seats.size():
		var level: float = levels[_engines[i]]
		var wide: float = _radii[i] * RADIUS_PER_NOZZLE * lerpf(ThrusterVisuals.MIN_RADIUS_FRACTION, 1.0, level)
		var size := Vector3(wide, _radii[i] * LENGTH_PER_NOZZLE * maxf(level, HIDE_BELOW), wide)
		MultiMeshUpload.set_instance_transform(multimesh, i, Transform3D(_seats[i].basis * Basis.from_scale(size), _seats[i].origin))
		multimesh.set_instance_color(i, Color(1.0, 1.0, 1.0, level if level >= HIDE_BELOW else 0.0))
