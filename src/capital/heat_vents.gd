class_name HeatVents
extends MultiMeshInstance3D
## Hot gas leaving a hull where its heat exchangers were (`CapitalOverheat`): a ragged cone out of each stump, one draw call a ship and none
## while nothing blows. Drawn only, it pushes nothing.

const SHADER: Shader = preload("res://assets/shaders/heat_vent.gdshader")
const RINGS: int = 8
const SIDES: int = 16
## Its mouth and its far end as shares of its length.
const MOUTH: float = 0.05
const END: float = 0.24


## A set of cones `long_m` long, one at each of `stumps` (its frame on the ship, +y the way out).
static func make(stumps: Array[Transform3D], long_m: float) -> HeatVents:
	var made := HeatVents.new()
	made.name = "HeatVents"
	var cone := CylinderMesh.new()
	cone.top_radius = END * long_m
	cone.bottom_radius = MOUTH * long_m
	cone.height = long_m
	cone.radial_segments = SIDES
	cone.rings = RINGS
	cone.cap_top = false
	cone.cap_bottom = false
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"long_m", long_m)
	cone.material = material
	made.multimesh = MultiMesh.new()
	made.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	made.multimesh.use_custom_data = true
	made.multimesh.mesh = cone
	made.multimesh.instance_count = stumps.size()
	for k: int in stumps.size():
		MultiMeshUpload.set_instance_transform(made.multimesh, k, stumps[k] * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5 * long_m, 0.0)))
		made.multimesh.set_instance_custom_data(k, Color(0.0, float(k), 0.0))
	made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	made.visible = false
	return made


## Gas leaves where `open` says, at `strength` (0 none, 1 the most).
func blow(open: Array[bool], strength: float) -> void:
	visible = strength > 0.0 and open.has(true)
	if visible:
		for k: int in multimesh.instance_count:
			multimesh.set_instance_custom_data(k, Color(strength if open[k] else 0.0, float(k), 0.0))
