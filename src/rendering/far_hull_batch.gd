class_name FarHullBatch
extends RefCounted
## Every far instance of one mesh in one material, whichever ships they belong to: one draw call of `FarHulls`. It is made of what
## its node on a body shows, and its own node is made hidden, before it has anything to draw (`FarHulls.expect`), or at the latest then.

## How opaque it is drawn: a far mesh coming in over the full hull has a batch for each step of its fade.
var opacity: float = 1.0
var mesh: Mesh = null
var node: MultiMeshInstance3D = null

var _override: Material = null
var _dark: bool = false
var _layers: int = 1
var _parameters: Dictionary = {}


## `p_mesh` as it is, in its own materials.
static func of_mesh(p_mesh: Mesh) -> FarHullBatch:
	var out := FarHullBatch.new()
	out.mesh = p_mesh
	return out


## `p_mesh` as `shown` draws it on a body, or with every glow on it out when `dark`.
static func of_node(shown: GeometryInstance3D, p_mesh: Mesh, dark: bool) -> FarHullBatch:
	var out: FarHullBatch = of_mesh(p_mesh)
	out._override = shown.material_override
	out._dark = dark
	out._layers = shown.layers
	for parameter: Dictionary in RenderingServer.instance_geometry_get_shader_parameter_list(shown.get_instance()):
		var value: Variant = shown.get_instance_shader_parameter(parameter["name"])
		# The coloring is each instance's own, and out here a drive's light rests.
		if value != null and parameter["name"] != HullSheenMaterial.VARIANT_PARAMETER and parameter["name"] != DriveLight.LEVELS:
			out._parameters[parameter["name"]] = value
	return out


## `p_mesh` in `material`.
static func of_material(p_mesh: Mesh, material: Material, dark: bool) -> FarHullBatch:
	var out: FarHullBatch = of_mesh(p_mesh)
	out._override = material
	out._dark = dark
	return out


## The same, part faded.
func faded(p_opacity: float) -> FarHullBatch:
	var out: FarHullBatch = of_mesh(mesh)
	out._override = _override
	out._dark = _dark
	out._layers = _layers
	out._parameters = _parameters
	out.opacity = p_opacity
	return out


## What two of them must share to be one draw call.
func key() -> Array:
	return [mesh.get_instance_id(), _override.get_instance_id() if _override != null else 0, _dark, _layers, _parameters, opacity]


## Makes the node that draws it, hidden. The core fills its multimesh (`tier_upload`), which the resource does not hear of.
func make_node() -> MultiMeshInstance3D:
	node = MultiMeshInstance3D.new()
	node.name = "Batch%d" % get_instance_id()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.layers = _layers
	node.visible = false
	node.transparency = 1.0 - opacity
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.use_custom_data = true
	node.multimesh.mesh = mesh
	node.material_override = _override
	if _dark:
		_darken()
	for parameter: StringName in _parameters:
		node.set_instance_shader_parameter(parameter, _parameters[parameter])
	return node


func _darken() -> void:
	if _override != null:
		var copy: Material = CapitalHulkLights.dark_copy(_override)
		node.material_override = copy if copy != null else _override
	elif mesh.get_surface_count() == 1:
		node.material_override = CapitalHulkLights.dark_copy(mesh.surface_get_material(0))
	else:
		node.multimesh.mesh = _dark_mesh(mesh)


# A mesh of several materials with every glow out.
static func _dark_mesh(lit: Mesh) -> Mesh:
	var copy := lit.duplicate() as Mesh
	for i: int in copy.get_surface_count():
		var material: Material = CapitalHulkLights.dark_copy(copy.surface_get_material(i))
		if material != null:
			copy.surface_set_material(i, material)
	return copy
