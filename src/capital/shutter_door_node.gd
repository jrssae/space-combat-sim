class_name ShutterDoorNode
extends BayDoorNode
## A roll-up bay door (M10-T22, Q58): its shutter's slats over the mouth, wound up into the hull's roll housing as it opens. A thin
## adapter; the rules are in `BayDoors`.

## The slats, as one instanced mesh.
var slats: MultiMeshInstance3D = null

static var _materials: Dictionary = {}  # the slats' material by colour
static var _dark: StandardMaterial3D = null

var _backing: MeshInstance3D = null


func _build(door: Dictionary, hall_lit: bool) -> void:
	var size: Array = door.get("size_m", [1.0, 1.0, 0.2]) as Array
	var slat := BoxMesh.new()
	slat.size = Vector3(float(size[0]), 1.0, float(size[2]))
	slat.material = _shared_material(BayDoors.colour_of(door))
	_add_slats(slat, maxi(int(door.get("slats", 1)), 1))
	_add_backing(size, slat.material as StandardMaterial3D if hall_lit else null)


# The slats' instanced mesh, `count` of `slat`.
func _add_slats(slat: Mesh, count: int) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = slat
	mm.instance_count = count
	slats = MultiMeshInstance3D.new()
	slats.name = "Slats"
	slats.multimesh = mm
	slats.visibility_range_end = DRAW_RANGE_M
	slats.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(slats)


# A shut door shows no light: a dark plate behind the slats blocks the lit hall seen through their grooves. With `inner` it is
# the door's inner face instead, in the hall's light alone: lit by the hall's lamp from inside, dark in the grooves outside.
func _add_backing(size: Array, inner: StandardMaterial3D = null) -> void:
	var plate := BoxMesh.new()
	plate.size = Vector3(float(size[0]), 1.0, 0.05)
	plate.material = inner if inner != null else _dark_material()
	_backing = MeshInstance3D.new()
	_backing.name = "Backing"
	_backing.mesh = plate
	_backing.visibility_range_end = DRAW_RANGE_M
	_backing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if inner != null:
		_backing.layers = LightRig.INTERIOR_LAYER
	add_child(_backing)


# Lays out the slats still out of the housing, and the dark plate behind them.
func _show_at(at: float) -> void:
	var shown: Array[Vector2] = BayDoors.slats(_door, at)
	for i: int in shown.size():
		MultiMeshUpload.set_instance_transform(slats.multimesh, i, Transform3D(Basis.from_scale(Vector3(1.0, shown[i].y, 1.0)), Vector3(0.0, shown[i].x, 0.0)))
	slats.multimesh.visible_instance_count = shown.size()
	visible = not shown.is_empty()
	var back: Vector2 = BayDoors.backing(_door, at)
	var depth: float = float((_door.get("size_m", [1.0, 1.0, 0.2]) as Array)[2])
	_backing.transform = Transform3D(Basis.from_scale(Vector3(1.0, maxf(back.y, 1e-3), 1.0)), Vector3(0.0, back.x, -0.5 * depth - 0.03))


static func _dark_material() -> StandardMaterial3D:
	if _dark == null:
		_dark = StandardMaterial3D.new()
		_dark.albedo_color = Color(0.03, 0.03, 0.035)
		_dark.roughness = 1.0
	return _dark


# One material per slat colour, shared by every door of that colour.
static func _shared_material(colour: Color) -> StandardMaterial3D:
	if not _materials.has(colour):
		var made := StandardMaterial3D.new()
		made.albedo_color = colour
		made.roughness = 0.5
		made.metallic = 0.45
		_materials[colour] = made
	return _materials[colour]
