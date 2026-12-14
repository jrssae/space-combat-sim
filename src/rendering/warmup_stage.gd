class_name WarmupStage
extends RefCounted
## Where the shader warm-up draws its items (`WarmupGather`): a camera of its own in the scenario's world, under its sky and light
## rig, and an omni light to switch on and off (play has both). Each item stands before the camera plain, faded and mirrored, each
## its own pipeline. Everything goes straight to the renderer; no node is added.

## Drawn this far in front of the warm-up camera, m: every item at one point, inside the key star's nearest shadow cascade.
const DISTANCE_M: float = 20.0
## Every copy claims this much room, so none is culled: a mesh can lie far from its own origin (a station's section), and a
## pipeline compiles when its draw is recorded, whether or not it covers a pixel.
const UNCULLED := AABB(Vector3(-50000.0, -50000.0, -50000.0), Vector3(100000.0, 100000.0, 100000.0))
## A faded copy of each item: a fade (`transparency` above 0) draws an opaque material in the transparent pass.
const FADE: float = 0.5
## The omni light's reach, m, comfortably round every copy.
const OMNI_RANGE_M: float = 200.0

var _viewport: Viewport = null
var _scenario: RID = RID()
var _camera: RID = RID()
var _omni: RID = RID()
var _omni_instance: RID = RID()
var _instances: Array[RID] = []
var _stand_ins: Array[RID] = []


## Sets the stage in `viewport`, which draws through its camera until `close`.
func open(viewport: Viewport, scenario: RID) -> void:
	_viewport = viewport
	_scenario = scenario
	_omni = RenderingServer.omni_light_create()
	RenderingServer.light_set_param(_omni, RenderingServer.LIGHT_PARAM_RANGE, OMNI_RANGE_M)
	RenderingServer.light_set_cull_mask(_omni, LightRig.SLOT_CULL_MASK | LightRig.INTERIOR_LAYER)
	_omni_instance = RenderingServer.instance_create2(_omni, scenario)
	RenderingServer.instance_set_transform(_omni_instance, Transform3D(Basis.IDENTITY, Vector3(0.0, 2.0, -DISTANCE_M + 5.0)))
	_camera = RenderingServer.camera_create()
	RenderingServer.camera_set_perspective(_camera, 70.0, 0.05, 100000.0)
	RenderingServer.viewport_attach_camera(viewport.get_viewport_rid(), _camera)


## Puts `items` before the camera. Not `shown`, the next frame only queues their shaders and does not wait for them.
func enter(items: Array[Dictionary], shown: bool) -> void:
	var at := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -DISTANCE_M))
	# A mirrored node (a negative scale) is drawn with its faces' culling flipped: a pipeline of its own.
	var mirrored := Transform3D(Basis.from_scale(Vector3(-1.0, 1.0, 1.0)), at.origin)
	for item: Dictionary in items:
		_settle(item["materials"])
		var bases: Array[RID] = [item["base"]]
		if item.has("instanced"):
			var made: Array[RID] = _make_stand_ins(item["instanced"])
			_stand_ins.append_array(made)
			bases.append_array(made)
		for base: RID in bases:
			for pose: Transform3D in [at, mirrored]:
				for fade: float in [0.0, FADE]:
					_instances.append(_make_instance(base, item, pose, fade))
	for instance: RID in _instances if not shown else [] as Array[RID]:
		RenderingServer.instance_set_visible(instance, false)


func light(on: bool) -> void:
	RenderingServer.instance_set_visible(_omni_instance, on)


## Takes the items off again.
func clear() -> void:
	# The instances before what they draw.
	for rid: RID in _instances + _stand_ins:
		RenderingServer.free_rid(rid)
	_instances.clear()
	_stand_ins.clear()


## Strikes the stage: the viewport draws through its own camera again.
func close() -> void:
	clear()
	var shown: Camera3D = _viewport.get_camera_3d()
	RenderingServer.viewport_attach_camera(_viewport.get_viewport_rid(), shown.get_camera_rid() if shown != null else RID())
	for rid: RID in [_omni_instance, _omni, _camera]:
		RenderingServer.free_rid(rid)


# A material changed while the scene was built (a tint, a flag) makes its new shader at the end of the frame, after the warm-up
# would have drawn the old one; asking for its RID makes it now.
static func _settle(materials: Array) -> void:
	for material: Material in materials:
		material.get_rid()


# One-instance multimeshes in the format of `instanced`, one per mesh: an empty multimesh or an idle particle system draws nothing.
static func _make_stand_ins(instanced: Dictionary) -> Array[RID]:
	var out: Array[RID] = []
	for mesh: RID in instanced["meshes"]:
		var multimesh: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_allocate_data(multimesh, 1, instanced["format"], instanced["colors"], instanced["custom"])
		RenderingServer.multimesh_set_mesh(multimesh, mesh)
		if instanced["format"] == MultiMesh.TRANSFORM_2D:
			RenderingServer.multimesh_instance_set_transform_2d(multimesh, 0, Transform2D.IDENTITY)
		else:
			RenderingServer.multimesh_instance_set_transform(multimesh, 0, Transform3D.IDENTITY)
		if instanced["colors"]:
			RenderingServer.multimesh_instance_set_color(multimesh, 0, Color.WHITE)
		out.append(multimesh)
	return out


func _make_instance(base: RID, item: Dictionary, at: Transform3D, fade: float) -> RID:
	var instance: RID = RenderingServer.instance_create2(base, _scenario)
	RenderingServer.instance_set_transform(instance, at)
	RenderingServer.instance_set_custom_aabb(instance, UNCULLED)
	RenderingServer.instance_set_layer_mask(instance, item["layers"])
	RenderingServer.instance_geometry_set_cast_shadows_setting(instance, item["shadow"])
	RenderingServer.instance_geometry_set_transparency(instance, fade)
	if (item["override"] as RID).is_valid():
		RenderingServer.instance_geometry_set_material_override(instance, item["override"])
	if (item["overlay"] as RID).is_valid():
		RenderingServer.instance_geometry_set_material_overlay(instance, item["overlay"])
	var surfaces: Array = item["surfaces"]
	for i: int in surfaces.size():
		if (surfaces[i] as RID).is_valid():
			RenderingServer.instance_set_surface_override_material(instance, i, surfaces[i])
	return instance
