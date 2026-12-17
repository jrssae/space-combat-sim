class_name BayGlowNode
extends MeshInstance3D
## The dim glow in the corners of one bay's hall (the rules are in `BayGlow`): patches of added colour on the hall's walls,
## unlit, with no lamp, shown as far as the bay's door is open (`set_level`) and hidden while it is shut.

## The bay whose hall it glows in.
var bay: String = ""
## How far it is shown, 0 (hidden) to 1.
var level: float = 0.0
var _colour: Color = Color.RED
var _material: StandardMaterial3D = null


## The glow of one `corner_glow` light of `hardpoints.json`, hidden, in the hull's frame; null when it has no patch.
static func create(glow: Dictionary) -> BayGlowNode:
	var built: Dictionary = BayGlow.patches(glow)
	var vertices: PackedVector3Array = built["vertices"]
	if vertices.is_empty():
		return null
	var colours := PackedColorArray()
	for share: float in built["levels"] as PackedFloat32Array:
		colours.append(Color(share, share, share))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := BayGlowNode.new()
	node.bay = str(glow.get("name", "")).trim_suffix("_glow")
	node.name = "Glow%s" % node.bay.to_pascal_case().validate_node_name()
	node.mesh = mesh
	var c: Array = glow.get("colour", [1.0, 0.0, 0.0]) as Array
	node._colour = Color(float(c[0]), float(c[1]), float(c[2])) * float(glow.get("level", 1.0))
	node._material = StandardMaterial3D.new()
	node._material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	node._material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	node._material.vertex_color_use_as_albedo = true
	node._material.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = node._material
	var at: Array = glow.get("position", [0.0, 0.0, 0.0]) as Array
	node.position = Vector3(float(at[0]), float(at[1]), float(at[2]))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = BayDoorNode.DRAW_RANGE_M
	node.set_level(0.0)
	return node


## Shows the glow `amount` of the way (0 hidden, 1 full): as far as its bay's door is open.
func set_level(amount: float) -> void:
	level = clampf(amount, 0.0, 1.0)
	visible = level > 0.0
	_material.albedo_color = Color(_colour.r * level, _colour.g * level, _colour.b * level)


## The colour it adds in a corner now.
func shown_colour() -> Color:
	return _material.albedo_color
