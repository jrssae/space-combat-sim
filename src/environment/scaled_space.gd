class_name ScaledSpace
extends Node3D
## The scaled-space layer (M6-T10, D68): the star and the planets, drawn where they truly are in the sky and as large as they
## truly look, from anywhere in the local space and after any rebase. Each body is a small stand-in sphere a few km from the
## camera (`ScaledPlacement`), re-placed every frame from the ephemeris at sim time and the drawn camera, so no far position
## reaches the GPU. The layer shares the near world's camera and pass; its shader pins its depth just in front of the far
## plane, behind every near thing (the measured choice, M6-T10's Done notes).
##
## It also answers what the light needs: the true direction to the star and how much of its disc a planet leaves showing at
## the camera (`key_light`), which `SpaceEnvironment` puts on the `KeyStar`.
##
## The World is the one the current camera is in (`WorldFrame.of`), so nothing here assumes one frame (D71). With no star
## system on that World nothing is drawn and the light is left alone.
##
## A planet with generated maps (M6-T11, `PlanetLook`) is drawn by its own surface shader on the true sphere, with a haze
## shell over it; a body without maps keeps the plain stand-in. The star is a limb-darkened disc with a corona (M6-T12,
## `SunLook`, `scaled_star.gdshader`) on a sphere `SunLook.GLOW_SCALE` times its disc.
##
## A planet a few pixels across (a million km and more off) hands over to a far dot on the layer (M6-T15, D70): M4's rule
## and hysteresis at `FarPropMath.DOT_PX`, covering the disc's area, painted with its maps' mean albedo lit as its phase
## shows it, so it stays visible however far the camera goes.
##
## Console (§6.4): provider `scaled`, command `scaled`. The look is (H).

const SHADER_PATH: String = "res://assets/shaders/scaled_body.gdshader"
const PLANET_SHADER_PATH: String = "res://assets/shaders/scaled_planet.gdshader"
const STAR_SHADER_PATH: String = "res://assets/shaders/scaled_star.gdshader"
const ATMOSPHERE_SHADER_PATH: String = "res://assets/shaders/scaled_atmosphere.gdshader"
## Runs after the camera rig has moved the cameras this frame, as the sky does.
const LATE_PRIORITY: int = 1000
const PLANET_COLOUR: Color = Color(0.55, 0.36, 0.25)
const SPHERE_SEGMENTS: int = 128
## The planet surface's full sun (`scaled_planet.gdshader`'s `sun_strength`), which its far dot matches.
const SUN_STRENGTH: float = 1.5
const ACTIONS: PackedStringArray = ["status", "epoch", "show", "hide"]
## The layer's group: `frame orbit` reads its epoch offset to place the player against the star as drawn (M7-T68).
const GROUP: StringName = &"scaled_space"

## Added to the World's system time (its scenario's epoch and the sim clock, M6-T09) before the ephemeris is asked, s: zero
## but for captures (`scaled epoch`).
var epoch_offset_s: float = 0.0

# Where the layer is seen from without a World (`stand_at`): the system, the place in it and the time. Empty: from the World.
var _stand: Dictionary = {}
var _system: StarSystem = null
var _spheres: Dictionary = {}  # StringName -> MeshInstance3D
var _shells: Dictionary = {}  # StringName -> MeshInstance3D, the haze over a planet with maps
var _frames: Dictionary = {}  # StringName -> Basis, a planet's own axes in the game's
var _placements: Dictionary = {}  # StringName -> ScaledPlacement
var _dots: Dictionary = {}  # StringName -> MeshInstance3D, a planet's far dot
var _dotted: Dictionary = {}  # StringName -> bool, drawn as its dot now
var _albedo: Dictionary = {}  # StringName -> Color, a planet's mean albedo (linear)
var _hits_shown: Dictionary[StringName, int] = {}  # how many places a planet's surface shows struck
var _star: StringName = &""
var _sun_direction: Vector3 = Vector3.UP
var _has_sun: bool = false
var _key_light: float = 1.0
var _mesh: SphereMesh = null
var _planet_mesh: SphereMesh = null
var _shader: Shader = null


func _init() -> void:
	top_level = true
	add_to_group(GROUP)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = LATE_PRIORITY


func _ready() -> void:
	DebugConsole.registry.register_provider(&"scaled", ConsoleVars.new({
		&"bodies": {"get": drawn_count, "doc": "Far bodies drawn on the scaled-space layer this frame"},
		&"layout": {"get": _layout_text, "doc": "Each body: angular size, direction from the camera (game axes), true distance and where its stand-in is drawn"},
		&"has_sun": {"get": has_sun, "doc": "Whether the World has a star system, so the key light follows the true sun"},
		&"sun_direction": {"get": sun_direction, "doc": "Unit vector from the camera to the star, game axes"},
		&"key_light": {"get": key_light, "doc": "The part of the star's disc no planet hides at the camera, 0 to 1: the key light's factor"},
		&"epoch_h": {"get": func() -> float: return epoch_offset_s / 3600.0, "unit": "h",
				"doc": "How much later than the World's system time the layer looks at the system (captures only; the scenario sets the epoch, M6-T09)"},
		&"mapped": {"get": mapped_bodies, "doc": "The planets drawn with their generated maps and haze (M6-T11); the others are plain stand-ins"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"scaled",
			"The scaled-space layer (M6-T10): status, epoch <hours> (look at the system that much later than the World's system time, to move the sun and the planet's phase for captures), show or hide (draw the far bodies or not, to measure them)",
			[ConsoleArg.enum_optional(&"action", ACTIONS), ConsoleArg.float_optional(&"hours")]), _cmd_scaled, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _process(_delta: float) -> void:
	refresh(get_viewport().get_camera_3d())


## The shader warm-up (M9-T22) finds the bodies built: they are otherwise built on the first frame.
func prepare_warmup() -> void:
	refresh(get_viewport().get_camera_3d())


## Draws the sky of a scene without a World (the main menu's station): as seen from `place` of `system` at `time_s`, the
## scene's origin on that place. Null for `system` goes back to the World's.
func stand_at(system: StarSystem, place: StringName = &"", time_s: float = 0.0) -> void:
	_stand = {"system": system, "place": place, "time_s": time_s} if system != null else {}


## The resources the bodies of `system` are drawn with, for reading them before they are needed.
static func files_of(system: StarSystem) -> PackedStringArray:
	var out: PackedStringArray = [SHADER_PATH, PLANET_SHADER_PATH, STAR_SHADER_PATH, ATMOSPHERE_SHADER_PATH]
	for id: StringName in system.body_ids if system.is_valid() else PackedStringArray():
		var look: PlanetLook = PlanetLook.load_body(id, system.info(id)) if system.info(id)["kind"] != &"star" else null
		if look != null and look.valid:
			out.append_array([look.albedo_path, look.normal_path, look.wisp_path])
	return out


## Places every body for `camera` now. `_process` calls it; public for the tests.
func refresh(camera: Camera3D) -> void:
	var world: WorldFrame = WorldFrame.of(camera) if camera != null else null
	var system: StarSystem = world.star_system if world != null else null
	var standing: bool = world == null and camera != null and not _stand.is_empty()
	if standing:
		system = _stand["system"]
	if system == null or not system.is_valid() or (not standing and world.anchor_name == &""):
		_clear()
		return
	if system != _system:
		_build(system)
	var time_s: float = (float(_stand["time_s"]) if standing else world.system_time()) + epoch_offset_s
	var view: Transform3D = FarProp.drawn_pose(camera)
	var eye: PackedFloat64Array = ScaledPlacement.camera_from_anchor(UniversePos.new() if standing else world.origin, view.origin)
	var places: Dictionary = {}
	for id: StringName in system.body_ids:
		places[id] = body_from_place(system, _stand["place"], id, time_s) if standing else body_from_anchor(world, id, time_s)
	var to_star: PackedFloat64Array = _from(eye, places.get(_star, PackedFloat64Array()))
	_has_sun = to_star.size() == 3
	_key_light = 1.0
	var k: float = FarProp.k_of(camera)
	for id: StringName in system.body_ids:
		var at: PackedFloat64Array = places[id]
		var sphere: MeshInstance3D = _spheres[id]
		if at.size() < 3:
			sphere.visible = false
			if _dots.has(id):
				_dots[id].visible = false
			_placements.erase(id)
			continue
		var radius_m: float = float(system.info(id)["radius_m"])
		var placed: ScaledPlacement = ScaledPlacement.place(eye, at, radius_m)
		_placements[id] = placed
		if id == _star:
			_sun_direction = placed.direction
		elif _has_sun:
			_key_light = minf(_key_light, EclipseMath.lit_fraction(to_star, float(system.info(_star)["radius_m"]),
					_from(eye, at), radius_m))
		var dotted: bool = id != _star and LodSwitcherMath.far_dot(placed.distance_m, bool(_dotted.get(id, false)),
				radius_m * k / FarPropMath.DOT_PX)
		_dotted[id] = dotted
		sphere.visible = not dotted
		if _dots.has(id):
			_place_dot(_dots[id], dotted, view.origin + placed.offset, placed)
		var axes: Basis = _frames.get(id, Basis.IDENTITY)
		# The star's sphere also holds its corona.
		var reach: float = placed.radius * (SunLook.GLOW_SCALE if id == _star else 1.0)
		sphere.global_transform = Transform3D(axes * Basis.from_scale(Vector3.ONE * reach), view.origin + placed.offset)
		(sphere.material_override as ShaderMaterial).set_shader_parameter(&"layer_depth", placed.depth)
		if _shells.has(id):
			(_shells[id].material_override as ShaderMaterial).set_shader_parameter(&"layer_depth", placed.depth)
	_paint_hits(world)
	if _has_sun:
		for id: StringName in system.body_ids:
			# Each body is lit from where the star is seen from it, not from the camera.
			var lit_from: PackedFloat64Array = _from(places[id], places[_star])
			if id == _star or lit_from.size() != 3:
				continue
			if bool(_dotted.get(id, false)) and _dots.has(id):
				# The phase is the angle at the planet between the star and the eye.
				var phase: float = acos(clampf(_unit(lit_from).dot(_unit(_from(places[id], eye))), -1.0, 1.0))
				var lit: float = SUN_STRENGTH * FarPropMath.disc_mean_lit(phase)
				var albedo: Color = _albedo.get(id, PLANET_COLOUR.srgb_to_linear())
				# A Vector3: a Color would be taken as sRGB (FarProp's note).
				(_dots[id].material_override as ShaderMaterial).set_shader_parameter(&"paint",
						Vector3(albedo.r * lit, albedo.g * lit, albedo.b * lit))
			if not _frames.has(id):
				(_spheres[id].material_override as ShaderMaterial).set_shader_parameter(&"sun_direction", _unit(lit_from))
				continue
			# A planet with maps takes the sun in its own frame, where its shaders work.
			var sun_body: Vector3 = PlanetLook.sun_in_body(_unit(lit_from), _frames[id])
			(_spheres[id].material_override as ShaderMaterial).set_shader_parameter(&"sun_body", sun_body)
			if _shells.has(id):
				(_shells[id].material_override as ShaderMaterial).set_shader_parameter(&"sun_body", sun_body)


# The rocks that struck the planets with maps, on their surfaces.
func _paint_hits(world: WorldFrame) -> void:
	var drivers: MassDrivers = MassDrivers.of(world) if world != null else null
	for id: StringName in _frames if drivers != null else {}:
		_hits_shown[id] = drivers.hits.paint(_spheres[id].material_override as ShaderMaterial, id, int(_hits_shown.get(id, 0)), SimClock.now())


## Where body `id` is from the World's anchor at `time_s`: three numbers, m, game axes; empty when it cannot be told.
## A rail (a place's, or a body's own under `frame drop`, M7-T71) sees the body straight from the ephemeris; a free-falling
## anchor is held against its home body.
static func body_from_anchor(world: WorldFrame, id: StringName, time_s: float) -> PackedFloat64Array:
	var system: StarSystem = world.star_system
	if system == null or not system.has_id(id) or not system.has_id(world.anchor_name):
		return PackedFloat64Array()
	var off: PackedFloat64Array = world.anchor_offset
	if world.on_rail():
		var seen: PackedFloat64Array = system.relative_state(id, world.anchor_name, time_s)
		if seen.size() < 3:
			return PackedFloat64Array()
		var from_place: PackedFloat64Array = ScaledPlacement.to_game(seen)
		return PackedFloat64Array([from_place[0] - off[0], from_place[1] - off[1], from_place[2] - off[2]])
	var anchor: PackedFloat64Array = world.anchor_state()
	if anchor.size() < 3:
		return PackedFloat64Array()
	if id == world.anchor_name:
		return PackedFloat64Array([-anchor[0], -anchor[1], -anchor[2]])
	var from_home: PackedFloat64Array = system.relative_state(id, world.anchor_name, time_s)
	if from_home.size() < 3:
		return PackedFloat64Array()
	var home: PackedFloat64Array = ScaledPlacement.to_game(from_home)
	return PackedFloat64Array([home[0] - anchor[0], home[1] - anchor[1], home[2] - anchor[2]])


## Where body `id` is from `place` of `system` at `time_s`: three numbers, m, game axes; empty when it cannot be told.
static func body_from_place(system: StarSystem, place: StringName, id: StringName, time_s: float) -> PackedFloat64Array:
	var seen: PackedFloat64Array = system.relative_state(id, place, time_s) if system.has_id(id) and system.has_id(place) \
			else PackedFloat64Array()
	return ScaledPlacement.to_game(seen) if seen.size() >= 3 else PackedFloat64Array()


## How many bodies are drawn this frame.
func drawn_count() -> int:
	return _placements.size() if visible else 0


## The placement of body `id` this frame, or null when it is not drawn.
func placement_of(id: StringName) -> ScaledPlacement:
	return _placements.get(id) as ScaledPlacement


## The system's star, or empty without one.
func star_id() -> StringName:
	return _star


## The stand-in sphere of body `id`, or null.
func sphere_of(id: StringName) -> MeshInstance3D:
	return _spheres.get(id) as MeshInstance3D


## The far dot of planet `id` (shown once it is a few pixels across), or null.
func dot_of(id: StringName) -> MeshInstance3D:
	return _dots.get(id) as MeshInstance3D


## Whether planet `id` is drawn as its far dot now.
func is_dotted(id: StringName) -> bool:
	return bool(_dotted.get(id, false))


## The haze shell over planet `id` (a child of its sphere), or null when it has no maps.
func shell_of(id: StringName) -> MeshInstance3D:
	return _shells.get(id) as MeshInstance3D


## The planets drawn with their generated maps.
func mapped_bodies() -> PackedStringArray:
	var ids := PackedStringArray()
	for id: StringName in _frames:
		ids.append(String(id))
	return ids


func has_sun() -> bool:
	return _has_sun


## Unit vector from the camera to the star, game axes; meaningful while `has_sun()`.
func sun_direction() -> Vector3:
	return _sun_direction


## The part of the star's disc no planet hides at the camera, 0 to 1.
func key_light() -> float:
	return _key_light


## The lens flare's share of its strength: it fades as a planet covers the star's disc (M6-T12); 1 with no star in view.
func flare_strength() -> float:
	return SunLook.flare_factor(_key_light) if _has_sun else 1.0


# One sphere per body of `system`; the star's is the one that glows, in the star's own colour.
func _build(system: StarSystem) -> void:
	for sphere: MeshInstance3D in _spheres.values():
		sphere.queue_free()
	for dot: MeshInstance3D in _dots.values():
		dot.queue_free()
	_spheres.clear()
	_dots.clear()
	_dotted.clear()
	_albedo.clear()
	_shells.clear()
	_frames.clear()
	_hits_shown.clear()
	_placements.clear()
	_system = system
	_star = &""
	if _mesh == null:
		_mesh = SphereMesh.new()
		_mesh.radius = 1.0
		_mesh.height = 2.0
		_mesh.radial_segments = SPHERE_SEGMENTS
		_mesh.rings = SPHERE_SEGMENTS / 2
		_shader = load(SHADER_PATH) as Shader
	for id: StringName in system.body_ids:
		var is_star: bool = system.info(id)["kind"] == &"star"
		if is_star and _star == &"":
			_star = id
		if not is_star:
			var look: PlanetLook = PlanetLook.load_body(id, system.info(id))
			_add_dot(id)
			if look.valid:
				_albedo[id] = look.mean_albedo
				_add_mapped_planet(id, look)
				continue
			push_warning("ScaledSpace: %s drawn plain: %s" % [id, look.error])
		var material := ShaderMaterial.new()
		if is_star:
			material.shader = load(STAR_SHADER_PATH) as Shader
			var look: Dictionary = SunLook.uniforms(StarCatalog.temperature_k(system.id))
			for key: StringName in look:
				material.set_shader_parameter(key, look[key])
		else:
			material.shader = _shader
			material.set_shader_parameter(&"colour", PLANET_COLOUR)
		var sphere := MeshInstance3D.new()
		sphere.name = String(id).to_pascal_case()
		sphere.mesh = _mesh
		sphere.material_override = material
		sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sphere.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		sphere.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(sphere)
		_spheres[id] = sphere


# A planet with generated maps: its surface on the true sphere, turned to its own axes, and the haze shell over it.
func _add_mapped_planet(id: StringName, look: PlanetLook) -> void:
	if _planet_mesh == null:
		_planet_mesh = SphereMesh.new()
		_planet_mesh.radius = 1.0
		_planet_mesh.height = 2.0
		_planet_mesh.radial_segments = PlanetLook.SEGMENTS
		_planet_mesh.rings = PlanetLook.RINGS
	var surface := ShaderMaterial.new()
	surface.shader = load(PLANET_SHADER_PATH) as Shader
	surface.set_shader_parameter(&"albedo_map", load(look.albedo_path))
	surface.set_shader_parameter(&"normal_map", load(look.normal_path))
	surface.set_shader_parameter(&"wisp_map", load(look.wisp_path))
	var sphere: MeshInstance3D = _layer_mesh(String(id).to_pascal_case(), surface, look.surface_uniforms())
	add_child(sphere)
	_spheres[id] = sphere
	_frames[id] = PlanetLook.orientation()
	if look.atmosphere_top_m <= 0.0:
		return
	var haze := ShaderMaterial.new()
	haze.shader = load(ATMOSPHERE_SHADER_PATH) as Shader
	var shell: MeshInstance3D = _layer_mesh("Haze", haze, look.haze_uniforms())
	sphere.add_child(shell)
	_shells[id] = shell


func _layer_mesh(node_name: String, material: ShaderMaterial, uniforms: Dictionary) -> MeshInstance3D:
	for key: StringName in uniforms:
		material.set_shader_parameter(key, uniforms[key])
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	mesh.mesh = _planet_mesh
	# The shader pushes the vertices out; the culling box must follow.
	var reach: float = float(uniforms[&"mesh_inflate"])
	mesh.custom_aabb = AABB(-Vector3.ONE * reach, Vector3.ONE * 2.0 * reach)
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return mesh


# A planet's far dot: the props' dot shader with the layer's pinned depth.
func _add_dot(id: StringName) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var material := ShaderMaterial.new()
	material.shader = FarProp.DOT_SHADER
	var dot := MeshInstance3D.new()
	dot.name = String(id).to_pascal_case() + "Dot"
	dot.mesh = quad
	dot.material_override = material
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dot.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	dot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	dot.visible = false
	add_child(dot)
	_dots[id] = dot


# Shows `dot` at the planet's stand-in when `shown`, as large on screen as its disc's area (half its own disc is covered).
func _place_dot(dot: MeshInstance3D, shown: bool, at: Vector3, placed: ScaledPlacement) -> void:
	dot.visible = shown
	if not shown:
		return
	var radius: float = FarPropMath.dot_radius_m(PI * placed.radius * placed.radius)
	dot.global_transform = Transform3D(Basis.IDENTITY, at)
	dot.custom_aabb = AABB(-Vector3.ONE * (radius + 1.0), Vector3.ONE * 2.0 * (radius + 1.0))
	var material := dot.material_override as ShaderMaterial
	material.set_shader_parameter(&"radius_m", radius)
	material.set_shader_parameter(&"layer_depth", placed.depth)


# No star system in view: nothing drawn, the light left as the scene made it.
func _clear() -> void:
	if _placements.is_empty() and not _has_sun:
		return
	for sphere: MeshInstance3D in _spheres.values():
		sphere.visible = false
	for dot: MeshInstance3D in _dots.values():
		dot.visible = false
	_placements.clear()
	_has_sun = false
	_key_light = 1.0


static func _from(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	if a.size() < 3 or b.size() < 3:
		return PackedFloat64Array()
	return PackedFloat64Array([b[0] - a[0], b[1] - a[1], b[2] - a[2]])


static func _unit(v: PackedFloat64Array) -> Vector3:
	var length: float = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
	return Vector3(v[0] / length, v[1] / length, v[2] / length) if length > 0.0 else Vector3.UP


func _layout_text() -> String:
	var lines := PackedStringArray()
	for id: StringName in _placements:
		var placed: ScaledPlacement = _placements[id]
		lines.append("%s %.3f deg dir (%.4f, %.4f, %.4f) at %.1f km drawn %.0f m r %.1f m" % [id, placed.angular_size_deg(),
				placed.direction.x, placed.direction.y, placed.direction.z, placed.distance_m / 1000.0, placed.offset.length(),
				placed.radius])
	return "; ".join(lines) if visible else "hidden"


func _cmd_scaled(args: Dictionary) -> ConsoleResult:
	var action: StringName = StringName(args[&"action"]) if args[&"action"] != null else &"status"
	match action:
		&"epoch":
			if args[&"hours"] == null:
				return ConsoleResult.failure("scaled epoch: give the hours to look ahead of the World's system time")
			epoch_offset_s = float(args[&"hours"]) * 3600.0
		&"show":
			visible = true
		&"hide":
			visible = false
	refresh(get_viewport().get_camera_3d())
	return ConsoleResult.line("scaled: %d bodies; epoch +%.2f h; key light %.3f; %s" % [drawn_count(), epoch_offset_s / 3600.0,
			_key_light, _layout_text()])
