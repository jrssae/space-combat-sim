class_name CapitalTipLights
extends MultiMeshInstance3D
## The small lights at the tips of a capital's masts and aerials: the lights of the role `tip` in `hardpoints.json`, each a soft point
## of its own color and radius. A lamp that size is under a pixel from a few hundred meters and flickers; a point keeps a floor on the
## screen and dims with distance instead (`RunningLightDimming`), so it stays steady near and far. Each has a wider, faint one round it, its glow. One draw call a ship, no
## light and no work per frame. They go out with a disabled ship's other lights, and with the ship's switch (`set_dark`). A light marked
## `drive` is part of the nearest engine's (the Primus's bright hearts): it is drawn at that engine's level (`set_engine_levels`), rests
## with the drive, and the switch leaves it on. One marked `blink` goes slowly on and off, all in step; the shader does it.

const ROLE: String = "tip"
const MARKER_SHADER: Shader = preload("res://assets/shaders/station_light_marker.gdshader")
## How far the points may reach past the box round their places, m.
const CULL_MARGIN_M: float = 50.0
## The glow round a point: how many times as wide, and its share of the point's brightness.
const GLOW_SIZE: float = 2.8
const GLOW_SHARE: float = 0.03
## The marker shader's `min_radius_px` and `gain`.
const MIN_RADIUS_PX: float = 2.0
const GAIN: float = 4.0

# Every ship shares one quad with one material.
static var _quad: QuadMesh = null

## Each point's place, m, in the ship's frame.
var places: PackedVector3Array = PackedVector3Array()
## Each point's color as built (linear) and, in the alpha, its radius, m: negative for one that blinks, as the shader reads it.
var tints: PackedColorArray = PackedColorArray()
## The share of their strength they burn at, 0 to 1.
var level: float = 1.0
## Whether the ship's outside lights are switched off.
var dark: bool = false
## Per point, the engine whose light it is part of, by its place in the hardpoints; -1 for a mast's.
var engines: PackedInt32Array = PackedInt32Array()
## The share of its light a coasting drive keeps, and each engine's level (all at rest until they are set).
var rest: float = 1.0

var _engine_levels := PackedFloat64Array()


## The tip lights in `hardpoints` (body frame), or null when it lists none. With `sections`, only those on `piece` of the ship; `origin` is
## the place of the node they hang on: a turning piece's pivot, so that its lights turn with it.
static func make(hardpoints: Dictionary, sections: CapitalSections = null, piece: String = CapitalSections.HULL, origin: Vector3 = Vector3.ZERO) -> CapitalTipLights:
	var tips: Array[Dictionary] = tips_of(hardpoints)
	if sections != null:
		tips = tips.filter(func(tip: Dictionary) -> bool: return sections.piece_of(str(tip.get("section", ""))) == piece)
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
	points.mesh = shared_quad()
	points.instance_count = 2 * tips.size()  # the points, then their glows
	for i: int in tips.size():
		var at: Array = tips[i]["position"]
		var c: Array = tips[i]["colour"]
		made.places.append(Vector3(float(at[0]), float(at[1]), float(at[2])) - origin)
		for k: int in [i, i + tips.size()]:
			MultiMeshUpload.set_instance_transform(points, k, Transform3D(Basis.IDENTITY, made.places[i]))
		made.tints.append(Color(float(c[0]), float(c[1]), float(c[2]), float(tips[i]["radius_m"]) * (-1.0 if bool(tips[i].get("blink", false)) else 1.0)))
		made.engines.append(_nearest_engine(hardpoints, made.places[i] + origin) if bool(tips[i].get("drive", false)) else -1)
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


static func _nearest_engine(hardpoints: Dictionary, place: Vector3) -> int:
	var out: int = -1
	var best: float = INF
	var list: Array = hardpoints.get("engines", [])
	for i: int in list.size():
		var at: Array = list[i]["position"]
		var off: float = place.distance_squared_to(Vector3(float(at[0]), float(at[1]), float(at[2])))
		if off < best:
			best = off
			out = i
	return out


## Whether any of them is part of an engine's light.
func has_drive() -> bool:
	for engine: int in engines:
		if engine >= 0:
			return true
	return false


## Draws the drive's lights at their engines' levels (`levels` in the hardpoints' order).
func set_engine_levels(levels: PackedFloat64Array) -> void:
	_engine_levels = levels.duplicate()
	_write()


## The lights at `p_level` of their strength (1 lit, 0 dark: the shader draws no dark point).
func set_level(p_level: float) -> void:
	level = clampf(p_level, 0.0, 1.0)
	_write()


## Puts the lights of the masts out with the ship's outside lights, or on again.
func set_dark(p_dark: bool) -> void:
	if p_dark != dark:
		dark = p_dark
		_write()


func _write() -> void:
	var points: PackedColorArray = point_tints()
	for i: int in points.size():
		multimesh.set_instance_custom_data(i, points[i])


## Every point drawn, the lights and then their glows: where it is, and what the shader reads for it.
func point_places() -> PackedVector3Array:
	return places + places


func point_tints() -> PackedColorArray:
	return _tints_at(_engine_levels)


## The same with every engine at rest, for the pictures all ships of a kind share.
func resting_tints() -> PackedColorArray:
	return _tints_at(PackedFloat64Array())


func _tints_at(engine_levels: PackedFloat64Array) -> PackedColorArray:
	var out := PackedColorArray()
	for i: int in tints.size():
		out.append(_drawn_at(i, engine_levels))
	for i: int in tints.size():
		var c: Color = out[i]
		out.append(Color(c.r * GLOW_SHARE, c.g * GLOW_SHARE, c.b * GLOW_SHARE, c.a * GLOW_SIZE))
	return out


## What the shader reads for point `index`: its color at the level it burns at, and its radius in the alpha.
func drawn(index: int) -> Color:
	return _drawn_at(index, _engine_levels)


func _drawn_at(index: int, engine_levels: PackedFloat64Array) -> Color:
	var c: Color = tints[index]
	var engine: int = engines[index]
	var share: float = level
	if engine >= 0:
		share *= engine_levels[engine] if engine < engine_levels.size() else rest
	elif dark:
		share = 0.0
	return Color(c.r * share, c.g * share, c.b * share, c.a)


## How far off point `tint` (its light as drawn, its radius in the alpha) still lights a pixel, m, in a view of no zoom (a projection of 1):
## the marker shader's own rule for what it drops, its floor `MIN_RADIUS_PX` on 1 080 lines.
static func seen_m(tint: Color) -> float:
	return absf(tint.a) * 540.0 / MIN_RADIUS_PX * sqrt(GAIN * maxf(tint.r, maxf(tint.g, tint.b)) / RunningLightDimming.CULL_PEAK)


## The quad and the material every light point is drawn with.
static func shared_quad() -> QuadMesh:
	if _quad == null:
		var material := ShaderMaterial.new()
		material.shader = MARKER_SHADER
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE  # the shader scales it to the point's radius
		_quad.material = material
	return _quad
