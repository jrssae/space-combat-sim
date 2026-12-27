class_name LightsOut
extends RefCounted
## A hull with its outside lights off: every surface that glows (windows, floods, painted lamps, a skin's veins) drawn in a twin of its
## material with the glow at zero. A twin is made once and shared by every dark ship of the hull, so dark hulls batch as lit ones do, a
## whole fleet going dark makes nothing new, and nothing runs per frame. It goes by what a material does, so a new hull needs nothing.
##
## What stays lit: a drive's own surface, unless it follows the ship's beam (`DriveLight.BEAM`), and the canopy glass, by the start of the
## surface's name (`KEPT`), a Shadow skin's veins, which are its beam's light, and the nozzles of a small craft whose engine light is
## painted in the same glow map as its windows: its twin draws the map again round the nozzles alone.
##
## A piece of a ship that blew up has no power for any of these either: `kill` puts out all of it, in shared twins too.

## Surfaces that keep their light, by the start of their names.
const KEPT: Array[String] = ["drive", "glass", "canopy"]
const NOZZLES_SHADER: Shader = preload("res://assets/shaders/hull_nozzles_kept.gdshader")
## How many nozzles the shader takes, how far round each its light is kept, in radii, and the radius of one that names none, m.
const MAX_NOZZLES: int = 48
const KEPT_RADII: float = 1.6
const LEAST_RADIUS_M: float = 0.25

static var _twins: Dictionary[Material, Material] = {}  # null for a material with nothing to put out
static var _dead: Dictionary[Material, Material] = {}  # the twins with nothing kept; null for a material that does not glow
static var _lit: Dictionary[Material, Material] = {}  # each twin's own lit material
static var _mesh_twins: Dictionary[Mesh, Mesh] = {}  # for instances, whose surfaces take no material of their own
static var _lit_meshes: Dictionary[Mesh, Mesh] = {}


## `material` with its lights out: itself when it has none, or keeps them. `nozzles` is a small craft's thrusters, whose painted light stays.
static func twin(material: Material, nozzles: ThrusterLayout = null) -> Material:
	if material == null or _lit.has(material):
		return material
	if not _twins.has(material):
		var made: Material = null if _keeps(material) else CapitalHulkLights.dark_copy(material)
		if made != null:
			if nozzles != null:
				made.next_pass = _nozzle_light(material, nozzles)
			_remember(made, material)
		_twins[material] = made
	return _twins[material] if _twins[material] != null else material


## Puts out everything that glows on `node`, engines and canopy too: wreckage has no power source.
static func kill(node: MeshInstance3D) -> void:
	if node == null:
		return
	if node.material_override != null:
		node.material_override = _dead_twin(node.material_override)
		return
	for i: int in node.mesh.get_surface_count() if node.mesh != null else 0:
		var now: Material = node.get_active_material(i)
		var next: Material = _dead_twin(now)
		if next != now:
			node.set_surface_override_material(i, next)


## Puts the lights `node` draws out, or on again. A surface that something else left out or cleared stays as it is.
static func dress(node: GeometryInstance3D, lit: bool, nozzles: ThrusterLayout = null) -> void:
	if node.material_override != null:
		node.material_override = _lit.get(node.material_override, node.material_override) if lit else twin(node.material_override, nozzles)
		return
	var many := node as MultiMeshInstance3D
	if many != null and many.multimesh != null and many.multimesh.mesh != null:
		many.multimesh.mesh = _lit_meshes.get(many.multimesh.mesh, many.multimesh.mesh) if lit else _twin_mesh(many.multimesh.mesh)
	var drawn := node as MeshInstance3D
	if drawn == null or drawn.mesh == null:
		return
	for i: int in drawn.mesh.get_surface_count():
		var own: Material = drawn.mesh.surface_get_material(i)
		var now: Material = drawn.get_active_material(i)
		var next: Material = _lit.get(now, now) if lit else twin(now, nozzles)
		if next != now:
			drawn.set_surface_override_material(i, null if next == own else next)


## The same for every mesh under `root` and `root` itself, but for the branches of `apart`.
static func dress_all(root: Node, lit: bool, apart: Array[Node] = [], nozzles: ThrusterLayout = null) -> void:
	if root in apart:
		return
	if root is GeometryInstance3D:
		dress(root as GeometryInstance3D, lit, nozzles)
	for child: Node in root.get_children():
		dress_all(child, lit, apart, nozzles)


## Whether `material` shows a light that the switch puts out.
static func shines(material: Material) -> bool:
	return material != null and twin(material) != material


## Whether `mesh` has a surface of its own for its drive's light.
static func has_drive(mesh: Mesh) -> bool:
	for i: int in mesh.get_surface_count() if mesh != null else 0:
		var material: Material = mesh.surface_get_material(i)
		if material != null and material.resource_name.begins_with(KEPT[0]):
			return true
	return false


# `material` with no glow left: itself when it has none.
static func _dead_twin(material: Material) -> Material:
	var own: Material = _lit.get(material, material)
	if own == null:
		return material
	if not _dead.has(own):
		var made: Material = CapitalHulkLights.dark_copy(own)
		if made != null:
			_remember(made, own)
		_dead[own] = made
	return _dead[own] if _dead[own] != null else material


# Twin `made` belongs to `material`, and follows its settings.
static func _remember(made: Material, material: Material) -> void:
	_lit[made] = material
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)


# `mesh` in its materials' twins: itself when none of them has lights to put out.
static func _twin_mesh(mesh: Mesh) -> Mesh:
	if _lit_meshes.has(mesh):
		return mesh
	if not _mesh_twins.has(mesh):
		var made: Mesh = null
		for i: int in mesh.get_surface_count():
			if shines(mesh.surface_get_material(i)):
				made = made if made != null else mesh.duplicate() as Mesh
				made.surface_set_material(i, twin(mesh.surface_get_material(i)))
		if made != null:
			_lit_meshes[made] = mesh
		_mesh_twins[mesh] = made
	return _mesh_twins[mesh] if _mesh_twins[mesh] != null else mesh


static func _keeps(material: Material) -> bool:
	var painted := material as ShaderMaterial
	if painted != null and (painted.shader == ShadowSkinMaterial.SHADER or painted.shader == ShadowSkinMaterial.PHASE_SHADER):
		return true  # it glows only while its beam fires
	if String(material.get_meta(DriveLight.LIT_BY, "")) == DriveLight.BEAM:
		return false
	return KEPT.any(func(start: String) -> bool: return material.resource_name.begins_with(start))


# The painted light of the nozzles alone, drawn over the dark hull.
static func _nozzle_light(material: Material, nozzles: ThrusterLayout) -> ShaderMaterial:
	var mouths := PackedVector4Array()
	var exhausts := PackedVector3Array()
	for i: int in nozzles.nozzle_count():
		_add_nozzle(mouths, exhausts, nozzles.nozzle_positions[i], nozzles.nozzle_exhausts[i], nozzles.nozzle_radii[i])
	for rcs: Dictionary in nozzles.rcs_nozzles:
		_add_nozzle(mouths, exhausts, rcs["position"], rcs["exhaust"], float(rcs["radius"]))
	var out := ShaderMaterial.new()
	out.shader = NOZZLES_SHADER
	out.set_shader_parameter(&"mouth_count", mini(mouths.size(), MAX_NOZZLES))
	mouths.resize(MAX_NOZZLES)
	exhausts.resize(MAX_NOZZLES)
	out.set_shader_parameter(&"mouths", mouths)
	out.set_shader_parameter(&"exhausts", exhausts)
	_copy_glow(material, out)
	return out


static func _add_nozzle(mouths: PackedVector4Array, exhausts: PackedVector3Array, at: Vector3, exhaust: Vector3, radius: float) -> void:
	var kept: float = KEPT_RADII * maxf(radius, LEAST_RADIUS_M)
	mouths.append(Vector4(at.x, at.y, at.z, kept))
	exhausts.append(exhaust.normalized())


# The settings that change a hull's materials reach the twins once they have reached the materials themselves.
static func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"hull_sheen" or key == &"texture_detail":
		_follow_all.call_deferred()


static func _follow_all() -> void:
	for made: Material in _lit:
		var pass_kept := made.next_pass as ShaderMaterial
		var fresh: Material = CapitalHulkLights.dark_copy(_lit[made])
		if fresh == null:
			continue
		for property: Dictionary in fresh.get_property_list():
			if int(property["usage"]) & PROPERTY_USAGE_STORAGE and not String(property["name"]).begins_with("resource_"):
				made.set(property["name"], fresh.get(property["name"]))
		made.next_pass = pass_kept
		if pass_kept != null:
			_copy_glow(_lit[made], pass_kept)


# Gives a nozzles' pass the glow map and strength of the hull `material` it belongs to.
static func _copy_glow(material: Material, to: ShaderMaterial) -> void:
	var standard := material as StandardMaterial3D
	var painted := material as ShaderMaterial
	if standard != null:
		to.set_shader_parameter(&"emissive_map", standard.emission_texture)
		to.set_shader_parameter(&"emission_energy", standard.emission_energy_multiplier)
	elif painted != null:
		to.set_shader_parameter(&"emissive_map", painted.get_shader_parameter(&"emissive_map"))
		to.set_shader_parameter(&"emission_energy", painted.get_shader_parameter(&"emission_energy"))
