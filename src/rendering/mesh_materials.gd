class_name MeshMaterials
extends RefCounted
## Fixes the materials of the generated fallback meshes after import. The OBJ importer turns the generator's specular exponent
## into metallic 0.93-0.98 and roughness 1, and a nearly pure metal is lit only by reflections: against the black sky (or the
## dim panorama) every face the sun does not hit is black. A hull meant to read as painted plate gets a low metallic value instead.
##
## The cockpit interior's glow lives here too (`cockpit`, M3-T29): the OBJ importer reads no emission from the `.mtl`, and the faces must
## read red even when the cabin lamp has lost its light slot to explosions and nozzles.

const MAX_METALLIC: float = 0.15
const MIN_ROUGHNESS: float = 0.65
## A cockpit surface's own glow, by material name. What is not listed here is lit only by the cabin lamp and the sun. The surfaces
## are grey; the glow is the cabin's dark red light on them, subtle so the grey shows (Q36, Q37). The Falkosi's are green, under a
## plain soft light.
const COCKPIT_GLOW: Dictionary = {
	"ef_cockpit_red": Color(0.16, 0.006, 0.004),
	"ef_cockpit_red_dim": Color(0.05, 0.002, 0.0015),
	"ef_cockpit_dark": Color(0.006, 0.0015, 0.0015),
	"ef_cockpit_sill": Color(0.01, 0.002, 0.002),
	"ef_cockpit_metal": Color(0.01, 0.0025, 0.0025),
	# The Frazi's light strips, lamps, keys and lit panels, each its own color: lit whatever lights the cabin.
	"fz_cockpit_strip": Color(0.881, 0.26, 0.206),
	"fz_cockpit_rib": Color(1, 0.527, 0.396),
	"fz_cockpit_plate": Color(0.634, 0.16, 0.123),
	"fz_cockpit_sign": Color(0.809, 0.248, 0.172),
	"fz_cockpit_green": Color(0.349, 0.708, 0.437),
	"fz_cockpit_white": Color(0.896, 0.854, 0.722),
	"fz_cockpit_cyan": Color(0.349, 0.68, 0.665),
	"fz_cockpit_alcove": Color(0.381, 0.485, 0.366),
	"fz_cockpit_rim": Color(1, 0.701, 0.68),
	# The Sentri's lattice panes, keys, lamps and screen rims, each its own color.
	"st_cockpit_pane": Color(0.809, 0.708, 0.906),
	"st_cockpit_lilac": Color(0.584, 0.396, 0.68),
	"st_cockpit_amber": Color(0.906, 0.68, 0.349),
	"st_cockpit_rim": Color(0.978, 0.809, 0.537),
	# The Earth civilians' and the raider's keys, readouts, lamps and screen rims, each its own color.
	"ec_cockpit_green": Color(0.323, 0.696, 0.323),
	"ec_cockpit_amber": Color(0.805, 0.574, 0.174),
	"ec_cockpit_blue": Color(0.25, 0.449, 0.753),
	"ec_cockpit_white": Color(0.696, 0.696, 0.658),
	"ec_cockpit_red": Color(0.714, 0.146, 0.111),
	"ec_cockpit_haze": Color(0.47, 0.558, 0.658),
	"ec_cockpit_lamp": Color(0.589, 0.582, 0.55),
	"ec_cockpit_rim": Color(0.753, 0.785, 0.795),
	"ec_cockpit_mint": Color(0.323, 0.693, 0.532),
	"ec_cockpit_pink": Color(0.801, 0.515, 0.497),
	"ec_cockpit_lilac": Color(0.587, 0.549, 0.771),
	"ec_cockpit_peach": Color(0.82, 0.572, 0.367),
	"ec_cockpit_grid": Color(0.367, 0.323, 0.323),
	"ec_cockpit_cyan": Color(0.253, 0.684, 0.774),
	# The Sky Serpent's label strips, displays, traces and lamps.
	"ss_cockpit_trace": Color(0.42, 0.58, 0.13),
	"ss_cockpit_yellow": Color(0.62, 0.46, 0.1),
	"ss_cockpit_amber": Color(0.6, 0.33, 0.08),
	"ss_cockpit_scarlet": Color(0.58, 0.08, 0.06),
	"ss_cockpit_white": Color(0.48, 0.56, 0.53),
	"ss_cockpit_cell": Color(0.05, 0.17, 0.15),
	"ss_cockpit_rim": Color(0.42, 0.48, 0.17),
	"nl_cockpit_amber": Color(0.46, 0.21, 0.05),
	"nl_cockpit_orange": Color(0.27, 0.08, 0.02),
	# The Bokmai's ceiling lights, lit lines, charts, keys and the radar's rim.
	"bk_cockpit_light": Color(0.90, 0.975, 0.89),
	"bk_cockpit_line": Color(0.60, 0.88, 0.70),
	"bk_cockpit_chart": Color(0.485, 0.735, 0.60),
	"bk_cockpit_amber": Color(0.93, 0.83, 0.565),
	"bk_cockpit_rim": Color(0.585, 0.81, 0.665),
	# The Flyer's cool lights, yellow bars, orange screens and the amber inlay of its window's ring.
	"mf_cockpit_light": Color(0.81, 0.895, 1.0),
	"mf_cockpit_yellow": Color(0.70, 0.55, 0.19),
	"mf_cockpit_flame": Color(0.90, 0.36, 0.07),
	"mf_cockpit_core": Color(0.96, 0.62, 0.22),
	"mf_cockpit_amber": Color(0.55, 0.34, 0.12),
	"mf_cockpit_orange": Color(0.40, 0.19, 0.07),
	"bf_cockpit_green": Color(0.046, 0.078, 0.055),
	"bf_cockpit_green_dim": Color(0.010, 0.018, 0.012),
	"bf_cockpit_dark": Color(0.002, 0.004, 0.003),
	"bf_cockpit_sill": Color(0.034, 0.056, 0.040),
	"bf_cockpit_metal": Color(0.006, 0.010, 0.007),
	# The Thunderbolt's brown cabin: a dim warm light of its own.
	"ef_bolt_cockpit_strut": Color(0.030, 0.011, 0.005),
	"ef_bolt_cockpit_strut_dim": Color(0.014, 0.005, 0.0025),
	"ef_bolt_cockpit_dark": Color(0.007, 0.0028, 0.0018),
	"ef_bolt_cockpit_sill": Color(0.018, 0.007, 0.004),
	"ef_bolt_cockpit_metal": Color(0.022, 0.009, 0.005),
}
## Cockpit surfaces drawn as a flat colour, whatever lights the cabin: the round lamps and the screens' rims.
const COCKPIT_UNLIT: Array[String] = ["ef_cockpit_lamp", "ef_cockpit_rim", "ef_bolt_cockpit_amber", "ef_bolt_cockpit_rim", "nl_cockpit_light"]
## Cockpits whose meshes carry their light in their vertex colors, by the start of their materials' names: drawn with `COCKPIT_SHADE`.
const COCKPIT_SHADED: Array[String] = ["bk_cockpit_", "ec_cockpit_", "fz_cockpit_", "mf_cockpit_", "nl_cockpit_", "ss_cockpit_", "st_cockpit_"]
const COCKPIT_SHADE: Shader = preload("res://src/rendering/cockpit_shade.gdshader")
const COCKPIT_SHADE_GLOW: float = 0.3  # of its paint, what such a surface shows with every lamp out


## Lowers `metallic` and raises `roughness` on every surface material of `mesh` (idempotent; the materials are shared by
## every user of the mesh, which is the point). A null mesh is ignored.
static func matte(mesh: Mesh) -> void:
	if mesh == null:
		return
	for i: int in mesh.get_surface_count():
		var material := mesh.surface_get_material(i) as BaseMaterial3D
		if material == null:
			continue
		material.metallic = minf(material.metallic, MAX_METALLIC)
		material.roughness = maxf(material.roughness, MIN_ROUGHNESS)


## Gives the cockpit interior's surfaces their glow (see `COCKPIT_GLOW`, `COCKPIT_UNLIT`). A null mesh is ignored.
static func cockpit(mesh: Mesh) -> void:
	if mesh == null:
		return
	for i: int in mesh.get_surface_count():
		var material := mesh.surface_get_material(i) as BaseMaterial3D
		if material == null:
			continue
		var surface_name: String = String(material.resource_name)
		# Hardly any sheen: from this close, the sun's highlight turns near-black panels grey.
		material.roughness = 1.0
		material.metallic_specular = 0.1
		if COCKPIT_UNLIT.has(surface_name):
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		elif COCKPIT_SHADED.any(func(prefix: String) -> bool: return surface_name.begins_with(prefix)):
			mesh.surface_set_material(i, _shaded(material, surface_name))
		elif COCKPIT_GLOW.has(surface_name):
			material.emission_enabled = true
			material.emission = COCKPIT_GLOW[surface_name]


# The material of a surface with its light baked in its vertex colors: the paint and its glow, both under that light.
static func _shaded(material: BaseMaterial3D, surface_name: String) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.resource_name = surface_name
	out.shader = COCKPIT_SHADE
	var paint: Color = material.albedo_color.srgb_to_linear()
	var glow: Color = (COCKPIT_GLOW[surface_name] as Color).srgb_to_linear() if COCKPIT_GLOW.has(surface_name) else paint * COCKPIT_SHADE_GLOW
	out.set_shader_parameter(&"paint", Vector3(paint.r, paint.g, paint.b))
	out.set_shader_parameter(&"glow", Vector3(glow.r, glow.g, glow.b))
	return out


## Gives a mesh cut from `parent` the parent's materials, surface by surface by their names.
static func paint_as(mesh: Mesh, parent: Mesh) -> void:
	var by_name: Dictionary = {}
	for i: int in parent.get_surface_count():
		var material: Material = parent.surface_get_material(i)
		if material != null:
			by_name[String(material.resource_name)] = material
	for i: int in mesh.get_surface_count():
		var current: Material = mesh.surface_get_material(i)
		var name: String = String(current.resource_name) if current != null else ""
		mesh.surface_set_material(i, by_name.get(name, parent.surface_get_material(mini(i, parent.get_surface_count() - 1))))
