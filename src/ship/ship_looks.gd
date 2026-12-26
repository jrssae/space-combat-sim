class_name ShipLooks
extends RefCounted
## How a ship's hull is drawn: its textured mesh (`MeshAssets`, architecture §7, §9) and livery, the cockpit's meshes, screens
## and the canopy seen from inside, the cabin lamp, and what a far dot hides. The `Ship` owns one and hands it the nodes and flags
## each call needs.
##
## The hull node draws the asset's one shared textured mesh, so every copy instances; while the cockpit interior is shown it
## draws the hull's OBJ (the view the cockpit was built around) with the canopy cleared. Meshes load guarded, so the scene
## loads (with warnings) before `scripts/gen_assets.sh` has run.

const COCKPIT_MESH_FILE: String = "cockpit_interior.obj"
## How the material of a hull's own stripes is named in its OBJ.
const STRIPE_MATERIAL: String = "_stripe"

static var _clear_material: StandardMaterial3D = null
static var _warned_no_screens: bool = false

## The hull's textured mesh as loaded (null before it is generated).
var hull_mesh: Mesh = null
## The hull's far mesh (its manifest's `mesh.lods[0]`) and its entry; null and empty for a hull that has none.
var far_mesh: Mesh = null
var far_lod: Dictionary = {}
## The OBJ the cockpit view draws instead (the player's ship only).
var cockpit_hull: Mesh = null
## The cabin lamp: a short-range emitter that competes for a light slot while the cockpit view is on, and lights the frame.
var cabin_emitter: LightEmitter = null
# The livery the hull wears.
var _worn: Livery = null


## Loads the hull's textured mesh, paints it, and on a ship with a cockpit loads the interior and the hull's OBJ its view was
## built around. Returns the livery the hull wears: `livery`, or the default one it picked when that was null.
func load_visuals(spec: ShipSpec, hull: MeshInstance3D, cockpit_interior: MeshInstance3D, livery: Livery,
		console_owner: bool, display_name: String) -> Livery:
	var dir: String = Ship.asset_dir(spec)
	hull_mesh = MeshAssets.for_asset(spec.asset_id)
	if hull_mesh == null:
		push_warning("Ship: %s has no textured mesh (run scripts/gen_assets.sh, then import); the hull is not drawn" % spec.asset_id)
	far_lod = MeshAssets.far_lod_of(spec.asset_id)
	far_mesh = MeshAssets.load_textured(dir, far_lod) if not far_lod.is_empty() else null
	if far_mesh == null:
		far_lod = {}
	apply_far_node(hull)
	var section: Dictionary = MeshAssets.livery_section(spec.asset_id)
	if livery == null and not section.is_empty():
		livery = Livery.player(section) if console_owner else Livery.for_wing("", 0, section)
	_apply_livery(livery, hull)
	apply_band_livery(hull, spec, display_name)
	cockpit_hull = null
	if cockpit_interior != null:
		var with_interior: bool = spec.has_cockpit_interior
		cockpit_interior.mesh = _load_mesh(dir.path_join(COCKPIT_MESH_FILE)) if with_interior else null
		MeshMaterials.matte(cockpit_interior.mesh)
		_make_double_sided(cockpit_interior.mesh)
		MeshMaterials.cockpit(cockpit_interior.mesh)
		if with_interior:
			cockpit_hull = _load_mesh(dir.path_join(spec.asset_id + ".obj"))
			MeshMaterials.matte(cockpit_hull)
			_make_double_sided(cockpit_hull)
	return livery


## The far mesh's node beside `hull` (`HullFarMesh`), made when the hull has a far mesh and removed when it has none (a pooled
## ship that is built again as another hull).
func apply_far_node(hull: MeshInstance3D) -> void:
	var host: Node = hull.get_parent()
	var node := host.get_node_or_null(NodePath(HullFarMesh.NODE_NAME)) as HullFarMesh
	if node != null:
		node.detach()
		host.remove_child(node)
		node.free()
	if far_mesh == null:
		return
	node = HullFarMesh.new()
	host.add_child(node)
	node.attach(hull, far_mesh, far_lod)


## The mesh a ship in the low-attention tier is drawn as in a view of no zoom: its far mesh when it has one (it is past the swap out
## there), else the hull.
func tier_mesh() -> Mesh:
	return far_mesh if far_mesh != null else hull_mesh


## The hull for what the camera sees: the textured mesh, or from inside the cockpit the hull's OBJ with its canopy glass and
## window frames cleared; nothing while the ship is a far dot.
func apply_hull_visuals(hull: MeshInstance3D, interior_visible: bool, far_dot: bool) -> void:
	var inside: bool = interior_visible and cockpit_hull != null
	hull.mesh = cockpit_hull if inside else hull_mesh
	hull.visible = not far_dot
	_apply_canopy_glass(hull, inside)
	if inside:
		_paint_nose(hull)
	if interior_visible and not inside:
		HullSheenMaterial.set_inside(hull)  # a Vorlon pilot looks out through the skin itself
		ShadowSkinMaterial.set_inside(hull, true)  # and a Shadow pilot likewise


## Paints the hull in `livery` (its wing's colours and pattern and its number); null gives back the plain livery, or none for
## a hull without a livery table. Returns the livery the hull wears now.
func set_livery(spec: ShipSpec, livery: Livery, hull: MeshInstance3D) -> Livery:
	var section: Dictionary = MeshAssets.livery_section(spec.asset_id) if spec != null else {}
	var worn: Livery = livery if livery != null else (Livery.for_wing("", 0, section) if not section.is_empty() else null)
	_apply_livery(worn, hull)
	return worn


## Paints the hull in this ship's own colour, picked from its name: the Panama's band, as the Asimov liners' are, or a Vorlon's second
## coloring. A hull whose ships all look the same is left alone.
func apply_band_livery(hull: MeshInstance3D, spec: ShipSpec, display_name: String) -> void:
	if hull == null or spec == null:
		return
	if HullSheenMaterial.varies(spec.asset_id):
		var variant: float = HullSheenMaterial.variant_of_asset(spec.asset_id, display_name)
		HullSheenMaterial.set_variant(hull, variant)
		var far := hull.get_parent().get_node_or_null(NodePath(HullFarMesh.NODE_NAME)) as MeshInstance3D
		if far != null:  # the far mesh is tinted by the same ship colour
			HullSheenMaterial.set_variant(far, variant)
		var folding: WingFoldNode = WingFoldNode.of(hull.get_parent())
		if folding != null:
			folding.set_variant(variant)


# A soft lamp, red unless the ship's spec or its hull's lights name another color, just behind and above the pilot's eyes. Its range stops short of the wings, so it lights only the cockpit frame.
func build_cabin_emitter(anchor: Node3D, cockpit_anchor: Marker3D, color: Color) -> void:
	cabin_emitter = LightEmitter.new("cabin", LightEmitter.PRIORITY_CABIN, color,
			float(Settings.get_value(&"cockpit_light_energy")), 4.5, 0.8)
	cabin_emitter.anchor = anchor
	place_cabin_emitter(cockpit_anchor, color)


func place_cabin_emitter(cockpit_anchor: Marker3D, color: Color) -> void:
	if cabin_emitter != null and cockpit_anchor != null:
		cabin_emitter.offset = cockpit_anchor.position + Vector3(0.0, 0.45, 0.5)
		cabin_emitter.color = color


## The cabin lamp competes for a slot only in the cockpit camera (`shown`: the interior is shown and the ship processes); no
## other ship's interior is ever shown, so the pool adds no candidates.
func apply_cabin_emitter(ship: Node3D, shown: bool) -> void:
	var rig: LightRig = LightRig.of(ship)
	if rig == null or cabin_emitter == null:
		return
	if shown:
		rig.add_emitter(cabin_emitter)
	else:
		rig.remove_emitter(cabin_emitter)


## The console's screens on the ship the player flies, when its hardpoints have a console: made once, a rebuild only places
## them. Returns the screens the ship holds now (`screens`, or the new ones; null without an interior).
func build_cockpit_screens(ship: Node3D, screens: CockpitScreens, hardpoints: Hardpoints, interior: MeshInstance3D,
		asset_id: String, interior_visible: bool) -> CockpitScreens:
	if interior == null or interior.mesh == null:
		return screens
	if hardpoints.screens.is_empty():
		if hardpoints.valid and not _warned_no_screens:
			_warned_no_screens = true  # stale generated assets would otherwise just look like the old 2D HUD
			push_warning("Ship: %s lists no screens (run scripts/gen_assets.sh)" % asset_id)
		return screens
	if screens == null:
		screens = CockpitScreens.new()
		screens.name = "CockpitScreens"
		ship.add_child(screens)
	screens.setup(hardpoints.screens, interior, hardpoints.target_dome)
	screens.set_shown(interior_visible)
	return screens


## What a far dot hides (its plumes, markers, guns, cargo pods and turrets) and the world's `FarDots` that draws it instead;
## `on` false shows them again.
static func show_far_dot(ship: Ship, world: WorldFrame, on: bool) -> void:
	for path: NodePath in [^"ThrusterVisuals", ^"Thrusters", ^"RunningLights", ^"Guns", ^"CargoPods"]:
		var node := ship.get_node_or_null(path) as Node3D
		if node != null:
			_show_part(node, not on)
	for child: Node in ship.get_children():
		if child is TurretMount:
			_show_part(child as TurretMount, not on)
	var dots: FarDots = FarDots.attach(world) if on else FarDots.of(world)
	if dots != null:
		if on:
			dots.add(ship)
		else:
			dots.remove(ship)


# Hides or shows a part. The engine leaves a hidden branch at the pose it was last drawn with, and this runs between two ticks, so a
# part coming back is marked as moved: it is drawn on the hull from its first frame, with everything that hangs from it.
static func _show_part(node: Node3D, shown: bool) -> void:
	node.visible = shown
	if shown:
		node.transform = node.transform


## A far dot's ship is not interpolated: nothing of it is drawn but a dot, so a rebase has no history to reset on its nodes.
## Back near, it blends again from where it is.
static func apply_far_interpolation(ship: Node3D, far_dot: bool) -> void:
	var mode: Node.PhysicsInterpolationMode = Node.PHYSICS_INTERPOLATION_MODE_OFF if far_dot \
			else Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	if ship.physics_interpolation_mode == mode:
		return
	ship.physics_interpolation_mode = mode
	ship.reset_physics_interpolation()


## The cabin lamp leaves the light competition with the ship.
func remove_cabin_emitter(ship: Node3D) -> void:
	var rig: LightRig = LightRig.of(ship)
	if rig != null and cabin_emitter != null:
		rig.remove_emitter(cabin_emitter)


# The hull node carries the livery as instance values, and so does its far mesh where that takes one. The cockpit view keeps the
# color for the nose it shows.
func _apply_livery(livery: Livery, hull: MeshInstance3D) -> void:
	_worn = livery
	if livery == null or hull == null:
		return
	livery.apply(hull)
	if far_lod.has("livery"):
		livery.apply_far(hull.get_parent().get_node_or_null(NodePath(HullFarMesh.NODE_NAME)) as MeshInstance3D)
	if cockpit_hull != null and hull.mesh == cockpit_hull:
		_paint_nose(hull)


# The nose the pilot sees over the panel is painted with the ship's own stripe: where a wing's livery recolors the stripes, it does here.
func _paint_nose(hull: MeshInstance3D) -> void:
	if _worn == null or not _worn.recolors_stripe or _worn.pattern_index == 0:
		return
	for i: int in hull.mesh.get_surface_count():
		var material := hull.mesh.surface_get_material(i) as BaseMaterial3D
		if material != null and String(material.resource_name).ends_with(STRIPE_MATERIAL):
			var painted := material.duplicate() as BaseMaterial3D
			painted.albedo_color = _worn.primary.linear_to_srgb()
			hull.set_surface_override_material(i, painted)


# From inside, the interior is the whole cabin: the hull's canopy glass would tint the view and its window frames would cross the
# side panes, so while the interior is shown those surfaces of the cockpit hull get an override that draws nothing.
static func _apply_canopy_glass(hull: MeshInstance3D, inside: bool) -> void:
	var mesh: Mesh = hull.mesh
	for i: int in hull.get_surface_override_material_count():
		hull.set_surface_override_material(i, null)
	if mesh == null or not inside:
		return
	for i: int in mesh.get_surface_count():
		var material: Material = mesh.surface_get_material(i)
		if material != null and String(material.resource_name).contains("canopy"):
			hull.set_surface_override_material(i, _clear_glass())


static func _clear_glass() -> StandardMaterial3D:
	if _clear_material == null:
		_clear_material = StandardMaterial3D.new()
		_clear_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_clear_material.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
		_clear_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_clear_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _clear_material


# The cockpit bars are mirrored copies, whose faces wind the other way and vanish from inside with back-face culling on;
# the cockpit hull is seen from inside too. Both draw both sides.
static func _make_double_sided(mesh: Mesh) -> void:
	if mesh == null:
		return
	for i: int in mesh.get_surface_count():
		var material := mesh.surface_get_material(i) as BaseMaterial3D
		if material != null and material.cull_mode != BaseMaterial3D.CULL_DISABLED:
			material.cull_mode = BaseMaterial3D.CULL_DISABLED


static func _load_mesh(path: String) -> Mesh:
	if ResourceLoader.exists(path):
		var mesh: Mesh = load(path) as Mesh
		if mesh != null:
			return mesh
	push_warning("Ship: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
	return null
