class_name HudWires
extends Node
## The HUD's damage wireframes: the hull the player flies (the YOU panel) and the target's (the target
## box), each a fixed `WirePreview` (the target menu's lines, `FeatureEdges`, held still from in front and above), its lines
## coloured by zone (`WireDamage`). A capital, Babylon 5 and the raider strike carrier are drawn from their far meshes, every
## rotating section's too, every other ship from its own hull mesh (with its mounted pods). The edges are found a slice a frame and kept for the session, shared with the
## target menu. The HUD's feed calls `follow` every frame; a viewport draws a frame only when its hull or a colour changes.
## `HudPainter` draws the textures into the YOU and target rects on every canvas, the cockpit's screens too. An unknown
## target shows its outline only (`outline_parts_of`, Q181), no damage, fading in and out as the target menu's does (Q176).
## The sections that heal pulse on both (`WireDamage.pulsed`).
##
## Console: provider `hud_wires`.

## The viewports' size, pixels (4:3, about twice the HUD's panels at 1 080 lines), and the window lines it is for: a smaller
## window draws them smaller (`view_px`), or thin lines fall between the panel's pixels and break into dots.
const VIEW_PX := Vector2i(320, 240)
const VIEW_LINES: float = 1080.0
const LEAST_VIEW_SHARE: float = 0.5
## Capitals drawn from their full pieces instead: the Asimov's far meshes are heavier than its full ones and draw about five
## times the lines.
const FULL_MESH_TYPES: Array[StringName] = [&"ea_asimov"]

var own: WirePreview = null
var target: WirePreview = null

# Per wire: the body and hull it shows ("<body id>|<hull key>"), and that hull's zones.
var _shown: Dictionary = {}
var _damage: Dictionary = {}
# How long the target box has shown its unknown outline, seconds, and the body it is of (the fade's seed).
var _outline_s: float = 0.0
var _outline_seed: int = 0
var _healing: Dictionary[WirePreview, int] = {}  # per wire: the sections that pulse now


func _ready() -> void:
	own = _make("Own")
	target = _make("Target")
	DebugConsole.registry.register_provider(&"hud_wires", ConsoleVars.new({
		&"own": {"get": func() -> String: return _describe(own), "doc": "The YOU panel's hull: its key, lines, zones, frames drawn"},
		&"target": {"get": func() -> String: return _describe(target), "doc": "The target box's hull: its key, lines, zones, frames drawn"},
		&"cache": {"get": func() -> int: return WirePreview.cache_size(), "doc": "Meshes whose edges are kept for the session"},
		&"target_outline": {"get": func() -> bool: return target != null and target.has_hull() and target.outline_only,
				"doc": "The target box shows an unknown contact's outline only (no lines inside, no damage)"},
		&"own_healing": {"get": func() -> int: return _healing.get(own, 0), "doc": "Sections of the player's ship that pulse now: they heal"},
		&"target_healing": {"get": func() -> int: return _healing.get(target, 0), "doc": "Sections of the target that pulse now: they heal"},
		&"target_alpha": {"get": target_alpha, "doc": "How opaque the target box's wireframe is drawn now (an unknown's outline fades)"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Shows `own_body` in the YOU panel and `target_body` in the target box (null: none), coloured by their damage now; an
## unidentified target (`target_unknown`) as its outline only.
func follow(own_body: Node, target_body: Node, target_unknown: bool = false) -> void:
	_follow(own, own_body)
	_follow(target, target_body, target_unknown)


func _process(delta: float) -> void:
	_outline_s += delta
	var px: Vector2i = view_px(get_viewport().get_visible_rect().size.y)
	own.set_view_size(px)
	target.set_view_size(px)


## The viewports' size for a window `lines` high: always about twice the panels, never more than `VIEW_PX`.
static func view_px(lines: float) -> Vector2i:
	return Vector2i((Vector2(VIEW_PX) * clampf(lines / VIEW_LINES, LEAST_VIEW_SHARE, 1.0)).round())


## How opaque the target box is drawn now: whole, or an unknown's outline coming and going (`TargetPreviewModel.fade_alpha`).
func target_alpha() -> float:
	if target == null or not target.has_hull() or not target.outline_only:
		return 1.0
	return TargetPreviewModel.fade_alpha(_outline_s, _outline_seed)


## The YOU panel's drawing, or null while it shows no hull.
func own_texture() -> Texture2D:
	return own.get_texture() if own != null and own.has_hull() else null


## The target box's drawing, or null while it shows no hull.
func target_texture() -> Texture2D:
	return target.get_texture() if target != null and target.has_hull() else null


## A body's wireframe parts (`WirePreview.show_hull`): its render pieces' meshes (`RenderPiece.wire_mesh`: the wire or far meshes of a
## capital's or Babylon 5's pieces, the rotating ones posed as they turn; the whole pieces of a `FULL_MESH_TYPES` capital),
## else the far mesh its asset names (the strike
## carrier's), else a ship's hull mesh and its mounted pods, else a capital's drawn mesh; empty for anything else.
static func parts_of(body: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var body_3d := body as Node3D
	if body_3d == null:
		return out
	var inverse: Transform3D = body_3d.global_transform.affine_inverse()
	var full: bool = body is CapitalShip and FULL_MESH_TYPES.has((body as CapitalShip).type_id)
	for node: Node in body_3d.find_children("*", "RenderPiece", true, false):
		var piece := node as RenderPiece
		var mesh: Mesh = piece.whole_mesh() if full else piece.wire_mesh()
		if mesh != null:
			var at: Transform3D = piece.far_node.global_transform if piece.far_node != null and not full else piece.global_transform
			out.append({"mesh": mesh, "transform": inverse * at})
	if not out.is_empty():
		return out
	out = CargoHull.parts(body as Ship) if body is Ship else out
	if not out.is_empty():
		return out
	var far: Mesh = far_mesh_of(body)
	if far != null:
		out.append({"mesh": far, "transform": Transform3D.IDENTITY})
		return out
	var ship := body as Ship
	if out.is_empty() and ship != null and ship.hull_mesh() != null:
		out.append({"mesh": ship.hull_mesh(), "transform": Transform3D.IDENTITY})
		var pods: CargoPods = CargoPods.of(ship)
		if pods != null:
			out.append_array(pods.mounted_parts())
	var capital := body as CapitalBody
	if out.is_empty() and capital != null and capital.drawn_mesh() != null:
		out.append({"mesh": capital.drawn_mesh(), "transform": Transform3D.IDENTITY})
	return out


## A ship type's wireframe parts with none of it in the world (a menu's view): its hull mesh, or a capital's pieces as `parts_of`
## draws them, the rotating ones at rest on their pivots. Empty for a type with no mesh.
static func parts_of_type(type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var spec: ShipSpec = ShipCatalog.hull_spec(type)
	if spec == null or spec.asset_id.is_empty():
		return out
	if not ShipCatalog.is_capital(type):
		var hull: Mesh = MeshAssets.for_asset(spec.asset_id)
		if hull != null:
			out.append({"mesh": hull, "transform": Transform3D.IDENTITY})
		return out
	var pieces: Dictionary = MeshAssets.read_manifest(spec.asset_id).get("pieces", {})
	for piece_name: String in pieces:
		var piece: Dictionary = pieces[piece_name]
		var entry: Dictionary = piece.get("mesh", {})
		var lod: Dictionary = {} if FULL_MESH_TYPES.has(type) else FarMeshRange.lod_of(entry)
		var dir: String = ShipSpec.ASSET_ROOT.path_join(spec.asset_id)
		var mesh: Mesh = OutlineAssets.wire_mesh(dir, entry)
		if mesh == null:
			mesh = MeshAssets.load_textured(dir, lod if not lod.is_empty() else entry)
		var at: Array = piece.get("pivot", [0.0, 0.0, 0.0])
		if mesh != null:
			out.append({"mesh": mesh, "transform": Transform3D(Basis.IDENTITY, Vector3(float(at[0]), float(at[1]), float(at[2])))})
	return out


## A body's outline solids (Q181: what it shows as an unknown contact), as `parts_of` places its wireframe: each render
## piece's (`RenderPiece.outline_mesh`), else its asset's own (a ship's, a capital's, a display model's) with its mounted
## pods'. Empty when its asset has none.
static func outline_parts_of(body: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var body_3d := body as Node3D
	if body_3d == null:
		return out
	var inverse: Transform3D = body_3d.global_transform.affine_inverse()
	for node: Node in body_3d.find_children("*", "RenderPiece", true, false):
		var piece := node as RenderPiece
		var mesh: Mesh = piece.outline_mesh()
		if mesh != null:
			var at: Transform3D = piece.far_node.global_transform if piece.far_node != null else piece.global_transform
			out.append({"mesh": mesh, "transform": inverse * at})
	if not out.is_empty():
		return out
	var spec: ShipSpec = (body as Ship).spec if body is Ship else ((body as CapitalBody).spec if body is CapitalBody else null)
	var asset_id: String = spec.asset_id if spec != null else ((body as DisplayModel).asset_id if body is DisplayModel else "")
	if asset_id.is_empty():
		return out
	var dir: String = ShipSpec.ASSET_ROOT.path_join(asset_id)
	var manifest: Dictionary = MeshAssets.read_manifest(asset_id)
	var hull: Mesh = OutlineAssets.outline_mesh(dir, manifest.get("mesh", {}))
	if hull == null:
		return out
	out.append({"mesh": hull, "transform": Transform3D.IDENTITY})
	var pods: CargoPods = CargoPods.of(body as Ship) if body is Ship else null
	var pod: Mesh = OutlineAssets.outline_mesh(dir, (manifest.get("pod", {}) as Dictionary).get("mesh", {})) if pods != null else null
	if pod != null:
		for mounted: Dictionary in pods.mounted_parts():
			out.append({"mesh": pod, "transform": mounted["transform"]})
	return out


## The far mesh a body's asset lists for its one hull mesh (`mesh.lods[0]`, the strike carrier's), or null.
static func far_mesh_of(body: Node) -> Mesh:
	var spec: ShipSpec = (body as Ship).spec if body is Ship else ((body as CapitalBody).spec if body is CapitalBody else null)
	if spec == null or spec.asset_id.is_empty():
		return null
	var lod: Dictionary = FarMeshRange.lod_of(MeshAssets.read_manifest(spec.asset_id).get("mesh", {}))
	return MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(spec.asset_id), lod) if not lod.is_empty() else null


## What names a body's hull: its asset (with its pod count), a capital's type (and what is left of one that came apart), the
## station's name.
static func hull_key_of(body: Node) -> String:
	var ship := body as Ship
	if ship != null and ship.spec != null:
		var pods: CargoPods = CargoPods.of(ship)
		var count: int = pods.count if pods != null else 0
		if not ship.boxes_off.is_empty():
			return "%s-%s" % [ship.spec.asset_id, ",".join(ship.boxes_off)]
		return ship.spec.asset_id if count == 0 else "%s+%d pods" % [ship.spec.asset_id, count]
	if body is CapitalShip:
		var cap := body as CapitalShip
		var left: String = cap.hull_piece.wire_name() if cap.hull_piece != null else ""
		return String(cap.type_id) if left.is_empty() else "%s/%s" % [cap.type_id, left]
	if body is CapitalBody and (body as CapitalBody).spec != null:
		return (body as CapitalBody).spec.asset_id
	return String(body.name) if body != null else ""


## How a body's lines are split: a capital's sections and weapon kinds, the station's sections, else its zones.
static func damage_of(body: Node) -> WireDamage:
	if body is CapitalShip and (body as CapitalShip).damage != null:
		return WireDamage.for_capital((body as CapitalShip).damage)
	if body is Station:
		return WireDamage.for_sections((body as Station).section_boxes)
	var hull: Damageable = Damageable.of(body)
	return WireDamage.for_layout(hull.zones.layout) if hull != null else WireDamage.whole()


## A body's damage now, one severity a zone of `damage_of`.
static func severities_of(body: Node) -> PackedFloat32Array:
	if body is CapitalShip and (body as CapitalShip).damage != null:
		return WireDamage.capital_severities((body as CapitalShip).damage)
	var hull: Damageable = Damageable.of(body)
	if hull == null:
		return PackedFloat32Array([0.0])
	if hull.zones.totals.is_empty():
		return PackedFloat32Array([1.0 - hull.hull.fraction()])
	return hull.zone_severities()


## The zones of a body that heal now: a capital's sections, none of any other's.
static func healing_of(body: Node) -> PackedInt32Array:
	var cap := body as CapitalShip
	return WireDamage.capital_healing(cap.damage, SimClock.now()) if cap != null and cap.damage != null else PackedInt32Array()


func _make(wire_name: String) -> WirePreview:
	var wire := WirePreview.new()
	wire.name = wire_name
	wire.fixed = true
	wire.size = VIEW_PX
	add_child(wire)
	return wire


func _follow(wire: WirePreview, body: Node, outline_only: bool = false) -> void:
	_healing[wire] = 0
	if body != null and not is_instance_valid(body):
		body = null
	var key: String = "" if body == null else "%d|%s%s" % [body.get_instance_id(), hull_key_of(body), "|outline" if outline_only else ""]
	if key != String(_shown.get(wire, "")):
		_shown[wire] = key
		var parts: Array[Dictionary] = []
		if body != null:
			parts = outline_parts_of(body) if outline_only else parts_of(body)
		if parts.is_empty():
			wire.clear()
			wire.set_live(false)
			_damage.erase(wire)
			return
		if outline_only:
			_damage.erase(wire)
			_outline_s = 0.0
			_outline_seed = body.get_instance_id()
			wire.show_hull(hull_key_of(body), parts, null, true)
		else:
			var damage: WireDamage = damage_of(body)
			_damage[wire] = damage
			wire.show_hull(hull_key_of(body), parts, damage)
		wire.set_live(true)
	if wire.has_hull() and body != null and not wire.outline_only:
		var colors: PackedColorArray = WireDamage.colors(severities_of(body))
		var healing: PackedInt32Array = healing_of(body)
		_healing[wire] = healing.size()
		wire.set_zone_colors(colors if healing.is_empty() else WireDamage.pulsed(colors, healing, SimClock.now()))


func _describe(wire: WirePreview) -> String:
	if wire == null or not wire.has_hull():
		return "none"
	if wire.outline_only:
		return "%s, outline only, %d frames" % [wire.hull_key, wire.renders]
	var damage: WireDamage = _damage.get(wire)
	return "%s, %d lines%s, %d zones, %d frames" % [wire.hull_key, wire.edge_count, " (building)" if wire.building else "",
			damage.zone_count if damage != null else 1, wire.renders]
