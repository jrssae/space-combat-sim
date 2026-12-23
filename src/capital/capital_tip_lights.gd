class_name CapitalTipLights
extends MultiMeshInstance3D
## The small lights at the tips of a capital's masts and aerials: the lights of the role `tip` in `hardpoints.json`, each a soft point
## of its own color and radius. A lamp that size is under a pixel from a few hundred meters and flickers; a point keeps a floor on the
## screen and dims with distance instead (`RunningLightDimming`), so it stays steady near and far. Each has a wider, faint one round it, its glow. One draw call a ship, no
## light and no work per frame. They go out with a disabled ship's other lights.

const ROLE: String = "tip"
const MARKER_SHADER: Shader = preload("res://assets/shaders/station_light_marker.gdshader")
## How far the points may reach past the box round their places, m.
const CULL_MARGIN_M: float = 50.0
## The glow round a point: how many times as wide, and its share of the point's brightness.
const GLOW_SIZE: float = 2.8
const GLOW_SHARE: float = 0.03

# Every ship shares one quad with one material.
static var _quad: QuadMesh = null

## Each point's place, m, in the ship's frame.
var places: PackedVector3Array = PackedVector3Array()
## Each point's color as built (linear) and, in the alpha, its radius, m.
var tints: PackedColorArray = PackedColorArray()
## The share of their strength they burn at, 0 to 1.
var level: float = 1.0


## The tip lights in `hardpoints` (body frame), or null when it lists none.
static func make(hardpoints: Dictionary) -> CapitalTipLights:
	var tips: Array[Dictionary] = tips_of(hardpoints)
	if tips.is_empty():
		return null
	var made := CapitalTipLights.new()
	made.name = "TipLights"
	made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	made.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	made.extra_cull_margin = CULL_MARGIN_M
	var points := MultiMesh.new()
	points.transform_format = MultiMesh.TRANSFORM_3D
	points.use_custom_data = true
	points.mesh = _shared_quad()
	points.instance_count = 2 * tips.size()  # the points, then their glows
	for i: int in tips.size():
		var at: Array = tips[i]["position"]
		var c: Array = tips[i]["colour"]
		made.places.append(Vector3(float(at[0]), float(at[1]), float(at[2])))
		for k: int in [i, i + tips.size()]:
			MultiMeshUpload.set_instance_transform(points, k, Transform3D(Basis.IDENTITY, made.places[i]))
		made.tints.append(Color(float(c[0]), float(c[1]), float(c[2]), float(tips[i]["radius_m"])))
	made.multimesh = points
	made.set_level(1.0)
	return made


## The lights at the tips in a hardpoints dictionary.
static func tips_of(hardpoints: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for light: Variant in hardpoints.get("lights", []) if hardpoints.get("lights") is Array else []:
		if light is Dictionary and str((light as Dictionary).get("role", "")) == ROLE:
			out.append(light)
	return out


## The lights at `p_level` of their strength (1 lit, 0 dark: the shader draws no dark point).
func set_level(p_level: float) -> void:
	level = clampf(p_level, 0.0, 1.0)
	for i: int in tints.size():
		var c: Color = drawn(i)
		multimesh.set_instance_custom_data(i, c)
		multimesh.set_instance_custom_data(i + tints.size(), Color(c.r * GLOW_SHARE, c.g * GLOW_SHARE, c.b * GLOW_SHARE, c.a * GLOW_SIZE))


## What the shader reads for point `index`: its color at the level it burns at, and its radius in the alpha.
func drawn(index: int) -> Color:
	var c: Color = tints[index]
	return Color(c.r * level, c.g * level, c.b * level, c.a)


static func _shared_quad() -> QuadMesh:
	if _quad == null:
		var material := ShaderMaterial.new()
		material.shader = MARKER_SHADER
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE  # the shader scales it to the point's radius
		_quad.material = material
	return _quad
