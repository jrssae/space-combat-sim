class_name JetHalos
extends MultiMeshInstance3D
## The soft round glow about a ship's braking jets, seen from every side: one billboard a jet, all in one draw call, each shining at
## its jet's level and none drawn while every jet is out. Made by `ThrusterVisuals` for a ship whose jets have a color of their own.

## A halo's radius over its jet's, and how bright it is beside the jet's own color.
const RADIUS_SHARE: float = 6.0
const STRENGTH: float = 0.42
## How far out along the exhaust it stands, in jet radii: clear of the nozzle's rim.
const OUT_SHARE: float = 0.7

## Floats per instance in the multimesh buffer: a 3x4 transform and a color, whose alpha is the level.
const STRIDE: int = 16

# The jets' places among the ship's plumes.
var _plumes := PackedInt32Array()
var _buffer := PackedFloat32Array()


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


## Halos on `parent` about the braking jets of `layout` that are `drawn`, of `radii` (an entry a plume, `ThrusterVisuals`' order) and `color`.
static func about(parent: Node3D, layout: ThrusterLayout, drawn: PackedByteArray, radii: PackedFloat64Array, color: Color) -> JetHalos:
	var out := JetHalos.new()
	out.name = "JetHalos"
	for i: int in layout.nozzle_count():
		if not ThrusterLayout.is_main_group(layout.nozzle_groups[i]) and drawn[i] != 0:
			var size: float = radii[i] * 2.0 * RADIUS_SHARE
			var at: Vector3 = layout.nozzle_positions[i] + layout.nozzle_exhausts[i].normalized() * radii[i] * OUT_SHARE
			out._plumes.append(i)
			out._buffer.append_array(PackedFloat32Array([size, 0.0, 0.0, at.x, 0.0, size, 0.0, at.y, 0.0, 0.0, size, at.z, 1.0, 1.0, 1.0, 0.0]))
	var copy := PlumeMeshes.tinted(PlumeMeshes.CORE_MATERIAL, color * STRENGTH) as StandardMaterial3D
	copy.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	copy.billboard_keep_scale = true
	copy.vertex_color_use_as_albedo = true
	out.material_override = copy
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = PlumeMeshes.core_mesh()
	mm.instance_count = out._plumes.size()
	out.multimesh = mm
	parent.add_child(out)
	return out


## The halos at their jets' of all the ship's plumes' `levels` (0 to 1).
func shine(levels: PackedFloat64Array) -> void:
	var lit: bool = false
	for k: int in _plumes.size():
		var level: float = levels[_plumes[k]]
		_buffer[k * STRIDE + STRIDE - 1] = level
		lit = lit or level > 0.01
	visible = lit
	if lit:
		MultiMeshUpload.set_buffer(multimesh, _buffer)
