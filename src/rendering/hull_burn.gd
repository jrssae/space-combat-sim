class_name HullBurn
extends RefCounted
## Fire that eats through a hull's skin: holes with glowing rims that grow with one number, 0 (whole) to 1 (gone), a drawn mesh's own
## (`hull_burn.gdshaderinc`). Works on any mesh in the plain hull paint (`HullPaintMaterial`) and on the torn metal inside a break-up
## chunk (`TornMetalMaterial`); a surface in another material stays whole. The first time a mesh burns or its lights fail, its materials are
## swapped for their burning twins, which each material keeps for all its meshes: a hull that never burns draws with the shader it
## always had.

const LEVEL: StringName = &"burn"
const LIGHTS: StringName = &"burn_lights"
const FROM: StringName = &"burn_from"
const PAINT: Shader = preload("res://assets/shaders/hull_paint_burning.gdshader")
const TORN: Shader = preload("res://assets/shaders/hull_torn_burning.gdshader")


## Burns `node` to `level` with its lights at `lights` (0 to 1); `rim` is the color of the holes' glowing edges, `from` where the fire starts
## (the hull's space) and, in w, how far it spreads (`BreakupFire.spreads`).
static func burn(node: MeshInstance3D, level: float, lights: float, rim: Color, from: Vector4 = Vector4.ZERO) -> void:
	if node == null or node.mesh == null:
		return
	if not node.has_meta(LEVEL):
		if level <= 0.0 and lights >= 1.0:
			return
		for i: int in node.mesh.get_surface_count():
			var twin: ShaderMaterial = twin_of(node.get_active_material(i), rim)
			if twin != null:
				node.set_surface_override_material(i, twin)
		node.set_instance_shader_parameter(FROM, from)
		node.set_meta(LEVEL, true)
	node.set_instance_shader_parameter(LEVEL, clampf(level, 0.0, 1.0))
	node.set_instance_shader_parameter(LIGHTS, clampf(lights, 0.0, 1.0))


## The burning twin of `material` with edges of `rim`, or null for one that cannot burn.
static func twin_of(material: Material, rim: Color) -> ShaderMaterial:
	var shader: Shader = _burning(material)
	if shader == null:
		return null
	var key := StringName("burning_%s" % rim.to_html(false))
	if not material.has_meta(key):
		var twin := material.duplicate() as ShaderMaterial
		twin.shader = shader
		twin.set_shader_parameter(&"burn_rim", rim)
		material.set_meta(key, twin)
	return material.get_meta(key)


static func _burning(material: Material) -> Shader:
	if HullPaintMaterial.is_paint(material):
		return PAINT
	if material is ShaderMaterial and (material as ShaderMaterial).shader == TornMetalMaterial.SHADER:
		return TORN
	return null
