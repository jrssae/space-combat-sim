class_name ShaderWarmup
extends Node
## Compiles the scene's shader pipelines behind the loading screen (M9-T22, AC18): without it the first frames in space compile
## them as each ship, the station and the effects first come into view, a freeze of hundreds of ms on Metal, every run.
##
## Main runs it once its build is done, while the loading screen is still the frame on screen: every item `WarmupGather` finds in
## the viewport is drawn in front of a camera of its own in the scenario's world, under its sky and light rig, plain, faded and
## mirrored (each its own pipeline), with an omni light on and then off (play has both), and the HUD's kinds of 2D shape
## (`WarmupCanvas`) over them, until the renderer stops compiling. The frames are drawn and never shown, and no game time passes.
## A node that builds what it draws when first needed (the scaled-space bodies, the far dots, the beams, the bolts) builds it
## first through `prepare_warmup()`.
##
## Console (§6.4): provider `warmup`.

## A node with this method builds what it will draw now, for the warm-up to find.
const PREPARE_METHOD: StringName = &"prepare_warmup"
## Drawn this far in front of the warm-up camera, m: every item at one point, inside the key star's nearest shadow cascade.
const DISTANCE_M: float = 20.0
## Every copy claims this much room, so none is culled: a mesh can lie far from its own origin (a station's section), and a
## pipeline compiles when its draw is recorded, whether or not it covers a pixel.
const UNCULLED := AABB(Vector3(-50000.0, -50000.0, -50000.0), Vector3(100000.0, 100000.0, 100000.0))
## A faded copy of each item: a fade (`transparency` above 0) draws an opaque material in the transparent pass.
const FADE: float = 0.5
## A light state is drawn until this many frames in a row compile nothing: specialisations land a frame or two after asked for.
const QUIET_FRAMES: int = 2
## At most this many frames per light state, and this long in all, ms: a renderer that keeps compiling cannot hold the load.
const MAX_FRAMES: int = 30
const MAX_MS: int = 4000
## The omni light's reach, m, comfortably round every copy.
const OMNI_RANGE_M: float = 200.0

## `done`, `not run` (no loading screen: a scripted start, a test), or why it was skipped (`headless`: nothing is drawn).
var result: String = "not run"
## Items drawn, frames drawn, how long it took (ms) and the pipelines compiled meanwhile.
var items: int = 0
var frames: int = 0
var ms: float = 0.0
var compiled: int = 0

var _viewport: Viewport = null
var _warmed: Dictionary = {}  # item key -> true


func _ready() -> void:
	DebugConsole.registry.register_provider(&"warmup", ConsoleVars.new({
		&"result": {"get": func() -> String: return result,
				"doc": "done; not run (no loading screen: a scripted start); or why it was skipped (headless)"},
		&"items": {"get": func() -> int: return items, "doc": "Distinct meshes and materials drawn"},
		&"frames": {"get": func() -> int: return frames, "doc": "Frames drawn behind the loading screen"},
		&"ms": {"get": func() -> float: return ms, "unit": "ms", "doc": "The loading screen's added time"},
		&"compiled": {"get": func() -> int: return compiled, "doc": "Pipelines compiled during the warm-up"},
		&"missed": {"get": missed, "doc": "What the viewport draws now that the warm-up did not, by node name (a gap to close)"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Draws everything in `scene`'s viewport until the renderer stops compiling. Returns `result`.
func run(scene: Node) -> String:
	if RenderStatus.renderer() == RenderStatus.RENDERER_HEADLESS:
		result = "headless"
		return result
	var viewport: Viewport = scene.get_viewport()
	var world: World3D = viewport.find_world_3d() if viewport != null else null
	if world == null:
		result = "no world"
		return result
	var started_us: int = Time.get_ticks_usec()  # profiling readout only, never gameplay time
	var before: int = _total(PipelineTally.read_monitors())
	_prepare(viewport)
	# The whole viewport, not only the scene: pools kept by the autoloads (the hit flashes) draw in the same world.
	var gathered: Array[Dictionary] = WarmupGather.gather(viewport, world)
	items = gathered.size()
	_viewport = viewport
	var instances: Array[RID] = []
	var stand_ins: Array[RID] = []
	var at := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -DISTANCE_M))
	# A mirrored node (a negative scale) is drawn with its faces' culling flipped: a pipeline of its own.
	var mirrored := Transform3D(Basis.from_scale(Vector3(-1.0, 1.0, 1.0)), at.origin)
	for item: Dictionary in gathered:
		_warmed[WarmupGather.key_of(item)] = true
		_settle(item["materials"])
		var bases: Array[RID] = [item["base"]]
		if item.has("instanced"):
			var made: Array[RID] = _stand_ins(item["instanced"])
			stand_ins.append_array(made)
			bases.append_array(made)
		for base: RID in bases:
			for pose: Transform3D in [at, mirrored]:
				for fade: float in [0.0, FADE]:
					instances.append(_instance(base, item, world.scenario, pose, fade))
	var omni: RID = RenderingServer.omni_light_create()
	RenderingServer.light_set_param(omni, RenderingServer.LIGHT_PARAM_RANGE, OMNI_RANGE_M)
	RenderingServer.light_set_cull_mask(omni, LightRig.SLOT_CULL_MASK | LightRig.INTERIOR_LAYER)
	instances.append(RenderingServer.instance_create2(omni, world.scenario))
	RenderingServer.instance_set_transform(instances.back(), Transform3D(Basis.IDENTITY, Vector3(0.0, 2.0, -DISTANCE_M + 5.0)))
	var shapes: RID = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(shapes, viewport.find_world_2d().canvas)
	var kept: Array[Resource] = WarmupCanvas.fill(shapes)
	var camera: RID = RenderingServer.camera_create()
	RenderingServer.camera_set_perspective(camera, 70.0, 0.05, 100000.0)
	var shown: Camera3D = viewport.get_camera_3d()
	RenderingServer.viewport_attach_camera(viewport.get_viewport_rid(), camera)
	frames = 0
	for lit: bool in [true, false]:
		RenderingServer.instance_set_visible(instances.back(), lit)
		_draw_until_quiet(started_us)
	RenderingServer.viewport_attach_camera(viewport.get_viewport_rid(), shown.get_camera_rid() if shown != null else RID())
	# The instances before what they draw.
	for rid: RID in instances + stand_ins + [omni, camera, shapes]:
		RenderingServer.free_rid(rid)
	kept.clear()
	# Then the scene as play first sees it, through its own camera: on a cold shader cache this takes the sky's and the
	# post effects' first frame off play's.
	_draw_until_quiet(started_us)
	compiled = _total(PipelineTally.read_monitors()) - before
	ms = (Time.get_ticks_usec() - started_us) / 1000.0
	result = "done"
	print("[warmup] %d items, %d frames, %d pipelines, %.0f ms" % [items, frames, compiled, ms])
	return result


## The viewport's items now that the warm-up did not draw, by node name; "none" when it drew them all.
func missed() -> String:
	if _viewport == null or not is_instance_valid(_viewport):
		return "none"
	var names := PackedStringArray()
	for item: Dictionary in WarmupGather.gather(_viewport, _viewport.find_world_3d()):
		if not _warmed.has(WarmupGather.key_of(item)):
			names.append(item["source"])
	return "none" if names.is_empty() else " ".join(names)


# Frames are drawn, not shown, until `QUIET_FRAMES` in a row compile nothing.
func _draw_until_quiet(started_us: int) -> void:
	var quiet: int = 0
	var drawn: int = 0
	var last: int = _total(PipelineTally.read_monitors())
	while quiet < QUIET_FRAMES and drawn < MAX_FRAMES and (Time.get_ticks_usec() - started_us) / 1000 < MAX_MS:
		RenderingServer.force_draw(false, 0.0)
		drawn += 1
		var now: int = _total(PipelineTally.read_monitors())
		quiet = quiet + 1 if now == last else 0
		last = now
	frames += drawn


# Calls `PREPARE_METHOD` on every node under `root` that has it, after the walk: one may add children.
static func _prepare(root: Node) -> void:
	var found: Array[Node] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.has_method(PREPARE_METHOD):
			found.append(node)
		stack.append_array(node.get_children(true))
	for node: Node in found:
		node.call(PREPARE_METHOD)


# A material changed while the scene was built (a tint, a flag) makes its new shader at the end of the frame, after the warm-up
# would have drawn the old one; asking for its RID makes it now.
static func _settle(materials: Array) -> void:
	for material: Material in materials:
		material.get_rid()


# One-instance multimeshes in the format of `instanced`, one per mesh: an empty multimesh or an idle particle system draws nothing.
static func _stand_ins(instanced: Dictionary) -> Array[RID]:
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


static func _instance(base: RID, item: Dictionary, scenario: RID, at: Transform3D, fade: float) -> RID:
	var instance: RID = RenderingServer.instance_create2(base, scenario)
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


static func _total(counts: Dictionary) -> int:
	var sum: int = 0
	for source: StringName in PipelineTally.SOURCES:
		sum += int(counts[source])
	return sum
